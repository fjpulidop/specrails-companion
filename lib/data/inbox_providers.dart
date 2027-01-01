import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/localization.dart';
import '../core/notifications.dart';
import '../core/translations.dart';
import 'connection_manager.dart';
import 'desktop_repository.dart';
import 'cloud/cloud_providers.dart';
import 'cloud/cloud_waiting.dart';
import 'inbox_models.dart';
import 'providers.dart';

/// The inbox as the screen sees it: the last snapshot Desktop sent, whether a
/// refresh is running and whether the last refresh failed (the snapshot then
/// stays on screen as "offline", never as a blank list).
class InboxState {
  final InboxSnapshot snapshot;
  final bool loading;
  final bool failed;
  final bool loadedOnce;
  const InboxState({required this.snapshot, this.loading = false, this.failed = false, this.loadedOnce = false});

  InboxState copyWith({InboxSnapshot? snapshot, bool? loading, bool? failed, bool? loadedOnce}) => InboxState(
        snapshot: snapshot ?? this.snapshot,
        loading: loading ?? this.loading,
        failed: failed ?? this.failed,
        loadedOnce: loadedOnce ?? this.loadedOnce,
      );
}

const _nudgeDebounce = Duration(milliseconds: 400);
const _pollEvery = Duration(seconds: 60);

/// The cloud never says `inbox.changed`: it says what changed, and any of these may put something in the inbox or take it out.
const _cloudNews = {...projectListFrames, 'spec_record_updated', 'spec_chain_updated', 'mission.updated', 'cloud.order'};

/// Loads Desktop's inbox (`specrails_inbox(list)`) and keeps it fresh: on first read, when the link comes
/// (back) online, on every `inbox.changed` nudge (debounced; through the cloud,
/// on what it says that changed) and every minute as a safety net. It also tells the system about rows that appeared since the
/// previous read, so a tap on that notification lands on the row.
class InboxController extends Notifier<InboxState> {
  Timer? _debounce;
  Timer? _poll;
  Set<String>? _seen;
  int _epoch = 0;

  @override
  InboxState build() {
    final mgr = ref.watch(connectionManagerProvider);
    final repo = ref.watch(repoProvider);
    _debounce?.cancel();
    _poll?.cancel();
    _seen = null;
    final epoch = ++_epoch;
    StreamSubscription<Map<String, dynamic>>? messages;
    StreamSubscription<LinkState>? link;
    if (mgr != null) {
      messages = mgr.messages.listen((m) {
        // What is scheduled is of the whole computer, and some of it may wait for the person.
        if (const {'inbox.changed', 'desktop.schedule'}.contains(m['type']) || _cloudNews.contains(m['type']) && ref.read(sourceProvider) == DataSource.cloud) _nudge();
      });
      link = mgr.linkState.listen((s) {
        if (s == LinkState.online) refresh();
      });
      // The inbox spans projects: keep the nudge subscribed for every one of them.
      ref.listen(projectsProvider, (_, next) {
        next.whenData((projects) => mgr.subscribeInbox({for (final p in projects) p.id}));
      }, fireImmediately: true);
    }
    _poll = Timer.periodic(_pollEvery, (_) => refresh());
    ref.onDispose(() {
      _debounce?.cancel();
      _poll?.cancel();
      messages?.cancel();
      link?.cancel();
    });
    if (repo != null) Future.microtask(() => epoch == _epoch ? refresh() : null);
    return InboxState(snapshot: InboxSnapshot.empty);
  }

  void _nudge() {
    _debounce?.cancel();
    _debounce = Timer(_nudgeDebounce, refresh);
  }

  Future<void> refresh() async {
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    final epoch = _epoch;
    state = state.copyWith(loading: true);
    final waiting = ref.read(cloudWaitingProvider.notifier).refresh();
    try {
      final snapshot = await repo.inbox();
      if (epoch != _epoch) return;
      _announce(snapshot);
      state = InboxState(snapshot: snapshot, loadedOnce: true);
    } catch (_) {
      if (epoch != _epoch) return;
      state = state.copyWith(loading: false, failed: true);
    }
    await waiting;
    if (epoch == _epoch) ref.read(inboxSnoozeProvider.notifier).match(state.snapshot.withFound(ref.read(cloudFoundProvider)).items);
  }

