import 'dart:async';
import 'connection_manager.dart';
import 'webrtc_transport.dart';

class ReconnectDenied implements Exception {}

/// Keeps one paired Desktop connected while the app is on screen. Never
/// replays mutations.
///
/// A link in trouble is not dropped: a new one is set up beside it and takes
/// its place when it is ready, so a hiccup costs the person nothing. Only a
/// link that ended, or that stays silent while no new one can be made, puts
/// the app offline.
class ReconnectController {
  final ConnectionManager session;
  final Future<PeerTransport?> Function() connect;
  final void Function() cancel;

  /// Wait before the first try after a link ends, and between failed tries.
  final Duration firstDelay;
  final List<Duration> delays;
  final Duration healthInterval;

  /// How long an interrupted link has to come back by itself. It is said
  /// after [saidAfter]: most of them are back sooner.
  final Duration grace;

  /// How long Desktop may take to answer a health check; [wakeTimeout] when
  /// the app just came back on screen, where a dead link is likely and the
  /// person is looking.
  final Duration probeTimeout, wakeTimeout;
  final Future<bool> Function()? checkHealth;

  /// While an agent is at work on the screen, or something waits for its
  /// answer, silence is looked at every second: after [askAfter] Desktop is
  /// asked for a sign of life, after [saidAfter] without one the screen says
  /// so, and after [lostAfter] another link is made.
  static const askAfter = 2, saidAfter = 4, lostAfter = 7;

  /// How many tries in a row are said. A computer that is off is looked for
  /// all day, and nothing on the screen turns all day for it.
  static const saidTries = 4;
  StreamSubscription<LinkState>? _subscription;
  StreamSubscription<bool>? _interruptions, _work;
  Timer? _retry, _health, _grace, _look;
  bool _active = true, _disposed = false, _busy = false;
  int _epoch = 0, _failures = 0, _quiet = 0;
  DateTime? _heard;

