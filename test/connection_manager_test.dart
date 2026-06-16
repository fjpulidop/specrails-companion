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
  void send(Map<String, dynamic> msg) => sent.add(msg);
  @override
  Future<void> dispose() async {
    disposed = true;
    await _msg.close();
    await _state.close();
  }

  void emit(Map<String, dynamic> m) => _msg.add(m);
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