  /// First read seeds the "already seen" set silently; later reads notify about new rows.
  void _announce(InboxSnapshot snapshot) {
    // An engine is asked for once, whichever projects wait for it.
    String idOf(InboxItem item) => item.engine == null ? item.id : 'engine:${item.engine!.of}';
    final byId = {for (final item in snapshot.items) idOf(item): item};
    final seen = _seen;
    _seen = byId.keys.toSet();
    // A notification stays in the phone's own list, out of the app's reach: nothing of the cloud goes there.
    if (seen == null || ref.read(demoModeProvider) || ref.read(sourceProvider) == DataSource.cloud) return;
    final fresh = byId.values.where((i) => !seen.contains(idOf(i)) && !snoozeKeys(i).any(ref.read(inboxSnoozeProvider).containsKey)).toList();
    final announce = ref.read(inboxAnnouncerProvider);
    // An Intent waits each time its agent is done with it, also with its card in front: while the app is open, the count says so.
    final isInFront = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    for (final item in fresh.take(3)) {
      if (!isInFront || item.kind != InboxKind.intent) announce(item);
    }
  }
}

/// How a row that appeared since the last read is announced (a local
/// notification whose tap reveals it). A provider so tests can observe it.
final inboxAnnouncerProvider = Provider<void Function(InboxItem item)>(
  (ref) => (item) => NotificationService.instance.inboxItem(itemId: item.id, title: item.projectName, body: inboxAnnouncementBody(item, ref.read(languageProvider))),
);

/// What a new row's notification says: its title, and first what happened to it where the title
/// alone would not tell why it needs the person: a connection that was lost, a Spec that nobody
/// builds any more, a plan that ended, a yes that did not go ahead. For an Intent, what it asks
/// or that it is ready; for what could not start, why.
String inboxAnnouncementBody(InboxItem item, String language) {
  String says(String words) => translations[language]?[words] ?? words;
  final title = item.title.isEmpty ? says('Untitled mission') : item.title;
  final happened = switch (item.kind) {
    InboxKind.mission => 'Connection lost',
    InboxKind.abandoned => 'Nobody is building it any more',
    InboxKind.finished => 'Plan finished',
    InboxKind.intent when item.lapsed != null => 'Your yes did not go ahead',
    _ => null,
  };
  if (item.engine case final engine?) return engine.needsOf(title, says);
  if (happened != null) return '${says(happened)} · $title';
  if (item.kind == InboxKind.intent) return [title, ?(item.detail ?? item.why)].join(' · ');
  if (item.kind == InboxKind.start) return [title, ?item.why].join(' · ');
  return title;
}

final inboxProvider = NotifierProvider<InboxController, InboxState>(InboxController.new);

/// Snooze and Done, shared with Desktop and MCP through `specrails_inbox`
/// snooze / done (Desktop then leaves the row out of the inbox on every surface).
///
/// The local map (`id|version` -> epoch ms) hides the row at once and keeps it
/// hidden while the request is on the wire or offline. A changed version
/// brings the row back either way (Desktop refuses a Done on a newer state).
class InboxSnoozeController extends Notifier<Map<String, int>> {
  /// A Done row stays hidden locally for this long; Desktop owns it after that.
  static const doneHoldMs = 30 * 24 * 60 * 60 * 1000;
  static const prefsKey = 'inbox:snoozed';
  Timer? _expiry;

  @override
  Map<String, int> build() {
    ref.onDispose(() => _expiry?.cancel());
    _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(prefsKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      final loaded = <String, int>{
        for (final e in decoded.entries)
          if (e.value is int && (e.value as int) > now) '${e.key}': e.value as int,
      };
      // Merge: a snooze made before the load finished must survive it.
      state = {...loaded, ...state};
      _schedule();
    } catch (_) {/* storage is best-effort */}
  }

  Future<void> _save() async {
    try {
      (await SharedPreferences.getInstance()).setString(prefsKey, jsonEncode(state)).ignore();
    } catch (_) {/* storage is best-effort */}
  }

  void _schedule() {
    _expiry?.cancel();
    if (state.isEmpty) return;
    final next = state.values.reduce((a, b) => a < b ? a : b);
    final wait = Duration(milliseconds: (next - DateTime.now().millisecondsSinceEpoch).clamp(1000, 86400000));
    _expiry = Timer(wait, () {
      final now = DateTime.now().millisecondsSinceEpoch;
      state = {for (final e in state.entries) if (e.value > now) e.key: e.value};
      _save();
      _schedule();
    });
  }

