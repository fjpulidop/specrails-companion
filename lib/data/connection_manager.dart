import 'dart:async';
import 'dart:convert';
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
  bool _disposed = false;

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
  final _interruptions = StreamController<bool>.broadcast();
  LinkState _current = LinkState.offline;

  Set<String> _projects = {};
  Set<String> _topics = {};
  Set<String> _inboxProjects = {};
  Map<String, String>? _watch;

  /// The missions on screen, per screen showing one (two in a split view).
  final _missions = <Object, String>{};
  bool _interrupted = false;

  Stream<Map<String, dynamic>> get messages => _messages.stream;
  Stream<LinkState> get linkState => _link.stream;
  LinkState get currentLink => _current;
  bool get isOnline => _current == LinkState.online;

  /// Completes true once the link is up (at once when it is), false when it
  /// is not within [timeout].
  Future<bool> waitOnline(Duration timeout) async {
    if (isOnline) return true;
    if (_disposed || _current == LinkState.revoked) return false;
    try {
      final state = await linkState.firstWhere((s) => s == LinkState.online || s == LinkState.revoked).timeout(timeout);
      return state == LinkState.online;
    } catch (_) {
      return false; // timed out, or the session ended
    }
  }

  /// The link is up but its path stopped answering for now. Nothing is torn
  /// down: what is sent meanwhile goes out when the path is back.
  bool get interrupted => _interrupted;
  Stream<bool> get interruptions => _interruptions.stream;

  /// When Desktop was last heard from on the current link.
  DateTime? get lastHeard => _transport?.lastHeard;

  void _setInterrupted(bool value) {
    if (_disposed || _interrupted == value) return;
    _interrupted = value;
    if (!_interruptions.isClosed) _interruptions.add(value);
  }

  void _setLink(LinkState s) {
    if (_disposed || _current == s) return;
    _current = s;
    if (!_link.isClosed) _link.add(s);
  }

  /// Adopt a freshly-established transport. Wires its frame + state streams,
  /// flips online when the channel is open, and (re)sends active subscriptions.
  /// Over a link that is still up (it was failing its health checks), the new
  /// one takes its place without the app ever going offline.
  void adopt(PeerTransport transport) {
    if (_disposed) {
      transport.dispose();
      return;
    }
    final replacing = _transport != null && isOnline && transport.isOpen;
    _detach(keepReads: replacing);
    _transport = transport;
    _setLink(transport.isOpen ? LinkState.online : LinkState.connecting);
    _msgSub = transport.messages.listen(_onFrame);
    _stateSub = transport.state.listen((s) {
      switch (s) {
        case PeerState.connected:
          _setInterrupted(false);
          if (isOnline) return; // the path came back: nothing was lost
          _setLink(LinkState.online);
          _resubscribe();
        case PeerState.interrupted:
          _setInterrupted(true);
        case PeerState.failed:
        case PeerState.closed:
          _setInterrupted(false);
          _rpc.failAll();
          _setLink(LinkState.offline);
        case PeerState.connecting:
          _setLink(LinkState.connecting);
      }
    });
    if (transport.isOpen) _resubscribe();
    if (replacing) _rpc.migrate();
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

  void _detach({bool keepReads = false}) {
    _msgSub?.cancel();
    _msgSub = null;
    _stateSub?.cancel();
    _stateSub = null;
    _setInterrupted(false);
    if (!keepReads) _rpc.failAll();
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

  /// Topics the app follows for every project, whatever screen is open.
  static const appWideTopics = {'inbox', 'rails'};

  void subscribe(Set<String> projects, Set<String> topics) {
    _projects = projects;
    _topics = topics;
    _resubscribe();
  }

  /// Keep the app-level topics flowing for [projects] whatever a project screen
  /// subscribes to: the inbox nudge (`inbox.changed`) and rail/loop outcomes
  /// (`rails`, for the finished/failed notifications) span every project, so
  /// they are merged into, never replaced by, the per-project subscription.
  void subscribeInbox(Set<String> projects) {
    _inboxProjects = projects;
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

  /// Follow [missionId]'s reply word by word while [screen] shows it (null:
  /// it shows none). Every other mission still announces that it changed,
  /// without sending its words to a phone that does not show them.
  void watchMission(Object screen, String? missionId) {
    if (missionId == null ? _missions.remove(screen) == null : _missions[screen] == missionId) return;
    if (missionId != null) _missions[screen] = missionId;
    _sendWatchedMissions();
  }

  void _sendWatchedMissions() {
    final t = _transport;
    if (t == null || !t.isOpen) return;
    t.send({'type': 'watch_missions', 'conversationIds': _missions.values.toSet().toList()});
  }

  Map<String, dynamic>? _lastSubscription;
  PeerTransport? _subscribedOn;

  void _resubscribe() {
    final t = _transport;
    if (t == null || !t.isOpen) return;
    final subscription = {
      'type': 'subscribe',
      'projects': {..._projects, ..._inboxProjects}.toList()..sort(),
      'topics': {..._topics, if (_inboxProjects.isNotEmpty) ...appWideTopics}.toList()..sort(),
    };
    // Screens subscribe as they open; only a change is worth a frame.
    if (!identical(_subscribedOn, t) || jsonEncode(subscription) != jsonEncode(_lastSubscription)) {
      _subscribedOn = t;
      _lastSubscription = subscription;
      t.send(subscription);
    }
    if (_missions.isNotEmpty) _sendWatchedMissions();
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
    if (!_interruptions.isClosed) _interruptions.close();
  }
}
