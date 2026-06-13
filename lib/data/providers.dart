import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/desktop_connection.dart';
import 'connection_manager.dart';
import 'demo_repository.dart';
import 'desktop_repository.dart';
import 'models.dart';

/// Demo mode: the whole app runs against [DemoRepository] fake data with all
/// actions guarded. Ephemeral — not persisted, so a fresh launch always lands
/// on the Welcome screen again.
class DemoModeNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}

final demoModeProvider = NotifierProvider<DemoModeNotifier, bool>(DemoModeNotifier.new);

/// Secure-storage-backed Specrails Desktop connection. Loaded once at startup; set on pairing,
/// cleared on unpair.
class DesktopNotifier extends Notifier<DesktopConnection?> {
  final _store = DesktopConnectionStore();

  @override
  DesktopConnection? build() => null;

  Future<void> loadFromStore() async {
    state = await _store.load();
  }

  Future<void> setConnection(DesktopConnection conn) async {
    await _store.save(conn);
    state = conn;
  }

  Future<void> unpair() async {
    await _store.clear();
    state = null;
  }
}

final desktopProvider = NotifierProvider<DesktopNotifier, DesktopConnection?>(DesktopNotifier.new);

final repoProvider = Provider<DesktopRepository?>((ref) {
  if (ref.watch(demoModeProvider)) return DemoRepository();
  final conn = ref.watch(desktopProvider);
  return conn == null ? null : DesktopRepository(conn);
});

/// One ConnectionManager per connection; disposed when the connection changes.
final connectionManagerProvider = Provider<ConnectionManager?>((ref) {
  final conn = ref.watch(desktopProvider);
  if (conn == null) return null;
  final mgr = ConnectionManager(conn);
  mgr.connect();
  ref.onDispose(mgr.dispose);
  return mgr;
});

/// The live link state as a provider so screens can `ref.listen` for the
/// reconnect edge and re-fetch data that errored while the link was down (after
/// an app/desktop restart the WS may briefly fail before the gateway is up;
/// without this, a once-errored `projectsProvider` would never re-fetch).
final linkStateProvider = StreamProvider<LinkState>((ref) {
  final mgr = ref.watch(connectionManagerProvider);
  if (mgr == null) return const Stream<LinkState>.empty();
  return mgr.linkState;
});

/// The project the user is currently viewing.
class ActiveProjectNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? id) => state = id;
}

final activeProjectProvider = NotifierProvider<ActiveProjectNotifier, String?>(ActiveProjectNotifier.new);

/// The selected tab in ProjectShell (0=Specs, 1=Rails, 2=Analytics). Lets the
/// Specs board jump to Rails ("Go to Rail").
class ProjectTabNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void set(int i) => state = i;
}

final projectTabProvider = NotifierProvider<ProjectTabNotifier, int>(ProjectTabNotifier.new);

// ─── Data providers (REST snapshot; WS invalidation handled in widgets) ──────

final projectsProvider = FutureProvider<List<Project>>((ref) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return const [];
  return repo.listProjects();
});

final ticketsProvider = FutureProvider.family<List<Ticket>, String>((ref, pid) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return const [];
  return repo.tickets(pid);
});

final queueProvider = FutureProvider.family<QueueSnapshot, String>((ref, pid) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return QueueSnapshot(jobs: const [], paused: false, activeJobId: null);
  return repo.queue(pid);
});

final jobsProvider = FutureProvider.family<List<Job>, String>((ref, pid) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return const [];
  return repo.jobs(pid);
});

final spendingProvider = FutureProvider.family<SpendingSummary, ({String pid, String? provider})>((ref, key) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return SpendingSummary.empty();
  return repo.spending(key.pid, provider: key.provider);
});

/// The installed providers for a project (for the Analytics engine filter +
/// the Add-Spec engine picker). Empty when unknown.
final projectProvidersProvider = FutureProvider.family<List<String>, String>((ref, pid) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return const [];
  try {
    return (await repo.defaultSpecModel(pid)).providers;
  } catch (_) {
    return const [];
  }
});

final railsProvider = FutureProvider.family<List<Map<String, dynamic>>, String>((ref, pid) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return const [];
  return repo.rails(pid);
});