  /// Hides [item] until [until] here and on Desktop. Resolves to whether
  /// Desktop recorded it (false keeps the snooze on this device only).
  Future<bool> snooze(InboxItem item, DateTime until) {
    _hide(item, until.millisecondsSinceEpoch);
    return _remote((repo) => repo.dismissInboxItem(item, until: until));
  }

  /// Marks [item] done here and on Desktop: it stays hidden until its state changes.
  Future<bool> done(InboxItem item) {
    _hide(item, DateTime.now().millisecondsSinceEpoch + doneHoldMs);
    return _remote((repo) => repo.dismissInboxItem(item));
  }

  /// Undo of [snooze] / [done]: the row comes back here and on Desktop.
  Future<bool> unsnooze(InboxItem item) {
    // By any version: it may have been found by another one since.
    if (state.keys.any((key) => key.startsWith('${item.id}|'))) {
      state = {...state}..removeWhere((key, _) => key.startsWith('${item.id}|'));
      _save();
      _schedule();
    }
    return _remote((repo) => repo.restoreInboxItem(item.id));
  }

  void _hide(InboxItem item, int untilMs) => _put({for (final key in snoozeKeys(item)) key: untilMs});

  void _put(Map<String, int> more) {
    state = {...state, ...more};
    _save();
    _schedule();
  }

  /// What is hidden by one of the versions of its state is so by the others too:
  /// next time it may be found by any of them alone.
  void match(Iterable<InboxItem> items) {
    final now = DateTime.now().millisecondsSinceEpoch, more = <String, int>{};
    for (final item in items) {
      final keys = snoozeKeys(item), until = keys.map((key) => state[key] ?? 0).reduce(max);
      if (until > now) more.addAll({for (final key in keys) if (state[key] != until) key: until});
    }
    if (more.isNotEmpty) _put(more);
  }

  Future<bool> _remote(Future<bool> Function(DesktopRepository repo) call) async {
    final repo = ref.read(repoProvider);
    if (repo == null) return false;
    try {
      final ok = await call(repo);
      if (ok) ref.read(inboxProvider.notifier).refresh().ignore();
      return ok;
    } catch (_) {
      return false;
    }
  }
}

final inboxSnoozeProvider = NotifierProvider<InboxSnoozeController, Map<String, int>>(InboxSnoozeController.new);

/// The inbox as it is shown: what Desktop lists and, through the cloud, what the app found waiting beside it.
final wholeInboxProvider = Provider<InboxState>((ref) {
  final listed = ref.watch(inboxProvider);
  if (ref.watch(sourceProvider) != DataSource.cloud) return listed;
  final waiting = ref.watch(cloudWaitingProvider), snapshot = listed.snapshot.withFound(ref.watch(cloudFoundProvider));
  return listed.copyWith(snapshot: snapshot, failed: listed.failed || waiting.failed, loadedOnce: listed.loadedOnce && (waiting.loadedOnce || snapshot.items.isNotEmpty));
});

/// What currently needs the person: every row that is not snoozed.
final visibleInboxProvider = Provider<List<InboxItem>>((ref) {
  final all = ref.watch(wholeInboxProvider).snapshot.items;
  final snoozed = ref.watch(inboxSnoozeProvider);
  final looks = ref.watch(sourceProvider) == DataSource.cloud && ref.watch(cloudWaitingProvider.select((waiting) => !waiting.loadedOnce && !waiting.failed));
  final now = DateTime.now().millisecondsSinceEpoch;
  bool isAway(InboxItem item) {
    if (snoozeKeys(item).any((key) => (snoozed[key] ?? 0) > now)) return true;
    // Put away by a version that only the app gives it, and the app is about to look at it: it does not come and go meanwhile.
    return looks && item.kind == InboxKind.delivery && item.elsewhere && snoozed.entries.any((one) => one.value > now && one.key.startsWith('${item.id}|'));
  }

  return [for (final item in all) if (!isAway(item)) item];
});

/// Badge number on the Inbox destination.
final inboxCountProvider = Provider<int>((ref) => ref.watch(visibleInboxProvider).length);

/// The row a notification tap asked to reveal (set by the notification
/// callback, consumed by the Inbox screen).
class InboxFocusNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void focus(String? itemId) => state = itemId;
}

final inboxFocusProvider = NotifierProvider<InboxFocusNotifier, String?>(InboxFocusNotifier.new);

/// Which Home destination is showing: 0 Projects, 1 Inbox.
class HomeTabNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void set(int i) => state = i;
}

final homeTabProvider = NotifierProvider<HomeTabNotifier, int>(HomeTabNotifier.new);
