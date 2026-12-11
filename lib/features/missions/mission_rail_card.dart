import 'dart:async';
import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/desktop_repository.dart';
import '../../data/providers.dart';
import '../deliveries/decision_flow.dart';
import '../../data/mission_models.dart';
import '../jobs/job_detail_screen.dart';
import 'mission_cards.dart';
import 'mission_protocol.dart';
import '../../widgets/swipe_back_route.dart';
import '../../widgets/adaptive.dart';

class RailRequestFailure implements Exception {
  final int status;
  final String message;
  const RailRequestFailure(this.status, this.message);
  @override
  String toString() => message;
}

Future<Map<String, dynamic>> railRequest(
  WidgetRef ref,
  String method,
  String path, [
  Object? body,
]) async {
  if (ref.read(demoModeProvider)) throw Exception('Demo');
  final session = ref.read(desktopSessionProvider);
  if (!session.isOnline) throw Exception('Desktop is offline');
  final result = await session.rpc.request(
    method,
    path,
    body: body,
    timeout: const Duration(seconds: 30),
  );
  if (!result.ok) {
    throw RailRequestFailure(
      result.status,
      '${result.map['error'] ?? 'HTTP ${result.status}'}',
    );
  }
  return result.map;
}

/// The project's rails, specs, loops and profiles come from Desktop's MCP
/// tools (through [DesktopRepository]); like [railRequest], not in the demo
/// and not while Desktop is offline.
DesktopRepository railRepository(WidgetRef ref) {
  if (ref.read(demoModeProvider)) throw Exception('Demo');
  final repo = ref.read(repoProvider);
  if (repo == null || !ref.read(desktopSessionProvider).isOnline) throw Exception('Desktop is offline');
  return repo;
}

class MissionRailCard extends ConsumerStatefulWidget {
  final MissionPart part;
  final String projectId, conversationId;
  final bool enabled, canLaunch;
  final String? messageId;
  final Map<String, dynamic>? intent;

  /// Opens the delivery's review (changes, checks, decisions) on the phone.
  final VoidCallback? onReview;

  /// Sets the launch aside (Dismiss); null: not offered.
  final VoidCallback? onDismiss;

  /// What became of the launch ("Launched", "Dismissed"); null while open.
  final String? outcome;

  /// The delivery's own moves (merge, publish, discard…).
  final Widget? decisions;

  /// What a run that waits (paused, at a limit, asking) can do now.
  final Widget Function(String runId, String hold)? onHeld;

  /// Told when the launch went through.
  final VoidCallback? onLaunched;
  const MissionRailCard({
    super.key,
    required this.part,
    required this.projectId,
    required this.conversationId,
    required this.enabled,
    this.canLaunch = false,
    this.messageId,
    this.intent,
    this.onReview,
    this.onDismiss,
    this.outcome,
    this.decisions,
    this.onHeld,
    this.onLaunched,
  });
  @override
  ConsumerState<MissionRailCard> createState() => _MissionRailCardState();
}

class _MissionRailCardState extends ConsumerState<MissionRailCard> {
  Timer? _timer;
  Map<String, dynamic>? _active;
  Map<String, dynamic>? _launch;
  String? _error;
  bool _busy = false, _loading = false;
  int? get _index => int.tryParse(
    '${_launch?['railIndex'] ?? widget.intent?['railIndex'] ?? widget.part.data['railIndex']}',
  );
  List<String> get _runs => {
    ...cardStrings(widget.part.data['runIds']),
    ...cardStrings(_launch?['runIds']),
    ...cardStrings(widget.intent?['runIds']),
  }.toList();

  /// Whether its run may be going: only then is its rail worth following. A
  /// long mission holds many finished cards, and each used to ask Desktop
  /// about its rail every five seconds for as long as the chat was open.
  bool get _live => widget.part.kind == 'delivery' ? widget.part.data['decision'] == 'building' : _launch != null;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(MissionRailCard old) {
    super.didUpdateWidget(old);
    if (old.part.data['decision'] != widget.part.data['decision']) _follow();
  }

