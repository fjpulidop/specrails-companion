import '../../data/models.dart' show refId;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/semantics.dart' show CustomSemanticsAction, SemanticsService;
import 'package:flutter/services.dart';
import 'mission_attachments.dart';
import 'mission_images.dart';
import 'model_picker.dart';
import 'mission_actions.dart';
import 'pending_cards.dart';
import '../../widgets/decision_flow.dart';
import '../../widgets/action_dock.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart';
import '../../data/cloud/cloud_providers.dart';
import '../cloud/cloud_notice.dart' show CloudNote;
import '../cloud/cloud_words.dart';
import '../cloud/order_status.dart';
import '../cloud/order_words.dart' show orderComputer;
import '../cloud/waiting_strip.dart' show BelowStrip;
import '../schedule/schedule_card.dart';
import '../specs/spec_actions.dart' show confirmSpecAction;
import '../../widgets/common.dart' show FadesOut, formatUsd;
import '../../widgets/opening.dart';
import '../../data/mcp_client.dart';
import '../../data/demo_mcp_client.dart';
import '../../widgets/edge_navigation.dart';
import 'agent_activity.dart';
import '../../widgets/running_halo.dart';
import 'conversation_frame.dart';
import 'follow_scroll.dart';
import 'mission_feed.dart';
import 'mission_stage.dart';
import 'turn_lines.dart';
import 'turn_reader.dart';
import 'turn_status.dart';
import 'mission_event_cards.dart';
import 'status_pills.dart';
import 'context_ring.dart';
import 'usage_pill.dart';
import 'ai_quota_button.dart';
import 'header_pill.dart';
import 'mission_cards.dart';
import 'mission_protocol.dart';
import '../../core/breakpoints.dart';
import '../../core/clock.dart';
import '../../core/localization.dart';
import 'dart:async';
import 'dart:convert' show base64Encode;
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../widgets/adaptive.dart';
import 'mission_content.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../data/ai_quota_provider.dart';
import '../../data/connection_manager.dart';
import '../../data/inbox_models.dart' show openedSpecId;
import '../../data/mission_drafts.dart';
import '../../data/mission_outbox.dart';
import '../../data/mission_models.dart';
import '../../data/mission_providers.dart';
import '../../data/mission_repository.dart';
import '../../data/providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../specs/mission_specs.dart';
import '../specs/spec_screen.dart';

/// The last conversation each mission showed, and the last capabilities: a
/// mission opened again (Back, Forward, the menu) shows them at once while the
/// fresh read comes, instead of a placeholder title and an empty screen.
/// Kept per paired Desktop (its repository): another Desktop starts clean.
class _Seen {
  final feeds = <String, MissionFeed>{};

  /// Where each conversation was left, and whether it followed its end.
  final places = <String, ({String? center, double at, bool following})>{};

  /// Its running apps (the activity bar must not drop out and back in).
  final processes = <String, List<MissionProcess>>{};
  MobileCapabilities? capabilities;
}

final _seenBy = Expando<_Seen>();
String _shotKey(String projectId, String missionId) => '$projectId|$missionId';

void _keepFeed(_Seen seen, String projectId, String missionId, MissionFeed feed) {
  final key = _shotKey(projectId, missionId);
  seen.feeds.remove(key);
  seen.feeds[key] = feed;
  while (seen.feeds.length > 12) {
    seen.feeds.remove(seen.feeds.keys.first);
  }
}

/// A project's missions and their conversations.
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

  /// The conversation as its own full screen (phones): it owns the navigation
  /// bar, like a chat in any messaging app.
  final bool asPage;

  /// Where the app shell shows a chosen mission (instead of pushing a screen).
  final ValueChanged<String>? onOpenMission;

  /// The navigation bar's leading control when the chat is the shell's main
  /// view (the menu button).
  final Widget? leading;

  /// Only the list (the first column of a wide tablet, the chat beside it):
  /// it never opens a mission itself, and marks [current] as the open one.
  final bool listOnly;
  final String? current;

  /// Told the project's missions each time they load (newest first).
  final ValueChanged<List<Mission>>? onLoaded;
  const MissionsScreen({
    super.key,
    required this.projectId,
    required this.projectName,
    this.initialMissionId,
    this.detailOnly = false,
    this.onClose,
    this.onOpenBeside,
    this.asPage = false,
    this.onOpenMission,
    this.leading,
    this.listOnly = false,
    this.current,
    this.onLoaded,
  });
  @override
  ConsumerState<MissionsScreen> createState() => _MissionsScreenState();
}

class _MissionsScreenState extends ConsumerState<MissionsScreen> with SingleTickerProviderStateMixin {
  final _draft = TextEditingController();
  final _writing = FocusNode();
  late final Drafts _allDrafts;

  _Seen _seen(MissionRepository? repository) => repository == null ? _Seen() : (_seenBy[repository] ??= _Seen());

  /// What this Desktop's screens saw, held for dispose (ref is gone there).
  _Seen? _seenHere;

  /// What is known of the open mission, what of it is on the screen by now,
  /// and what a screen reader has heard of it.
  MissionFeed _feed = MissionFeed();
  MissionStage _stage = MissionStage();
  TurnReader? _reader;

  /// Where one is in it: each time a mission is opened it has its own.
  FollowController _follow = FollowController();

  /// The last thing said when its end was let go of, and how the last turn had
  /// ended the last time one was there.
  String? _leftAt, _endSeen;

  /// What comes was not seen being written: the mission has just been opened,
  /// or comes back after a cut or from the background.
  bool _missed = true;

  /// Less motion was asked for; the connection is lost, and not for a moment;
  /// the person asked the agent to stop and it has not yet.
  bool _still = false, _away = false, _stopping = false;

  static bool get _hidden => const {AppLifecycleState.hidden, AppLifecycleState.paused}.contains(WidgetsBinding.instance.lifecycleState);
  late final AppLifecycleListener _lifecycle;

