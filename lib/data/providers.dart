import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/desktop_connection.dart';
import '../core/platform.dart';
import 'cloud/cloud_providers.dart';
import 'connection_manager.dart';
import 'demo_repository.dart';
import 'desktop_repository.dart';
import 'mission_drafts.dart';
import 'mission_providers.dart' show mcpClientProvider;
import 'models.dart';
import 'rpc_channel.dart';
import 'signaling_reconnect.dart';
import 'reconnect_controller.dart';
import 'webrtc_transport.dart';

/// Demo mode: the whole app runs against [DemoRepository] fake data with all
/// actions guarded. Ephemeral — not persisted, so a fresh launch always lands
/// on the Welcome screen again.
class DemoModeNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}

final demoModeProvider = NotifierProvider<DemoModeNotifier, bool>(
  DemoModeNotifier.new,
);

/// Secure-storage-backed Specrails Desktop identity. Loaded once at startup; set
/// on pairing, cleared on unpair.
class DesktopNotifier extends Notifier<DesktopConnection?> {
  final _store = DesktopConnectionStore();

  @override
  DesktopConnection? build() => null;

  Future<void> loadFromStore() async {
    state = await _store.load();
    if (state == null) await ref.read(desktopSessionProvider).rpc.clearCache();
    // One may have been unpaired from another page of the app.
    ref.read(draftsProvider).keepOnly({cloudMissions, for (final one in await _store.loadAll()) one.hubInstanceId});
  }

  /// Complete a pairing: adopt the live WebRTC transport into the app session,
  /// persist the identity, and flip the app to paired.
  Future<void> pair(DesktopConnection conn, PeerTransport transport) async {
    ref.read(reconnectControllerProvider)?.suspend();
    await _clearForIdentity(conn);
    ref.read(desktopSessionProvider).adopt(transport);
    await _store.save(conn);
    state = conn;
    // It was just connected to be used: it comes before the cloud's copy.
    ref.read(sourceChoiceProvider.notifier).choose(null);
  }

  Future<void> setConnection(DesktopConnection conn) async {
    await _clearForIdentity(conn);
    await _store.save(conn);
    state = conn;
  }

  /// Forgets the active Desktop. Another paired Desktop, if any, becomes active.
  Future<void> unpair() async {
    ref.read(reconnectControllerProvider)?.suspend();
    ref.read(desktopSessionProvider).reset();
    await ref.read(desktopSessionProvider).rpc.clearCache();
    final current = state;
    if (current != null) await _store.remove(current.hubInstanceId);
    await _store.clear();
    state = null;
    if (current != null) ref.read(draftsProvider).forget(current.hubInstanceId);
    final others = await _store.loadAll();
    if (others.isNotEmpty) await switchTo(others.first);
  }

  /// Makes another paired Desktop the active one: the live link restarts and
  /// reconnects to it (no new QR: its stored device token re-authorizes).
  Future<void> switchTo(DesktopConnection conn) async {
    if (state?.hubInstanceId == conn.hubInstanceId) return;
    await setConnection(conn);
    await tryReconnect();
  }

  /// Forgets a Desktop that is not the active one.
  Future<void> forget(DesktopConnection conn) async {
    if (state?.hubInstanceId == conn.hubInstanceId) return unpair();
    await _store.remove(conn.hubInstanceId);
    ref.read(draftsProvider).forget(conn.hubInstanceId);
    // The active one is still the same, so the list that follows it has to be
    // told: through the container, as a provider may not do it to its own.
    ref.container.invalidate(pairedDesktopsProvider);
  }

  Future<void> _clearForIdentity(DesktopConnection conn) async {
    if (state?.hubInstanceId != conn.hubInstanceId ||
        state?.deviceId != conn.deviceId ||
        state?.token != conn.token) {
      // Before there is a link to the other one: what waits for this one is not for it.
      ref.read(draftsProvider).end();
      ref.read(reconnectControllerProvider)?.suspend();
      ref.read(desktopSessionProvider).reset();
      await ref.read(desktopSessionProvider).rpc.clearCache();
    }
  }

  /// Silently re-establish the live link via the signaling mailbox (after a
  /// reload / app resume), re-using the stored device token. No-op if not paired
  /// or already online; on failure the app stays on cached data + offline.
  Future<void> tryReconnect() async {
    await ref.read(reconnectControllerProvider)?.retryNow(verify: true);
  }
}

final desktopProvider = NotifierProvider<DesktopNotifier, DesktopConnection?>(
  DesktopNotifier.new,
);