  void _follow() {
    if (!_live) {
      _timer?.cancel();
      _timer = null;
      _active = null;
      return;
    }
    _refresh();
    _timer ??= Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading || !widget.enabled || _index == null) return;
    _loading = true;
    try {
      final rails = await railRepository(ref).rails(widget.projectId);
      final rail = rails.where((r) => r['railIndex'] == _index).firstOrNull;
      final running = rail != null && rail['status'] == 'running';
      if (mounted) setState(() => _active = running ? rail : null);
    } catch (_) {
      if (mounted) setState(() => _active = null);
    } finally {
      _loading = false;
    }
  }

  Future<void> _stop() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const AppText('Stop rail?'),
        content: const AppText('The current execution will be stopped.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const AppText('Stop'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Stop the referenced execution, never a newer run which reused the rail.
      final repo = railRepository(ref);
      for (final id in _visibleRuns.where(
        (id) => id == _active?['jobId'] || id == _active?['loopRunId'],
      )) {
        if (!await repo.cancelJob(widget.projectId, id)) {
          throw Exception('Could not stop the run. Try again.');
        }
      }
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> get _visibleRuns {
    if (_runs.isNotEmpty) return _runs;
    // Legacy Desktop omitted runIds; only associate the active rail when its
    // ticket selection matches the card. Never attach an unrelated reused rail.
    final proposed = widget.part.data['ticketIds'];
    final activeTickets = _active?['ticketIds'];
    if (proposed is List &&
        activeTickets is List &&
        proposed.isNotEmpty &&
        proposed.length == activeTickets.length &&
        proposed.every(activeTickets.contains)) {
      return [
        if (_active?['loopRunId'] is String) _active!['loopRunId'],
        if (_active?['jobId'] is String) _active!['jobId'],
      ];
    }
    return [];
  }

  @override
  Widget build(BuildContext context) {
    final current = _visibleRuns.where((id) => id == _active?['jobId'] || id == _active?['loopRunId']).firstOrNull;
    final running = current != null;
    final hold = running && _active?['hold'] is String ? _active!['hold'] as String : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MissionCard(
          onReview: widget.onReview,
          // Desktop's live hold of the run (paused, a question…) tells its state.
          part: hold != null
              ? MissionPart(widget.part.kind, text: widget.part.text, proposalIndex: widget.part.proposalIndex, data: {...widget.part.data, 'hold': hold})
              : widget.part,
          showDesktopHint: false,
          outcome: widget.outcome,
          decisions: widget.decisions ?? (hold == null ? null : widget.onHeld?.call(current!, hold)),
          actions: [
            for (var i = 0; i < _visibleRuns.length; i++)
              CardAction(
                '${context.tr('View log')}${_visibleRuns.length > 1 ? ' · ${i + 1}' : ''}',
                widget.enabled
                    ? () => Navigator.of(context).push(
                        AppPageRoute(
                          builder: (_) => JobDetailScreen(
                            projectId: widget.projectId,
                            jobId: _visibleRuns[i],
                          ),
                        ),
                      )
                    : null,
                icon: Icons.terminal,
              ),
            if (running) CardAction('Stop', widget.enabled && !_busy ? _stop : null, icon: Icons.stop_circle_outlined),
            if (widget.onDismiss != null && _launch == null) CardAction('Dismiss', widget.enabled ? widget.onDismiss : null, quiet: true),
          ],
          configuration:
              widget.part.kind == 'rail-launch' &&
                  _launch == null &&
                  widget.outcome == null &&
                  widget.intent == null
              ? MissionRailEditor(
                  projectId: widget.projectId,
                  conversationId: widget.conversationId,
                  proposal: widget.part.data,
                  messageId: widget.messageId,
                  proposalIndex: widget.part.proposalIndex,
                  embedded: true,
                  enabled: widget.enabled && widget.canLaunch,
                  onLaunched: (result) {
                    setState(() => _launch = result);
                    _follow();
                    widget.onLaunched?.call();
                  },
                )
              : null,
        ),
        if (_error != null)
          Text(
            context.tr(_error!.replaceFirst('Exception: ', '')),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}

class MissionRailEditor extends ConsumerStatefulWidget {
  final String projectId, conversationId;
  final Map<String, dynamic> proposal;
  final String? messageId;
  final int proposalIndex;
  final bool embedded, enabled;
  final ValueChanged<Map<String, dynamic>>? onLaunched;
  const MissionRailEditor({
    super.key,
    required this.projectId,
    required this.conversationId,
    required this.proposal,
    this.messageId,
    this.proposalIndex = 0,
    this.embedded = false,
    this.enabled = true,
    this.onLaunched,
  });
  @override
  ConsumerState<MissionRailEditor> createState() => _MissionRailEditorState();
}

class _MissionRailEditorState extends ConsumerState<MissionRailEditor> {
  final _name = TextEditingController(),
      _branch = TextEditingController(),
      _pr = TextEditingController();
  List<Map<String, dynamic>> _rails = [],
      _tickets = [],
      _loops = [],
      _profiles = [];
  List<String> _providers = [], _models = [], _efforts = [];
  String _rail = 'new',
      _mode = 'implement',
      _provider = '',
      _model = '',
      _effort = '',
      _profile = '',
      _loop = '';
  Set<int> _selected = {};
  bool _loading = true,
      _busy = false,
      _catalogBusy = false,
      _launchUncertain = false;
  String? _error;
  int _catalogEpoch = 0;
  @override
  void initState() {
    super.initState();
    final d = widget.proposal;
    _rail = d['newRail'] != null
        ? 'new'
        : d['railIndex'] is int
        ? '${d['railIndex']}'
        : 'new';
    _name.text = cardString(d['railName']);
    _branch.text = cardString(d['baseBranch']);
    _pr.text = d['targetPrNumber'] == null ? '' : '${d['targetPrNumber']}';
    // Legacy Batch cards (batch / batch-implement) open as Implement.
    _mode = normalizeRailLaunchMode(cardString(d['mode']));
    _provider = cardString(d['aiEngine']);
    _model = cardString(d['model']);
    _effort = cardString(d['reasoningEffort']);
    _profile = cardString(d['profileName']);
    _loop = cardString(d['loopId']);
    final ids = d['ticketIds'] ?? d['specs'] ?? d['tickets'];
    if (ids is List) {
      _selected = ids
          .map((v) => int.tryParse('$v'.replaceFirst('#', '')))
          .whereType<int>()
          .toSet();
    }
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _branch.dispose();
    _pr.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final caps = await railRequest(ref, 'GET', '/v1/capabilities');
      if ((caps['features'] as Map?)?['missionRailCards'] != true) {
        throw Exception('Update Desktop to configure mission rails');
      }
      final repo = railRepository(ref);
      final pid = widget.projectId;
      final (rails, tickets, providers, loops) = await (repo.rails(pid), repo.tickets(pid), repo.projectProviders(pid), repo.loops()).wait;
      if (!mounted) return;
      _rails = rails;
      _tickets = [for (final t in tickets) {'id': t.id, 'title': t.title}];
      _providers = providers;
      // The library lists the built-in loops too: each once.
      final seen = <String>{};
      _loops = [for (final l in loops) if (seen.add('${l['id']}')) l];
      if (!_providers.contains(_provider)) {
        _provider = _providers.firstOrNull ?? '';
      }
      if (_rail != 'new' && !_rails.any((r) => '${r['railIndex']}' == _rail)) {
        _rail = 'new';
      }
      // Existing assignments remain authoritative; unavailable specs cannot be launched.
      _selected.removeWhere((id) => !_tickets.any((t) => t['id'] == id));
      await _catalog();
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _catalog() async {
    final epoch = ++_catalogEpoch;
    if (_provider.isEmpty) return;
    setState(() => _catalogBusy = true);
    final repo = railRepository(ref);
    final (models, profiles) = await (
      repo.providerModels(_provider, model: _model.isEmpty ? null : _model),
      repo.profiles(widget.projectId, _provider),
    ).wait;
    if (!mounted || epoch != _catalogEpoch) return;
    setState(() {
      _catalogBusy = false;
      _models = missionRows(models['models']).map((m) => '${m['value']}').toList();
      _profiles = profiles;
      _efforts = cardStrings(models['efforts']);
      if (!_efforts.contains(_effort)) _effort = '';
      if (!_models.contains(_model)) _model = '';
      if (!_profiles.any((p) => p['name'] == _profile)) _profile = '';
    });
  }

  Widget _select(
    String label,
    String value,
    Map<String, String> options,
    ValueChanged<String> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label:$value:${options.keys.join(',')}'),
      initialValue: options.containsKey(value)
          ? value
          : options.keys.firstOrNull,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: context.tr(label),
        border: const OutlineInputBorder(),
      ),
      items: options.entries
          .map(
            (e) => DropdownMenuItem(
              value: e.key,
              child: Text(
                e.value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: _busy || !widget.enabled
          ? null
          : (v) {
              if (v != null) setState(() => change(v));
            },
    ),
  );
  Future<void> _launch() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_pr.text.trim().isNotEmpty &&
          (int.tryParse(_pr.text.trim()) ?? 0) < 1) {
        throw Exception('Invalid PR number');
      }
      if (_selected.isEmpty) throw Exception('Select specs');
      final repo = railRepository(ref);
      final pid = widget.projectId;
      // The mission's own card: launched and recorded on it in one call, as Desktop's card does.
      if (widget.messageId != null) return await _launchCard(repo);
      if (_rail == 'new') {
        final created = await repo.createRail(pid, name: _name.text.trim().isEmpty ? null : _name.text.trim());
        if (created == null) throw Exception('Could not create the rail');
        _rail = '$created';
      }
      final index = int.parse(_rail);
      // Read the rail right before changing it: never overwrite an active one.
      final latest = await repo.rails(pid);
      if (latest.any((r) => r['railIndex'] == index && r['status'] == 'running')) {
        throw Exception('Rail is already running');
      }
      if (_name.text.trim().isNotEmpty && !await repo.setRailName(pid, index, _name.text.trim())) {
        throw Exception('Could not rename the rail');
      }
      if (!await repo.setRailTickets(pid, index, _selected.toList())) {
        throw Exception('Could not assign the specs');
      }
      if (!mounted) return;
      // Desktop's launch preview (forecast, preflight) and the person's yes first.
      String? failure;
      final env = await runMcpOffer(
        context,
        ref,
        railLaunchOffer(
          pid,
          index,
          label: context.tr('Launch rail'),
          mode: _mode,
          provider: _provider.isEmpty ? null : _provider,
          model: _model.isEmpty ? null : _model,
          effort: _effort.isEmpty ? null : _effort,
          profile: _profile.isEmpty ? null : _profile,
          loopId: _loop.isEmpty ? null : _loop,
          baseBranch: _branch.text.trim().isEmpty ? null : _branch.text.trim(),
          targetPr: _pr.text.trim().isEmpty ? null : int.parse(_pr.text.trim()),
          mission: widget.conversationId,
        ),
        quiet: true,
        onFailure: (message, _) => failure = message,
      );
      if (env == null) return; // backed out of the preview
      if (!env.ok) {
        // The answer was lost (or Desktop failed mid-call): the run may exist.
        final code = env.errorCode ?? '';
        if (code == 'offline' || code == 'mcp_call_failed' || code.startsWith('http_5')) {
          _launchUncertain = true;
          if (!mounted) return;
          throw StateError(
            context.tr(
              'Launch confirmation was lost. Check the rail or mission log before launching again.',
            ),
          );
        }
        throw Exception(failure ?? env.errorMessage ?? 'Launch failed');
      }
      final launched = launchedRuns(env);
      final ids = launched.runIds;
      ref.invalidate(railsProvider(widget.projectId));
      if (mounted) {
        final launchResult = <String, dynamic>{'railIndex': index, 'runIds': ids};
        if (widget.embedded) {
          widget.onLaunched?.call(launchResult);
        } else {
          Navigator.pop(context, launchResult);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Launches this card (`specrails_missions(card_decide, launch)` with the
  /// person's edits): Desktop assigns the specs, launches and records the
  /// launch on the message at once, after its cost preview and the yes.
  Future<void> _launchCard(DesktopRepository repo) async {
    final pid = widget.projectId;
    final name = _name.text.trim();
    if (_rail != 'new') {
      final index = int.parse(_rail);
      // Read the rail right before changing it: never overwrite an active one.
      final latest = await repo.rails(pid);
      if (latest.any((r) => r['railIndex'] == index && r['status'] == 'running')) {
        throw Exception('Rail is already running');
      }
      if (name.isNotEmpty && !await repo.setRailName(pid, index, name)) {
        throw Exception('Could not rename the rail');
      }
    }
    if (!mounted) return;
    String? failure;
    final env = await runMcpOffer(
      context,
      ref,
      railCardLaunchOffer(
        widget.conversationId,
        '${widget.messageId}:rail-launch:${widget.proposalIndex}',
        label: context.tr('Launch rail'),
        rail: _rail == 'new' ? 'new' : int.parse(_rail),
        railName: name.isEmpty ? null : name,
        specIds: _selected.toList(),
        mode: _mode,
        provider: _provider.isEmpty ? null : _provider,
        model: _model.isEmpty ? null : _model,
        effort: _effort.isEmpty ? null : _effort,
        profile: _profile.isEmpty ? null : _profile,
        loopId: _loop.isEmpty ? null : _loop,
        baseBranch: _branch.text.trim().isEmpty ? null : _branch.text.trim(),
        targetPr: _pr.text.trim().isEmpty ? null : int.parse(_pr.text.trim()),
      ),
      quiet: true,
      onFailure: (message, _) => failure = message,
    );
    if (env == null) return; // backed out of the preview
    if (!env.ok) {
      // The answer was lost (or Desktop failed mid-call): the run may exist.
      final code = env.errorCode ?? '';
      if (code == 'offline' || code == 'mcp_call_failed' || code.startsWith('http_5')) {
        _launchUncertain = true;
        if (!mounted) return;
        throw StateError(
          context.tr(
            'Launch confirmation was lost. Check the rail or mission log before launching again.',
          ),
        );
      }
      throw Exception(failure ?? env.errorMessage ?? 'Launch failed');
    }
    final launch = cardLaunchOf(env);
    ref.invalidate(railsProvider(pid));
    if (!mounted) return;
    final launchResult = <String, dynamic>{'railIndex': launch.railIndex, 'runIds': launch.runIds};
    if (widget.embedded) {
      widget.onLaunched?.call(launchResult);
    } else {
      Navigator.pop(context, launchResult);
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = _form(context);
    if (widget.embedded) {
      return Padding(padding: const EdgeInsets.only(top: 16), child: content);
    }
    return Scaffold(
      appBar: AppNavBar(floating: true, title: const AppText('Configure rail')),
      body: content,
    );
  }

  Widget _form(BuildContext context) => _loading
      ? const Center(child: CircularProgressIndicator())
      : ListView(
          shrinkWrap: widget.embedded,
          physics: widget.embedded
              ? const NeverScrollableScrollPhysics()
              : null,
          padding: EdgeInsets.all(widget.embedded ? 0 : 20),
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  context.tr(_error!.replaceFirst('Exception: ', '')),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            _select('Rail', _rail, {
              'new': context.tr('New rail'),
              for (final r in _rails)
                '${r['railIndex']}':
                    '${r['name'] ?? 'Rail ${(r['railIndex'] as num).toInt() + 1}'}',
            }, (v) => _rail = v),
            _select(
              'Mode',
              _mode,
              {'implement': context.tr('Implement'), 'loop': context.tr('Loop')},
              (v) {
                _mode = v;
                _loop = '';
              },
            ),
            _select(
              'Loop',
              _loop,
              {
                '': context.tr('Default'),
                for (final l in _loops) '${l['id']}': '${l['name'] ?? l['id']}',
              },
              (v) {
                _loop = v;
              },
            ),
            if (_providers.isNotEmpty)
              _select(
                'Provider',
                _provider,
                {for (final p in _providers) p: p},
                (v) {
                  _provider = v;
                  _model = '';
                  _effort = '';
                  _profile = '';
                  _catalog().catchError((Object e) {
                    if (mounted) setState(() => _error = '$e');
                  });
                },
              ),
            _select(
              'Model',
              _model,
              {'': context.tr('Default'), for (final m in _models) m: m},
              (v) {
                _model = v;
                _effort = '';
                _catalog().catchError((Object e) {
                  if (mounted) setState(() => _error = '$e');
                });
              },
            ),
            _select('Reasoning effort', _effort, {
              '': context.tr('Default'),
              for (final e in _efforts) e: e,
            }, (v) => _effort = v),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const AppText('Advanced options'),
              children: [
                TextField(
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 60,
                  decoration: InputDecoration(
                    labelText: context.tr('Rail name'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                const AppText(
                  'Assigned specs',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                ..._tickets.map(
                  (t) => CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('#${t['id']} · ${t['title']}'),
                    value: _selected.contains(t['id']),
                    onChanged: _busy || !widget.enabled
                        ? null
                        : (v) => setState(() {
                            if (v == true) {
                              _selected.add(t['id'] as int);
                            } else {
                              _selected.remove(t['id']);
                            }
                          }),
                  ),
                ),
                const SizedBox(height: 16),
                _select('Profile', _profile, {
                  '': context.tr('Default'),
                  for (final p in _profiles) '${p['name']}': '${p['name']}',
                }, (v) => _profile = v),
                TextField(
                  controller: _branch,
                  enabled: !_busy,
                  decoration: InputDecoration(
                    labelText: context.tr('Base branch'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _pr,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: context.tr('Target PR'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed:
                  !widget.enabled ||
                      _launchUncertain ||
                      _catalogBusy ||
                      _busy ||
                      _selected.isEmpty ||
                      _providers.isEmpty
                  ? null
                  : _launch,
              icon: Icon(_busy ? Icons.hourglass_top : Icons.play_arrow),
              label: const AppText('Launch rail'),
            ),
          ],
        );
}
