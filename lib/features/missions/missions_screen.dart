import 'package:flutter/services.dart';
import 'mission_attachments.dart';
import 'mission_images.dart';
import 'mission_actions.dart';
import 'pending_cards.dart';
import '../deliveries/decision_flow.dart';
import '../../data/mcp_client.dart';
import '../deliveries/deliveries_screen.dart';
import '../../widgets/edge_navigation.dart';
import 'mission_rail_card.dart';
import 'mission_cards.dart';
import 'mission_protocol.dart';
import '../../core/localization.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'mission_content.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme.dart';
import '../../data/connection_manager.dart';
import '../../data/mission_models.dart';
import '../../data/mission_providers.dart';
import '../../data/mission_repository.dart';
import '../../data/providers.dart';

/// Snapshot-driven mission workspace. Events invalidate the current view;
/// reconnect never reconstructs a transcript from missed token deltas.
class MissionsScreen extends ConsumerStatefulWidget {
  final String projectId, projectName;

  /// Selected once the missions load (opened from another screen).
  final String? initialMissionId;

  /// The second pane of a split view: only this mission's conversation, with
  /// its own live state; its back button closes the pane ([onClose]).
  final bool detailOnly;
  final VoidCallback? onClose;

  /// Offered as "Open beside" where the screen is wide enough for two missions.
  final ValueChanged<String>? onOpenBeside;
  const MissionsScreen({
    super.key,
    required this.projectId,
    required this.projectName,
    this.initialMissionId,
    this.detailOnly = false,
    this.onClose,
    this.onOpenBeside,
  });
  @override
  ConsumerState<MissionsScreen> createState() => _MissionsScreenState();
}