/// Every Desktop this phone is paired with (the active one first).
final pairedDesktopsProvider = FutureProvider<List<DesktopConnection>>((ref) async {
  ref.watch(desktopProvider);
  final all = await DesktopConnectionStore().loadAll();
  final active = ref.read(desktopProvider);
  return [
    ...all.where((c) => c.hubInstanceId == active?.hubInstanceId),
    ...all.where((c) => c.hubInstanceId != active?.hubInstanceId),
  ];
});

/// Whether this app can be paired and unpaired here. On a web page beside a Desktop it comes with that one, for good.
final pairingOfferedProvider = Provider<bool>((ref) => true);

/// Rebuilt when pairing identity changes; disposal cancels the old handshake.
final reconnectControllerProvider = Provider.autoDispose<ReconnectController?>((
  ref,
) {
  final conn = ref.watch(desktopProvider);
  if (conn == null || conn.deviceId.isEmpty) return null;
  SignalingReconnect? pending;
  final controller = ReconnectController(
    session: ref.watch(desktopSessionProvider),
    connect: () async {
      final attempt = SignalingReconnect(
        room: conn.deviceId,
        deviceName: deviceLabel(),
        platform: platformName(),
        token: conn.token,
        requireProof: conn.verifies || verifiedDesktops.contains(conn.hubInstanceId),
        onVerifies: () {
          // Remembered without touching the active connection: changing it
          // would restart this very reconnect.
          if (verifiedDesktops.add(conn.hubInstanceId) && !conn.verifies) {
            DesktopConnectionStore().remember(conn.copyWith(verifies: true)).ignore();
          }
        },
      );
      pending = attempt;
      try {
        return await attempt.attempt();
      } finally {
        attempt.close();
        if (identical(pending, attempt)) pending = null;
      }
    },
    cancel: () {
      pending?.close();
      pending = null;
    },
  );
  ref.onDispose(controller.dispose);
  return controller;
});

/// The live link to the paired Desktop. A single [ConnectionManager] that survives the
/// pairing→home transition (the handshake hands it a transport via adopt()).
/// Disposed only when the app shuts down.
/// Read-through RPC cache (browser storage on web). Overridden in `main()` once
/// the platform store is ready; null in tests / before init.
final rpcCacheProvider = Provider<RpcReadCache?>((ref) => null);

final desktopSessionProvider = Provider<ConnectionManager>((ref) {
  final mgr = ConnectionManager(cache: ref.watch(rpcCacheProvider));
  // A computer that puts this phone out takes along what was written to it.
  final link = mgr.linkState.where((state) => state == LinkState.revoked).listen((_) => ref.read(draftsProvider).forget(ref.read(desktopProvider)?.hubInstanceId ?? ''));
  ref.onDispose(link.cancel);
  ref.onDispose(mgr.dispose);
  return mgr;
});

final repoProvider = Provider<DesktopRepository?>((ref) {
  if (ref.watch(demoModeProvider)) return DemoRepository();
  final session = watchSession(ref);
  if (session == null) return null;
  return DesktopRepository(session.rpc, mcp: ref.watch(mcpClientProvider));
});

/// The live manager of the source in use (the paired Desktop or the cloud), or
/// null when there is none (screens skip live wiring and the LinkPill hides).
final connectionManagerProvider = Provider<ConnectionManager?>(watchSession);

/// The live link state as a provider so screens can `ref.listen` for the
/// reconnect edge and re-fetch data that errored while the link was down (after
/// an app/desktop restart the WS may briefly fail before the gateway is up;
/// without this, a once-errored `projectsProvider` would never re-fetch).
final linkStateProvider = StreamProvider<LinkState>((ref) {
  final mgr = ref.watch(connectionManagerProvider);
  if (mgr == null) return const Stream<LinkState>.empty();
  return mgr.linkState;
});

/// How long the link may be down before the app says so: most drops are over
/// sooner, and a light that blinks for each one only worries.
const linkShownAfter = Duration(seconds: 4);

/// [states] as the person sees them: the link coming up (or the device being
/// revoked) shows at once, a drop only once it lasts [after]. [now]: the state
/// as the stream starts.
Stream<LinkState> steadyLink(Stream<LinkState> states, LinkState now, {Duration after = linkShownAfter}) {
  late StreamController<LinkState> out;
  StreamSubscription<LinkState>? sub;
  Timer? wait;
  var shown = now, latest = now;
  void show(LinkState s) {
    wait?.cancel();
    wait = null;
    if (s == shown || out.isClosed) return;
    shown = s;
    out.add(s);
  }

  out = StreamController<LinkState>(
    onListen: () {
      out.add(now);
      sub = states.listen((s) {
        latest = s;
        if (s == LinkState.online || s == LinkState.revoked || shown != LinkState.online) return show(s);
        wait ??= Timer(after, () => show(latest));
      });
    },
    onCancel: () {
      wait?.cancel();
      sub?.cancel();
    },
  );
  return out.stream;
}

