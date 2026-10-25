import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/notifications.dart';
import 'connection_manager.dart';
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

/// Loads `GET /v1/inbox` and keeps it fresh: on first read, when the link comes
/// (back) online, on every `inbox.changed` nudge (debounced) and every minute
/// as a safety net. It also tells the system about rows that appeared since the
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
        if (m['type'] == 'inbox.changed') _nudge();
      });
      var last = mgr.currentLink;
      link = mgr.linkState.listen((s) {
        if (s == LinkState.online && last != LinkState.online) refresh();
        last = s;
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
    try {
      final snapshot = await repo.inbox();
      if (epoch != _epoch) return;
      _announce(snapshot);
      state = InboxState(snapshot: snapshot, loadedOnce: true);
    } catch (_) {
      if (epoch != _epoch) return;
      state = state.copyWith(loading: false, failed: true);
    }
  }

  /// First read seeds the "already seen" set silently; later reads notify about new rows.
  void _announce(InboxSnapshot snapshot) {
    final ids = snapshot.items.map((i) => i.id).toSet();
    final seen = _seen;
    _seen = ids;
    if (seen == null || ref.read(demoModeProvider)) return;
    final fresh = snapshot.items.where((i) => !seen.contains(i.id) && !ref.read(inboxSnoozeProvider).containsKey(snoozeKey(i))).toList();
    final announce = ref.read(inboxAnnouncerProvider);
    for (final item in fresh.take(3)) {
      announce(item);
    }
  }
}

/// How a row that appeared since the last read is announced (a local
/// notification whose tap reveals it). A provider so tests can observe it.
final inboxAnnouncerProvider = Provider<void Function(InboxItem item)>(
  (ref) => (item) => NotificationService.instance.inboxItem(itemId: item.id, title: item.projectName, body: item.title),
);

final inboxProvider = NotifierProvider<InboxController, InboxState>(InboxController.new);

/// Per-device snooze (local only, never sent to Desktop): `id|version` -> epoch ms
/// until which the row stays hidden. A changed version brings the row back.
class InboxSnoozeController extends Notifier<Map<String, int>> {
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

  void snooze(InboxItem item, DateTime until) {
    state = {...state, snoozeKey(item): until.millisecondsSinceEpoch};
    _save();
    _schedule();
  }

  void unsnooze(InboxItem item) {
    if (!state.containsKey(snoozeKey(item))) return;
    state = {...state}..remove(snoozeKey(item));
    _save();
    _schedule();
  }
}

final inboxSnoozeProvider = NotifierProvider<InboxSnoozeController, Map<String, int>>(InboxSnoozeController.new);

/// What currently needs the person: every row that is not snoozed.
final visibleInboxProvider = Provider<List<InboxItem>>((ref) {
  final all = ref.watch(inboxProvider).snapshot.items;
  final snoozed = ref.watch(inboxSnoozeProvider);
  final now = DateTime.now().millisecondsSinceEpoch;
  return [for (final i in all) if ((snoozed[snoozeKey(i)] ?? 0) <= now) i];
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
