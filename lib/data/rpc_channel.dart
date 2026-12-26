import 'dart:async';
import 'dart:convert';

/// A read-through cache for RPC GETs (browser/OS storage). Lets a paired
/// companion keep showing its last-synced data across a page reload — before the
/// WebRTC link is re-established — instead of a blank/offline screen.
abstract class RpcReadCache {
  String? read(String key);
  void write(String key, String value);
  void remove(String key);
  Future<void> clear();
}

/// Result of an RPC call over the DataChannel. Deliberately mirrors the old
/// `HttpResult` surface (`status`, `json`, `map`, `ok`) so [DesktopRepository]
/// reads the same way whether the transport was pinned HTTPS or WebRTC.
class RpcResult {
  final int status;
  final dynamic json;

  /// Nobody answered now: it is what was answered to the same read before.
  final bool remembered;
  RpcResult(this.status, this.json, {this.remembered = false});

  bool get ok => status >= 200 && status < 300;
  Map<String, dynamic> get map =>
      json is Map<String, dynamic> ? json as Map<String, dynamic> : <String, dynamic>{};

  /// True when Desktop refused the action because its MCP permission tier is
  /// off (Settings ▸ MCP): the phone follows the same switches as MCP clients.
  bool get tierDisabled => status == 403 && map['error'] == 'tier_disabled';

  /// Why the call failed, for the person: a tier refusal becomes the
  /// [tierDisabledMessage] interface key (pass it through `context.tr`).
  String get errorText => tierDisabled
      ? tierDisabledMessageFor(map['tier'])
      : (map['error']?.toString() ?? 'HTTP $status');
}

/// Interface copy (a translations.dart key) for a write refused because its
/// MCP permission tier is turned off on Desktop.
const tierDisabledMessage = 'Turned off in Desktop settings (Settings ▸ MCP)';

/// The same, naming the switch that is off: "MCP is on" alone does not tell
/// the person which of its permissions refused (AI runs, edits, deletions).
String tierDisabledMessageFor(Object? tier) => switch (tier) {
      'ai-spawn' => 'AI runs are turned off in Desktop settings (Settings ▸ MCP ▸ AI spawn)',
      'write' => 'Changes are turned off in Desktop settings (Settings ▸ MCP ▸ Write)',
      'destructive' => 'Deletions are turned off in Desktop settings (Settings ▸ MCP ▸ Destructive)',
      _ => tierDisabledMessage,
    };

/// Request/response RPC multiplexed over the single WebRTC DataChannel. Replaces
/// the desktop's `/v1` REST allow-list: each call is sent as
/// `{type:'rpc', id, method, path, body}` and answered with
/// `{type:'rpc_result', id, status, json}`. Correlated by a monotonic id.
class RpcChannel {
  final void Function(Map<String, dynamic> frame) _send;
  final RpcReadCache? _cache;
  final bool Function()? _connected;

  /// Told when [hasPendingMutations] is another.
  final void Function()? _onWaiting;
  // ignore: prefer_initializing_formals — keep the public named params `cache`/`connected`/`onWaiting`.
  RpcChannel(this._send, {RpcReadCache? cache, bool Function()? connected, void Function()? onWaiting}) : _cache = cache, _connected = connected, _onWaiting = onWaiting;

  final Set<String> _pendingMutations = {};
  bool get hasPendingMutations => _pendingMutations.isNotEmpty;

  void _waitFor(String id, {bool isOver = false}) {
    final before = hasPendingMutations;
    isOver ? _pendingMutations.remove(id) : _pendingMutations.add(id);
    if (hasPendingMutations != before) _onWaiting?.call();
  }

  // For every channel: the cloud's sessions share one peer, which may still
  // answer what the session before asked for.
  static int _seq = 0;
  int _cacheEpoch = 0;
  Future<void> clearCache() async { _cacheEpoch++; await _cache?.clear(); }
  final _pending = <String, Completer<RpcResult>>{};

  /// The reads in flight, as sent: a new connection asks them again.
  final _reads = <String, Map<String, dynamic>>{};