  /// Puts the mission [id] on the screen as it was last known, without waiting
  /// for the read that comes. [place]: where it was left; at its end without one.
  void _enter(String? id, {({String? center, double at, bool following})? place}) {
    final seen = _seenHere = _seen(_repo), key = id == null ? null : _shotKey(widget.projectId, id), known = seen.feeds[key];
    final stage = _stage, follow = _follow;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      stage.dispose();
      follow.dispose();
    });
    // Another screen may have it too, and each goes on by itself.
    _feed = known == null ? MissionFeed() : (MissionFeed.like(known)..missed());
    _stage = MissionStage()..take(_feed.rows);
    _follow = FollowController(center: place?.center, at: place?.at ?? 0, following: place?.following ?? true, arrivals: _stage.arrivals)
      ..still = _still
      ..following.addListener(_followed);
    _reader = null;
    _caughtUp();
    _missed = true;
    _stopping = false;
    _keepPlace();
    _live.value = _snapshot;
    _processes = seen.processes[key] ?? const [];
    _activity.value = const [];
  }

  void _followed() {
    // What the bar says to whoever was not there goes when they are.
    if (_follow.following.value && _endUnseen) setState(() {});
    _keepPlace();
  }

  void _keepPlace() {
    _leftAt = _follow.following.value ? null : _stage.shown.where(_isSpoken).lastOrNull?.element ?? '';
    _endSeen = _lastEnd?.element;
  }

  /// The last turn ended since the end of the conversation was let go of.
  bool get _endUnseen {
    final end = _lastEnd;
    return end != null && end.element != _endSeen;
  }

  static bool _isSpoken(FeedRow row) => row.message.role != 'system';

  /// How many things were said since its end was let go of.
  int get _newSince => _leftAt == null ? 0 : _stage.shown.reversed.takeWhile((row) => row.element != _leftAt).where(_isSpoken).length;

  /// Brings what is known to the screen, at its rhythm, and to who listens to
  /// it. Whether the screen has to be drawn again. [read]: it was just read.
  bool _show({bool read = false}) {
    final sees = !_missed && !_hidden, other = _stage.take(_feed.rows, whole: !sees || _still, follows: sees && _follow.following.value);
    if (_stage.moving && !_ticker.isActive) {
      _ticked = Duration.zero;
      _rests = false;
      _ticker.start();
    }
    if (!_feed.answers) _stopping = false;
    _manager?.followWork(this, _feed.working);
    if (_asksToInterrupt && _snapshot?.mission.elsewhere?.workingSince == null) {
      _asksToInterrupt = false;
      Navigator.of(context, rootNavigator: true).pop(false);
    }
    _say(read: read);
    return other;
  }

  void _say({bool read = false}) {
    for (final words in _reader?.says(context, _feed, stopping: _stopping, away: _away, settled: read) ?? const <String>[]) {
      SemanticsService.sendAnnouncement(View.of(context), words, Directionality.of(context));
    }
  }

  /// Moves only while something is coming out.
  late final Ticker _ticker;
  Duration _ticked = Duration.zero;

  /// The last frame took too long: the next one is left free.
  bool _rests = false;
  static const _frameMs = 8;

  void _onTick(Duration elapsed) {
    if (_rests) {
      _rests = false;
      return;
    }
    final work = Stopwatch()..start(), gone = elapsed - _ticked;
    _ticked = elapsed;
    if (_stage.advance(gone.inMicroseconds / 1000)) setState(() {});
    if (!_stage.moving) return _ticker.stop();
    WidgetsBinding.instance.addPostFrameCallback((_) => _rests = work.elapsedMilliseconds > _frameMs);
  }

  /// Nobody sees the page: all is seen when it comes back, and nothing moves meanwhile.
  void _onHidden() {
    if (_stage.showAll()) setState(() {});
  }

  void _onShown() {
    _lost();
    _schedule(after: Duration.zero);
  }

  /// News may have been missed: what comes next is seen as it is.
  void _lost() {
    _feed.missed();
    _missed = true;
    _expect();
  }

  /// Runs while something that was missed is waited for: over, it has taken so
  /// long to come that it is worth a word.
  Timer? _late;
  void _expect() => _late ??= Timer(linkShownAfter, () => setState(() {}));

  void _caughtUp() {
    _missed = false;
    _unread = 0;
    _late?.cancel();
    _late = null;
  }

  MobileCapabilities? _capabilities;
  List<Mission> _missions = [];
  List<ProjectRepositoryInfo> _repositories = [];
  List<MissionProcess> _processes = [];
  MissionSnapshot? get _snapshot => _feed.snapshot;

  /// The snapshot as open sheets follow it (the plan, the sub-agents).
  final _live = ValueNotifier<MissionSnapshot?>(null);

  /// How the plan of the open mission was when it last changed.
  ({String mission, String? steps})? _planWas;

  bool get _working => _feed.working;

  /// What the agent did this turn, as this screen heard of it, with a Desktop
  /// that does not put it in the conversation.
  final _activity = ValueNotifier<List<ActivityEntry>>(const []);

  void _noteTool(String tool) {
    final a = agentActivity(tool, agent: _snapshot?.subagents.where((s) => s.running).lastOrNull?.description);
    final label = context.trf(a.key, a.values);
    _activity.value = [...(_activity.value.length > 199 ? _activity.value.skip(1) : _activity.value), (label: label, at: DateTime.now())];
  }

  ConnectionManager? _manager;

  /// This screen opened on a mission seen before: its pill is already there.
  bool _shown = false;
  String? _selected, _error;

  /// Desktop's cards in this mission that wait for a decision, by card id
  /// (`<messageId>:<kind>:<index>`): their buttons show on the card itself.
  Map<String, PendingCard> _pending = const {};

  /// The cards an older Desktop (3.9 and before) tells apart from the
  /// conversation, with what each holds; empty when the snapshot has them.
  List<MissionCardState> _olderCards = const [];

  /// The mission's cards, wherever this Desktop puts them.
  List<MissionCardState> get _cards => _snapshot?.whole == true ? _snapshot!.cards : _olderCards;

  MissionCardState? _card(String messageId, String kind, int index) =>
      _cards.where((c) => c.messageId == messageId && c.kind == kind && c.index == index).firstOrNull;

  /// What the person decided on a card, until it is known what became of it.
  ({String card, String decision})? _deciding;

  Timer? _resyncTimer;

  /// The read under way, what it reads, and whether another is wanted after it.
  Future<void>? _reading;
  String? _readingFor;
  bool _readAgain = false;
  String? _forwardMission;
  final _attempts = <String, ({String id, String text, String files, String? mode, String? questionId})>{};
  bool _loading = true, _acting = false;

  /// What was sent from here and is on its way, and what is written and was not.
  late MissionOutbox _outbox;
  MissionDrafts get _drafts => _outbox.drafts;
  int _epoch = 0, _snapshotVersion = 0;
  Timer? _refreshTimer;
  StreamSubscription? _messages, _link, _silence;

  /// How they want what they write while the agent works to reach it; until they choose, as Desktop does it there.
  String? _mode;
  MissionRepository? get _repo => ref.read(missionRepositoryProvider);
  bool get _online =>
      ref.read(connectionManagerProvider)?.isOnline ?? _repo != null;
  bool get _canControl => _capabilities?.control == true && _online && !_acting;

  /// A message may be sent out of reach too: it goes when the link is back.
  bool get _canSend => _capabilities?.control == true;

  /// The cloud's copy, while nothing can be sent through it: what would write
  /// or decide is not on screen, instead of being there and doing nothing.
  bool get _onlyReads => _capabilities?.fromCloud == true && !_canSend;

  /// A computer of theirs starts one for whoever reads the cloud's copy.
  bool get _starts => _capabilities?.canMcp('specrails_missions', 'create') ?? false;

  /// Another computer has the open mission, and the one this phone is linked
  /// to refuses whatever would be said or changed in it.
  MissionElsewhere? get _held => _onlyReads ? null : _snapshot?.mission.elsewhere;

  /// Nothing is said in the open mission from here, nor chosen.
  bool get _isRead => _onlyReads || _held != null;

  /// What can be asked of the computer that has the open mission, through the
  /// cloud, as it was offered over what is on screen now; [_offered] is the
  /// last that was read. When that one asks something else, the conversation
  /// is read again first: nobody answers over what they have not seen.
  OrderAbout? _about, _offered;
  String? _aboutFor;

  /// How many times the open mission reached the screen.
  int _reads = 0;

  OrderItem get _missionItem => missionItem(widget.projectId, _selected ?? '');

  /// Its agent works on the computer that has the open mission, or what was
  /// just asked of it is on its way there. Without a connection nothing is known of now.
  bool _worksThere(MissionSnapshot snapshot) {
    final works = snapshot.mission.elsewhere?.workingSince != null;
    if (!_onlyReads) return works;
    if (ref.watch(cloudProvider.select((view) => view.state.offline))) return false;
    final asked = ref.watch(ordersAskedProvider), now = DateTime.now();
    return works || asked.asksItsAgent(_missionItem, _offered, now) || asked.waitsForItsAgent(_missionItem, _said(snapshot), now);
  }

  /// The conversation, as what was asked through the cloud is looked for in it.
  static List<({String id, String text, bool mine})> _said(MissionSnapshot snapshot) => [for (final one in snapshot.messages) (id: one.id, text: one.content, mine: one.role == 'user')];

  void _followAbout() {
    final id = _selected;
    if (_aboutFor != id) {
      _aboutFor = id;
      _about = _offered = null;
    }
    // Where else it could go on is known by the time that they ask.
    if (_onlyReads) ref.watch(missionPlacesProvider(widget.projectId));
    final offered = id == null || !_onlyReads ? null : ref.watch(orderAboutProvider(_missionItem)).value;
    if (identical(offered, _offered)) return;
    _offered = offered;
    if (offered == null || offered.asksAs(_about)) {
      _about = offered;
      return;
    }
    Future.microtask(() async {
      if (!mounted) return;
      final before = _reads;
      await _refresh();
      if (mounted && _reads > before && identical(_offered, offered)) setState(() => _about = offered);
    });
  }

  /// [kind] as it can be asked now, and whether it is not being asked already.
  ({OrderCan can, OrderPlace at, bool open})? _asks(String kind) {
    final can = _about?.of(kind), at = _about?.at;
    return can == null || at == null ? null : (can: can, at: at, open: !ref.watch(ordersAskedProvider).holds(_missionItem, can, _offered ?? _about!));
  }

  /// Why the last thing could not be asked, by mission: told over the message box, which it does not cover.
  final _notAsked = <OrderItem, ({OrderAnswer answer, String computer})>{};

  Future<bool> _askIt(OrderCan can, OrderPlace at, [Map<String, Object?> says = const {}]) {
    final item = _missionItem;
    setState(() => _notAsked.remove(item));
    return askComputer(context, ref, item, can, to: at, says: says, onRefused: (answer) => setState(() => _notAsked[item] = (answer: answer, computer: at.name)));
  }

  /// Sends what is written to the computer that has the mission. It stays in
  /// the box until it is known to have left, and never goes by itself.
  /// The pictures that go with the next order of each mission. They are only
  /// here: what goes through the cloud is not uploaded until it is sent.
  final _forCloud = <String, List<PickedFile>>{};

  Future<void> _pickForCloud() async {
    final cid = _selected;
    if (cid == null) return;
    setState(() => _attaching = true);
    try {
      final file = await pickAttachmentFile(context, forCloud: true);
      if (file != null) (_forCloud[cid] ??= []).add(file);
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  Future<void> _askToWrite(OrderCan can, OrderPlace at) async {
    final pictures = [...?_forCloud[_selected]];
    final cid = _selected, written = _draft.text, drafts = _drafts;
    if (written.trim().isEmpty) return;
    final sent = await _askIt(can, at, {
      'text': written.trim(),
      if (pictures.isNotEmpty) 'pictures': [for (final one in pictures) {'name': one.name, 'base64': base64Encode(one.bytes)}],
    });
    if (!sent || cid == null) return;
    drafts.left(cid, written);
    if (mounted) setState(() => _forCloud[cid]?.removeWhere(pictures.contains));
  }

  /// The question of interrupting an agent that works is on the screen. It goes when that agent ends.
  bool _asksToInterrupt = false;

  Future<void> _askToInterrupt(OrderCan can, OrderPlace at) async {
    final cid = _selected;
    _asksToInterrupt = _snapshot?.mission.elsewhere?.workingSince != null;
    final yes = await confirmSpecAction(
      context,
      title: context.trf('Interrupt its agent on {computer}?', {'computer': orderComputer(context, at.name)}),
      body: context.tr('It leaves what it is doing now. What it did stays there.'),
      action: context.tr('Interrupt'),
      danger: true,
    );
    _asksToInterrupt = false;
    if (yes && mounted && _selected == cid) await _askIt(can, at);
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _lifecycle = AppLifecycleListener(onHide: _onHidden, onShow: _onShown);
    _allDrafts = ref.read(draftsProvider)..addListener(_onDrafts);
    ref.listenManual(missionOutboxProvider, (before, now) {
      before?.unfollow(_onOutgoing);
      _outbox = now..follow(_onOutgoing);
    }, fireImmediately: true);
    _draft.addListener(_onWritten);
    _live.addListener(_onPlan);
    // Seen before: the mission shows as it was at once (no placeholder title,
    // no empty screen, no pill born again) while the fresh read comes.
    final initial = widget.initialMissionId;
    final seen = _seenHere = _seen(_repo);
    _capabilities = seen.capabilities;
    if (initial != null && seen.feeds.containsKey(_shotKey(widget.projectId, initial))) {
      _selected = initial;
      // Back where it was left: the first frame is the frame the person saw.
      _enter(initial, place: seen.places[_shotKey(widget.projectId, initial)]);
      _draft.text = _drafts.of(initial);
      _shown = true;
      // No spinner over a mission already on screen.
      if (_capabilities != null) _loading = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _wire();
        _load();
        _tellRefused();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow.still = _still = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(MissionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) {
      _epoch++;
      _snapshotVersion++;
      _selected = null;
      _forwardMission = null;
      _enter(null);
      _missions = [];
      _draft.clear();
      _attempts.clear();
      _acting = false;
      _load();
    }
  }

  /// Of the minor news, what has been used and what is loaded. The end of the
  /// turn is read anyway, so while it goes on they are only looked at now and then.
  static const _counts = {'agent_context_usage', 'agent_usage', 'agent_resident_state'};

  /// What says that a turn begins: what the last one did is past.
  static const _beginnings = {'agent_live', 'agent_input_started', 'agent_dequeued', 'agent_turn_started'};

  void _wire() {
    final manager = _manager = ref.read(connectionManagerProvider);
    manager?.watchMission(this, _selected);
    _messages = manager?.messages.listen((event) {
      if (!mounted || event['projectId'] != widget.projectId) return;
      final type = event['type'];
      if (type is! String) return;
      // A running app announcing its address arrives as a process update.
      if (type.startsWith('background_process.')) {
        final process = event['process'];
        if (process is! Map || process['chatId'] != _selected) return;
        _processesStale = true;
        return _schedule();
      }
      if (type != 'mission.updated') return;
      final news = '${event['event'] ?? ''}';
      if (movesMissions(news)) _listStale = true;
      if (event['conversationId'] != _selected) return _scheduleList();
      _hear(news, event);
    });
    _link = manager?.linkState.listen((state) {
      if (!mounted) return;
      if (state == LinkState.revoked) {
        _forgetMission('Device access was revoked. Pair with Desktop again.');
        return;
      }
      if (state != LinkState.online) _lost();
      setState(() {});
      if (state == LinkState.online) _load();
    });
    _silence = manager?.silences.listen((isSilent) {
      if (!mounted) return;
      if (!isSilent && manager.isOnline) {
        // It is heard again, or another link took its place: what was said meanwhile may not come.
        _lost();
        _schedule(after: Duration.zero);
      }
      setState(() {});
    });
  }

  /// The step its agent is on is no change of a Spec, and nobody tells it: as
  /// the plan moves, what is shown of the one that is built here is read again.
  void _onPlan() {
    final mission = _selected, snapshot = _live.value;
    if (mission == null || snapshot == null) return;
    final was = _planWas, steps = snapshot.plan?.steps.map((step) => step.status).join(' ');
    _planWas = (mission: mission, steps: steps);
    if (was == null || was.mission != mission || was.steps == steps) return;
    final spec = ref.read(missionSpecProvider((pid: widget.projectId, mission: mission))).value;
    if (spec?.state == 'building') ref.invalidate(specStandingProvider((pid: widget.projectId, id: spec!.id)));
  }

  /// Takes in news of the open mission. What is said and done comes whole in
  /// it, so the conversation is read again only when something is missing or
  /// the news is of something else.
  void _hear(String news, Map<String, dynamic> event) {
    final before = _feed.working;
    if (!before && _beginnings.contains(news)) _unfold();
    final after = _feed.hear(event), isDrawn = _show();
    if (event['tool'] case final String tool when !_feed.inPieces) _noteTool(tool);
    _live.value = _snapshot;
    // While a text grows only its own bubble is drawn again.
    if (isDrawn || news != 'agent_stream' || _feed.working != before) setState(() {});
    if (news == 'agent_done' || news == 'agent_live') _processesStale = true;
    switch (after) {
      case AfterNews.nothing:
        // Without knowing where each piece goes, a slow read keeps it honest if one was lost.
        if (news != 'agent_stream' || _feed.inPieces) return;
        _resyncTimer ??= Timer(const Duration(seconds: 8), () {
          _resyncTimer = null;
          if (mounted) _refresh();
        });
      case AfterNews.read:
        _readMissing();
      case AfterNews.asBefore:
        final wait = switch (news) {
          // What waited is being answered: its bubble says so at once.
          'agent_dequeued' => 50,
          _ when _counts.contains(news) && _feed.working && _feed.inPieces => 30000,
          // Worth a fresh read, but not one each.
          _ when minorMissionNews.contains(news) => 2500,
          _ => 350,
        };
        _schedule(after: Duration(milliseconds: wait));
    }
  }

  /// What is asked over the message box folds while the conversation is read
  /// far from its end, and opens there and for the next thing they ask.
  void _unfold() {
    _dock.value = false;
    _activity.value = const [];
  }

  DateTime? _missingReadAt;

  /// Something of the conversation did not come: it is read at once, if that
  /// was not just done.
  void _readMissing() {
    final now = DateTime.now(), next = _missingReadAt?.add(const Duration(seconds: 2));
    final wait = next == null || next.isBefore(now) ? Duration.zero : next.difference(now);
    _missingReadAt = now.add(wait);
    _schedule(after: wait);
  }

  /// When the next read of the mission is due, at the latest.
  DateTime? _due;

  /// Reads the mission again [after] a moment, gathering the news that comes
  /// meanwhile; sooner news brings a read already due forward, never back.
  void _schedule({Duration after = const Duration(milliseconds: 500)}) {
    final due = DateTime.now().add(after);
    if (_refreshTimer != null && _due != null && !due.isBefore(_due!)) return;
    _unschedule();
    _due = due;
    _refreshTimer = Timer(after, () {
      _unschedule();
      if (mounted) _capabilities == null ? _load() : _refresh();
    });
  }

  /// An answer did not come, and nothing may say that Desktop can be reached
  /// again: it is asked for again after a while, each time a longer one.
  void _readLater() {
    _expect();
    if (_online) _schedule(after: Duration(seconds: const [2, 4, 8, 15, 30][_unread.clamp(0, 4)]));
    _unread++;
  }

  int _unread = 0;

  void _unschedule() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _due = null;
  }

  Timer? _listTimer;

  /// Another mission changed: only the list says so here.
  void _scheduleList() {
    if (widget.detailOnly && widget.onLoaded == null) return;
    _listTimer ??= Timer(const Duration(milliseconds: 1500), () async {
      _listTimer = null;
      final repository = _repo;
      if (!mounted || repository == null || _capabilities?.missions != true) return;
      try {
        final missions = await repository.missions(widget.projectId);
        if (!mounted) return;
        _listStale = false;
        widget.onLoaded?.call(missions);
        setState(() => _missions = missions);
      } catch (_) {/* the next read tries again */}
    });
  }

  /// The missions list and the mission's processes are read when something
  /// said they changed, not on every read of the conversation.
  bool _listStale = true, _processesStale = true;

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
    // The read that was due is this one.
    _unschedule();
    try {
      final capabilities = await repository.capabilities();
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _capabilities = capabilities;
        _seen(repository).capabilities = capabilities;
        _error = null;
        if (!capabilities.missions) {
          _enter(null);
          _missions = [];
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
          if (_pushesChats) {
            await _refresh(epoch: epoch);
            if (mounted) unawaited(_open(initial));
          } else if (_selected == initial && _snapshot != null) {
            // Already showing it (seen before): refresh in place, keeping
            // where the conversation was left.
            await _refresh(epoch: epoch);
          } else {
            _select(initial);
          }
        } else {
          await _refresh(epoch: epoch);
        }
      }
    } catch (error) {
      if (mounted && epoch == _epoch) {
        setState(() => _error = '$error');
        if (error is MissionRequestException && error.unreachable) _readLater();
      }
    } finally {
      if (mounted && epoch == _epoch) setState(() => _loading = false);
    }
  }

  /// Reads the mission again. One read at a time: asked for while one is
  /// under way, another follows it, and the future completes after that one.
  /// (Each used to make the last one's answer void, so while news kept coming
  /// faster than Desktop answered, nothing reached the screen at all.)
  Future<void> _refresh({int? epoch}) {
    final current = epoch ?? _epoch;
    final key = '$current|$_selected';
    final reading = _reading;
    if (reading != null && _readingFor == key) {
      _readAgain = true;
      return reading;
    }
    _readingFor = key;
    late final Future<void> run;
    run = () async {
      try {
        do {
          _readAgain = false;
          await _read(current);
        } while (_readAgain && mounted && _readingFor == key && current == _epoch);
      } finally {
        if (identical(_reading, run)) {
          _reading = null;
          _readingFor = null;
        }
      }
    }();
    return _reading = run;
  }

  Future<void> _read(int current) async {
    final repository = _repo;
    if (repository == null || _capabilities?.missions != true) return;
    final processErrorPrefix = context.tr('Process history could not refresh');
    final version = ++_snapshotVersion, selected = _selected, feed = _feed;
    // Theirs that Desktop has are in what is read now.
    final arrived = [for (final message in _outgoing) if (message.sent) message];
    // The list shows beside the conversation, or tells the shell what there is.
    final list = (_listStale || selected == null) && (!widget.detailOnly || widget.onLoaded != null || _missions.isEmpty);
    final readProcesses = selected != null && _capabilities?.processes == true && (_processesStale || _snapshot?.mission.id != selected);
    // What was heard until now is in what is read now: it needs no read of its own.
    if (feed.inPieces) _unschedule();
    try {
      List<Mission>? missions;
      if (list) {
        _listStale = false;
        missions = await repository.missions(widget.projectId);
      }
      MissionSnapshot? snapshot;
      List<MissionProcess>? processes;
      String? processError;
      if (selected != null) {
        try {
          final known = _snapshot;
          feed.asking();
          snapshot = await repository.snapshot(widget.projectId, selected, known: known?.mission.id == selected ? known : null);
        } on MissionRequestException catch (error) {
          // Gone on Desktop (trashed there, or from another device): it
          // leaves the navigation as one trashed here does, instead of
          // standing as an unknown conversation.
          if (error.status != 404 || !mounted || version != _snapshotVersion) rethrow;
          _seen(repository).feeds.remove(_shotKey(widget.projectId, selected));
          missionsGone.add(selected);
          if (!widget.detailOnly) {
            _select(null);
          } else if (widget.onClose != null) {
            widget.onClose!();
          } else if (widget.asPage && widget.leading == null) {
            // A pushed page (a project's list opened it): back to that list.
            unawaited(Navigator.maybePop(context));
          }
          return;
        }
        if (readProcesses) {
          try {
            processes = await repository.processes(widget.projectId, selected);
            _processesStale = false;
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
        // Nobody saw these answers: they are still due.
        if (list) _listStale = true;
        if (readProcesses) _processesStale = true;
        return;
      }
      if (missions != null) widget.onLoaded?.call(missions);
      var isMissing = false;
      setState(() {
        if (missions != null) _missions = missions;
        if (snapshot != null) {
          final wasHeld = _held != null;
          isMissing = feed.read(snapshot);
          // Why the last message was refused is said in the place of its box.
          if (!wasHeld && _held != null) _inline = null;
          for (final message in arrived) {
            _outbox.drop(message);
            feed.forget(message.id);
          }
          // One on its way there: Desktop may not have known of it when it answered.
          if (_outgoing.any((message) => !message.waiting && !message.sent)) feed.begin();
          _reads++;
          _show(read: true);
          _caughtUp();
          _reader ??= TurnReader(feed);
          _keepFeed(_seen(_repo), widget.projectId, selected!, feed);
        }
        _live.value = _snapshot;
        if (processes != null || selected == null) _processes = processes ?? const [];
        if (selected != null && processes != null) _seen(_repo).processes[_shotKey(widget.projectId, selected)] = processes;
        _error = processError;
        if (snapshot != null && snapshot.whole) {
          _pending = const {};
          _olderCards = const [];
        }
      });
      if (isMissing) _readMissing();
      if (snapshot != null && snapshot.whole) _onMenuOffers([for (final o in snapshot.offers) if (o.weighty && !_decidedOnCards(o)) o]);
      // An older Desktop tells its cards apart.
      if (snapshot == null || !snapshot.whole) unawaited(_loadPending());
    } catch (error) {
      if (list) _listStale = true;
      if (!mounted || current != _epoch || version != _snapshotVersion) return;
      if (error is MissionRequestException && error.revokesAccess) {
        _forgetMission('$error');
        return;
      }
      // Out of reach for a moment: what is on screen stands until it is read again.
      if (error is MissionRequestException && error.unreachable) {
        _readLater();
        if (_snapshot != null) return;
      }
      setState(() => _error = '$error');
    } finally {
      // Without an answer, what was heard meanwhile is what there is.
      if (version == _snapshotVersion) feed.unanswered();
    }
  }

  /// An offer that a card of the conversation already makes.
  static bool _decidedOnCards(McpOffer o) => '${o.args['action']}' == 'card_decide';

  /// [isLost]: this phone may not read these missions any more, and forgets what was written in them.
  void _forgetMission(String reason, {bool isLost = true}) {
    _epoch++;
    _snapshotVersion++;
    setState(() {
      _selected = null;
      _forwardMission = null;
      _enter(null);
      _missions = [];
      _repositories = [];
      _draft.clear();
      if (isLost) _drafts.clear();
      _attempts.clear();
      _acting = false;
      _capabilities = MobileCapabilities(reason: reason);
    });
  }

  bool _openedInitial = false;

  /// What was uploaded to the open mission, sent with its next message.
  List<PendingAttachment> get _attachments => _drafts.files(_selected ?? '');
  bool _attaching = false;

  Future<void> _attach() async {
    final cid = _selected, drafts = _drafts;
    if (cid == null) return;
    setState(() => _attaching = true);
    try {
      final attachment = await pickAndAttach(context, ref, cid);
      if (attachment != null) drafts.attach(cid, attachment);
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  /// The mission's destructive moves, for the "…" menu (from the row of next
  /// steps above the composer).
  List<McpOffer> _menuOffers = const [];

  void _onMenuOffers(List<McpOffer> menuOffers) {
    if (!mounted || listEquals(menuOffers.map((o) => o.id).toList(), _menuOffers.map((o) => o.id).toList())) return;
    setState(() => _menuOffers = menuOffers);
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
      onBranch: id == _selected ? () => _branch(null) : null,
      menuOffers: id == _selected ? _menuOffers : const [],
      onUndone: () { if (mounted) _refresh(); },
      onOpenSpec: id == _selected ? _openSpec : null,
    );
    if (!mounted || result == null) return;
    if ((result == MissionActionResult.archived || result == MissionActionResult.trashed) && _selected == id) _select(null);
    await _refresh();
  }

  /// Opens a Spec of this mission's project, as its card does.
  void _openSpec(int specId) => openSpecScreen(context, projectId: widget.projectId, specId: specId, missionId: _selected, onOpenMission: _open);

  bool get _canBranch => _capabilities?.canMcp('specrails_missions', 'branch') == true && _online;

  /// A new mission with this one's history up to [throughMessageId] (the
  /// last message when null), opened at once; this one stays as it was.
  Future<void> _branch(String? throughMessageId) async {
    final client = ref.read(mcpClientProvider);
    final id = _selected;
    if (client == null || id == null) return;
    HapticFeedback.selectionClick();
    final env = await client.call('specrails_missions', {
      'action': 'branch',
      'ref': 'mission:$id',
      'options': {'mode': 'fork', 'throughMessageId': ?throughMessageId},
    });
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!env.ok) {
      messenger.showSnackBar(SnackBar(content: Text(mcpFailureText(context, env))));
      return;
    }
    messenger.showSnackBar(SnackBar(content: AppText('Branched into a new mission')));
    await _open(refId(env.data['ref']));
  }

  /// Phones open a mission as its own screen (one navigation bar, the whole
  /// height for the chat); wide screens keep the list beside it.
  bool get _pushesChats => !widget.detailOnly && MediaQuery.sizeOf(context).width < 900;

  Future<void> _open(String id) async {
    if (widget.onOpenMission case final open?) return open(id);
    if (!_pushesChats) return _select(id);
    await pushScreen(
      context,
      (_) => MissionsScreen(
        projectId: widget.projectId,
        projectName: widget.projectName,
        initialMissionId: id,
        detailOnly: true,
        asPage: true,
      ),
      root: true,
    );
    if (mounted) await _refresh();
  }

  void _select(String? id) {
    if (id == null && _selected != null) _forwardMission = _selected;
    if (id != null) _forwardMission = null;
    _snapshotVersion++;
    _manager?.watchMission(this, id);
    _processesStale = true;
    setState(() {
      _selected = id;
      _draft.text = id == null ? '' : _drafts.of(id);
      _inline = null;
      _error = null;
      _dock.value = false;
      _enter(id);
    });
    _tellRefused();
    _refresh();
  }

  /// A failed send or action, told in the chat where it happened, with a way
  /// to try again when that can help.
  ({String message, VoidCallback? retry})? _inline;

  Future<void> _act(
    Future<void> Function(MissionRepository repository) action, {
    VoidCallback? retry,
  }) async {
    if (!_canControl || _repo == null) return;
    final epoch = _epoch;
    setState(() {
      _acting = true;
      _error = null;
      _inline = null;
    });
    try {
      await action(_repo!);
      if (mounted && epoch == _epoch) await _refresh();
    } catch (error) {
      if (mounted && epoch == _epoch) {
        if (error is MissionRequestException && error.revokesAccess) {
          _forgetMission('$error');
        } else {
          final friendly = friendlyError(context, error);
          setState(() => _inline = (message: friendly.message, retry: friendly.retryable ? retry : null));
        }
      }
    } finally {
      if (mounted && epoch == _epoch) setState(() => _acting = false);
    }
  }

  /// Asks the agent to stop: it is told until it has.
  Future<void> _stop() async {
    HapticFeedback.mediumImpact();
    setState(() => _stopping = true);
    _say();
    await _act((repository) => repository.abort(widget.projectId, _selected!));
    // It could not be asked.
    if (mounted && _inline != null) setState(() => _stopping = false);
  }

  /// Stops [process] after the person confirms in Desktop's own sheet
  /// (stopping cannot be undone; Desktop holds it until the yes).
  void _stopProcess(MissionProcess process) {
    final cid = _selected;
    if (cid == null) return;
    final title = context.tr('Stop this process');
    _act((repository) async {
      final held = await repository.stopProcess(widget.projectId, cid, process);
      if (held == null || !mounted) return;
      final yes = await showMcpConfirmSheet(context, title, held);
      if (yes == true) await repository.confirm(held);
    });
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
    final env = await client.call('specrails_missions', {'action': 'get', 'ref': 'mission:$cid', 'fields': ['cards']});
    if (!mounted || cid != _selected || !env.ok) return;
    final raw = env.data['pendingCards'] is List ? env.data['pendingCards'] as List : const [];
    final waiting = {for (final c in raw) if (c is Map) c['id']};
    setState(() {
      _pending = {
        for (final c in raw)
          if (PendingCard.fromJson(c) case final card? when decidableCardKinds.contains(card.kind) && card.decisions.isNotEmpty) card.id: card,
      };
      _olderCards = [
        for (final c in env.data['cards'] is List ? env.data['cards'] as List : const [])
          if (c is Map) ?MissionCardState.fromJson({...c.cast<String, dynamic>(), 'pending': waiting.contains(c['id'])}),
      ];
    });
  }

  /// The card [kind] of message [messageId] while it waits for the person.
  PendingCard? _waiting(String messageId, String kind, int index) {
    final card = _card(messageId, kind, index);
    if (card == null) return _snapshot?.whole == true ? null : _pending['$messageId:$kind:$index'];
    return card.pending && card.decisions.isNotEmpty ? PendingCard(card.id, card.kind, card.decisions) : null;
  }

  /// The buttons of the card [kind] in message [messageId], when it waits.
  List<CardAction> _cardActions(String messageId, String kind, int index) {
    final card = _waiting(messageId, kind, index);
    if (card == null || _isRead) return const [];
    return [
      for (final (i, decision) in card.decisions.indexed)
        CardAction(
          context.tr(cardDecisionLabel(card.kind, decision)),
          _canControl && _deciding == null ? () => _decideCard(card, decision) : null,
          primary: i == 0,
          quiet: decision == 'dismiss',
          busy: _deciding == (card: card.id, decision: decision),
        ),
    ];
  }

  /// What became of a card that no longer waits, in a few words.
  String? _cardOutcome(String messageId, String kind, int index) {
    final card = _card(messageId, kind, index);
    if (card == null || card.pending || card.decided == null) return null;
    return switch ((kind, card.decided)) {
      (_, 'dismissed') => context.tr('Dismissed'),
      ('workspace-plan', 'accepted') => context.tr('Approved'),
      _ => null,
    };
  }

  /// Decides a card through Desktop's MCP (its policies, costs and
  /// confirmations); the reply then arrives in the chat like any other.
  Future<void> _decideCard(PendingCard card, String decision) async {
    HapticFeedback.selectionClick();
    setState(() {
      _deciding = (card: card.id, decision: decision);
      _inline = null;
    });
    String? failure;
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
        onFailure: (message, retry) => failure = message,
      );
      if (env?.ok == true && mounted) {
        setState(() {
          _pending = {..._pending}..remove(card.id);
          _olderCards = [for (final c in _olderCards) if (c.id != card.id) c];
        });
      }
      await _refresh();
      // Only the answer may have been lost, with the link: the card says whether it was decided.
      if (failure case final message? when _pending.containsKey(card.id) || _cards.any((one) => one.id == card.id && one.pending)) _decisionFailure(message);
    } finally {
      if (mounted) setState(() => _deciding = null);
    }
  }

  /// The cards a message holds without a block of its own in the text: the
  /// spec made from its draft, and the launch that spec was assigned to.
  List<Widget> _detachedCards(MissionMessage message) {
    final shown = parseMissionProtocol(message.content);
    if (_snapshot?.whole != true && _olderCards.isEmpty) {
      final kinds = shown.map((p) => p.kind).toSet();
      return [
        for (final card in _pending.values)
          if (card.id.startsWith('${message.id}:') && !kinds.contains(card.kind))
            MissionCard(
              key: ValueKey('detached-${card.id}'),
              part: MissionPart(card.kind),
              title: cardKindTitle(card.kind),
            ),
      ];
    }
    final blocks = {for (final p in shown) '${p.kind}:0'};
    return [
      for (final card in _cards)
        if (card.messageId == message.id && !blocks.contains('${card.kind}:${card.index}'))
          if (card.pending && decidableCardKinds.contains(card.kind) && message.role != 'system')
            MissionCard(
              key: ValueKey('detached-${card.id}'),
              part: MissionPart(card.kind, data: card.data),
              title: cardKindTitle(card.kind),
            ),
    ];
  }

  /// The last message somebody said (Desktop's own rows do not count).
  MissionMessage? get _lastSpoken => _feed.rows.where(_isSpoken).lastOrNull?.message;

  /// How the last turn ended when it did not by itself, while nobody has said anything since.
  FeedRow? get _lastEnd => _feed.rows.reversed.takeWhile((row) => !_isSpoken(row)).where((row) => row.message.end != null).firstOrNull;

  void _onWritten() {
    if (_selected case final id?) _drafts.keep(id, _draft.text);
  }

  /// The box has what its mission has, words and files, also when that changes from a screen that was closed since.
  void _onDrafts() => setState(() {
    final text = _selected == null ? '' : _allDrafts.of(_selected!);
    if (text != _draft.text) _draft.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  });

  Future<void> _sendChoice(String choice, String questionId) async {
    if (!_canControl) return;
    // Back from a cut or from the background: it may have been answered elsewhere, and something else asked.
    if (_missed) {
      setState(() => _acting = true);
      await (_reading ?? _refresh());
      if (!mounted) return;
      setState(() => _acting = false);
      if (_missed) return _decisionFailure(context.tr('Connection lost. Trying again…'));
    }
    if (_lastSpoken?.id != questionId || _working) return;
    await _send(choice: choice, questionId: questionId);
  }

  Future<void> _send({String? choice, String? questionId}) async {
    final cid = _selected;
    final attachments = choice != null ? const <PendingAttachment>[] : _attachments;
    // A message with only attachments names them (Desktop needs some text).
    final typed = choice?.trim() ?? _draft.text.trim();
    final text = typed.isNotEmpty ? typed : attachments.map((a) => '📎 ${a.name}').join('\n');
    if (cid == null || text.isEmpty || !_canSend || _held != null) return;
    // A timeout is ambiguous. A second tap on the same answer retries it,
    // but identical answers to different questions are separate turns.
    final files = attachments.map((a) => a.id).join(' ');
    var attempt = _attempts[cid];
    if (attempt == null || attempt.text != text || attempt.files != files || attempt.questionId != questionId) {
      attempt = (
        id: List.generate(
          16,
          (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join(),
        text: text,
        files: files,
        mode: _mode,
        questionId: questionId,
      );
      _attempts[cid] = attempt;
    }
    final isOnItsWay = _outbox.messages.any((m) => m.id == attempt!.id);
    if (isOnItsWay && choice != null) return;
    // What was being written is seen whole: the person has read enough of it to answer.
    _stage.showAll();
    final follow = _follow;
    // Once its own bubble is there.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(follow, _follow)) follow.toEnd();
    });
    setState(() {
      _inline = null;
      if (!_working) _unfold();
      if (!isOnItsWay) _feed.sends(attempt!.id, text);
      // Sent, as far as the person is concerned: the box is free for the next.
      if (choice == null) {
        _draft.clear();
        _drafts.keepFiles(cid, const []);
      }
    });
    // Written again because it has not left: it is the same one, and is tried now.
    if (isOnItsWay) return _outbox.flush();
    await _outbox.send(OutgoingMessage(id: attempt.id, project: widget.projectId, mission: cid, text: text, mode: attempt.mode, attachments: attachments, choice: choice != null, question: questionId, after: _working ? null : _feed.rows.lastOrNull?.element ?? ''));
  }

  /// The person's messages on their way to the open mission.
  List<OutgoingMessage> get _outgoing => [for (final m in _outbox.messages) if (m.project == widget.projectId && m.mission == _selected) m];

  /// The conversation where a turn is taken to have begun with a message that
  /// left [at], until it is known that it arrived.
  ({String message, MissionFeed feed, DateTime at})? _begun;

  /// [message] leaves, waits, has arrived or, with [error], did not go.
  void _onOutgoing(OutgoingMessage message, Object? error) {
    if (!mounted || message.project != widget.projectId) return;
    if (message.sent && _attempts[message.mission]?.id == message.id) _attempts.remove(message.mission);
    if (_begun case final begun? when begun.message == message.id && (message.sent || message.waiting || error != null)) {
      _begun = null;
      if (!message.sent) begun.feed.notBegun();
    }
    if (error is MissionRequestException && error.revokesAccess) return _forgetMission('$error');
    if (message.mission != _selected) return;
    // The agent has it as soon as it leaves, as far as the person is concerned.
    if (message.leaving && !message.waiting && _online && _feed.begin()) _begun = (message: message.id, feed: _feed, at: timeNow());
    if (error != null) {
      _feed.forget(message.id);
      // A quick reply belongs to one assistant turn: nothing may send it
      // again after another device answers.
      if (message.choice) _decisionFailure(friendlyError(context, error).message);
    }
    setState(_show);
    _tellRefused();
    // Refused: the mission may not be as it is on the screen.
    if (message.sent || error != null) _refresh();
  }

  /// A message that was refused has its words in the box again: what was wrong
  /// is said over it, also if its mission was not open then.
  void _tellRefused() {
    final error = _outbox.refused.remove(_selected);
    if (error == null || !mounted || _held != null) return;
    final friendly = friendlyError(context, error);
    setState(() => _inline = (message: friendly.message, retry: friendly.retryable ? () => _send() : null));
  }

  Future<void> _newMission() async {
    if (_onlyReads) {
      if (_starts) ref.read(composeRequestProvider.notifier).request(widget.projectId);
      return;
    }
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
        await showDialog<({String provider, String? model, String? effort})>(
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
        effort: choice.effort,
      );
      if (mounted && widget.projectId == projectId) unawaited(_open(id));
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
      final cid = _selected!, drafts = _drafts;
      await _act((repository) async {
        try {
          await repository.edit(widget.projectId, cid, message.id, edited);
        } catch (_) {
          // A provider may claim the queued input while the edit dialog is open:
          // what they wrote there goes to the box, with what it had.
          drafts.giveBack(cid, edited);
          rethrow;
        }
      });
    }
  }

  @override
  void dispose() {
    _epoch++;
    _manager
      ?..watchMission(this, null)
      ..followWork(this, false);
    _allDrafts.removeListener(_onDrafts);
    _outbox.unfollow(_onOutgoing);
    final selected = _selected;
    if (selected != null && _snapshot != null) {
      _seenHere?.places[_shotKey(widget.projectId, selected)] = (center: _follow.center, at: _follow.at, following: _follow.following.value);
    }
    _messages?.cancel();
    _link?.cancel();
    _silence?.cancel();
    _refreshTimer?.cancel();
    _listTimer?.cancel();
    _resyncTimer?.cancel();
    _late?.cancel();
    _lifecycle.dispose();
    _ticker.dispose();
    _live.dispose();
    _dock.dispose();
    _activity.dispose();
    _askAside.dispose();
    _stage.dispose();
    _follow.dispose();
    _draft.dispose();
    _writing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // "+" on the board asked for a new mission of this project: the list opens its sheet.
    if (!widget.detailOnly) {
      ref.listen<String?>(newMissionRequestProvider, (_, pid) {
        if (pid != widget.projectId) return;
        ref.read(newMissionRequestProvider.notifier).clear();
        _newMission();
      });
    }
    // Its Spec was given out, or closed, from another screen: what its agent had asked may be answered, and nothing in the mission says so.
    if (_selected case final mission?) {
      ref.listen(missionSpecProvider((pid: widget.projectId, mission: mission)).select((spec) => spec.value?.state), (before, _) {
        if (before != null) _schedule();
      });
    }
    ref.listen(desktopProvider, (previous, next) {
      if (previous?.hubInstanceId != next?.hubInstanceId ||
          previous?.deviceId != next?.deviceId ||
          previous?.token != next?.token) {
        _messages?.cancel();
        _link?.cancel();
        _silence?.cancel();
        _forgetMission('Connection changed. Checking mission access…', isLost: false);
        _wire();
        _load();
      }
    });
    if (_loading) return _page(const Center(child: CircularProgressIndicator.adaptive()));
    _followAbout();
    final manager = ref.watch(connectionManagerProvider);
    // A drop the app is about to mend is not worth a word (nor a jump of the page).
    final away = manager == null ? _repo == null : (ref.watch(steadyLinkProvider).asData?.value ?? manager.currentLink) != LinkState.online;
    final isCloud = ref.watch(sourceProvider) == DataSource.cloud;
    final elsewhere = _snapshot?.mission.elsewhere;
    // Of when this is, and for how long its agent has been at work there.
    if (isCloud) ref.watch(cloudProvider.select((view) => (cloudAge(view.state), minutesSince(elsewhere?.workingSince))));
    final cloud = isCloud ? ref.read(cloudProvider).state : null, copy = cloud != null && cloud.offline;
    final isLive = cloud != null && !copy && elsewhere != null && !elsewhere.coming && cloud.live.contains(elsewhere.id);
    // Back on line, what is on the screen is still of before the cut until it has been read again.
    // Of the cloud it is known when it is a copy, and that is said.
    final isBehind = _missed && _selected != null, isOld = away || isBehind && cloud == null && _late?.isActive == false;
    final isLost = isOld || (manager?.isSilent ?? false) || _away && isBehind;
    if (isLost != _away) {
      _away = isLost;
      // Not while the page is being built.
      scheduleMicrotask(() {
        if (mounted) _say();
      });
    }
    // Over an open conversation, so that none of them moves what is read when it comes or goes.
    final over = !widget.listOnly && _capabilities?.missions == true && _selected != null && _snapshot != null;
    // Opened without a connection: there is no state to speak of, nor is it known what can be done with it.
    final isUnknown = away && _capabilities == null;
    final notices = [
      if (_error != null && !isUnknown) _notice(friendlyError(context, _error!).message, error: true, action: _load),
      if (isOld && !isUnknown) _notice('Disconnected · showing the last received state. Your messages go out when the connection is back.'),
      if (copy) _notice(cloudFreshness(context, cloud)),
      if (elsewhere != null) _notice(elsewhereWords(context, elsewhere, asks: _about?.at != null && _about?.at?.why == null), isLive: isLive),
      if (_capabilities?.reason != null && !(widget.asPage && _isDemo)) _notice(_capabilities!.reason!),
    ];
    return _page(Column(
      children: [
        if (!over) ...[
          if (notices.isNotEmpty || _capabilities?.missions != true) SizedBox(height: _topInset),
          ...notices,
        ],
        if (_capabilities?.missions != true)
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isUnknown ? Icons.cloud_off_outlined : Icons.lock_outline,
                      size: 42,
                      color: context.colors.textMuted,
                    ),
                    const SizedBox(height: 16),
                    AppText(
                      isUnknown ? 'Connection lost. Trying again…' : 'Missions are not available on this connection',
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
                  if (widget.asPage) {
                    Navigator.maybePop(context);
                  } else if (widget.detailOnly) {
                    widget.onClose?.call();
                  } else if (_selected != null) {
                    _select(null);
                  }
                },
              },
              child: widget.detailOnly ? _detail(notices) : widget.listOnly ? _list() : LayoutBuilder(
              builder: (context, size) {
                final wide = size.maxWidth >= 900;
                return EdgeNavigation(
                  // As a page of the app shell, Back is the shell's history.
                  onBack: !wide && _selected != null && !widget.asPage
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
                      if (wide || _selected != null) Expanded(child: _detail(notices)),
                    ],
                  ),
                );
              },
            ),
            ),
          ),
      ],
    ));
  }

  /// The chat's own screen: the mission, its live status and its actions
  /// float on the conversation (no bar of their own);
  /// tapping the title opens the mission's details.
  Widget _page(Widget body) {
    if (!widget.asPage) return body;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: _navBar(),
      body: body,
    );
  }

  /// The plans are those of the computer that has the mission.
  QuotaScope _quotaScope(MissionSnapshot? snapshot) => (project: widget.projectId, active: snapshot?.mission.activeProvider, computer: snapshot?.mission.elsewhere?.id);

  AppNavBar _navBar() {
    final snapshot = _snapshot;
    // What the agent is doing shows once, in the conversation (the live line
    // above the composer); the bar keeps the mission's place and engine.
    final status = snapshot == null
        ? null
        : '${widget.projectName} · ${modelChipLabel(context, ModelChoice(snapshot.mission.provider, model: snapshot.mission.model))}';
    final usage = snapshot?.mission.context;
    final consumption = snapshot?.usage;
    return AppNavBar(
      floating: true,
      title: Text(snapshot?.mission.title ?? context.tr('Mission')),
      subtitle: status == null ? null : (_isDemo ? '${context.tr('Demo')} · $status' : status),
      previousTitle: widget.projectName,
      leading: widget.leading,
      onTitleTap: snapshot == null ? null : _showInfo,
      onSubtitleTap: snapshot == null || !_canChangeModel ? null : _changeModel,
      actions: [
        MissionHeaderPill(
          quotaScope: _quotaScope(snapshot),
          born: _shown,
          context: _selected == null
              ? null
              : consumption != null && consumption.shown
              ? () => showUsageSheet(context, usage: consumption, load: () => _repo?.usage(widget.projectId, _selected!) ?? Future.error(StateError('Desktop is not connected')))
              : usage == null
              ? null
              : () => showContextSheet(context, usage: usage),
          usage: usage,
          consumption: consumption,
          working: snapshot != null && _working,
          isLost: _away,
          more: _canOrganize && _selected != null ? () => _organize(_selected!, snapshot?.mission.title ?? '') : null,
        ),
      ],
    );
  }

  /// How far the floating header reaches down the screen: the conversation
  /// starts under it and scrolls beneath it.
  double get _topInset => widget.asPage ? MediaQuery.paddingOf(context).top + _navBar().preferredSize.height : 0;

  /// A one-line status strip (demo, offline, an error); a tap shows the whole text.
  /// [isLive]: it is of a computer that the phone has a direct line with.
  Widget _notice(String text, {bool error = false, bool isLive = false, VoidCallback? action}) {
    final c = context.colors;
    final tone = error ? c.danger : c.info;
    final full = context.tr(text);
    return Material(
      // It may be over a conversation, which is not seen through it.
      color: Color.alphaBlend(tone.withValues(alpha: .1), Theme.of(context).scaffoldBackgroundColor),
      child: InkWell(
        onTap: () => ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(full))),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 6, action == null ? 16 : 4, 6) + Breakpoints.sides(context),
          child: Row(
            children: [
              Icon(error ? (isApple(context) ? CupertinoIcons.exclamationmark_circle : Icons.error_outline) : (isApple(context) ? CupertinoIcons.info_circle : Icons.info_outline), size: 15, color: tone),
              const SizedBox(width: 8),
              Expanded(child: Text(full, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.textPrimary))),
              if (isLive) ...[
                const SizedBox(width: 8),
                LiveDot(key: const ValueKey('mission-live'), color: c.success),
                AppText('Live now', style: TextStyle(fontSize: 13, color: c.textMuted)),
              ],
              if (action != null)
                IconButton(
                  onPressed: action,
                  tooltip: context.tr('Retry'),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(isApple(context) ? CupertinoIcons.refresh : Icons.refresh, size: 18),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list() {
    final apple = isApple(context);
    final c = context.colors;
    final list = RefreshIndicator.adaptive(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // Room under the last row for the floating New mission button.
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          if (_forwardMission != null && _missions.any((m) => m.id == _forwardMission))
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: context.tr('Forward'),
                onPressed: () => _open(_forwardMission!),
                icon: Icon(apple ? CupertinoIcons.chevron_forward : Icons.arrow_forward),
              ),
            ),
          if (_missions.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 24, 32, 0),
              child: AppText(
                _away
                    ? 'Connection lost. Trying again…'
                    : _onlyReads && !_starts
                    ? 'No missions yet.'
                    : 'Start a mission to discuss a Spec, plan changes or follow its build.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.textMuted),
              ),
            )
          else
            AppListSection(
              // A column under the project's own bar needs no second title.
              header: widget.listOnly ? null : context.tr('Missions'),
              children: [
                for (final mission in _missions)
                  // Right-click (mouse, iPad trackpad) opens the same actions as a long-press.
                  GestureDetector(
                    onSecondaryTap: _canOrganize ? () => _organize(mission.id, mission.title) : null,
                    child: AppListTile(
                      selected: mission.id == (widget.listOnly ? widget.current : _selected),
                      leading: Icon(
                        apple ? (mission.running ? CupertinoIcons.chat_bubble_fill : CupertinoIcons.chat_bubble) : (mission.running ? Icons.chat_bubble : Icons.chat_bubble_outline),
                        color: mission.running ? c.info : c.textMuted,
                      ),
                      title: Text(mission.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        '${providerLabel(mission.provider)} · ${context.tr(mission.running ? 'Working' : 'Conversation')}',
                        style: TextStyle(color: mission.running ? c.info : c.textMuted),
                      ),
                      trailing: _onlyReads && ref.watch(orderOpenProvider(missionItem(widget.projectId, mission.id))) != null ? OrderSign(missionItem(widget.projectId, mission.id)) : null,
                      onTap: () => _open(mission.id),
                      onLongPress: _canOrganize
                          ? () {
                              HapticFeedback.mediumImpact();
                              _organize(mission.id, mission.title);
                            }
                          : null,
                    ),
                  ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 12, 32, 0),
            child: Text(
              _repositories.isEmpty
                  ? (_onlyReads ? '' : context.tr('Talk to your missions. Desktop handles the work.'))
                  : _repositories.length == 1
                  ? context.tr('One repository')
                  : context.trf('{n} repositories · one shared backlog', {'n': _repositories.length}),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: c.textMuted),
            ),
          ),
        ],
      ),
    );
    // New mission sits where the thumb is, as a floating button (bottom right).
    return Stack(
      children: [
        Positioned.fill(child: list),
        if (!_onlyReads || _starts)
          Positioned(
          right: 16,
          bottom: 16,
          child: NewMissionButton(enabled: _canControl || _onlyReads && _starts && _online, onPressed: _newMission),
        ),
      ],
    );
  }

  /// The open mission, with [notices] over its conversation.
  Widget _detail(List<Widget> notices) {
    if (_selected == null) {
      return const Center(
        child: AppText(
          'Select a mission to see the conversation and live work.',
        ),
      );
    }
    final snapshot = _snapshot;
    if (snapshot == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final running = _processes.where((p) => p.status == 'running').toList(), items = _items(snapshot, running);
    return Column(
      children: [
        if (!widget.asPage)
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
                      icon: const BackButtonIcon(),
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
                      [providerLabel(snapshot.mission.provider), snapshot.mission.model ?? context.tr('Default model'), if (snapshot.running || !_isRead) context.tr(snapshot.running ? 'Working' : 'Ready for a message')].join(' · '),
                      style: TextStyle(
                        fontSize: 11,
                        color: context.colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.tr('Mission details'),
                onPressed: _showInfo,
                icon: Icon(isApple(context) ? CupertinoIcons.info_circle : Icons.info_outline),
              ),
              if (ref.watch(quotasOfferedProvider(_quotaScope(snapshot)))) AiQuotaButton(_quotaScope(snapshot)),
              if (_canOrganize)
                IconButton(
                  key: const ValueKey('mission-actions'),
                  onPressed: () => _organize(_selected!, snapshot.mission.title),
                  tooltip: context.tr('Mission actions'),
                  icon: Icon(moreIcon(context)),
                ),
            ],
          ),
        ),
        Expanded(
          child: ConversationFrame(
            head: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The conversation shows through the last of the bar, but not over something that is said right under it.
                if (notices.isEmpty && running.isEmpty) SizedBox(height: _topInset) else ColoredBox(color: context.colors.background, child: SizedBox(width: double.infinity, height: _topInset)),
                if (notices.isNotEmpty || running.isNotEmpty)
                  BelowStrip(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ...notices,
                        // Apps the mission started: a slim live bar (like a call in progress)
                        // instead of cards in the chat; it opens them in a sheet.
                        if (running.isNotEmpty) _ActivityBar(processes: running, onTap: _showProcesses),
                      ],
                    ),
                  ),
              ],
            ),
            conversation: (context, covered) => KeyedSubtree(key: ObjectKey(_follow), child: _conversation(items, covered)),
            foot: _foot(snapshot),
          ),
        ),
      ],
    );
  }

  void _toEnd() {
    _follow.toEnd();
    _dock.backAtEnd();
  }

  Widget _conversation(List<ConversationItem> items, EdgeInsets covered) => Stack(
    children: [
      Positioned.fill(
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) => !_working && _dock.onConversation(notification, isAtEnd: _follow.following.value),
          child: CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.end): _toEnd},
            child: ConversationSelection(
              controller: _askAside,
              child: ConversationView(
                key: const ValueKey('mission-conversation'),
                controller: _follow,
                padding: EdgeInsets.fromLTRB(16, 16 + covered.top, 16, 16 + covered.bottom) + Breakpoints.sides(context),
                covered: covered,
                items: items,
              ),
            ),
          ),
        ),
      ),
      Positioned(
        right: 14 + Breakpoints.sides(context).right,
        bottom: 12 + covered.bottom,
        child: ListenableBuilder(
          listenable: Listenable.merge([_follow.following, _follow.goesOn]),
          builder: (context, _) => _ToEnd(
            isShown: !_follow.following.value && _follow.goesOn.value,
            news: _newSince,
            onPressed: () {
              HapticFeedback.selectionClick();
              _toEnd();
            },
          ),
        ),
      ),
    ],
  );

  /// The mission's next steps and the composer go over the end of the
  /// conversation, which fades out just above them and is not seen through them.
  Widget _foot(MissionSnapshot snapshot) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return CustomPaint(
      painter: FadesOut(bg),
      child: SafeArea(top: false, bottom: false, child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 14),
          if (_capabilities?.canMcp('specrails_missions', 'card_decide') ?? false)
            PendingCardsPanel(
              // Decisions use the dock below. Keep the remaining mission offers here.
              showCards: false,
              missionId: _selected!,
              revision: Object.hash(snapshot.messages.length, snapshot.messages.lastOrNull?.id, snapshot.running),
              // A Desktop that says them with the conversation is not asked again.
              offers: snapshot.whole ? [for (final o in snapshot.offers) if (!_decidedOnCards(o) && o.id != 'retry' && o.id != 'continue_here' && !o.id.startsWith('limit.') && !o.id.startsWith('network.') && !_isInRow(o)) o] : null,
              enabled: _canControl,
              onDecided: _refresh,
              onOpenSpec: _openSpec,
            ),
          _missionDock(snapshot),
          if (_onlyReads && (_notAsked.containsKey(_missionItem) || ordersToTell(ref, _missionItem).isNotEmpty))
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .3),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_notAsked[_missionItem] case final no?) OrderRefusal(no.answer, computer: no.computer, onClose: () => setState(() => _notAsked.remove(_missionItem))),
                  OrderRows(_missionItem),
                ]),
              ),
            ),
          if (_held != null || _onlyReads && _asks('mission.send') == null && _asks('mission.stop') == null)
            ComposerBottomGap(child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: _held == null ? OrderNote(_missionItem) : _heldNote(snapshot, _held!)))
          else
            _composer(snapshot),
        ],
      )),
    );
  }

  /// It opens the Spec that the row under it already opens, by its name and with how it is.
  bool _isInRow(McpOffer offer) => switch (openedSpecId(offer)) {
    final id? => missionRowOpens(ref, projectId: widget.projectId, missionId: _selected!, specId: id),
    _ => false,
  };

  /// In the place of the message box while [there] has the mission: what it
  /// takes to write in it, and the way to that. What was written waits for its box.
  Widget _heldNote(MissionSnapshot snapshot, MissionElsewhere there) {
    final here = {'computer': orderComputer(context, ref.watch(desktopProvider)?.hubName ?? '')};
    final goOn = snapshot.offers.where((o) => o.id == 'continue_here' && !o.off && (_capabilities?.canMcp(o.tool, '${o.args['action']}') ?? false)).firstOrNull;
    return CloudNote(
      key: const ValueKey('mission-held'),
      icon: Icons.computer,
      text: [
        context.trf(there.coming ? 'You can write here as soon as it is on {computer}.' : 'To write here, first continue the mission on {computer}.', here),
        if (_draft.text.trim().isNotEmpty || _attachments.isNotEmpty) context.tr('What you were writing here is kept.'),
      ].join('\n'),
      actions: [
        if (goOn != null)
          Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('mission-continue-here'),
                onPressed: _canControl ? () => _runOffer(goOn.named(context.trf('Continue on {computer}', here))) : null,
                child: Text(context.trf('Continue on {computer}', here)),
              ),
            ),
          ),
      ],
    );
  }

  /// Everything in the conversation, from its beginning: its messages, what is
  /// being said and done now, and what waits for its turn.
  List<ConversationItem> _items(MissionSnapshot snapshot, List<MissionProcess> running) {
    final rows = _stage.shown, there = {for (final row in rows) row.element, for (final one in snapshot.pending) one.id};
    final outgoing = [for (final one in _outgoing) if (!there.contains(one.id)) one];
    return [
      if (snapshot.truncated)
        ConversationItem('truncated', (context) => AppText('Showing recent conversation excerpts. Open Desktop for the complete history.', style: TextStyle(color: context.colors.textMuted)), lasts: true),
      ..._messagesWithDays(rows, outgoing),
      if (rows.isEmpty && outgoing.isEmpty && !_working && !_isRead)
        ConversationItem(
          'empty',
          (context) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: AppText(
              'Describe what you want to build. Reference a Spec with # and include the repositories it affects.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textMuted),
            ),
          ),
        ),
      // Asked for through the cloud: that computer has them, and the conversation does not say them yet.
      if (_onlyReads)
        for (final message in ref.watch(ordersAskedProvider).onTheirWay(_missionItem, _said(snapshot)))
          ConversationItem(message.id, gap: _betweenTurns, (_) => _QueuedBubble(key: ValueKey('sent-${message.id}'), text: message.text, label: context.tr('Queued for the next turn'))),
      // Messages waiting for the agent: the person's own bubbles,
      // dimmed with a clock until delivered; a tap offers edit,
      // steer now or remove.
      for (final message in snapshot.pending)
        ConversationItem(
          message.id,
          gap: _betweenTurns,
          // What Specrails has to say to the agent waits too, and is not the person's to change.
          (_) => message.automatic != null
              ? Opacity(opacity: .6, child: AutomaticTurnLine(key: ValueKey('queued-${message.id}'), label: automaticTurnLabel(message.automatic), text: message.text))
              : _QueuedBubble(
            key: ValueKey('queued-${message.id}'),
            text: message.text,
            label: context.tr(message.mode == 'steer' ? 'Pending steering' : 'Queued for the next turn'),
            onTap: _canControl && !_isRead ? () => _queuedActions(message) : null,
            // A double tap steers it in now: the quickest way to the agent.
            onDoubleTap: _canControl && !_isRead && message.mode != 'steer' ? () => _steerNow(message) : null,
          ),
        ),
      // The chat says it too, as a system line, where the work is happening.
      for (final process in running)
        ConversationItem(
          'process-${process.id}',
          gap: _withinTurn,
          (context) => _SystemLine(
            key: ValueKey('process-line-${process.id}'),
            icon: isApple(context) ? CupertinoIcons.play_circle : Icons.play_circle_outline,
            text: '${process.command} · ${process.repositoryName ?? context.tr('Project')}',
            onTap: _showProcesses,
          ),
        ),
    ];
  }

  /// Whether what [last] asks still waits for a reply. Desktop says with the conversation when they answered it another
  /// way (on the card, or by giving the work out); what the Spec says by now counts too, which may have come before.
  bool _asksReply(MissionSnapshot snapshot, MissionMessage last, SpecStanding? standing) =>
      !(snapshot.whole && snapshot.card(last.id, 'options')?.pending == false) && !isAnsweredSince(standing, last.at);

  /// The Spec of the open mission, as Desktop last said it; null when it has none.
  SpecSummary? get _missionSpec => _selected == null ? null : ref.watch(missionSpecProvider((pid: widget.projectId, mission: _selected!))).value;

  /// Over the message box: what the agent is at while it has a turn, what
  /// went wrong or what it asks, and the row of what the mission is about.
  Widget _missionDock(MissionSnapshot snapshot) {
    final c = context.colors;
    final last = _lastSpoken;
    // Until the last word of the turn is out. What it asks comes after it.
    final working = _working || _stage.moving;
    final spec = _missionSpec, standing = spec == null ? null : ref.watch(specStandingProvider((pid: widget.projectId, id: spec.id))).value;
    final options = !_isRead && last?.role == 'assistant' && !working && last?.status != 'failed' && !_outgoing.any((m) => m.choice) && _asksReply(snapshot, last!, standing)
        ? parseMissionOptions(last.content).options
        : const <String>[];
    final plan = _cards.where((card) => card.pending && decidableCardKinds.contains(card.kind) && card.decisions.isNotEmpty).firstOrNull;
    final older = _pending.values.firstOrNull;
    final decisions = working || _capabilities?.canMcp('specrails_missions', 'card_decide') != true
        ? const <CardAction>[]
        : plan != null
        ? _cardActions(plan.messageId, plan.kind, plan.index)
        : older != null
        ? _cardActions(older.id.split(':${older.kind}:').first, older.kind, int.tryParse(older.id.split(':').last) ?? 0)
        : const <CardAction>[];
    final failed = _inline, end = working ? null : _lastEnd?.message.end;
    final stopped = !working && (end?.failed ?? last?.status == 'failed');
    final enabled = snapshot.offers.where(
      (o) => !o.off && !o.weighty && o.needs.isEmpty && (_capabilities?.canMcp(o.tool, '${o.args['action']}') ?? false),
    );
    final retry = stopped && _canControl
        ? enabled.where((o) => o.id == 'retry' && o.args['ref'] == 'mission:$_selected').firstOrNull
        : null;
    final continuations = [
      if (!_onlyReads)
        for (final offer in enabled)
          if (offer.id == 'network.resume' && snapshot.networkWait != null || offer.id == 'limit.continue') offerHere(context, offer),
    ];
    final at = _about?.at;
    final cards = at == null ? const <OrderCan>[] : [for (final can in _about!.can) if (can.kind == 'mission.card') can];
    // On its side there is little height, and the strip over the conversation says it already of a computer that is there.
    final isToldWho = Breakpoints.isLow(context) && snapshot.mission.elsewhere != null && at != null && at.isThere(DateTime.now());
    final pending = decisions.isNotEmpty || options.isNotEmpty || continuations.isNotEmpty || cards.isNotEmpty;
    final asked = decisions.isEmpty ? last?.id : plan?.id ?? older?.id;
    // How it ended is told in the conversation: the bar is for what can be pressed, or for whoever is not there.
    final told = end != null && retry == null && (_follow.following.value || !_endUnseen);
    final error = failed != null || stopped && !told, pills = _statusPills(snapshot);
    final cost = snapshot.usage?.costUsd ?? standing?.usage?.wholeSpentUsd;
    Widget? dock;
    if (error) {
      // How it ended: the conversation has its line, with what the provider said. An older Desktop left it as its last message.
      final said = failed == null && end != null;
      final reason = failed?.message ?? (last?.role == 'assistant' ? last?.content.trim() : null) ?? '';
      final words = said ? turnEndWords(context, end) : context.tr('Failed');
      final shown = said ? null : (reason.isEmpty ? context.tr('unknown') : reason);
      dock = ActionDock(
        controller: _dock,
        embedded: true,
        summary: words,
        compactSummary: [words, ?shown].join(' · '),
        tone: c.danger,
        icon: Icons.error_outline,
        child: shown == null && retry == null
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (failed != null)
                    _ErrorLine(key: const ValueKey('mission-inline-error'), message: failed.message, onRetry: _canControl ? failed.retry : null)
                  else if (shown != null)
                    Text(shown),
                  if (retry != null && failed == null) FilledButton(onPressed: () => _runOffer(retry), child: Text(retry.label)),
                ],
              ),
      );
    } else if (pending) {
      // Of a turn that was cut nothing is asked: what is decided is how it goes on.
      final cut = options.isEmpty && continuations.isNotEmpty ? snapshot.messages.map((m) => whyItWaits(context, m.card)).nonNulls.lastOrNull : null;
      final asks = cut ?? (last == null ? '' : askedIn(last.content));
      dock = ActionDock(
        controller: _dock,
        embedded: true,
        summary: "${context.tr('Decision')} · ${decisions.isNotEmpty ? context.tr('Workspace plan') : asks.isEmpty ? snapshot.mission.title : asks}",
        tone: c.warning,
        icon: Icons.question_answer_outlined,
        lead: cards.isEmpty || isToldWho ? null : GoesTo(at!),
        child: _JustCame(
          key: ValueKey('asks-$asked'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final offer in continuations)
                    FilledButton(onPressed: _canControl ? () => _runOffer(offer) : null, child: Text(offer.label)),
                  for (final decision in decisions) _decisionButton(decision),
                  for (final option in options)
                    OutlinedButton(onPressed: _canControl ? () => _sendChoice(option, last!.id) : null, child: Text(option)),
                ],
              ),
              for (final card in cards) _askedCard(card, at!),
            ],
          ),
        ),
      );
    } else if (working) {
      dock = ActionDock(
        controller: _dock,
        embedded: true,
        tone: c.info,
        live: Row(
          children: [
            const LiveDot(size: 8),
            const SizedBox(width: 10),
            Expanded(
              child: TurnStatus(key: ObjectKey(_stage), feed: _feed, stage: _stage, style: ActionDock.words(context), stopping: _stopping, away: _away, sentAt: identical(_begun?.feed, _feed) ? _begun?.at : null),
            ),
            // Until a turn ends nobody knows what the first one costs, and what rounds to nothing says nothing.
            if (cost != null && cost >= .005)
              Text(formatUsd(context, cost), style: TextStyle(fontSize: 13, color: c.textMuted, fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
        child: null,
      );
    }
    // Typing leaves the line of the turn alone over the message box.
    final isTyping = ActionDock.keyboardOf(context) > 0;
    if (dock != null && !isTyping && !pills.isEmpty && Breakpoints.isLow(context)) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [Expanded(child: dock), Expanded(child: pills)],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [?dock, if (dock == null || !isTyping) pills],
    );
  }

  Widget _decisionButton(CardAction decision) {
    final icon = decision.busy ? const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)) : null, label = Text(decision.label);
    return decision.primary && !decision.quiet
        ? FilledButton.icon(onPressed: decision.onTap, icon: icon, label: label)
        : TextButton.icon(onPressed: decision.onTap, icon: icon, label: label);
  }

  /// A question of the agent, answered on the computer that has the mission.
  Widget _askedCard(OrderCan card, OrderPlace at) {
    final open = !ref.watch(ordersAskedProvider).holds(_missionItem, card, _offered ?? _about!);
    void answer(Object answer) {
      HapticFeedback.selectionClick();
      _askIt(card, at, {'answer': answer});
    }

    // Without options it is not answered from here: it can only be turned down.
    final only = card.options.isEmpty, kind = _cards.where((one) => one.id == card.card).firstOrNull?.kind ?? '';
    return Column(key: ValueKey('order-card-${card.card}'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (only) ...[
        Text(context.tr(cardKindTitle(kind)), style: TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: context.colors.textPrimary)),
        Text(context.trf('It can only be approved on {computer}. From here you can reject it.', {'computer': orderComputer(context, at.name)}), key: const ValueKey('order-card-only-there'), style: TextStyle(fontSize: 13, height: 1.35, color: context.colors.textMuted)),
        const SizedBox(height: 6),
      ],
      Wrap(spacing: 8, children: [
        for (final (index, option) in card.options.indexed)
          OutlinedButton(key: ValueKey('order-answer-$index'), onPressed: open ? () => answer(index) : null, child: Text(option)),
        if (card.dismiss) TextButton(key: const ValueKey('order-answer-dismiss'), onPressed: open ? () => answer('dismiss') : null, child: Text(context.tr(only ? 'Reject' : 'None of these'))),
      ]),
    ]);
  }

  /// The row above the message box: the Spec, its sub-agents and its plan.
  MissionStatusPills _statusPills(MissionSnapshot snapshot) {
    return MissionStatusPills(
      activity: _working && !_feed.inPieces ? _activity.value.length : 0,
      agents: snapshot.subagents,
      plan: snapshot.plan,
      onActivity: _showActivity,
      onAgents: _showAgents,
      onPlan: _showPlan,
      lead: [if (_selected case final mission?) ...missionSpecPills(context, ref, projectId: widget.projectId, missionId: mission, working: _working, onOpenMission: _open)],
    );
  }

  /// A sheet that follows the mission while it is open.
  Future<void> _liveSheet({required String title, required Widget? Function(MissionSnapshot snapshot) builder}) => _sheet(
    title: title,
    builder: (ctx) => ValueListenableBuilder<MissionSnapshot?>(
      valueListenable: _live,
      builder: (_, snapshot, _) => (snapshot == null ? null : builder(snapshot)) ?? const SizedBox.shrink(),
    ),
  );

  Future<void> _showActivity() => _sheet(
    title: context.tr('Activity'),
    builder: (ctx) => ValueListenableBuilder<List<ActivityEntry>>(
      valueListenable: _activity,
      builder: (_, entries, _) => ActivityList(entries: entries, working: _working),
    ),
  );

  Future<void> _showAgents() => _liveSheet(
    title: _snapshot?.subagents.every((a) => a.isCommand) ?? false ? agentsLabel(context, _snapshot!.subagents) : context.tr('Agents'),
    builder: (snapshot) => SubagentList(agents: snapshot.subagents, onStop: _canStopAgents ? _stopAgents : null),
  );

  Future<void> _showPlan() => _liveSheet(
    title: _snapshot?.plan?.title ?? context.tr('Work plan'),
    builder: (snapshot) => snapshot.plan == null ? null : PlanList(plan: snapshot.plan!),
  );

  bool get _canStopAgents => _canControl && !_isRead && (_capabilities?.canMcp('specrails_missions', 'subagents_stop') ?? false);

  Future<void> _stopAgents(List<String> ids) async {
    final client = ref.read(mcpClientProvider), cid = _selected;
    if (client == null || cid == null) return;
    HapticFeedback.mediumImpact();
    final env = await client.call('specrails_missions', {'action': 'subagents_stop', 'ref': 'mission:$cid', 'options': {'subagentIds': ids}});
    if (!mounted) return;
    if (!env.ok) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText('Could not stop agents')));
    await _refresh();
  }

  /// One selection over the conversation: a passage can run across messages,
  /// and Ask aside lights every message it touches.
  late final _askAside = AskAsideController(
    (quote, phase) async {
      final cid = _selected;
      if (cid == null) return;
      await askAside(context, ref, missionId: cid, quote: quote, phase: phase);
    },
    // Only where the connection lets the phone ask (never in the demo).
    available: () => _selected != null && _held == null && (_capabilities?.canMcp('specrails_missions', 'ask') ?? false),
  );

  final _dock = DockController();

  /// Whose agent gets what is written, when its computer's name fits in the
  /// box. When it does not, what says where the mission is has the name.
  String _hint(BuildContext context, OrderPlace at, TextStyle style, double room) {
    bool fits(String words) {
      final line = TextPainter(
        text: TextSpan(text: words, style: Theme.of(context).textTheme.bodyLarge?.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = line.width;
      line.dispose();
      return width <= room;
    }

    final short = context.tr('Message…');
    return [context.trf('Message for its agent on {computer}', {'computer': orderComputer(context, at.name)}), context.tr('Message the mission…')].firstWhere(fits, orElse: () => short);
  }

  /// The message bar, as in any messaging app: attach on the left, a rounded
  /// field, and one round button that sends — or, while the agent works and
  /// nothing is typed, stops it.
  Widget _composer(MissionSnapshot snapshot) {
    final c = context.colors;
    final apple = isApple(context);
    final forCloud = _onlyReads ? _forCloud[_selected] ?? const <PickedFile>[] : const <PickedFile>[];
    final hasText = _draft.text.trim().isNotEmpty || _attachments.isNotEmpty || forCloud.isNotEmpty;
    // Through the cloud: what the computer that has it lets be asked, and nothing else.
    final asksToWrite = _onlyReads ? _asks('mission.send') : null, asksToStop = _onlyReads ? _asks('mission.stop') : null;
    final stopping = _onlyReads ? asksToStop != null && (!hasText || asksToWrite == null) : _feed.answers && !hasText;
    final length = _draft.text.trim().length, max = _onlyReads ? orderTextMax : messageTextMax, tooLong = length > max;
    final followUp = _mode ?? (snapshot.offers.any((offer) => offer.id == 'send' && offer.args['options'] is Map && (offer.args['options'] as Map)['deliveryMode'] == 'steer') ? 'steer' : 'queue');
    final canSend = !tooLong && (_onlyReads ? asksToWrite != null && asksToWrite.open && length > 0 && forCloud.length <= asksToWrite.can.pictures : _canSend);
    void submit() {
      if (!canSend || !hasText) return;
      HapticFeedback.lightImpact();
      asksToWrite != null ? _askToWrite(asksToWrite.can, asksToWrite.at) : _send();
    }

    final canAttach = !_onlyReads && (_capabilities?.canMcp('specrails_missions', 'attach') ?? false), most = asksToWrite?.can.pictures ?? 0;
    final written = TextStyle(fontSize: apple ? 17 : 16, letterSpacing: apple ? -0.4 : 0);
    // Part of the conversation, as in the chat apps: the chat's own
    // background, no box or hairline around the bar.
    return ColoredBox(
      color: Colors.transparent,
      child: ComposerBottomGap(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // One that is not there gets it when it is back.
              if (asksToWrite != null && !asksToWrite.at.isThere(DateTime.now())) Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 6), child: GoesTo(asksToWrite.at)),
              if (tooLong)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                  child: Semantics(liveRegion: true, child: Text(context.trf('It is too long: {length} of {max} characters.', {'length': length, 'max': max}), key: const ValueKey('order-too-long'), style: TextStyle(fontSize: 13, color: c.danger))),
                ),
              // While the agent works, a typed message either waits for the
              // next turn or steers the current one.
              if (!_onlyReads && _feed.answers && hasText)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                  child: SizedBox(
                    width: double.infinity,
                    child: apple
                        ? CupertinoSlidingSegmentedControl<String>(
                            key: const ValueKey('follow-up-mode'),
                            groupValue: followUp,
                            onValueChanged: (v) => _canControl && v != null ? setState(() => _mode = v) : null,
                            children: {
                              'queue': Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: AppText('After this turn', style: const TextStyle(fontSize: 13))),
                              'steer': Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: AppText('Add to current work', style: const TextStyle(fontSize: 13))),
                            },
                          )
                        : SegmentedButton<String>(
                            key: const ValueKey('follow-up-mode'),
                            showSelectedIcon: false,
                            segments: [
                              ButtonSegment(value: 'queue', label: AppText('After this turn')),
                              ButtonSegment(value: 'steer', label: AppText('Add to current work')),
                            ],
                            selected: {followUp},
                            onSelectionChanged: _canControl ? (v) => setState(() => _mode = v.first) : null,
                          ),
                  ),
                ),
              PendingAttachmentsBar(
                items: _attachments,
                onRemove: (a) => _drafts.keepFiles(_selected!, [for (final one in _attachments) if (!identical(one, a)) one]),
              ),
              if (forCloud.isNotEmpty)
                PendingAttachmentsBar(
                  items: [for (final (at, one) in forCloud.indexed) PendingAttachment(id: 'cloud:$at', name: one.name, type: one.type, size: one.bytes.length, preview: one.bytes)],
                  onRemove: (a) => setState(() => _forCloud[_selected]!.removeAt(int.parse(a.id.split(':').last))),
                ),
              // One pill: attach inside on the left,
              // the text in the middle, send (or stop) inside on the right.
              RunningHalo(
                active: _working || _worksThere(snapshot),
                radius: 24,
                child: Container(
                key: const ValueKey('mission-composer-pill'),
                // One 40-pt line inside a 4-pt ring: attach, the text and send
                // share that line, so all three sit on the same centre.
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: c.surfaceAlt,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: c.border, width: 0.5),
                ),
                child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (canAttach || most > 0)
                    _RoundIconButton(
                      key: const ValueKey('mission-attach'),
                      tooltip: context.tr(most > 0 ? 'Attach a photo' : 'Attach a photo or file'),
                      onPressed: most > 0 ? (!_attaching && forCloud.length < most ? _pickForCloud : null) : (_canControl && !_attaching ? _attach : null),
                      child: _attaching
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator.adaptive(strokeWidth: 2))
                          : Icon(apple ? CupertinoIcons.plus : Icons.add, size: 24, color: c.textMuted),
                    )
                  else
                    const SizedBox(width: 10),
                  Expanded(
                    // ⌘↵ / Ctrl+↵ sends from a hardware keyboard (iPad, Android tablets).
                    child: CallbackShortcuts(
                      bindings: {
                        const SingleActivator(LogicalKeyboardKey.enter, meta: true): submit,
                        const SingleActivator(LogicalKeyboardKey.enter, control: true): submit,
                      },
                      // One line: centred in the buttons' 40 pt; more lines grow
                      // the pill and the buttons stay at its foot.
                      child: Container(
                        constraints: BoxConstraints(minHeight: _composerLineOf(context)),
                        alignment: Alignment.centerLeft,
                        child: LayoutBuilder(builder: (context, room) => TextField(
                        key: const ValueKey('mission-composer'),
                        controller: _draft,
                        focusNode: _writing,
                        enabled: _capabilities?.control == true || asksToWrite != null,
                        minLines: 1,
                        // Nothing is cut: too long is said, and does not go.
                        maxLines: 6,
                        textCapitalization: TextCapitalization.sentences,
                        style: written,
                        decoration: InputDecoration(
                          hintText: asksToWrite == null ? context.tr('Message the mission…') : _hint(context, asksToWrite.at, written, room.maxWidth - 12),
                          hintMaxLines: _onlyReads ? 1 : null,
                          counterText: '',
                          isDense: true,
                          // The pill around it is the field's shape.
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                        ),
                        onChanged: (_) => setState(() {}),
                      )),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedSwitcher(
                    duration: _still ? Duration.zero : const Duration(milliseconds: 180),
                    // Grows from 60 %: the incoming button takes a tap from its first frame.
                    transitionBuilder: (child, a) => ScaleTransition(
                      scale: Tween(begin: .6, end: 1.0).animate(a),
                      child: FadeTransition(opacity: a, child: child),
                    ),
                    // The button on its way out never takes a tap: a quick
                    // send right after typing must not stop the mission.
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.center,
                      children: [for (final p in previous) IgnorePointer(child: p), ?current],
                    ),
                    child: stopping
                        ? _SendButton(
                            key: const ValueKey('mission-stop'),
                            tooltip: context.tr(_onlyReads ? 'Interrupt its agent' : 'Stop mission and cancel queued messages'),
                            color: c.danger,
                            iconColor: c.onDanger,
                            icon: apple ? CupertinoIcons.stop_fill : Icons.stop_rounded,
                            onPressed: asksToStop != null
                                ? (asksToStop.open ? () => _askToInterrupt(asksToStop.can, asksToStop.at) : null)
                                : _canControl && !_stopping
                                ? _stop
                                : null,
                          )
                        : _SendButton(
                            key: const ValueKey('mission-send'),
                            tooltip: _feed.answers && followUp == 'queue' ? context.tr('Queue message') : context.tr('Send message'),
                            color: c.primary,
                            iconColor: c.onPrimary,
                            icon: apple ? CupertinoIcons.arrow_up : Icons.arrow_upward_rounded,
                            busy: _acting || asksToWrite != null && ref.watch(ordersAskedProvider).isSending(_missionItem, asksToWrite.can),
                            onPressed: canSend && hasText ? submit : null,
                          ),
                  ),
                ],
              ),
              ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A sheet in the system's style: a draggable Cupertino-like card on iOS, a
  /// Material bottom sheet elsewhere.
  Future<void> _sheet({required String title, required WidgetBuilder builder}) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.colors.background,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .55,
      minChildSize: .3,
      maxChildSize: .92,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4)),
          ),
          builder(ctx),
        ],
      ),
    ),
  );

  /// The demo's own notice: in a chat it is the header's "Demo ·" instead.
  bool get _isDemo => _capabilities?.reason == DemoMcpClient.demoNotice;

  bool get _canChangeModel => (_canControl && !_isRead || _onlyReads && _online && !_acting) && (_capabilities?.canMcp('specrails_missions', 'update') ?? false);

  /// Switch the mission's provider, model or effort (Desktop's MCP update);
  /// the next turn runs on it.
  Future<void> _changeModel() async {
    final snapshot = _snapshot, repo = _repo, cid = _selected;
    if (snapshot == null || repo == null || cid == null) return;
    final projects = ref.read(projectsProvider).asData?.value ?? const [];
    final providers = projects.where((p) => p.id == widget.projectId).firstOrNull?.providers ?? const <String>[];
    final current = ModelChoice(snapshot.mission.provider, model: snapshot.mission.model, effort: snapshot.mission.effort);
    final places = _onlyReads ? ref.read(missionPlacesProvider(widget.projectId)).value ?? const <OrderPlace>[] : const <OrderPlace>[], at = _about?.at?.id;
    String? to;
    final picked = await showModelPicker(
      context,
      repository: repo.on(at),
      providers: agentsToOffer(providers, null),
      current: current,
      places: places,
      project: widget.projectId,
      computer: at,
      onComputer: (id) => to = id,
    );
    if (picked == null || !mounted) return;
    if (to case final id? when !await _bringTo(repo, cid, places.firstWhere((place) => place.id == id))) return;
    if (picked == current || !mounted) return;
    final client = ref.read(mcpClientProvider);
    if (client == null) return;
    final env = await client.call('specrails_missions', {
      'action': 'update',
      'ref': 'mission:$cid',
      'provider': picked.provider,
      // "default" puts the provider's default back.
      'model': picked.model ?? 'default',
      'effort': picked.effort ?? 'default',
      'on': ?(to ?? at),
    });
    if (!mounted) return;
    if (env.ok) {
      HapticFeedback.lightImpact();
      await _refresh();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mcpFailureText(context, env))));
    }
  }

  /// Another of the person's computers goes on with the mission. It asks only what that computer asks. Whether it is there now.
  Future<bool> _bringTo(MissionRepository repo, String cid, OrderPlace place) async {
    final there = repo.on(place.id), messenger = ScaffoldMessenger.of(context), computer = {'computer': orderComputer(context, place.name)};
    void say(String text, {bool waits = false}) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: waits ? const Duration(minutes: 3) : const Duration(seconds: 4)));
    final going = context.trf('Taking the mission to {computer}…', computer), done = context.trf('The mission is on {computer} now.', computer), title = context.trf('Continue it on {computer}?', computer);
    setState(() => _acting = true);
    say(going, waits: true);
    try {
      final held = await there.bring(widget.projectId, cid);
      if (held != null) {
        if (!mounted) return false;
        messenger.hideCurrentSnackBar();
        if (await showMcpConfirmSheet(context, title, held) != true) return false;
        say(going, waits: true);
        await there.confirm(held);
      }
      HapticFeedback.lightImpact();
      say(done);
      if (mounted) await _refresh();
      return true;
    } catch (error) {
      if (mounted) say(friendlyError(context, error).message);
      return false;
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  /// The mission's details (tap on its title): computer, model, repositories, apps.
  Future<void> _showInfo() async {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    final apple = isApple(context);
    await _sheet(
      title: snapshot.mission.title,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppListSection(
            children: [
              if (_about?.at case final at? when _canChangeModel)
                AppListTile(
                  key: const ValueKey('info-computer'),
                  leading: Icon(apple ? CupertinoIcons.device_laptop : Icons.laptop),
                  title: Text(orderComputer(context, at.name)),
                  subtitle: AppText('Computer'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _changeModel();
                  },
                ),
              AppListTile(
                key: const ValueKey('info-model'),
                navigates: _canChangeModel,
                leading: Icon(apple ? CupertinoIcons.sparkles : Icons.auto_awesome_outlined),
                title: Text(providerLabel(snapshot.mission.provider)),
                subtitle: Text(snapshot.mission.model ?? context.tr('Default model')),
                onTap: _canChangeModel
                    ? () {
                        Navigator.pop(ctx);
                        _changeModel();
                      }
                    : null,
              ),
              if (snapshot.running || !_isRead)
                AppListTile(
                navigates: false,
                leading: Icon(apple ? CupertinoIcons.circle_fill : Icons.circle, size: 12, color: snapshot.running ? context.colors.info : context.colors.textMuted),
                title: AppText(snapshot.running ? 'Working' : 'Ready for a message'),
              ),
            ],
          ),
          if (_repositories.isNotEmpty)
            AppListSection(
              header: context.tr('Repositories'),
              children: [
                for (final r in _repositories)
                  AppListTile(
                    navigates: false,
                    leading: Icon(r.kind == 'git' ? (apple ? CupertinoIcons.arrow_branch : Icons.account_tree_outlined) : (apple ? CupertinoIcons.folder : Icons.folder_outlined)),
                    title: Text(r.name),
                  ),
              ],
            ),
          if (_processes.isNotEmpty) _processSection(ctx),
        ],
      ),
    );
  }

  Future<void> _showProcesses() => _sheet(title: context.tr('Apps & process history'), builder: _processSection);

  Widget _processSection(BuildContext ctx) {
    final apple = isApple(context);
    return AppListSection(
      header: context.tr('Apps & process history'),
      children: [
        for (final process in _processes)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppListTile(
                leading: Icon(
                  apple ? CupertinoIcons.chevron_left_slash_chevron_right : Icons.terminal,
                  color: process.status == 'running' ? context.colors.info : context.colors.textMuted,
                ),
                title: Text(process.command, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('${process.repositoryName ?? context.tr('Project')} · ${process.status}${process.error == null ? '' : '\n${process.error}'}'),
                onTap: () => showModalBottomSheet(
                  context: ctx,
                  isScrollControlled: true,
                  builder: (_) => _ProcessLogs(repository: _repo!, pid: widget.projectId, cid: _selected!, process: process),
                ),
                trailing: process.canStop && !_onlyReads
                    ? IconButton(
                        onPressed: _canControl
                            ? () {
                                HapticFeedback.mediumImpact();
                                _stopProcess(process);
                                Navigator.maybePop(ctx);
                              }
                            : null,
                        tooltip: context.tr('Stop this process'),
                        icon: Icon(apple ? CupertinoIcons.stop_circle : Icons.stop_circle_outlined, color: context.colors.danger),
                      )
                    : null,
              ),
              if (process.appUrl case final url?)
                Padding(padding: const EdgeInsets.fromLTRB(56, 0, 16, 10), child: _AppLink(url: url)),
            ],
          ),
      ],
    );
  }

  /// Moves a queued message into the agent's current work (Steer now).
  Future<void> _steerNow(PendingMissionMessage message) async {
    final cid = _selected;
    if (cid == null) return;
    HapticFeedback.mediumImpact();
    await _act((r) => r.steer(widget.projectId, cid, message.id));
  }

  /// A queued message's choices, as the platform's action sheet.
  Future<void> _queuedActions(PendingMissionMessage message) async {
    final choice = await _askAbout(message.text, canEdit: !message.truncated, canSteer: true);
    if (!mounted || choice == null || _selected == null) return;
    final cid = _selected!;
    switch (choice) {
      case 'edit':
        await _edit(message);
      case 'steer':
        await _steerNow(message);
      case 'remove':
        await _act((r) => r.remove(widget.projectId, cid, message.id));
    }
  }

  /// The same for one that has not left the phone. Its words are to be written on in the box.
  Future<void> _waitingActions(OutgoingMessage message) async {
    final choice = await _askAbout(message.text);
    if (!mounted || choice == null || message.sent) return;
    if (choice == 'edit') {
      _outbox.takeBack(message);
      _writing.requestFocus();
    } else {
      _outbox.drop(message);
    }
    setState(() => _feed.forget(message.id));
  }

  Future<String?> _askAbout(String text, {bool canEdit = true, bool canSteer = false}) async {
    HapticFeedback.selectionClick();
    final edit = context.tr('Edit'), steer = context.tr('Steer now'), remove = context.tr('Remove queued message');
    if (isApple(context)) {
      return showCupertinoModalPopup<String>(
        context: context,
        builder: (ctx) => CupertinoActionSheet(
          message: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
          actions: [
            if (canEdit) CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'edit'), child: Text(edit)),
            if (canSteer) CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'steer'), child: Text(steer)),
            CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, 'remove'), child: Text(remove)),
          ],
          cancelButton: CupertinoActionSheetAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
        ),
      );
    }
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (canEdit) ListTile(leading: const Icon(Icons.edit_outlined), title: Text(edit), onTap: () => Navigator.pop(ctx, 'edit')),
          if (canSteer) ListTile(leading: const Icon(Icons.bolt_outlined), title: Text(steer), onTap: () => Navigator.pop(ctx, 'steer')),
          ListTile(leading: Icon(Icons.delete_outline, color: context.colors.danger), title: Text(remove, style: TextStyle(color: context.colors.danger)), onTap: () => Navigator.pop(ctx, 'remove')),
        ]),
      ),
    );
  }

  /// Loads the pictures of the open mission: the one that is open now, so a
  /// later switch cannot point the request at another.
  MissionImageLoader? get _loadsPictures => switch ((_repo, _selected)) {
    (final repo?, final cid?) => (id) => repo.attachmentImage(widget.projectId, cid, id, size: _onlyReads ? 'small' : null),
    _ => null,
  };

  /// Through the cloud a small one comes first, and the large one when it is opened.
  MissionImageLoader? get _loadsWhole => switch ((_repo, _selected)) {
    (final repo?, final cid?) when _onlyReads => (id) => repo.attachmentImage(widget.projectId, cid, id, size: 'large'),
    _ => null,
  };

  /// The reply whose options are read with it: the last one, where nobody can choose from here. Elsewhere they are buttons of the dock.
  String? get _asksInWords {
    final last = _lastSpoken;
    return _isRead && last?.role == 'assistant' && last?.status != 'failed' && !_worksThere(_snapshot!) && (_held != null || nothingToAsk(ref, _missionItem)) ? last!.id : null;
  }

  /// [row]. [options]: what it lets choose is read with it. [bar]: what can be done with it is under it, once all of it is out.
  /// [ends]: it is the last of a turn that is over.
  Widget _message(FeedRow row, {bool options = false, bool bar = true, bool ends = false}) {
    final message = row.message;
    if (row.work case final work?) return work.calls == 0 ? const SizedBox.shrink() : WorkLine(work: work, now: row.open?.now);
    if (message.end case final end?) return TurnEndLine(end: end);
    if (message.role == 'system') {
      final card = message.card;
      if (card == null) return const SizedBox.shrink();
      if (card['kind'] == 'session-summary') {
        return AutomaticTurnLine(key: ValueKey('summary-${message.id}'), label: 'Session renewed · summary', text: cardString(card['summary']));
      }
      // The mission waits for its provider's network now: this outage's card, live, with its actions,
      // on its last "lost" row (a resume that failed the same way leaves another after its turn).
      final wait = _snapshot?.networkWait;
      if (card['kind'] == 'mission-network-wait' && card['status'] == 'lost' && wait != null && wait.key == card['key'] && _lastLostRow(wait.key) == message.id) {
        return _eventCard(message, {...card, 'live': {'mode': wait.mode, 'paused': wait.paused, 'nextProbeAt': wait.nextProbeAt?.toUtc().toIso8601String(), 'queued': wait.queued, 'reason': wait.reason}});
      }
      if (railWaitLine(context, card) case final wait?) {
        // What was said is short: at the end of the conversation it opens in view, and the end stays there.
        return AutomaticTurnLine(key: ValueKey('rail-wait-${message.id}'), icon: wait.isOver ? Icons.replay_rounded : Icons.pause_circle_outline, label: wait.text, text: wait.why, isPlain: true);
      }
      if (missionEventLine(context, card) case final line?) {
        return _SystemLine(
          key: ValueKey('event-line-${message.id}'),
          icon: line.icon(isApple(context)),
          text: line.text,
          alert: line.alert,
        );
      }
      if (MissionEventCard.kinds.contains(card['kind'])) return _eventCard(message, card);
      return const SizedBox.shrink();
    }
    // A turn Desktop wrote for the agent is not the person speaking: it reads
    // as a quiet line that opens what the agent was told.
    if (message.role == 'user' && message.automatic != null) {
      if (message.automatic == 'opening') return const SizedBox.shrink();
      return AutomaticTurnLine(
        key: ValueKey('automatic-${message.id}'),
        label: automaticTurnLabel(message.automatic),
        text: message.content,
      );
    }
    return Column(
      crossAxisAlignment: message.role == 'user'
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (row.isSaid)
          // A text that grows draws its own bubble again, and nothing else.
          ListenableBuilder(
            listenable: _stage.said(row),
            builder: (_, _) {
              final said = _stage.said(row);
              // No bubble before its first word.
              if (said.seen.isEmpty && !said.isWhole) return const SizedBox.shrink();
              final bubble = _bubble(said.seen, live: !said.isWhole, options: options && said.isWhole, message: message, element: row.element);
              // The bubble stays the first of the two: it is not made again when it is whole.
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  bubble,
                  if (bar && said.isWhole) MessageBar(id: message.id, text: message.content, at: message.at, ends: ends, children: [if (ends && _canBranch) _branchButton(message)]),
                ],
              );
            },
          )
        else
          _bubble(message.content, user: message.role == 'user', message: message, element: row.element),
        if (message.attachments.isNotEmpty) MissionImages(alignEnd: message.role == 'user'),
        ..._detachedCards(message),
        if (message.role == 'user')
          MessageBar(
            id: message.id,
            text: message.content,
            at: message.at,
            children: [
              const SizedBox(width: 4),
              Tooltip(
              message: context.tr(switch (message) {
                MissionMessage(status: 'interrupted') => 'Message interrupted',
                MissionMessage(status: 'cancelled') => 'Message cancelled',
                MissionMessage(receipt: 'read') => 'Message read',
                MissionMessage(receipt: 'received') => 'Message received',
                _ => 'Message sent',
              }),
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
              const SizedBox(width: 8),
            ],
          ),
      ],
    );
  }

  /// A new mission from the turn that ends with [said], as in the chat apps.
  Widget _branchButton(MissionMessage said) => Semantics(
    button: true,
    label: context.tr('Branch from here'),
    excludeSemantics: true,
    child: Pressable(
      key: ValueKey('branch-${said.id}'),
      onTap: () => _branch(said.id),
      child: SizedBox(width: MessageBar.touch, height: MessageBar.height, child: Center(child: Icon(Icons.call_split, size: 17, color: context.colors.textMuted))),
    ),
  );

  /// A card Desktop wrote into the mission on its own, with its decisions.
  /// The id of the last "lost" row of the outage [key]: the one its live card sits on.
  String? _lastLostRow(String key) {
    for (final message in (_snapshot?.messages ?? const <MissionMessage>[]).reversed) {
      final card = message.card;
      if (message.role == 'system' && card?['kind'] == 'mission-network-wait' && card?['status'] == 'lost' && card?['key'] == key) return message.id;
    }
    return null;
  }

  Widget _eventCard(MissionMessage message, Map<String, dynamic> card) {
    final kind = '${card['kind']}';
    final latest = _snapshot?.messages.where((m) => m.card?['kind'] == kind).lastOrNull?.id == message.id;
    return MissionEventCard(
      key: ValueKey('event-${message.id}'),
      card: card,
      actions: [
        if (!_isRead) ...[
        // Waiting for the network: continue now, pause or wait again, stop waiting (Desktop's own moves).
        if (kind == 'mission-network-wait') ...[
          for (final offer in (_snapshot?.offers ?? const <McpOffer>[]).where((o) => o.id.startsWith('network.') && o.id != 'network.resume'))
            CardAction(
              offer.label,
              _canControl ? () => _runOffer(offer) : null,
              quiet: offer.id == 'network.cancel' || offer.id == 'network.pause',
            ),
        ],
        // Only the newest limit can still be acted on.
        if (kind == 'usage-limit' && latest) ...[
          for (final offer in (_snapshot?.offers ?? const <McpOffer>[]).where((o) => o.id.startsWith('limit.') && o.id != 'limit.continue'))
            CardAction(offer.label, _canControl ? () => _runOffer(offer) : null, quiet: offer.id == 'limit.cancel'),
          for (final provider in _otherProviders('${card['provider'] ?? ''}'))
            CardAction(context.trf('Continue now with {provider}', {'provider': providerLabel(provider)}), _canControl ? () => _continueWith(provider) : null),
        ],
        ],
      ],
    );
  }

  // A decision may be resolved elsewhere. Only the current snapshot can
  // offer another attempt, never a callback captured by an earlier error.
  void _decisionFailure(String message) {
    if (!mounted) return;
    // There for as long as it takes to read.
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), duration: Duration(seconds: 4 + message.length ~/ 30)));
  }

  Future<void> _runOffer(McpOffer offer) async {
    if (!_canControl) return;
    setState(() {
      _acting = true;
      _inline = null;
    });
    try {
      await runMcpOffer(
        context,
        ref,
        offer,
        quiet: true,
        onFailure: (message, retry) {
          _decisionFailure(message);
        },
      );
      if (mounted) await _refresh();
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  /// The project's providers other than the one at its limit.
  List<String> _otherProviders(String limited) {
    final projects = ref.read(projectsProvider).asData?.value ?? const [];
    return [for (final p in projects.where((p) => p.id == widget.projectId).firstOrNull?.providers ?? const <String>[]) if (p != limited) p];
  }

  /// Goes on with the mission on another provider: it gets the conversation, then a word to continue.
  Future<void> _continueWith(String provider) async {
    final client = ref.read(mcpClientProvider), cid = _selected;
    if (client == null || cid == null) return;
    final word = context.tr('Continue where the previous agent stopped at its usage limit. Check what was already done before repeating any step.');
    final env = await client.call('specrails_missions', {'action': 'update', 'ref': 'mission:$cid', 'provider': provider, 'model': 'default', 'effort': 'default'});
    if (!mounted) return;
    if (!env.ok) {
      setState(() => _inline = (message: mcpFailureText(context, env), retry: null));
      return;
    }
    await _send(choice: word);
  }

  /// Between two pieces of the same turn, and between any others.
  static const double _withinTurn = 4, _betweenTurns = 12;

  /// The conversation with a day line wherever the date changes ("Today",
  /// "Yesterday", a date), as in any messaging app. [outgoing]: what is on its
  /// way to Desktop, each after what there was when it was sent.
  List<ConversationItem> _messagesWithDays(List<FeedRow> rows, List<OutgoingMessage> outgoing) {
    final out = <ConversationItem>[], asks = _asksInWords, again = toldAgain(rows);
    void add(String id, Widget Function() build, {double gap = _betweenTurns, bool lasts = true}) => out.add(ConversationItem(id, (_) => build(), gap: out.isEmpty ? 0 : gap, lasts: lasts));
    DateTime? last;
    FeedRow? before;
    // Whether [at] is the first of its day.
    bool sayDay(DateTime? at) {
      if (at == null || (last != null && DateUtils.isSameDay(last, at))) return false;
      add('day-${at.year}-${at.month}-${at.day}', () => _DayLine(day: at), gap: _withinTurn);
      last = at;
      before = null;
      return true;
    }

    void sendAfter(bool Function(String? after) goesHere) {
      for (final message in outgoing.where((one) => goesHere(one.after))) {
        // It says its day already: nothing moves when it is in the conversation.
        final isFirst = sayDay(message.at);
        add(
          message.id,
          gap: isFirst ? _withinTurn : _betweenTurns,
          lasts: false,
          () => _QueuedBubble(
            key: ValueKey('outgoing-${message.id}'),
            text: message.text,
            label: context.tr(message.waiting ? 'Goes out when the connection is back' : 'Sending…'),
            onTap: message.waiting ? () => _waitingActions(message) : null,
          ),
        );
      }
    }

    // The turn that goes on in another computer is known by its rows alone.
    final newest = _snapshot?.mission.elsewhere?.workingSince == null ? null : rows.lastOrNull?.message;
    final there = newest?.role == 'user' || newest?.end != null ? null : newest?.turnId;
    // Under the last row of each turn that is over, the last thing that the agent said in it, once all of it is out.
    final under = <String, MissionMessage>{}, lastOf = <String, String>{}, told = <String>{}, elements = <String>{};
    for (final row in rows.reversed) {
      elements.add(row.element);
      final message = row.message, turn = message.turnId, key = turn ?? row.element;
      if (row.isSaid || row.work != null || message.end != null) lastOf.putIfAbsent(key, () => row.element);
      if (!row.isSaid || !told.add(key)) continue;
      if (row.open == null && !_feed.isLive(turn) && (turn == null || turn != there) && _stage.isOut(row)) under[lastOf[key]!] = message;
    }
    sendAfter((after) => after == '');
    for (final row in rows) {
      final m = row.message;
      if (!again.contains(row.element)) {
        sayDay(m.at);
        final previous = before?.message;
        final goesOn = previous != null && previous.role != 'user' && m.role != 'user' && m.turnId != null && previous.turnId == m.turnId;
        add(
          row.element,
          gap: goesOn || previous == null ? _withinTurn : _betweenTurns,
          () => MessageFiles(
            scope: '${widget.projectId}/$_selected',
            files: row.open == null ? m.attachments : null,
            load: _loadsPictures,
            loadWhole: _loadsWhole,
            // The message stays the first of the two: it is not made again when its turn ends.
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // The last thing of a turn that goes on has it when the next one comes, or when it ends.
                _message(row, options: m.id == asks, bar: under[row.element] == m || lastOf[m.turnId ?? row.element] != row.element, ends: under[row.element] == m),
                // The turn ended in what it did, not in what it said: a new mission from it is under all of it.
                if (under[row.element] case final said? when said != m && _canBranch) Align(alignment: AlignmentDirectional.centerStart, child: _branchButton(said)),
              ],
            ),
          ),
        );
        before = row;
      }
      // A branch: where the copied history ends and this mission begins.
      final origin = _snapshot?.forkedFrom;
      if (origin != null && origin.after == m.id) {
        add('origin', () => _ForkLine(key: const ValueKey('fork-origin'), title: origin.title ?? context.tr('Untitled mission'), onOpen: () => _open(origin.mission)), gap: 0);
      }
      sendAfter((after) => after == row.element);
    }
    sendAfter((after) => after != '' && !elements.contains(after));
    return out;
  }

  Widget _bubble(
    String text, {
    bool user = false,
    bool live = false,
    bool options = false,
    MissionMessage? message,
    String? element,
  }) => KeyedSubtree(
    key: ValueKey('bubble-${element ?? message?.id ?? text.hashCode}'),
    child: MissionContent(
      text: text,
      user: user,
      live: live,
      cardBuilder: (part) => part.kind == schedulePlanKind && _selected != null
          ? SchedulePlanCard(
              key: ValueKey('schedule-plan-$element-${part.proposalIndex}'),
              missionId: _selected!,
              part: part,
              card: message == null ? null : _card(message.id, part.kind, part.proposalIndex),
              // While it is being said it can still change.
              canDecide: !live && !_isRead && _canControl && _capabilities!.canMcp('specrails_missions', 'card_decide'),
              isLive: live,
              onDecided: () => unawaited(_refresh()),
            )
          : MissionCard(
              part: part,
              outcome: message == null ? null : _cardOutcome(message.id, part.kind, 0),
            ),
      showOptions: options,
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
    content: TextField(controller: text, maxLines: 5, maxLength: messageTextMax),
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
                                fontFamily: monoFont, fontFamilyFallback: monoFallback,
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


/// The slim live bar under the navigation bar while the mission's apps run.
class _ActivityBar extends StatelessWidget {
  final List<MissionProcess> processes;
  final VoidCallback onTap;
  const _ActivityBar({required this.processes, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final url = processes.map((p) => p.appUrl).whereType<String>().firstOrNull;
    final label = processes.length == 1
        ? context.tr('1 app running')
        : context.trf('{n} apps running', {'n': processes.length});
    return Material(
      // The conversation goes under it.
      color: Color.alphaBlend(c.info.withValues(alpha: .12), Theme.of(context).scaffoldBackgroundColor),
      child: InkWell(
        key: const ValueKey('mission-activity'),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7) + Breakpoints.sides(context),
          child: Row(
            children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: c.info, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.info)),
              if (url != null) ...[
                Text('  ·  ', style: TextStyle(fontSize: 13, color: c.info)),
                Expanded(child: Text(url.replaceFirst(RegExp('^https?://'), ''), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.info))),
              ] else
                const Spacer(),
              Icon(isApple(context) ? CupertinoIcons.chevron_forward : Icons.chevron_right, size: 15, color: c.info),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a turn is about that Desktop sent the agent on its own (an interface key).
String automaticTurnLabel(String? automatic) => switch (automatic) {
  'briefing' => 'Briefing from Specrails',
  'build' => 'Specrails · Starts building the Spec',
  'checks' => 'Specrails · The checks failed',
  'merge' => 'Specrails · The pull request needs updating',
  'delivery' => 'Specrails · How the delivery ended',
  'intent' => 'Specrails · News on the Intent',
  'agreement' => 'Specrails · About what you agreed to',
  'workspace' => 'Specrails · The workspace is ready',
  'session' => 'Specrails · Goes on in a fresh session',
  'network' => 'Specrails · Resumes after the outage',
  'continued' => 'Specrails · Continued on its own',
  'rail' => "Specrails · The rail's supervisor",
  _ => 'Specrails wrote to the agent',
};

/// A turn Desktop sent the agent on its own: a centred line like the Intent
/// lines; tapping it shows what the agent was told. What a Spec that is built
/// alone waits for is one too, and shows what was said.
class AutomaticTurnLine extends StatefulWidget {
  final String label, text;
  final IconData? icon;

  /// The text is what a program said: nothing in it is a mark.
  final bool isPlain;
  const AutomaticTurnLine({super.key, required this.label, required this.text, this.icon, this.isPlain = false});
  @override
  State<AutomaticTurnLine> createState() => _AutomaticTurnLineState();
}

class _AutomaticTurnLineState extends State<AutomaticTurnLine> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context), isStill = MediaQuery.disableAnimationsOf(context);
    final words = !_open
        ? null
        : Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(24, 2, 24, 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: c.surfaceAlt.withValues(alpha: .5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.textMuted.withValues(alpha: .18)),
            ),
            child: widget.isPlain ? Text(widget.text, style: TextStyle(fontSize: 13, height: 1.4, color: c.textMuted)) : MissionMarkdown(text: widget.text, muted: true),
          );
    return Column(
      children: [
        Semantics(
          expanded: _open,
          child: _SystemLine(
            icon: widget.icon ?? (apple ? CupertinoIcons.sparkles : Icons.auto_awesome_outlined),
            text: context.tr(widget.label),
            onTap: widget.text.trim().isEmpty
                ? null
                : () {
                    setState(() => _open = !_open);
                    if (_open) isStill ? Opening.atOnce(this) : Opening.begins(this);
                  },
          ),
        ),
        if (isStill)
          ?words
        else
          AnimatedSize(
            onEnd: () {
              if (_open) Opening.ends(this);
            },
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: words ?? const SizedBox(width: double.infinity),
          ),
      ],
    );
  }
}