/// The link as shown on screen (lights, notices). What must react to every
/// reconnection listens to [linkStateProvider].
final steadyLinkProvider = StreamProvider<LinkState>((ref) {
  final mgr = ref.watch(connectionManagerProvider);
  if (mgr == null) return const Stream<LinkState>.empty();
  return steadyLink(mgr.linkState, mgr.currentLink);
});

/// The link is up, and nobody answers on it.
final silentLinkProvider = StreamProvider<bool>((ref) => ref.watch(connectionManagerProvider)?.silences ?? const Stream<bool>.empty());

/// Nobody answers, and what is on the screen is what was last received.
final outOfReachProvider = Provider<bool>((ref) {
  final mgr = ref.watch(connectionManagerProvider);
  return mgr != null && (ref.watch(steadyLinkProvider).asData?.value ?? mgr.currentLink) != LinkState.online;
});

/// The project the user is currently viewing.
class ActiveProjectNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? id) => state = id;
}

final activeProjectProvider = NotifierProvider<ActiveProjectNotifier, String?>(
  ActiveProjectNotifier.new,
);

/// The selected tab in ProjectShell (0=Specs, 1=Rails, 2=Analytics, 3=Missions).
class ProjectTabNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void set(int i) => state = i;
}

final projectTabProvider = NotifierProvider<ProjectTabNotifier, int>(
  ProjectTabNotifier.new,
);

// ─── Data providers (REST snapshot; WS invalidation handled in widgets) ──────

/// Desktop's frames that say its projects changed (a project added, removed, or the list itself).
const projectListFrames = {'hub.project_added', 'hub.project_removed', 'hub.projects'};

final projectsProvider = FutureProvider<List<Project>>((ref) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return const [];
  // The list follows Desktop: a project added or removed there shows here at
  // once, and the list is read again whenever the link comes back.
  final mgr = ref.watch(connectionManagerProvider);
  if (mgr != null) {
    final messages = mgr.messages.listen((m) {
      if (projectListFrames.contains(m['type'])) ref.invalidateSelf();
    });
    final link = mgr.linkState.listen((s) {
      if (s == LinkState.online) ref.invalidateSelf();
    });
    ref.onDispose(() {
      messages.cancel();
      link.cancel();
    });
  }
  return repo.listProjects();
});

/// What is read of a project stays when its screen goes, and whoever reads it
/// again as it changes (`ProjectLive`) goes with it. So it hears that by itself:
/// it is read again at once, or, with nobody looking, when it is next shown.
void rereadOn(Ref ref, String pid, bool Function(String type) changes) {
  final frames = ref.watch(connectionManagerProvider)?.messages.listen((m) {
    if (m['projectId'] == pid && changes('${m['type']}')) ref.invalidateSelf();
  });
  ref.onDispose(() => frames?.cancel());
}

final ticketsProvider = FutureProvider.family<List<Ticket>, String>((
  ref,
  pid,
) async {
  rereadOn(ref, pid, (type) => type.startsWith('ticket_'));
  final repo = ref.watch(repoProvider);
  if (repo == null) return const [];
  return repo.tickets(pid);
});

/// A spec's full text: the backlog list carries none, so a screen that shows
/// the body reads it here (re-read when the backlog is).
final specBodyProvider = FutureProvider.autoDispose.family<String, ({String pid, int id})>((ref, key) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return '';
  ref.watch(ticketsProvider(key.pid));
  return repo.specBody(key.pid, key.id);
});

final spendingProvider =
    FutureProvider.family<SpendingSummary, ({String pid, String? provider, String period})>((
      ref,
      key,
    ) async {
      final repo = ref.watch(repoProvider);
      if (repo == null) return SpendingSummary.empty();
      return repo.spending(key.pid, provider: key.provider, period: key.period);
    });

/// The installed providers for a project (for the Analytics engine filter +
/// the Add-Spec engine picker). Empty when unknown.
final projectProvidersProvider = FutureProvider.family<List<String>, String>((
  ref,
  pid,
) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return const [];
  try {
    return await repo.projectProviders(pid);
  } catch (_) {
    return const [];
  }
});

/// A new mission asked for from outside a project's missions list (the
/// board's "+"): the project it is for. The missions list of that project
/// opens its New mission sheet and clears it.
class NewMissionRequestNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void request(String projectId) => state = projectId;
  void clear() => state = null;
}

/// The same, to be written as a fresh chat: through the cloud a mission begins with its first message.
final composeRequestProvider = NotifierProvider<NewMissionRequestNotifier, String?>(NewMissionRequestNotifier.new);

final newMissionRequestProvider = NotifierProvider<NewMissionRequestNotifier, String?>(NewMissionRequestNotifier.new);
