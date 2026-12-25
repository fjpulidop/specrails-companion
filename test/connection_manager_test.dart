import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';

/// Controllable stand-in for the WebRTC transport so the session logic is
/// testable without a browser/native WebRTC stack.
class FakeTransport implements PeerTransport {
  final _msg = StreamController<Map<String, dynamic>>.broadcast();
  final _state = StreamController<PeerState>.broadcast();
  final List<Map<String, dynamic>> sent = [];
  bool open;
  bool disposed = false;

  FakeTransport({this.open = true});

  @override
  Stream<Map<String, dynamic>> get messages => _msg.stream;
  @override
  Stream<PeerState> get state => _state.stream;
  @override
  bool get isOpen => open;
  @override
  DateTime? lastHeard;
  @override
  void send(Map<String, dynamic> msg) => sent.add(msg);
  @override
  Future<void> dispose() async {
    disposed = true;
    await _msg.close();
    await _state.close();
  }

  void emit(Map<String, dynamic> m) {
    lastHeard = DateTime.now();
    _msg.add(m);
  }
  void emitState(PeerState s) => _state.add(s);
}

Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  test('adopt on an open transport goes online and (re)sends the subscription', () {
    final mgr = ConnectionManager();
    mgr.subscribe({'p1'}, {'queue', 'tickets'});
    final t = FakeTransport(open: true);
    mgr.adopt(t);

    expect(mgr.currentLink, LinkState.online);
    final sub = t.sent.firstWhere((m) => m['type'] == 'subscribe');
    expect((sub['projects'] as List), contains('p1'));
    expect((sub['topics'] as List), containsAll(['queue', 'tickets']));
    mgr.dispose();
  });

  test('rpc_result frames resolve the matching RPC call', () async {
    final mgr = ConnectionManager();
    final t = FakeTransport(open: true);
    mgr.adopt(t);

    final fut = mgr.rpc.getJson('/v1/projects');
    final id = t.sent.firstWhere((m) => m['type'] == 'rpc')['id'];
    t.emit({'type': 'rpc_result', 'id': id, 'status': 200, 'json': {'projects': []}});

    final r = await fut;
    expect(r.status, 200);
    expect(r.ok, isTrue);
    mgr.dispose();
  });

  test('push frames flow to the messages stream; rpc_result frames do not', () async {
    final mgr = ConnectionManager();
    final t = FakeTransport(open: true);
    mgr.adopt(t);
    final seen = <Map<String, dynamic>>[];
    final sub = mgr.messages.listen(seen.add);

    t.emit({'type': 'queue', 'projectId': 'p1'});
    t.emit({'type': 'rpc_result', 'id': 'x', 'status': 200, 'json': {}});
    await _pump();

    expect(seen, hasLength(1));
    expect(seen.single['type'], 'queue');
    await sub.cancel();
    mgr.dispose();
  });

  test('a revoked frame moves the link to revoked', () async {
    final mgr = ConnectionManager();
    final t = FakeTransport(open: true);
    mgr.adopt(t);
    t.emit({'type': 'revoked'});
    await _pump();
    expect(mgr.currentLink, LinkState.revoked);
    mgr.dispose();
  });

  test('a closed peer state goes offline and fails in-flight RPC', () async {
    final mgr = ConnectionManager();
    final t = FakeTransport(open: true);
    mgr.adopt(t);
    final fut = mgr.rpc.getJson('/v1/projects');
    t.emitState(PeerState.closed);
    await _pump();
    expect(mgr.currentLink, LinkState.offline);
    expect((await fut).status, 0);
    mgr.dispose();
  });

  test('a momentary interruption keeps the link, its calls and its subscription', () async {
    final mgr = ConnectionManager();
    final t = FakeTransport(open: true);
    mgr.subscribe({'p1'}, {'missions'});
    mgr.adopt(t);
    final states = <LinkState>[];
    mgr.linkState.listen(states.add);
    final fut = mgr.rpc.getJson('/v1/projects');
    t.emitState(PeerState.interrupted);
    await _pump();
    expect(mgr.interrupted, isTrue);
    expect(mgr.isOnline, isTrue);
    t.emitState(PeerState.connected);
    await _pump();
    expect(mgr.interrupted, isFalse);
    t.emit({'type': 'rpc_result', 'id': t.sent.firstWhere((m) => m['type'] == 'rpc')['id'], 'status': 200, 'json': {}});
    expect((await fut).ok, isTrue);
    expect(states, isEmpty); // the app never heard of it
    expect(t.sent.where((m) => m['type'] == 'subscribe'), hasLength(1));
    mgr.dispose();
  });

  test('a new link takes over a live one: reads are asked again, writes are not repeated, and the app reads what it missed', () async {
    final mgr = ConnectionManager();
    final old = FakeTransport(open: true), fresh = FakeTransport(open: true);
    mgr.adopt(old);
    final states = <LinkState>[];
    mgr.linkState.listen(states.add);
    final read = mgr.rpc.getJson('/v1/projects');
    final write = mgr.rpc.postJson('/v1/mcp/x', {'action': 'send'});
    mgr.adopt(fresh);
    expect((await write).status, 0);
    final again = fresh.sent.where((m) => m['type'] == 'rpc').toList();
    expect(again.single['path'], '/v1/projects');
    fresh.emit({'type': 'rpc_result', 'id': again.single['id'], 'status': 200, 'json': {}});
    expect((await read).ok, isTrue);
    expect(states, [LinkState.online]);
    expect(old.disposed, isTrue);
    mgr.dispose();
  });

  test('follows only the missions on screen, again on every new link', () {
    final mgr = ConnectionManager();
    final t = FakeTransport(open: true);
    mgr.adopt(t);
    mgr.subscribeInbox({'p1', 'p2'});
    // It says so before it asks for their news: they would come with the words of every mission.
    expect(t.sent.first, {'type': 'watch_missions', 'conversationIds': isEmpty});
    final left = Object(), right = Object();
    mgr.watchMission(left, 'a');
    mgr.watchMission(left, 'a'); // unchanged: no frame
    mgr.watchMission(right, 'b');
    mgr.watchMission(left, null);
    List<Object?> watched(FakeTransport t) => [for (final m in t.sent) if (m['type'] == 'watch_missions') m['conversationIds']];
    expect(watched(t), [[], ['a'], ['a', 'b'], ['b']]);
    final next = FakeTransport(open: true);
    mgr.adopt(next);
    expect(watched(next), [['b']]);
    mgr.dispose();
  });

  test('a screen that subscribes to the same things sends nothing', () {
    final mgr = ConnectionManager();
    final t = FakeTransport(open: true);
    mgr.adopt(t);
    t.sent.clear();
    mgr.subscribe({'p1'}, {'queue'});
    mgr.subscribe({'p1'}, {'queue'});
    expect(t.sent.where((m) => m['type'] == 'subscribe'), hasLength(1));
    mgr.dispose();
  });

  test('waitOnline answers when the link is back, or that it is not', () async {
    final mgr = ConnectionManager();
    expect(await mgr.waitOnline(const Duration(milliseconds: 5)), isFalse);
    final waiting = mgr.waitOnline(const Duration(seconds: 5));
    mgr.adopt(FakeTransport(open: true));
    expect(await waiting, isTrue);
    mgr.dispose();
  });

  test('reset tears down the transport and goes offline', () {
    final mgr = ConnectionManager();
    final t = FakeTransport(open: true);
    mgr.adopt(t);
    expect(mgr.currentLink, LinkState.online);
    mgr.reset();
    expect(mgr.currentLink, LinkState.offline);
    expect(t.disposed, isTrue);
    mgr.dispose();
  });
}