class _SystemLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback? onTap;

  /// Something went wrong: its icon says so.
  final bool alert;
  const _SystemLine({super.key, required this.icon, required this.text, this.onTap, this.alert = false});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: Material(
          color: c.surfaceAlt,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: alert ? c.danger : c.info),
                  const SizedBox(width: 6),
                  Flexible(child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.textMuted))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What goes under a message of the person: as tall while it waits as when it
/// has its time and its receipt. It is not copied with what was said.
class _UnderMine extends StatelessWidget {
  final List<Widget> children;
  const _UnderMine({required this.children});
  @override
  Widget build(BuildContext context) => Container(
    // As tall as what is there once it is sent: nothing moves then.
    constraints: const BoxConstraints(minHeight: MessageBar.height),
    padding: const EdgeInsets.only(top: 2, right: 8),
    child: SelectionContainer.disabled(child: Row(mainAxisSize: MainAxisSize.min, children: children)),
  );
}

/// A message the person sent that waits for the agent: their own bubble,
/// dimmed, with a clock and what will happen to it.
class _QueuedBubble extends StatelessWidget {
  final String text, label;
  final VoidCallback? onTap, onDoubleTap;
  const _QueuedBubble({super.key, required this.text, required this.label, this.onTap, this.onDoubleTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Semantics(
          onTapHint: onTap == null ? null : context.tr(onDoubleTap == null ? 'Edit or remove' : 'Edit, steer or remove'),
          customSemanticsActions: onDoubleTap == null ? null : {CustomSemanticsAction(label: context.tr('Steer now')): onDoubleTap!},
          child: GestureDetector(
            onTap: onTap,
            onDoubleTap: onDoubleTap,
            child: Opacity(opacity: .6, child: MissionContent(text: text, user: true, showOptions: false)),
          ),
        ),
        _UnderMine(
          children: [
            Icon(isApple(context) ? CupertinoIcons.clock : Icons.schedule, size: 12, color: c.warning),
            const SizedBox(width: 4),
            Flexible(child: Text(label, style: TextStyle(fontSize: 11, color: c.warning))),
          ],
        ),
      ],
    );
  }
}

