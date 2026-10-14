import 'dart:async';
import 'preview_channel.dart';
import 'rpc_channel.dart';
import 'webrtc_transport.dart';

enum LinkState { connecting, reconnecting, online, offline, revoked }

/// Owns the live WebRTC DataChannel to a paired Specrails Desktop.
///
/// App-level singleton: a [WebRtcTransport] is established by the pairing
/// handshake (or a reconnect) and handed in via [adopt], so the live link
/// survives the pairing→home transition. Exposes a broadcast stream of push
/// frames, a stable [RpcChannel] for `/v1` request/response, and the link state
/// the UI surfaces as a status pill. Keeps the same public surface the old
/// WebSocket manager had (`messages`, `subscribe`, `watchJob`, `unwatchJob`,
/// `currentLink`, `linkState`, `kick`) so the feature screens are unchanged.
class ConnectionManager {
  final RpcReadCache? _cache;
  // ignore: prefer_initializing_formals — keep the public named param `cache`.
  ConnectionManager({RpcReadCache? cache}) : _cache = cache;

  PeerTransport? _transport;
  StreamSubscription? _msgSub;
  StreamSubscription? _stateSub;
  StreamSubscription? _previewSub;
  bool _disposed = false;

  /// Preview channels Desktop opened, keyed by label, until a viewer takes
  /// them. A channel can arrive before or after the RPC that announced it.
  final _pipes = <String, PreviewPipe>{};
  final _pipeWaiters = <String, Completer<PreviewPipe?>>{};

  /// Stable RPC channel: its send closure always targets the *current*
  /// transport, so callers can capture `rpc` once and it survives reconnects.
  late final RpcChannel _rpc = RpcChannel(
    (frame) => _transport?.send(frame),
    cache: _cache,
    connected: () => isOnline,
  );
  RpcChannel get rpc => _rpc;

  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _link = StreamController<LinkState>.broadcast();
  LinkState _current = LinkState.offline;

  Set<String> _projects = {};
  Set<String> _topics = {};
  Map<String, String>? _watch;

  Stream<Map<String, dynamic>> get messages => _messages.stream;
  Stream<LinkState> get linkState => _link.stream;
  LinkState get currentLink => _current;
  bool get isOnline => _current == LinkState.online;

  void _setLink(LinkState s) {
    if (_disposed || _current == s) return;
    _current = s;
    if (!_link.isClosed) _link.add(s);
  }

  /// Adopt a freshly-established transport. Wires its frame + state streams,
  /// flips online when the channel is open, and (re)sends active subscriptions.
  void adopt(PeerTransport transport) {
    if (_disposed) {
      transport.dispose();
      return;
    }
    _detach();
    _transport = transport;
    _setLink(transport.isOpen ? LinkState.online : LinkState.connecting);
    _msgSub = transport.messages.listen(_onFrame);
    if (transport is PreviewChannelHost) {
      _previewSub = (transport as PreviewChannelHost).previewChannels.listen(
        _onPreviewChannel,
      );
    }
    _stateSub = transport.state.listen((s) {
      switch (s) {
        case PeerState.connected:
          _setLink(LinkState.online);
          _resubscribe();
        case PeerState.failed:
        case PeerState.closed:
          _rpc.failAll();
          _setLink(LinkState.offline);
        case PeerState.connecting:
          _setLink(LinkState.connecting);
      }
    });
    if (transport.isOpen) _resubscribe();
  }

  void _onPreviewChannel(PreviewPipe pipe) {
    final waiter = _pipeWaiters.remove(pipe.label);
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete(pipe);
      return;
    }
    _pipes.remove(pipe.label)?.close();
    _pipes[pipe.label] = pipe;
  }

  /// The preview channel [label] Desktop opened (or opens within [timeout]).
  /// Null when it never arrives, e.g. the link dropped meanwhile.
  Future<PreviewPipe?> takePreviewChannel(
    String label, {
    Duration timeout = const Duration(seconds: 10),
  }) {
    final ready = _pipes.remove(label);
    if (ready != null) return Future.value(ready);
    _pipeWaiters.remove(label)?.complete(null);
    final waiter = Completer<PreviewPipe?>();
    _pipeWaiters[label] = waiter;
    return waiter.future.timeout(
      timeout,
      onTimeout: () {
        if (_pipeWaiters[label] == waiter) _pipeWaiters.remove(label);
        return null;
      },
    );
  }

  void _onFrame(Map<String, dynamic> m) {
    final type = m['type'];
    if (type == 'rpc_result') {
      _rpc.complete(m);
      return;
    }
    // 'revoked' = the desktop dropped this device → terminal, send to pairing.
    if (type == 'revoked') {
      markRevoked();
      return;
    }
    if (!_messages.isClosed) _messages.add(m);
  }

  void markRevoked() {
    _detach();
    _rpc.clearCache().ignore();
    _setLink(LinkState.revoked);
  }

  void _detach() {
    _msgSub?.cancel();
    _msgSub = null;
    _stateSub?.cancel();
    _stateSub = null;
    _previewSub?.cancel();
    _previewSub = null;
    for (final pipe in _pipes.values) {
      pipe.close();
    }
    _pipes.clear();
    for (final waiter in _pipeWaiters.values) {
      if (!waiter.isCompleted) waiter.complete(null);
    }
    _pipeWaiters.clear();
    _rpc.failAll();
    final t = _transport;
    _transport = null;
    t?.dispose();
  }

  /// Tear down the live link (e.g. on unpair) and go offline.
  void reset() {
    _detach();
    _setLink(LinkState.offline);
  }

  /// Surface a "reconnecting" status while a signaling-mailbox reconnect is in
  /// flight, so the UI shows that instead of a bare "Offline".
  void markReconnecting() {
    if (_disposed || _current == LinkState.online) return;
    _setLink(LinkState.reconnecting);
  }

  /// A reconnect attempt gave up → back to offline (unless a link raced in).
  void markOffline() {
    if (_disposed || _current == LinkState.online) return;
    _setLink(LinkState.offline);
  }

  void subscribe(Set<String> projects, Set<String> topics) {
    _projects = projects;
    _topics = topics;
    _resubscribe();
  }

  void watchJob(String projectId, String jobId) {
    _watch = {'projectId': projectId, 'jobId': jobId};
    _transport?.send({
      'type': 'watch_job',
      'projectId': projectId,
      'jobId': jobId,
    });
  }

  void unwatchJob() {
    _watch = null;
    _transport?.send({'type': 'unwatch_job'});
  }

  void _resubscribe() {
    final t = _transport;
    if (t == null || !t.isOpen) return;
    t.send({
      'type': 'subscribe',
      'projects': _projects.toList(),
      'topics': _topics.toList(),
    });
    final w = _watch;
    if (w != null) {
      t.send({
        'type': 'watch_job',
        'projectId': w['projectId'],
        'jobId': w['jobId'],
      });
    }
  }

  void dispose() {
    _disposed = true;
    _detach();
    if (!_messages.isClosed) _messages.close();
    if (!_link.isClosed) _link.close();
  }
}
