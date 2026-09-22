import 'dart:async';
import 'connection_manager.dart';
import 'webrtc_transport.dart';

class ReconnectDenied implements Exception {}

/// One foreground reconnect loop per paired identity. Never replays mutations.
class ReconnectController {
  final ConnectionManager session;
  final Future<PeerTransport?> Function() connect;
  final void Function() cancel;
  final List<Duration> delays;
  final Duration healthInterval;
  final Future<bool> Function()? checkHealth;
  StreamSubscription<LinkState>? _subscription;
  Timer? _retry, _health;
  bool _active = true, _disposed = false, _busy = false;
  int _epoch = 0, _failures = 0;

  ReconnectController({
    required this.session,
    required this.connect,
    required this.cancel,
    this.delays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ],
    this.healthInterval = const Duration(seconds: 15),
    this.checkHealth,
  }) {
    _subscription = session.linkState.listen((state) {
      if (state == LinkState.revoked) {
        suspend();
        return;
      }
      if (state == LinkState.online) {
        _failures = 0;
        _retry?.cancel();
      }
      if (state == LinkState.offline) _schedule();
    });
    _startHealth();
    if (!session.isOnline) _schedule(immediate: true);
  }

  void _startHealth() {
    _health?.cancel();
    _health = Timer.periodic(healthInterval, (_) {
      if (session.isOnline) retryNow(verify: true);
    });
  }

  void _schedule({bool immediate = false}) {
    if (!_active ||
        _disposed ||
        _busy ||
        session.isOnline ||
        session.currentLink == LinkState.revoked ||
        (_retry?.isActive ?? false)) {
      return;
    }
    final delay = immediate
        ? Duration.zero
        : delays[(_failures - 1).clamp(0, delays.length - 1)];
    _retry = Timer(delay, () {
      _retry = null;
      retryNow();
    });
  }

  Future<void> retryNow({bool verify = false}) async {
    if (!_active ||
        _disposed ||
        _busy ||
        session.currentLink == LinkState.revoked) {
      return;
    }
    _retry?.cancel();
    _retry = null;
    if (session.isOnline && (!verify || session.rpc.hasPendingMutations)) {
      return;
    }
    final epoch = _epoch;
    _busy = true;
    try {
      if (session.isOnline) {
        final healthy = await (checkHealth?.call() ?? _probe());
        if (_disposed || !_active || epoch != _epoch) return;
        if (healthy || session.rpc.hasPendingMutations) return;
        // A rail startup can delay an RPC without breaking WebRTC. Confirm
        // silence before disposing the channel and failing in-flight launches.
        final confirmedHealthy = await (checkHealth?.call() ?? _probe());
        if (_disposed || !_active || epoch != _epoch) return;
        if (confirmedHealthy || session.rpc.hasPendingMutations) return;
        session.reset();
      }
      session.markReconnecting();
      final transport = await connect();
      if (_disposed ||
          !_active ||
          epoch != _epoch ||
          session.currentLink == LinkState.revoked) {
        await transport?.dispose();
        return;
      }
      if (transport != null) {
        session.adopt(transport);
        _failures = 0;
      } else {
        session.markOffline();
        _failures++;
      }
    } on ReconnectDenied {
      if (!_disposed && epoch == _epoch) session.markRevoked();
    } catch (_) {
      if (!_disposed && epoch == _epoch) {
        session.markOffline();
        _failures++;
      }
    } finally {
      if (epoch == _epoch) {
        _busy = false;
        _schedule();
      }
    }
  }

  Future<bool> _probe() async {
    // request bypasses the offline read cache: cached data isn't proof of life.
    final result = await session.rpc.request(
      'GET',
      '/v1/capabilities',
      timeout: const Duration(seconds: 5),
    );
    if (result.status == 401) throw ReconnectDenied();
    return result.status != 0 && result.status != 408 && result.status != 502;
  }

  void suspend() {
    _active = false;
    _epoch++;
    _busy = false;
    _retry?.cancel();
    _retry = null;
    _health?.cancel();
    cancel();
    if (session.currentLink == LinkState.reconnecting) session.markOffline();
  }

  void resume() {
    if (_disposed || session.currentLink == LinkState.revoked) return;
    _active = true;
    _startHealth();
    retryNow(verify: true);
  }

  void dispose() {
    suspend();
    _disposed = true;
    _subscription?.cancel();
  }
}
