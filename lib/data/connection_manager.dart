import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/io.dart';
import '../core/desktop_connection.dart';
import '../core/pinned_http.dart';

enum LinkState { connecting, online, offline, revoked }

/// Owns the single /mws WebSocket: pinned TLS, device-token auth, subscribe on
/// (re)connect, exponential backoff. Exposes a broadcast stream of decoded
/// gateway messages and a link-state stream the UI surfaces as a status pill.
class ConnectionManager {
  final DesktopConnection conn;
  ConnectionManager(this.conn);

  static const _backoff = [1, 2, 4, 8, 16];

  IOWebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _retryTimer;
  int _attempt = 0;
  bool _disposed = false;
  // True while a connect cycle is live (between connect() and the first drop).
  // Makes _onDrop idempotent — `ready` failing and the stream erroring can both
  // fire for the same channel, and we must only schedule one retry.
  bool _active = false;

  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _link = StreamController<LinkState>.broadcast();
  LinkState _current = LinkState.connecting;

  Set<String> _projects = {};
  Set<String> _topics = {};
  Map<String, String>? _watch; // {projectId, jobId}

  Stream<Map<String, dynamic>> get messages => _messages.stream;
  Stream<LinkState> get linkState => _link.stream;

  /// The latest link state — broadcast streams don't replay to late
  /// subscribers, so the UI seeds its StreamBuilder with this.
  LinkState get currentLink => _current;

  void _setLink(LinkState s) {
    _current = s;
    _link.add(s);
  }

  void connect() {
    if (_disposed) return;
    _active = true;
    _setLink(LinkState.connecting);
    try {
      final client = PinnedHttp(fingerprint: conn.fingerprint).newClient();
      final channel = IOWebSocketChannel.connect(
        Uri.parse(conn.wsUrl),
        headers: {'Authorization': 'Bearer ${conn.token}'},
        customClient: client,
        pingInterval: const Duration(seconds: 20),
      );
      _channel = channel;
      // IOWebSocketChannel.connect() returns a channel SYNCHRONOUSLY, before the
      // TLS/HTTP upgrade + device-token auth at /mws complete. We must NOT
      // declare online here — doing so (the old behaviour) painted a false
      // "Live" on every attempt and, combined with the early `_attempt = 0`
      // reset, defeated the backoff so any failure flapped Live/Offline at ~1s
      // forever. Instead wait for the PROVEN-connected edge: `channel.ready`
      // completes (or, belt-and-suspenders, the first inbound frame arrives).
      channel.ready.then(
        (_) {
          if (_disposed || !identical(_channel, channel)) return;
          _markOnline();
        },
        onError: (Object _) {
          if (_disposed || !identical(_channel, channel)) return;
          _onDrop(channel.closeCode);
        },
      );
      _sub = channel.stream.listen(
        (data) {
          _markOnline(); // first frame = proven live (idempotent with `ready`)
          try {
            final m = jsonDecode(data as String) as Map<String, dynamic>;
            _messages.add(m);
          } catch (_) {/* ignore non-JSON */}
        },
        onDone: () => _onDrop(channel.closeCode),
        onError: (_) => _onDrop(channel.closeCode),
        cancelOnError: true,
      );
    } catch (_) {
      _onDrop(null);
    }
  }

  /// Flip to online only on a PROVEN-good connection. Resets the backoff (so it
  /// only ever resets after a real success — letting consecutive failures climb
  /// 1→2→4→8→16s) and (re)sends subscriptions on a live sink.
  void _markOnline() {
    if (_disposed || _current == LinkState.online) return;
    _setLink(LinkState.online);
    _attempt = 0;
    _resubscribe();
  }

  void _onDrop(int? closeCode) {
    if (!_active) return; // already handled this cycle's failure
    _active = false;
    _sub?.cancel();
    _sub = null;
    _channel = null;
    if (_disposed) return;
    // 4401 = device revoked by the desktop → terminal, send the user to pairing.
    if (closeCode == 4401) {
      _setLink(LinkState.revoked);
      return;
    }
    _setLink(LinkState.offline);
    final delay = _backoff[_attempt < _backoff.length ? _attempt : _backoff.length - 1];
    _attempt++;
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: delay), connect);
  }

  /// Force an immediate reconnect (e.g. app resumed / network regained).
  void kick() {
    if (_disposed) return;
    _retryTimer?.cancel();
    _sub?.cancel();
    _sub = null;
    _channel = null;
    _attempt = 0;
    connect();
  }

  void subscribe(Set<String> projects, Set<String> topics) {
    _projects = projects;
    _topics = topics;
    _resubscribe();
  }

  void watchJob(String projectId, String jobId) {
    _watch = {'projectId': projectId, 'jobId': jobId};
    _send({'type': 'watch_job', 'projectId': projectId, 'jobId': jobId});
  }

  void unwatchJob() {
    _watch = null;
    _send({'type': 'unwatch_job'});
  }

  void _resubscribe() {
    _send({'type': 'subscribe', 'projects': _projects.toList(), 'topics': _topics.toList()});
    final w = _watch;
    if (w != null) _send({'type': 'watch_job', 'projectId': w['projectId'], 'jobId': w['jobId']});
  }

  void _send(Map<String, dynamic> msg) {
    final ch = _channel;
    if (ch == null) return;
    try {
      ch.sink.add(jsonEncode(msg));
    } catch (_) {/* dropped — resubscribe on next connect */}
  }

  void dispose() {
    _disposed = true;
    _active = false;
    _retryTimer?.cancel();
    _sub?.cancel();
    _channel?.sink.close();
    _messages.close();
    _link.close();
  }
}