/// What can be pressed and was not there a moment ago takes no tap yet: a
/// finger already on its way was going for what it took the place of.
class _JustCame extends StatefulWidget {
  final Widget child;
  const _JustCame({super.key, required this.child});
  @override
  State<_JustCame> createState() => _JustCameState();
}

class _JustCameState extends State<_JustCame> {
  bool _isNew = true;
  late final Timer _seen;

  @override
  void initState() {
    super.initState();
    _seen = Timer(const Duration(milliseconds: 400), () => setState(() => _isNew = false));
  }

  @override
  void dispose() {
    _seen.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AbsorbPointer(absorbing: _isNew, child: widget.child);
}

/// Back to the end of the conversation, as in any chat, and how many things
/// were said since it was let go of.
class _ToEnd extends StatelessWidget {
  final bool isShown;
  final int news;
  final VoidCallback onPressed;
  const _ToEnd({required this.isShown, required this.news, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final c = context.colors, still = MediaQuery.disableAnimationsOf(context);
    final words = switch (news) {
      0 => context.tr('Latest message'),
      1 => context.tr('1 new message'),
      _ => context.trf('{n} new messages', {'n': news}),
    };
    return ExcludeSemantics(
      excluding: !isShown,
      child: IgnorePointer(
        ignoring: !isShown,
        child: AnimatedScale(
          scale: isShown ? 1 : .6,
          duration: still ? Duration.zero : const Duration(milliseconds: 200),
          curve: Curves.easeOutBack,
          child: AnimatedOpacity(
            opacity: isShown ? 1 : 0,
            duration: still ? Duration.zero : const Duration(milliseconds: 160),
            child: Semantics(
              button: true,
              label: words,
              excludeSemantics: true,
              child: Pressable(
                key: const ValueKey('jump-to-latest'),
                // Out of sight it is not reached with a keyboard either.
                onTap: isShown ? onPressed : null,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                  padding: EdgeInsets.symmetric(horizontal: news == 0 ? 0 : 14),
                  decoration: BoxDecoration(
                    color: c.surfaceAlt,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: c.border, width: 0.5),
                    boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 10, offset: Offset(0, 3))],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(isApple(context) ? CupertinoIcons.chevron_down : Icons.keyboard_arrow_down, size: 20, color: c.textPrimary),
                      if (news > 0) ...[
                        const SizedBox(width: 6),
                        Text(words, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.textPrimary)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The composer's line: one of its text, and the buttons beside it, as tall.
const double _composerLine = 40;
double _composerLineOf(BuildContext context) => max(_composerLine, MediaQuery.textScalerOf(context).scale(isApple(context) ? 17 : 16) * 1.5 + 16);

/// The composer's round send / stop button: presses down under the finger.
class _SendButton extends StatelessWidget {
  final Color color, iconColor;
  final IconData icon;
  final String tooltip;
  final bool busy;
  final VoidCallback? onPressed;
  const _SendButton({super.key, required this.color, required this.iconColor, required this.icon, required this.tooltip, this.onPressed, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      // Its label says it: a browser would say both.
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: Pressable(
          onTap: onPressed,
          // The composer's 40-pt line, the 36-pt circle centred in it: the
          // same 6-pt ring of pill around it on every side.
          child: SizedBox(
            width: _composerLine,
            height: _composerLineOf(context),
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: enabled ? color : context.colors.surfaceAlt, shape: BoxShape.circle),
                child: Center(
                  child: busy
                      ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: iconColor))
                      : Icon(icon, size: 19, color: enabled ? iconColor : context.colors.textMuted),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A 44-pt round icon button in the composer.
class _RoundIconButton extends StatelessWidget {
  final String tooltip;
  final Widget child;
  final VoidCallback? onPressed;
  const _RoundIconButton({super.key, required this.tooltip, required this.child, this.onPressed});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    excludeFromSemantics: true,
    child: Semantics(
      button: true,
      label: tooltip,
      child: Pressable(
        onTap: onPressed,
        child: SizedBox(width: _composerLine, height: _composerLineOf(context), child: Center(child: child)),
      ),
    ),
  );
}


/// A failure in the chat, where it happened: what went wrong in plain words,
/// and "Try again" when that can help.
class _ErrorLine extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const _ErrorLine({super.key, required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
            color: c.danger.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.danger.withValues(alpha: .3), width: 0.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(apple ? CupertinoIcons.exclamationmark_circle : Icons.error_outline, size: 18, color: c.danger),
              const SizedBox(width: 10),
              Flexible(child: Text(message, style: TextStyle(fontSize: 14, color: c.textPrimary, height: 1.3))),
              if (onRetry != null) ...[
                const SizedBox(width: 6),
                TextButton(
                  key: const ValueKey('mission-retry'),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    onRetry!();
                  },
                  child: AppText('Try again', style: TextStyle(fontWeight: FontWeight.w600, color: c.primary)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}


/// A centred day line in the conversation: "Today", "Yesterday" or the date.
/// "Created from" and the original mission between the copied history and the branch's own
/// turns, the original's title a link to it.
class _ForkLine extends StatelessWidget {
  final String title;
  final VoidCallback onOpen;
  const _ForkLine({super.key, required this.title, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final rule = Expanded(child: Divider(color: c.textMuted.withValues(alpha: .5), thickness: .8));
    return Semantics(
      link: true,
      label: '${context.tr('Created from')} $title',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 22),
        child: Row(children: [
          rule,
          Flexible(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: InkWell(
                key: const ValueKey('fork-origin-open'),
                onTap: onOpen,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    AppText('Created from', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: c.textMuted)),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: c.textMuted, decoration: TextDecoration.underline, decorationColor: c.textMuted),
                    ),
                  ]),
                ),
              ),
            ),
          ),
          rule,
        ]),
      ),
    );
  }
}

class _DayLine extends StatelessWidget {
  final DateTime day;
  const _DayLine({required this.day});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: c.surfaceAlt, borderRadius: BorderRadius.circular(10)),
          child: SelectionContainer.disabled(child: Text(dayWords(context, day), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.textMuted))),
        ),
      ),
    );
  }
}

