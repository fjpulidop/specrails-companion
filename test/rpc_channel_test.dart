import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

class _FakeCache implements RpcReadCache {
  final Map<String, String> store = {};
  @override
  String? read(String key) => store[key];
  @override
  void write(String key, String value) => store[key] = value;
  @override
  void remove(String key) => store.remove(key);
  @override
  Future<void> clear() async => store.clear();
}

void main() {
  test('failed transport sends release the mutation guard', () async {
    final rpc = RpcChannel((_) => throw StateError('closed'));
    expect((await rpc.request('POST', '/v1/launch')).status, 0);
    expect(rpc.hasPendingMutations, isFalse);
  });
  test('disconnect resolves a pending mutation and releases its guard', () async {
    final rpc = RpcChannel((_) {});
    final pending = rpc.request('POST', '/v1/launch');
    expect(rpc.hasPendingMutations, isTrue);
    rpc.failAll();
    expect((await pending).status, 0);
    expect(rpc.hasPendingMutations, isFalse);
  });
  test('request sends an rpc frame and completes on the matching result', () async {
    final sent = <Map<String, dynamic>>[];
    final rpc = RpcChannel(sent.add);
    final fut = rpc.postJson('/v1/x', {'a': 1});

    expect(sent, hasLength(1));
    expect(sent.single['type'], 'rpc');
    expect(sent.single['method'], 'POST');
    expect(sent.single['path'], '/v1/x');
    expect(sent.single['body'], {'a': 1});

    final id = sent.single['id'] as String;
    rpc.complete({'type': 'rpc_result', 'id': id, 'status': 201, 'json': {'ok': true}});

    final r = await fut;
    expect(r.status, 201);
    expect(r.ok, isTrue);
    expect(r.map['ok'], true);
  });

  test('ignores results with an unknown id', () async {
    final sent = <Map<String, dynamic>>[];
    final rpc = RpcChannel(sent.add);
    final fut = rpc.getJson('/v1/y');
    rpc.complete({'type': 'rpc_result', 'id': 'nope', 'status': 200, 'json': {}});
    // The real result still resolves the call.
    rpc.complete({'type': 'rpc_result', 'id': sent.single['id'], 'status': 200, 'json': {}});
    expect((await fut).status, 200);
  });

  test('times out to 408 when no result arrives', () async {
    final rpc = RpcChannel((_) {});
    final r = await rpc.request('GET', '/v1/y', timeout: const Duration(milliseconds: 30));
    expect(r.status, 408);
  });

  test('failAll resolves in-flight calls with status 0', () async {
    final rpc = RpcChannel((_) {});
    final fut = rpc.getJson('/v1/z');
    rpc.failAll();
    final r = await fut;
    expect(r.status, 0);
    expect(r.ok, isFalse);
  });

  test('GET omits the body; verb helpers set the right method', () {
    final sent = <Map<String, dynamic>>[];
    final rpc = RpcChannel(sent.add);
    rpc.getJson('/v1/a');
    rpc.deleteJson('/v1/b');
    rpc.putJson('/v1/c', {'k': 1});
    expect(sent[0]['method'], 'GET');
    expect(sent[0].containsKey('body'), isFalse);
    expect(sent[1]['method'], 'DELETE');
    expect(sent[2]['method'], 'PUT');
    expect(sent[2]['body'], {'k': 1});
  });

  test('getJson caches a successful read and serves it when the channel is down', () async {
    final cache = _FakeCache();
    final sent = <Map<String, dynamic>>[];
    final rpc = RpcChannel(sent.add, cache: cache);

    final f1 = rpc.getJson('/v1/projects');
    rpc.complete({'type': 'rpc_result', 'id': sent.last['id'], 'status': 200, 'json': {'projects': [1, 2]}});
    expect((await f1).json, {'projects': [1, 2]});
    expect(cache.store.containsKey('/v1/projects'), isTrue);

    // Offline: the request fails → the cached value is replayed as a 200.
    final f2 = rpc.getJson('/v1/projects');
    rpc.failAll();
    final r2 = await f2;
    expect(r2.status, 200);
    expect(r2.json, {'projects': [1, 2]});
  });

  test('a live permission denial never replays previously cached data', () async {
    final cache = _FakeCache()..store['/v1/projects'] = '{"projects":["private"]}';
    final sent = <Map<String, dynamic>>[];
    final rpc = RpcChannel(sent.add, cache: cache);
    for (final status in [401, 403, 404]) {
      final pending = rpc.getJson('/v1/projects');
      rpc.complete({'id': sent.last['id'], 'status': status, 'json': {'error': 'Denied'}});
      final response = await pending;
      expect(response.status, status); expect(response.map.containsKey('projects'), isFalse);
    }
  });

  test('identity changes prevent an already completed read from repopulating private cache', () async {
    final cache = _FakeCache(); final sent = <Map<String, dynamic>>[];
    final rpc = RpcChannel(sent.add, cache: cache);
    final pending = rpc.getJson('/v1/projects');
    rpc.complete({'id': sent.last['id'], 'status': 200, 'json': {'projects': ['old Desktop']}});
    await rpc.clearCache();
    expect((await pending).status, 0); expect(cache.store, isEmpty);
  });

  test('getJson passes the live failure through when nothing is cached', () async {
    final rpc = RpcChannel((_) {}, cache: _FakeCache());
    final f = rpc.getJson('/v1/uncached');
    rpc.failAll();
    expect((await f).status, 0);
  });

  test('an MCP read (POST) replays its last good answer offline, is no mutation, and never caches a refusal', () async {
    final cache = _FakeCache();
    var online = true;
    final sent = <Map<String, dynamic>>[];
    final rpc = RpcChannel(sent.add, cache: cache, connected: () => online);
    final first = rpc.postRead('/v1/mcp/specrails_specs', {'action': 'list', 'project': 'p1'});
    expect(rpc.hasPendingMutations, isFalse);
    rpc.complete({'type': 'rpc_result', 'id': sent.last['id'], 'status': 200, 'json': {'v': 2, 'ok': true, 'data': {'items': [1]}}});
    expect((await first).ok, isTrue);
    // A refusal answers as is and does not replace the good answer.
    final refused = rpc.postRead('/v1/mcp/specrails_specs', {'action': 'list', 'project': 'p1'});
    rpc.complete({'type': 'rpc_result', 'id': sent.last['id'], 'status': 200, 'json': {'v': 2, 'ok': false, 'error': {'code': 'unauthorized'}}});
    expect((await refused).map['ok'], false);
    online = false;
    final replay = await rpc.postRead('/v1/mcp/specrails_specs', {'action': 'list', 'project': 'p1'});
    expect(replay.ok, isTrue);
    expect(replay.map['data'], {'items': [1]});
    // Another call is another entry.
    expect((await rpc.postRead('/v1/mcp/specrails_specs', {'action': 'list', 'project': 'p2'})).status, 0);
  });
}
