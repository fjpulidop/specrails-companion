import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/hub_connection.dart';
import 'connection_manager.dart';
import 'demo_repository.dart';
import 'hub_repository.dart';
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

/// Secure-storage-backed hub connection. Loaded once at startup; set on pairing,
/// cleared on unpair.
class HubNotifier extends Notifier<HubConnection?> {
  final _store = HubConnectionStore();

  @override
  HubConnection? build() => null;

  Future<void> loadFromStore() async {
    state = await _store.load();
  }

  Future<void> setConnection(HubConnection conn) async {
    await _store.save(conn);
    state = conn;
  }

  Future<void> unpair() async {
    await _store.clear();
    state = null;
  }
}

final hubProvider = NotifierProvider<HubNotifier, HubConnection?>(HubNotifier.new);

final repoProvider = Provider<HubRepository?>((ref) {
  if (ref.watch(demoModeProvider)) return DemoRepository();
  final conn = ref.watch(hubProvider);
  return conn == null ? null : HubRepository(conn);
});

/// One ConnectionManager per connection; disposed when the connection changes.
final connectionManagerProvider = Provider<ConnectionManager?>((ref) {
  final conn = ref.watch(hubProvider);
  if (conn == null) return null;
  final mgr = ConnectionManager(conn);
  mgr.connect();
  ref.onDispose(mgr.dispose);
  return mgr;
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