  Future<RpcResult> request(
    String method,
    String path, {
    Object? body,
    Duration timeout = const Duration(seconds: 15),
    bool? mutation,
    bool isTakenOnce = false,
  }) {
    // Offline (no live DataChannel) → fail fast instead of waiting out the
    // timeout, so a getJson can fall straight back to its cached value.
    if (_connected != null && !_connected()) {
      return Future.value(RpcResult(0, {'error': 'offline'}));
    }
    final id = 'r${_seq++}';
    final c = Completer<RpcResult>();
    _pending[id] = c;
    final frame = <String, dynamic>{
      'type': 'rpc',
      'id': id,
      'method': method,
      'path': path,
      'body': ?body,
    };
    // [mutation]: a read sent as POST (an MCP read) is not one. [isTakenOnce]:
    // whoever sent it can send it again, so no link is kept to wait for it.
    if (mutation ?? (method != 'GET' && method != 'HEAD')) {
      if (!isTakenOnce) _waitFor(id);
    } else {
      _reads[id] = frame;
    }
    try {
      _send(frame);
    } catch (_) {
      _pending.remove(id);
      _waitFor(id, isOver: true);
      _reads.remove(id);
      return Future.value(RpcResult(0, {'error': 'disconnected'}));
    }
    return c.future.timeout(timeout, onTimeout: () {
      _pending.remove(id);
      _waitFor(id, isOver: true);
      _reads.remove(id);
      return RpcResult(408, {'error': 'timeout'});
    });
  }

  /// Routes an incoming `rpc_result` frame to its waiting caller.
  void complete(Map<String, dynamic> frame) {
    final id = frame['id'] as String?;
    if (id == null) return;
    _waitFor(id, isOver: true);
    _reads.remove(id);
    final c = _pending.remove(id);
    if (c == null || c.isCompleted) return;
    c.complete(RpcResult((frame['status'] ?? 0) as int, frame['json']));
  }

  /// Fails every in-flight call (e.g. on disconnect) so awaiting futures resolve
  /// instead of hanging until timeout.
  void failAll() {
    for (final c in _pending.values) {
      if (!c.isCompleted) c.complete(RpcResult(0, {'error': 'disconnected'}));
    }
    _pending.clear();
    for (final id in [..._pendingMutations]) {
      _waitFor(id, isOver: true);
    }
    _reads.clear();
  }

  /// The connection was replaced by a new one: what the old one was still
  /// asked for is asked again on the new one, so a screen mid-read never sees
  /// the change. A write is never repeated: whether Desktop got it is unknown.
  void migrate() {
    for (final id in [..._pending.keys]) {
      if (_reads.containsKey(id)) continue;
      final c = _pending.remove(id)!;
      _waitFor(id, isOver: true);
      if (!c.isCompleted) c.complete(RpcResult(0, {'error': 'disconnected'}));
    }
    for (final frame in [..._reads.values]) {
      try {
        _send(frame);
      } catch (_) {/* the new connection is gone too: its own timeout answers */}
    }
  }

  // ── PinnedHttp-compatible verb helpers ─────────────────────────────────────

  /// GET with an offline read-through cache: a successful response is persisted
  /// and replayed when the channel is down (e.g. right after a page reload,
  /// before reconnecting), so the UI shows last-synced data instead of blanking.
  Future<RpcResult> getJson(String p) => _readThrough(p, () => request('GET', p), evictOn403: true);

  /// A read sent as POST (an MCP v2 read: `POST /v1/mcp/:tool`) with the same
  /// offline read-through cache as [getJson], keyed by path and body. Only a
  /// 401 (the device lost its pairing) evicts the cache: a 403 here is one
  /// action Desktop keeps to itself, not a revoked device.
  Future<RpcResult> postRead(String p, Map<String, dynamic> body, {Duration timeout = const Duration(seconds: 30)}) =>
      _readThrough('POST $p ${jsonEncode(body)}', () => request('POST', p, body: body, timeout: timeout, mutation: false),
          keep: (r) => r.json is! Map || (r.json as Map)['ok'] != false);

  Future<RpcResult> _readThrough(String key, Future<RpcResult> Function() send, {bool evictOn403 = false, bool Function(RpcResult r)? keep}) async {
    final epoch = _cacheEpoch;
    final res = await send();
    if (epoch != _cacheEpoch) return RpcResult(0, {'error': 'connection changed'});
    final cache = _cache;
    if (cache == null) return res;
    if (res.ok && res.json != null) {
      if (keep == null || keep(res)) {
        try {
          cache.write(key, jsonEncode(res.json));
        } catch (_) {/* best-effort */}
      }
      return res;
    }
    if (res.status == 401 || (evictOn403 && res.status == 403)) {
      try { await clearCache(); } catch (_) { /* best-effort eviction */ }
    }
    if (res.status != 0 && res.status != 408) return res;
    final cached = cache.read(key);
    if (cached != null) {
      try {
        return RpcResult(200, jsonDecode(cached), remembered: true);
      } catch (_) {/* corrupt entry → fall through to the live (failed) result */}
    }
    return res;
  }

  Future<RpcResult> postJson(String p, [Object? body]) =>
      request('POST', p, body: body ?? const <String, dynamic>{});
  Future<RpcResult> patchJson(String p, Object body) => request('PATCH', p, body: body);
  Future<RpcResult> putJson(String p, Object body) => request('PUT', p, body: body);
  Future<RpcResult> deleteJson(String p) => request('DELETE', p);
}