/// The floating "New mission" button of a project's missions list: a pill
/// with the compose icon, in the primary colour, sinking under the finger.
class NewMissionButton extends StatelessWidget {
  final bool enabled;
  final VoidCallback onPressed;
  const NewMissionButton({super.key, required this.enabled, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    final icon = Icon(apple ? CupertinoIcons.plus : Icons.add, size: 20);
    if (!apple) {
      return FloatingActionButton.extended(
        key: const ValueKey('new-mission'),
        heroTag: null,
        onPressed: enabled ? onPressed : null,
        backgroundColor: enabled ? c.primary : c.surfaceAlt,
        foregroundColor: enabled ? c.onPrimary : c.textMuted,
        icon: icon,
        label: AppText('New mission'),
      );
    }
    return Semantics(
      button: true,
      enabled: enabled,
      child: Pressable(
        key: const ValueKey('new-mission'),
        onTap: enabled
            ? () {
                HapticFeedback.lightImpact();
                onPressed();
              }
            : null,
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: enabled ? c.primary : c.surfaceAlt,
            borderRadius: BorderRadius.circular(25),
            boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 6))],
          ),
          child: IconTheme.merge(
            data: IconThemeData(color: enabled ? c.onPrimary : c.textMuted),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                const SizedBox(width: 6),
                AppText('New mission', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: enabled ? c.onPrimary : c.textMuted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