  ReconnectController({
    required this.session,
    required this.connect,
    required this.cancel,
    this.firstDelay = const Duration(milliseconds: 100),
    this.delays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ],
    this.healthInterval = const Duration(seconds: 15),
    this.grace = const Duration(seconds: 6),
    this.probeTimeout = const Duration(seconds: 5),
    this.wakeTimeout = const Duration(milliseconds: 2500),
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
        _followWork();
      }
      if (state == LinkState.offline) {
        _grace?.cancel();
        _schedule();
      }
    });
    _interruptions = session.interruptions.listen(_followInterruption);
    _work = session.work.listen((_) => _followWork());
    _startHealth();
    _followWork();
    if (!session.isOnline) _schedule(immediate: true);
  }

  /// The path to Desktop does not answer, or does again: then what was on its
  /// way comes too. Nobody has to be asked on one that does not.
  void _followInterruption(bool isInterrupted) {
    _grace?.cancel();
    if (!isInterrupted) return session.markHeard();
    if (!_active) return;
    final began = DateTime.now();
    const said = Duration(seconds: saidAfter);
    _grace = Timer(said, () {
      if (!_heardSince(began)) session.markSilent();
      _grace = Timer(grace - said, () => retryNow(verify: true, isSilent: session.isSilent));
    });
  }

  void _followWork() {
    _look?.cancel();
    _look = null;
    if (!_active || _disposed || !session.followsWork) return;
    _quiet = 0;
    _heard = session.lastHeard;
    // Its answer tells that it knows how to.
    session.ask();
    _look = Timer.periodic(const Duration(seconds: 1), (_) => _listen());
  }

  void _listen() {
    if (!session.isOnline) return;
    if (session.lastHeard != _heard) {
      _heard = session.lastHeard;
      _quiet = 0;
      return session.markHeard();
    }
    _quiet++;
    if (_quiet == askAfter) session.ask();
    if (_quiet < saidAfter || !session.answers) return;
    session.markSilent();
    if (_quiet >= lostAfter) retryNow(verify: true, isSilent: true);
  }

  /// The phone lost its network: nothing is heard until Desktop says otherwise.
  void networkGone() {
    if (!_active || _disposed) return;
    session
      ..markSilent()
      ..ask();
  }

  void _startHealth() {
    _health?.cancel();
    _health = Timer.periodic(healthInterval, (_) {
      // An interrupted link has its own clock; one just heard from is alive,
      // however busy it is (a long answer holds the checks behind it back).
      if (session.isOnline && !session.interrupted && !_heardSince(DateTime.now().subtract(healthInterval))) retryNow(verify: true);
    });
  }

  bool _heardSince(DateTime when) => session.lastHeard?.isAfter(when) ?? false;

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
        : _failures == 0
        ? firstDelay
        : delays[(_failures - 1).clamp(0, delays.length - 1)];
    _retry = Timer(delay, () {
      _retry = null;
      _try(isSaid: _failures < saidTries);
    });
  }

  /// Connects when the link is down; with [verify], also checks one that looks
  /// up and replaces it if it does not answer. [waking]: the app just came
  /// back on screen. [isSilent]: it was asked already, and does not answer.
  Future<void> retryNow({bool verify = false, bool waking = false, bool isSilent = false}) =>
      _try(verify: verify, waking: waking, isSilent: isSilent, isSaid: true);

  Future<void> _try({bool verify = false, bool waking = false, bool isSilent = false, required bool isSaid}) async {
    if (!_active ||
        _disposed ||
        session.currentLink == LinkState.revoked) {
      return;
    }
    if (_busy) {
      // Whoever asks sees the one that is under way.
      if (isSaid) session.markReconnecting();
      return;
    }
    _retry?.cancel();
    _retry = null;
    // A write in flight waits for its answer: replacing the link would lose
    // it. Not on waking, when the link slept with the phone, nor when it is
    // silent: neither answers anybody.
    if (session.isOnline && (!verify || (!waking && !isSilent && session.rpc.hasPendingMutations))) {
      return;
    }
    final epoch = _epoch;
    bool stale() => _disposed || !_active || epoch != _epoch;
    _busy = true;
    final started = DateTime.now();
    try {
      final replacing = session.isOnline;
      if (!replacing) {
        if (isSaid) session.markReconnecting();
      } else if (!isSilent) {
        // One slow answer is not a dead link (a rail starting up holds one
        // back): ask twice, unless the person is waiting on a waking app.
        for (var ask = 0; ask < (waking ? 1 : 2); ask++) {
          if (await _healthy(waking ? wakeTimeout : probeTimeout)) return;
          if (stale() || (!waking && session.rpc.hasPendingMutations) || _heardSince(started)) return;
        }
        session.markSilent();
      }
      final transport = await connect();
      if (stale() || session.currentLink == LinkState.revoked) {
        await transport?.dispose();
        return;
      }
      // Also when the old link was heard again meanwhile: Desktop closed it as it greeted this one.
      if (transport != null) {
        session.adopt(transport);
        _failures = 0;
      } else {
        _gaveUp(started);
      }
    } on ReconnectDenied {
      if (!_disposed && epoch == _epoch) session.markRevoked();
    } catch (_) {
      if (!_disposed && epoch == _epoch) _gaveUp(started);
    } finally {
      if (epoch == _epoch) {
        _busy = false;
        _schedule();
      }
    }
  }

  /// No new link could be made. One that is still up goes only if it stayed
  /// silent all along: the mailbox being out of reach says nothing about it.
  void _gaveUp(DateTime started) {
    if (session.isOnline) {
      if (_heardSince(started)) return;
      session.reset();
    } else {
      session.markOffline();
    }
    _failures++;
  }

  Future<bool> _healthy(Duration timeout) => checkHealth?.call() ?? _probe(timeout);

  Future<bool> _probe(Duration timeout) async {
    // request bypasses the offline read cache: cached data isn't proof of life.
    final result = await session.rpc.request(
      'GET',
      '/v1/capabilities',
      timeout: timeout,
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
    _look?.cancel();
    _grace?.cancel();
    cancel();
    if (session.currentLink == LinkState.reconnecting) session.markOffline();
  }

  void resume() {
    if (_disposed || session.currentLink == LinkState.revoked) return;
    _active = true;
    // What failed before says nothing about now, and somebody is looking.
    _failures = 0;
    _startHealth();
    _followWork();
    retryNow(verify: true, waking: true);
  }

  void dispose() {
    suspend();
    _disposed = true;
    _subscription?.cancel();
    _interruptions?.cancel();
    _work?.cancel();
  }
}