class _MissionsScreenState extends ConsumerState<MissionsScreen> {
  final _draft = TextEditingController();
  final _conversationScroll = ScrollController();
  bool _followLatest = false;
  void _scrollToLatest({bool force = false, int passes = 5}) {
    if (!force && !_followLatest) return;
    if (force) _followLatest = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_conversationScroll.hasClients || !_followLatest) return;
      _conversationScroll.jumpTo(_conversationScroll.position.maxScrollExtent);
      // Lazy list layout refines its extent as later markdown cards mount.
      if (passes > 0) {
        _scrollToLatest(passes: passes - 1);
        WidgetsBinding.instance.scheduleFrame();
      }
    });
  }

  MobileCapabilities? _capabilities;
  List<Mission> _missions = [];
  List<ProjectRepositoryInfo> _repositories = [];
  List<MissionProcess> _processes = [];
  MissionSnapshot? _snapshot;
  String? _selected, _error, _tool;

  /// Desktop's cards in this mission that wait for a decision, by card id
  /// (`<messageId>:<kind>:<index>`): their buttons show on the card itself.
  Map<String, PendingCard> _pending = const {};
  String? _deciding;

  /// Live reply text received as `agent_stream` deltas since the last snapshot
  /// (shown after the snapshot's own `streamingText`), and the deltas received
  /// since the current snapshot request started (merged by overlap when it lands).
  String _liveDelta = '', _sinceRequest = '';
  bool _requesting = false;
  Timer? _resyncTimer;
  String? _forwardMission;
  final _attempts = <String, ({String id, String text, String mode})>{};
  bool _loading = true, _acting = false;
  final _drafts = <String, String>{};
  int _epoch = 0, _snapshotVersion = 0;
  Timer? _refreshTimer;
  StreamSubscription? _messages, _link;
  String _mode = 'queue';
  MissionRepository? get _repo => ref.read(missionRepositoryProvider);
  bool get _online =>
      ref.read(connectionManagerProvider)?.isOnline ?? _repo != null;
  bool get _canControl => _capabilities?.control == true && _online && !_acting;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _wire();
        _load();
      }
    });
  }

  @override
  void didUpdateWidget(MissionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) {
      _epoch++;
      _snapshotVersion++;
      _selected = null;
      _forwardMission = null;
      _snapshot = null;
      _missions = [];
      _processes = [];
      _draft.clear();
      _attempts.clear();
      _drafts.clear();
      _acting = false;
      _load();
    }
  }

  void _wire() {
    final manager = ref.read(connectionManagerProvider);
    _messages = manager?.messages.listen((event) {
      final type = event['type'];
      if (event['projectId'] != widget.projectId) return;
      // A running app announcing its address arrives as a process update.
      if (type is String && type.startsWith('background_process.')) {
        final process = event['process'];
        if (process is! Map || process['chatId'] != _selected) return;
      } else if (type != 'mission.updated') {
        return;
      }
      if (event['conversationId'] == _selected &&
          event['tool'] is String &&
          mounted) {
        setState(() => _tool = event['tool'] as String);
      }
      // Token stream: append the delta in place instead of re-reading the
      // whole snapshot. A slow resync keeps it honest if a frame was lost.
      final delta = event['delta'];
      if (event['event'] == 'agent_stream' && delta is String) {
        if (event['conversationId'] == _selected && delta.isNotEmpty && mounted) {
          setState(() {
            _liveDelta += delta;
            if (_requesting) _sinceRequest += delta;
          });
          _resyncTimer ??= Timer(const Duration(seconds: 8), () {
            _resyncTimer = null;
            if (mounted) _refresh();
          });
        }
        return;
      }
      _refreshTimer ??= Timer(const Duration(milliseconds: 500), () {
        _refreshTimer = null;
        if (mounted) _refresh();
      });
    });
    _link = manager?.linkState.listen((state) {
      if (!mounted) return;
      if (state == LinkState.revoked) {
        _forgetMission('Device access was revoked. Pair with Desktop again.');
        return;
      }
      setState(() {});
      if (state == LinkState.online) _load();
    });
  }

  Future<void> _load() async {
    final repository = _repo;
    if (repository == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Pair with Desktop to open missions.';
        });
      }
      return;
    }
    final epoch = ++_epoch;
    try {
      final capabilities = await repository.capabilities();
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _capabilities = capabilities;
        _error = null;
        if (!capabilities.missions) {
          _snapshot = null;
          _missions = [];
          _processes = [];
          _draft.clear();
          _drafts.clear();
          _attempts.clear();
        }
      });
      if (capabilities.repositories) {
        final repositories = await repository.repositories(widget.projectId);
        if (!mounted || epoch != _epoch) return;
        setState(() => _repositories = repositories);
      }
      if (capabilities.missions) {
        final initial = widget.initialMissionId;
        if (initial != null && !_openedInitial) {
          _openedInitial = true;
          _select(initial);
        } else {
          await _refresh(epoch: epoch);
        }
      }
    } catch (error) {
      if (mounted && epoch == _epoch) setState(() => _error = '$error');
    } finally {
      if (mounted && epoch == _epoch) setState(() => _loading = false);
    }
  }

  Future<void> _refresh({int? epoch}) async {
    final repository = _repo;
    if (repository == null || _capabilities?.missions != true) return;
    final processErrorPrefix = context.tr('Process history could not refresh');
    final current = epoch ?? _epoch,
        version = ++_snapshotVersion,
        selected = _selected;
    _requesting = true;
    _sinceRequest = '';
    try {
      final missions = await repository.missions(widget.projectId);
      MissionSnapshot? snapshot;
      List<MissionProcess> processes = [];
      String? processError;
      if (selected != null) {
        snapshot = await repository.snapshot(widget.projectId, selected);
        if (_capabilities?.processes == true) {
          try {
            processes = await repository.processes(widget.projectId, selected);
          } catch (error) {
            if (error is MissionRequestException && error.revokesAccess) {
              rethrow;
            }
            processError = '$processErrorPrefix: $error';
          }
        }
      }
      if (!mounted ||
          current != _epoch ||
          version != _snapshotVersion ||
          selected != _selected) {
        return;
      }
      setState(() {
        _missions = missions;
        _snapshot = snapshot;
        _processes = processes;
        _error = processError;
        // Deltas that arrived while the request was out may already be in the
        // snapshot; keep only what it does not end with.
        _liveDelta = snapshot?.running == true
            ? liveTextAfterSnapshot(snapshot!.streamingText, _sinceRequest)
            : '';
        if (snapshot?.running != true) _tool = null;
      });
      unawaited(_loadPending());
    } catch (error) {
      if (!mounted || current != _epoch || version != _snapshotVersion) return;
      if (error is MissionRequestException && error.revokesAccess) {
        _forgetMission('$error');
        return;
      }
      setState(() => _error = '$error');
    } finally {
      if (version == _snapshotVersion) _requesting = false;
    }
  }

  void _forgetMission(String reason) {
    _epoch++;
    _snapshotVersion++;
    setState(() {
      _selected = null;
      _forwardMission = null;
      _snapshot = null;
      _missions = [];
      _processes = [];
      _repositories = [];
      _draft.clear();
      _drafts.clear();
      _attempts.clear();
      _acting = false;
      _capabilities = MobileCapabilities(reason: reason);
    });
  }

  bool _openedInitial = false;

  /// Uploaded attachments per mission, sent with that mission's next message.
  final Map<String, List<PendingAttachment>> _attachments = {};
  bool _attaching = false;

  Future<void> _attach() async {
    final cid = _selected;
    if (cid == null) return;
    setState(() => _attaching = true);
    try {
      final attachment = await pickAndAttach(context, ref, cid);
      if (attachment != null && mounted) setState(() => (_attachments[cid] ??= []).add(attachment));
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  /// Rename, favorite, archive or trash missions (Desktop's MCP surface).
  bool get _canOrganize => _capabilities?.canMcp('specrails_missions', 'update') ?? false;

  Future<void> _organize(String id, String title) async {
    final result = await showMissionActions(
      context,
      ref,
      missionId: id,
      title: title,
      onOpenBeside: widget.onOpenBeside == null || id == _selected ? null : () => widget.onOpenBeside!(id),
    );
    if (!mounted || result == null) return;
    if ((result == MissionActionResult.archived || result == MissionActionResult.trashed) && _selected == id) _select(null);
    await _refresh();
  }

  void _select(String? id) {
    if (id == null && _selected != null) _forwardMission = _selected;
    if (id != null) _forwardMission = null;
    _followLatest = id != null;
    if (_selected != null) _drafts[_selected!] = _draft.text;
    _draft.text = id == null ? '' : (_drafts[id] ?? '');
    _snapshotVersion++;
    setState(() {
      _selected = id;
      _snapshot = null;
      _processes = [];
      _tool = null;
      _error = null;
      _liveDelta = '';
      _sinceRequest = '';
    });
    _refresh();
  }

  Future<void> _act(
    Future<void> Function(MissionRepository repository) action,
  ) async {
    if (!_canControl || _repo == null) return;
    final epoch = _epoch;
    setState(() {
      _acting = true;
      _error = null;
    });
    try {
      await action(_repo!);
      if (mounted && epoch == _epoch) await _refresh();
    } catch (error) {
      if (mounted && epoch == _epoch) {
        if (error is MissionRequestException && error.revokesAccess) {
          _forgetMission('$error');
        } else {
          setState(() => _error = '$error');
        }
      }
    } finally {
      if (mounted && epoch == _epoch) setState(() => _acting = false);
    }
  }

  /// Re-reads which cards of the open mission wait for the person (Desktop's
  /// MCP `get`, the same list an MCP client decides from).
  Future<void> _loadPending() async {
    final cid = _selected;
    final client = ref.read(mcpClientProvider);
    if (cid == null || client == null || !(_capabilities?.canMcp('specrails_missions', 'card_decide') ?? false)) {
      if (_pending.isNotEmpty && mounted) setState(() => _pending = const {});
      return;
    }
    final env = await client.call('specrails_missions', {'action': 'get', 'ref': 'mission:$cid', 'fields': ['cards', 'intent']});
    if (!mounted || cid != _selected || !env.ok) return;
    final raw = env.data['pendingCards'] is List ? env.data['pendingCards'] as List : const [];
    setState(() => _pending = {
      for (final c in raw)
        if (PendingCard.fromJson(c) case final card? when decidableCardKinds.contains(card.kind) && card.decisions.isNotEmpty) card.id: card,
    });
  }

  /// The buttons of the card [kind] in message [messageId], when it waits.
  List<CardAction> _cardActions(String messageId, String kind, int index) {
    final card = _pending['$messageId:$kind:$index'];
    if (card == null) return const [];
    return [
      for (final (i, decision) in card.decisions.where((d) => d != 'dismiss').indexed)
        CardAction(
          context.tr(cardDecisionLabel(card.kind, decision)),
          _canControl && _deciding == null ? () => _decideCard(card, decision) : null,
          primary: i == 0,
        ),
    ];
  }

  /// Decides a card through Desktop's MCP (its policies, costs and
  /// confirmations); the reply then arrives in the chat like any other.
  Future<void> _decideCard(PendingCard card, String decision) async {
    setState(() => _deciding = card.id);
    try {
      final env = await runMcpOffer(
        context,
        ref,
        McpOffer(
          id: 'card_decide.$decision',
          label: context.tr(cardDecisionLabel(card.kind, decision)),
          tool: 'specrails_missions',
          // Do not wait for the agent's answer: it streams into the chat.
          args: {'action': 'card_decide', 'ref': 'mission:$_selected', 'cardId': card.id, 'decision': decision, 'options': {'waitMs': 0}},
        ),
        quiet: true,
      );
      if (env?.ok == true && mounted) setState(() => _pending = {..._pending}..remove(card.id));
      await _refresh();
    } finally {
      if (mounted) setState(() => _deciding = null);
    }
  }

  /// Cards Desktop attaches to a message without a block in its text (a spec
  /// just created, a PR whose CI failed…): their decisions under the message.
  List<Widget> _detachedCards(MissionMessage message) {
    final shown = parseMissionProtocol(message.content).map((p) => p.kind).toSet();
    return [
      for (final card in _pending.values)
        if (card.id.startsWith('${message.id}:') && !shown.contains(card.kind))
          MissionCard(
            key: ValueKey('detached-${card.id}'),
            part: MissionPart(card.kind),
            title: cardKindTitle(card.kind),
            actions: _cardActions(message.id, card.kind, int.tryParse(card.id.split(':').last) ?? 0),
          ),
    ];
  }

  /// Sends a tapped option (or reading) as the person's reply; a draft in
  /// the composer stays untouched.
  Future<void> _sendChoice(String choice) => _send(choice: choice);

  Future<void> _send({String? choice}) async {
    final cid = _selected;
    final attachments = choice != null ? <PendingAttachment>[] : [...?_attachments[cid]];
    // A message with only attachments names them (Desktop needs some text).
    final typed = choice?.trim() ?? _draft.text.trim();
    final text = typed.isNotEmpty ? typed : attachments.map((a) => '📎 ${a.name}').join('\n');
    if (cid == null || text.isEmpty || !_canControl) return;
    // A timeout is ambiguous. Keep the same key when retrying identical text so
    // the durable Desktop inbox can acknowledge it without a second AI turn.
    var attempt = _attempts[cid];
    if (attempt == null || attempt.text != text) {
      attempt = (
        id: List.generate(
          16,
          (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join(),
        text: text,
        mode: _mode,
      );
      _attempts[cid] = attempt;
    }
    _scrollToLatest(force: true);
    final request = attempt;
    await _act((repository) async {
      await repository.send(
        widget.projectId,
        cid,
        text,
        request.id,
        mode: request.mode,
        attachmentIds: [for (final a in attachments) a.id],
      );
      _attempts.remove(cid);
      if (choice != null) return;
      _attachments.remove(cid);
      _drafts.remove(cid);
      if (mounted && _selected == cid && _draft.text.trim() == text) {
        _draft.clear();
      }
    });
  }

  Future<void> _newMission() async {
    if (!_canControl || _repo == null) return;
    final providers =
        ref
            .read(projectsProvider)
            .asData
            ?.value
            .where((project) => project.id == widget.projectId)
            .firstOrNull
            ?.providers ??
        ['claude', 'codex'];
    final choice =
        await showDialog<({String provider, String? model, int tier, String? effort})>(
          context: context,
          builder: (context) => _NewMissionDialog(
            repository: _repo!,
            providers: providers.isEmpty ? ['claude'] : providers,
          ),
        );
    if (choice == null || !mounted) return;
    final projectId = widget.projectId;
    await _act((repository) async {
      final id = await repository.create(
        projectId,
        provider: choice.provider,
        model: choice.model,
        tier: choice.tier,
        effort: choice.effort,
      );
      if (mounted && widget.projectId == projectId) _select(id);
    });
  }

  Future<void> _edit(PendingMissionMessage message) async {
    final edited = await showDialog<String>(
      context: context,
      builder: (context) => _EditQueuedDialog(initialText: message.text),
    );
    if (edited != null &&
        edited.trim().isNotEmpty &&
        mounted &&
        _selected != null) {
      final cid = _selected!;
      await _act((repository) async {
        try {
          await repository.edit(widget.projectId, cid, message.id, edited);
        } catch (_) {
          // A provider may claim the queued input while the edit dialog is open.
          // Keep the user's revision as a new draft instead of silently losing it.
          _drafts[cid] = edited;
          if (mounted && _selected == cid) _draft.text = edited;
          rethrow;
        }
      });
    }
  }

  @override
  void dispose() {
    _epoch++;
    _messages?.cancel();
    _link?.cancel();
    _refreshTimer?.cancel();
    _resyncTimer?.cancel();
    _conversationScroll.dispose();
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(desktopProvider, (previous, next) {
      if (previous?.hubInstanceId != next?.hubInstanceId ||
          previous?.deviceId != next?.deviceId ||
          previous?.token != next?.token) {
        _messages?.cancel();
        _link?.cancel();
        _forgetMission('Connection changed. Checking mission access…');
        _wire();
        _load();
      }
    });
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Column(
      children: [
        if (_error != null) _notice(_error!, error: true, action: _load),
        if (!_online)
          _notice(
            'Disconnected · showing the last received state. Controls resume after reconnect.',
          ),
        if (_capabilities?.reason != null) _notice(_capabilities!.reason!),
        if (_capabilities?.missions != true)
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lock_outline,
                      size: 42,
                      color: context.colors.textMuted,
                    ),
                    const SizedBox(height: 16),
                    const AppText(
                      'Missions are not available on this connection',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const AppText('Check again'),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          Expanded(
            // Esc leaves the open mission (or closes a split pane).
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  if (widget.detailOnly) {
                    widget.onClose?.call();
                  } else if (_selected != null) {
                    _select(null);
                  }
                },
              },
              child: widget.detailOnly ? _detail() : LayoutBuilder(
              builder: (context, size) {
                final wide = size.maxWidth >= 900;
                return EdgeNavigation(
                  onBack: !wide && _selected != null
                      ? () => _select(null)
                      : null,
                  onForward:
                      !wide &&
                          _selected == null &&
                          _forwardMission != null &&
                          _missions.any((m) => m.id == _forwardMission)
                      ? () => _select(_forwardMission)
                      : null,
                  child: Row(
                    children: [
                      if (wide || _selected == null)
                        SizedBox(
                          width: wide ? 300 : size.maxWidth,
                          child: _list(),
                        ),
                      if (wide) const VerticalDivider(width: 1),
                      if (wide || _selected != null) Expanded(child: _detail()),
                    ],
                  ),
                );
              },
            ),
            ),
          ),
      ],
    );
  }

  Widget _notice(String text, {bool error = false, VoidCallback? action}) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: (error ? context.colors.danger : context.colors.info).withValues(
          alpha: .1,
        ),
        child: Row(
          children: [
            Expanded(child: AppText(text, style: const TextStyle(fontSize: 12))),
            if (action != null)
              IconButton(
                onPressed: action,
                tooltip: context.tr('Retry'),
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
      );
  Widget _list() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_forwardMission != null &&
                _missions.any((m) => m.id == _forwardMission))
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: context.tr('Forward'),
                  onPressed: () => _select(_forwardMission),
                  icon: const Icon(Icons.arrow_forward),
                ),
              ),
            AppText(
              'MISSIONS',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: context.colors.primary,
                letterSpacing: 1.8,
              ),
            ),
            const SizedBox(height: 8),
            const AppText(
              'What shall we work on?',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              _repositories.isEmpty
                  ? context.tr('Talk to your missions. Desktop handles the work.')
                  : context.trf('{n} repositories · one shared backlog', {'n': _repositories.length}),
              style: TextStyle(color: context.colors.textMuted),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _canControl ? _newMission : null,
              icon: const Icon(Icons.add),
              label: const AppText('New mission'),
            ),
          ],
        ),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (_missions.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: AppText(
                    'Start a mission to discuss a spec, plan changes or follow an implementation.',
                  ),
                ),
              ..._missions.map(
                // Right-click (mouse, iPad trackpad) opens the same actions as a long-press.
                (mission) => GestureDetector(
                  onSecondaryTap: _canOrganize ? () => _organize(mission.id, mission.title) : null,
                  child: ListTile(
                  selected: mission.id == _selected,
                  leading: Icon(
                    mission.running
                        ? Icons.motion_photos_on
                        : Icons.chat_bubble_outline,
                    // Live work reads in the running colour (graphite's white primary is not a state).
                    color: mission.running
                        ? context.colors.info
                        : context.colors.textMuted,
                  ),
                  title: Text(
                    mission.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${mission.provider} · ${context.tr(mission.running ? 'Working' : 'Conversation')}',
                  ),
                  trailing: const Icon(Icons.chevron_right, size: 18),
                  onTap: () => _select(mission.id),
                  onLongPress: _canOrganize ? () => _organize(mission.id, mission.title) : null,
                ),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
  Widget _detail() {
    if (_selected == null) {
      return const Center(
        child: AppText(
          'Select a mission to see the conversation and live work.',
        ),
      );
    }
    final snapshot = _snapshot;
    _scrollToLatest();
    if (snapshot == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 12, 8),
          child: Row(
            children: [
              widget.detailOnly
                  ? IconButton(
                      key: const ValueKey('close-split'),
                      onPressed: widget.onClose,
                      tooltip: context.tr('Close this pane'),
                      icon: const Icon(Icons.close),
                    )
                  : IconButton(
                      onPressed: () => _select(null),
                      tooltip: context.tr('All missions'),
                      icon: const Icon(Icons.arrow_back),
                    ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      snapshot.mission.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${snapshot.mission.provider} · ${snapshot.mission.model ?? context.tr('Default model')} · ${context.tr(snapshot.running ? 'Working' : 'Ready for a message')}',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (snapshot.running)
                IconButton(
                  onPressed: _canControl
                      ? () => _act(
                          (repository) =>
                              repository.abort(widget.projectId, _selected!),
                        )
                      : null,
                  tooltip: context.tr(
                    'Stop mission and cancel queued messages',
                  ),
                  icon: Icon(
                    Icons.stop_circle_outlined,
                    color: context.colors.danger,
                  ),
                ),
              if (_canOrganize)
                IconButton(
                  key: const ValueKey('mission-actions'),
                  onPressed: () => _organize(_selected!, snapshot.mission.title),
                  tooltip: context.tr('Mission actions'),
                  icon: const Icon(Icons.more_vert),
                ),
            ],
          ),
        ),
        if (_repositories.isNotEmpty)
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: _repositories
                  .map(
                    (repository) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Chip(
                        label: Text(
                          repository.name,
                          style: const TextStyle(fontSize: 11),
                        ),
                        avatar: Icon(
                          repository.kind == 'git'
                              ? Icons.account_tree_outlined
                              : Icons.folder_outlined,
                          size: 14,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollUpdateNotification &&
                  notification.dragDetails != null) {
                _followLatest = notification.metrics.extentAfter < 80;
              }
              return false;
            },
            child: ListView(
              key: const ValueKey('mission-conversation'),
              controller: _conversationScroll,
              padding: const EdgeInsets.all(16),
              children: [
                if (snapshot.truncated)
                  AppText(
                    'Showing recent conversation excerpts. Open Desktop for the complete history.',
                    style: TextStyle(color: context.colors.textMuted),
                  ),
                ...snapshot.messages.map(_message),
                if (snapshot.running || _liveDelta.isNotEmpty)
                  _bubble(
                    snapshot.streamingText.isEmpty && _liveDelta.isEmpty
                        ? (_tool == null
                              ? context.tr('Working on the mission…')
                              : context.trf('Using {tool}…', {'tool': _tool}))
                        : snapshot.streamingText + _liveDelta,
                    live: true,
                  ),
                if (snapshot.messages.isEmpty && !snapshot.running && _liveDelta.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: AppText(
                      'Describe what you want to build. Reference a spec with # and include the repositories it affects.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.textMuted),
                    ),
                  ),
                ...snapshot.pending.map(
                  (message) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppText(
                            message.mode == 'steer'
                                ? 'Pending steering'
                                : 'Queued for the next turn',
                            style: TextStyle(
                              color: context.colors.warning,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(message.text),
                          if (message.truncated)
                            AppText(
                              'Long message preview · edit the complete text on Desktop.',
                              style: TextStyle(
                                fontSize: 11,
                                color: context.colors.textMuted,
                              ),
                            ),
                          Wrap(
                            alignment: WrapAlignment.end,
                            children: [
                              TextButton(
                                onPressed: _canControl && !message.truncated
                                    ? () => _edit(message)
                                    : null,
                                child: const AppText('Edit'),
                              ),
                              TextButton(
                                onPressed: _canControl
                                    ? () => _act(
                                        (repository) => repository.steer(
                                          widget.projectId,
                                          _selected!,
                                          message.id,
                                        ),
                                      )
                                    : null,
                                child: const AppText('Steer now'),
                              ),
                              IconButton(
                                onPressed: _canControl
                                    ? () => _act(
                                        (repository) => repository.remove(
                                          widget.projectId,
                                          _selected!,
                                          message.id,
                                        ),
                                      )
                                    : null,
                                tooltip: context.tr('Remove queued message'),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_processes.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: 16, bottom: 8),
                    child: Text(
                      context.tr('Apps & process history').toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        color: context.colors.textMuted,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                ..._processes.map(
                  (process) => Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          leading: Icon(
                            Icons.terminal,
                            color: process.status == 'running'
                                ? context.colors.primary
                                : context.colors.textMuted,
                          ),
                          title: Text(
                            process.command,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${process.repositoryName ?? 'Project'} · ${process.status}${process.error == null ? '' : '\n${process.error}'}',
                          ),
                          onTap: () => showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => _ProcessLogs(
                              repository: _repo!,
                              pid: widget.projectId,
                              cid: _selected!,
                              process: process,
                            ),
                          ),
                          trailing: process.canStop
                              ? IconButton(
                                  onPressed: _canControl
                                      ? () => _act(
                                          (repository) =>
                                              repository.stopProcess(
                                                widget.projectId,
                                                _selected!,
                                                process,
                                              ),
                                        )
                                      : null,
                                  tooltip: context.tr('Stop this process'),
                                  icon: const Icon(Icons.stop_circle_outlined),
                                )
                              : const Icon(Icons.chevron_right),
                        ),
                        // Outside the tile so it is its own tap target and
                        // accessibility node, not merged into "view logs".
                        if (process.appUrl case final url?)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(68, 0, 16, 8),
                            child: _AppLink(url: url),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_capabilities?.canMcp('specrails_missions', 'card_decide') ?? false)
          PendingCardsPanel(
            // Card decisions sit on the cards in the chat; this keeps the mission's own next steps.
            showCards: false,
            missionId: _selected!,
            revision: Object.hash(snapshot.messages.length, snapshot.messages.lastOrNull?.id, snapshot.running),
            enabled: _canControl,
            onDecided: _refresh,
          ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: context.colors.surfaceAlt)),
            ),
            child: Column(
              children: [
                if (snapshot.running)
                  Row(
                    children: [
                      AppText(
                        'Follow-up',
                        style: TextStyle(
                          fontSize: 12,
                          color: context.colors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: _mode,
                          items: const [
                            DropdownMenuItem(
                              value: 'queue',
                              child: AppText('Queue next turn'),
                            ),
                            DropdownMenuItem(
                              value: 'steer',
                              child: AppText('Steer current work'),
                            ),
                          ],
                          onChanged: _canControl
                              ? (value) => setState(() => _mode = value!)
                              : null,
                        ),
                      ),
                    ],
                  ),
                PendingAttachmentsBar(
                  items: _attachments[_selected] ?? const [],
                  onRemove: (a) => setState(() => _attachments[_selected!]?.remove(a)),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (_capabilities?.canMcp('specrails_missions', 'attach') ?? false)
                      IconButton(
                        key: const ValueKey('mission-attach'),
                        tooltip: context.tr('Attach a photo or file'),
                        onPressed: _canControl && !_attaching ? _attach : null,
                        icon: _attaching
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.add_photo_alternate_outlined),
                      ),
                    Expanded(
                      // ⌘↵ / Ctrl+↵ sends from a hardware keyboard (iPad, Android tablets).
                      child: CallbackShortcuts(
                        bindings: {
                          const SingleActivator(LogicalKeyboardKey.enter, meta: true): () {
                            if (_canControl) _send();
                          },
                          const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
                            if (_canControl) _send();
                          },
                        },
                        child: TextField(
                        key: const ValueKey('mission-composer'),
                        controller: _draft,
                        enabled: _capabilities?.control == true,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 40000,
                        decoration: InputDecoration(
                          hintText: context.tr('Message the mission…'),
                          counterText: '',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: _canControl && (_draft.text.trim().isNotEmpty || (_attachments[_selected]?.isNotEmpty ?? false))
                          ? _send
                          : null,
                      tooltip: snapshot.running && _mode == 'queue'
                          ? context.tr('Queue message')
                          : context.tr('Send message'),
                      icon: _acting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.arrow_upward),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Loads a message image of [cid], fixed at build time so a later mission
  /// switch cannot point the request at another mission.
  MissionImageLoader _imageLoader(MissionRepository repo, String cid) =>
      (aid) => repo.attachmentImage(widget.projectId, cid, aid);

  Widget _message(MissionMessage message) {
    if (message.role == 'system') {
      final card = message.card;
      if (card == null) return const SizedBox.shrink();
      return MissionRailCard(
        key: ValueKey('delivery:${widget.projectId}:$_selected:${message.id}'),
        part: MissionPart('delivery', data: card),
        projectId: widget.projectId,
        conversationId: _selected ?? '',
        enabled: _canControl,
      );
    }
    return Column(
      crossAxisAlignment: message.role == 'user'
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        _bubble(
          message.content,
          message: message,
          user: message.role == 'user',
          actionable:
              message.role == 'assistant' &&
              _snapshot?.messages.lastOrNull?.id == message.id,
        ),
        if (message.attachments.isNotEmpty && _repo != null && _selected != null)
          MissionImages(
            cacheScope: '${widget.projectId}/$_selected',
            attachments: message.attachments,
            alignEnd: message.role == 'user',
            load: _imageLoader(_repo!, _selected!),
          ),
        ..._detachedCards(message),
        if (message.role == 'user')
          Padding(
            padding: const EdgeInsets.only(right: 8, bottom: 12),
            child: Tooltip(
              message:
                  message.status == 'interrupted' ||
                      message.status == 'cancelled'
                  ? context.tr('Message ${message.status}')
                  : context.tr('Message ${message.receipt}'),
              child: Icon(
                message.status == 'cancelled' || message.status == 'interrupted'
                    ? Icons.error_outline
                    : message.receipt == 'read' || message.receipt == 'received'
                    ? Icons.done_all
                    : Icons.check,
                size: 14,
                color:
                    message.status == 'cancelled' ||
                        message.status == 'interrupted'
                    ? context.colors.warning
                    : message.receipt == 'read'
                    ? context.colors.success
                    : context.colors.textMuted,
              ),
            ),
          ),
      ],
    );
  }

  Widget _bubble(
    String text, {
    bool user = false,
    bool live = false,
    bool actionable = false,
    MissionMessage? message,
  }) => Align(
    alignment: user ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      constraints: const BoxConstraints(maxWidth: 760),
      decoration: BoxDecoration(
        color: user
            ? context.colors.primary.withValues(alpha: .1)
            : context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: live
            ? Border.all(color: context.colors.primary.withValues(alpha: .35))
            : null,
      ),
      child: MissionContent(
        text: text,
        user: user,
        live: live,
        cardBuilder: (part) => part.kind == 'rail-launch'
            ? MissionRailCard(
                part: part,
                projectId: widget.projectId,
                conversationId: _selected ?? '',
                enabled: _canControl && !live,
                canLaunch: actionable,
                key: ValueKey(
                  'proposal:$_selected:${message?.id}:${part.proposalIndex}',
                ),
                messageId: message?.id,
                intent: message?.intents
                    .where((i) => i['proposalIndex'] == part.proposalIndex)
                    .firstOrNull,
              )
            : MissionCard(
                part: part,
                actions: live || message == null ? const [] : _cardActions(message.id, part.kind, 0),
                onChoose: actionable && _canControl && !live ? _sendChoice : null,
                onReview: part.kind == 'delivery' &&
                        part.data['prDeliveryId'] is String &&
                        (_capabilities?.canMcp('specrails_deliveries', 'get') ?? false)
                    ? () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DeliveryScreen(
                            deliveryRef: part.data['prDeliveryId'] as String,
                            projectId: widget.projectId,
                          ),
                        ),
                      )
                    : null,
              ),
        showOptions: actionable && !live,
        // A quick reply, as in any chat: the choice is sent as the person's answer.
        onChoose: actionable && _canControl && !_acting ? _sendChoice : null,
      ),
    ),
  );
}

class _EditQueuedDialog extends StatefulWidget {
  final String initialText;
  const _EditQueuedDialog({required this.initialText});
  @override
  State<_EditQueuedDialog> createState() => _EditQueuedDialogState();
}

class _EditQueuedDialogState extends State<_EditQueuedDialog> {
  late final text = TextEditingController(text: widget.initialText);
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const AppText('Edit queued message'),
    content: TextField(controller: text, maxLines: 5, maxLength: 40000),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const AppText('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, text.text),
        child: const AppText('Save'),
      ),
    ],
  );
}

class _NewMissionDialog extends StatefulWidget {
  final List<String> providers;
  final MissionRepository repository;
  const _NewMissionDialog({required this.providers, required this.repository});
  @override
  State<_NewMissionDialog> createState() => _NewMissionDialogState();
}

class _NewMissionDialogState extends State<_NewMissionDialog> {
  late String provider = widget.providers.first;
  int tier = 3;
  String? model, modelError, effort;
  List<Map<String, dynamic>> models = [];

  /// Reasoning efforts the provider offers (Desktop's model catalog).
  List<String> efforts = [];
  bool loading = true;
  int request = 0;
  @override
  void initState() {
    super.initState();
    _loadModels();
  }

  Future<void> _loadModels() async {
    final current = ++request;
    setState(() {
      loading = true;
      model = null;
      models = [];
      efforts = [];
      effort = null;
      modelError = null;
    });
    try {
      final catalog = await widget.repository.models(provider);
      if (!mounted || current != request) return;
      setState(() {
        models = missionRows(catalog['models']).where((row) => row['value'] is String).toList();
        efforts = [for (final e in (catalog['efforts'] is List ? catalog['efforts'] as List : const [])) '$e'];
      });
    } catch (_) {
      if (mounted && current == request) {
        setState(
          () => modelError =
              'Models unavailable. Desktop will use the provider default.',
        );
      }
    } finally {
      if (mounted && current == request) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const AppText('New mission'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButton<String>(
            isExpanded: true,
            value: provider,
            items: widget.providers
                .map(
                  (value) => DropdownMenuItem(value: value, child: Text(value)),
                )
                .toList(),
            onChanged: (value) {
              if (value == null) return;
              setState(() => provider = value);
              _loadModels();
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('model-$provider-$request'),
            initialValue: model ?? '',
            isExpanded: true,
            decoration: InputDecoration(
              labelText: context.tr('Model'),
              helperText: loading ? context.tr('Loading models…') : (modelError == null ? null : context.tr(modelError!)),
              helperMaxLines: 3,
            ),
            items: [
              const DropdownMenuItem(
                value: '',
                child: AppText('Provider default'),
              ),
              for (final entry in models)
                DropdownMenuItem(
                  value: entry['value'] as String,
                  child: Text(
                    '${entry['label'] ?? entry['name'] ?? entry['value']}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: loading
                ? null
                : (value) => setState(() => model = value == '' ? null : value),
          ),
          if (efforts.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('effort-$provider-$request'),
              initialValue: effort ?? '',
              isExpanded: true,
              decoration: InputDecoration(labelText: context.tr('Effort')),
              items: [
                const DropdownMenuItem(value: '', child: AppText('Provider default')),
                for (final e in efforts) DropdownMenuItem(value: e, child: AppText(effortLabel(e))),
              ],
              onChanged: (value) => setState(() => effort = value == '' ? null : value),
            ),
          ],
          const SizedBox(height: 12),
          DropdownButton<int>(
            isExpanded: true,
            value: tier,
            items: const [
              DropdownMenuItem(
                value: 0,
                child: AppText('Observe · read project context'),
              ),
              DropdownMenuItem(
                value: 1,
                child: AppText('Edit · create and refine specs'),
              ),
              DropdownMenuItem(
                value: 2,
                child: AppText('Operate · launch implementations'),
              ),
              DropdownMenuItem(
                value: 3,
                child: AppText('Autonomous · all agent actions'),
              ),
            ],
            onChanged: (value) => setState(() => tier = value!),
          ),
          const SizedBox(height: 12),
          AppText(
            'Work starts only after you send a message.',
            style: TextStyle(fontSize: 12, color: context.colors.textMuted),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const AppText('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          provider: provider,
          model: model,
          tier: tier,
          effort: effort,
        )),
        child: const AppText('Create'),
      ),
    ],
  );
}

class _ProcessLogs extends StatefulWidget {
  final MissionRepository repository;
  final String pid, cid;
  final MissionProcess process;
  const _ProcessLogs({
    required this.repository,
    required this.pid,
    required this.cid,
    required this.process,
  });
  @override
  State<_ProcessLogs> createState() => _ProcessLogsState();
}

class _ProcessLogsState extends State<_ProcessLogs> {
  Map<String, dynamic>? logs;
  String? error;
  Timer? timer;
  bool loading = false;
  @override
  void initState() {
    super.initState();
    _load();
    timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (widget.process.canStop) _load();
    });
  }

  Future<void> _load() async {
    if (loading) return;
    loading = true;
    try {
      final value = await widget.repository.logs(
        widget.pid,
        widget.cid,
        widget.process,
      );
      if (mounted) {
        setState(() {
          logs = value;
          error = null;
        });
      }
    } catch (failure) {
      if (mounted) setState(() => error = '$failure');
    } finally {
      loading = false;
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .8,
      child: Column(
        children: [
          ListTile(
            title: const AppText('Process output'),
            subtitle: Text(widget.process.command, maxLines: 2),
            trailing: IconButton(
              onPressed: () => Navigator.pop(context),
              tooltip: context.tr('Close logs'),
              icon: const Icon(Icons.close),
            ),
          ),
          if (error != null)
            ListTile(
              title: Text(
                error!,
                style: TextStyle(color: context.colors.danger),
              ),
              trailing: IconButton(
                onPressed: _load,
                tooltip: context.tr('Retry logs'),
                icon: const Icon(Icons.refresh),
              ),
            ),
          if (logs?['truncated'] == true)
            const AppText('Earlier output was truncated.'),
          Expanded(
            child: logs == null
                ? const Center(child: CircularProgressIndicator())
                : SelectionArea(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: missionRows(logs!['lines'])
                          .map(
                            (row) => Text(
                              '${row['source'] ?? ''}  ${row['line'] ?? row['text'] ?? ''}',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                color: row['source'] == 'stderr'
                                    ? context.colors.warning
                                    : context.colors.textPrimary,
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
          ),
        ],
      ),
    ),
  );
}

/// A running app's LAN address, tappable to open it in the phone's browser.
class _AppLink extends StatelessWidget {
  final String url;
  const _AppLink({required this.url});

  @override
  Widget build(BuildContext context) {
    final color = context.colors.primary;
    return Tooltip(
      message: context.tr('Open app'),
      child: InkWell(
        onTap: () => openAppUrl(context, url),
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(Icons.open_in_browser, size: 18, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  // Host and port are what matter; the link opens the full URL.
                  url
                      .replaceFirst(RegExp(r'^https?://'), '')
                      .replaceFirst(RegExp(r'/$'), ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                    decorationColor: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a mission app's LAN address in the phone's own browser.
Future<void> openAppUrl(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  final opened =
      uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: AppText(
          'Could not open the app. Check that this phone is on the same Wi-Fi as Desktop.',
        ),
      ),
    );
  }
}

/// Interface key for a reasoning effort.
String effortLabel(String effort) => switch (effort) {
  'minimal' => 'Minimal',
  'low' => 'Low',
  'medium' => 'Medium',
  'high' => 'High',
  'xhigh' => 'Very high',
  'max' => 'Max',
  'ultra' => 'Ultra',
  _ => effort,
};
