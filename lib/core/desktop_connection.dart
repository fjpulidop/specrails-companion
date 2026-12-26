import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A paired Specrails Desktop identity. There is no host, URL or certificate to
/// remember: we keep the identity and the device token, which authorizes each
/// reconnect and which Desktop can revoke. [secret] is the one-time value from
/// pairing; nothing reads it afterwards.
class DesktopConnection {
  final String token;
  final String hubName;
  final String hubInstanceId;
  final String deviceId;
  final String secret;

  /// This Desktop proves who it is on a reconnect, before the token is sent.
  /// Once seen, a reconnect to a Desktop that cannot prove it is refused.
  final bool verifies;

  const DesktopConnection({
    required this.token,
    required this.hubName,
    required this.hubInstanceId,
    required this.deviceId,
    this.secret = '',
    this.verifies = false,
  });

  // FROZEN: 'hubName'/'hubInstanceId' field names — desktop pairing wire contract.
  Map<String, dynamic> toJson() => {
        'token': token,
        'hubName': hubName,
        'hubInstanceId': hubInstanceId,
        'deviceId': deviceId,
        'secret': secret,
        'verifies': verifies,
      };

  static DesktopConnection fromJson(Map<String, dynamic> m) => DesktopConnection(
        token: (m['token'] ?? '') as String,
        hubName: (m['hubName'] ?? 'Specrails Desktop') as String,
        hubInstanceId: (m['hubInstanceId'] ?? '') as String,
        deviceId: (m['deviceId'] ?? '') as String,
        secret: (m['secret'] ?? '') as String,
        verifies: m['verifies'] == true,
      );

  DesktopConnection copyWith({String? token, String? hubName, String? hubInstanceId, String? deviceId, String? secret, bool? verifies}) =>
      DesktopConnection(
        token: token ?? this.token,
        hubName: hubName ?? this.hubName,
        hubInstanceId: hubInstanceId ?? this.hubInstanceId,
        deviceId: deviceId ?? this.deviceId,
        secret: secret ?? this.secret,
        verifies: verifies ?? this.verifies,
      );
}

/// Persists the paired identities. Web uses flutter_secure_storage's
/// WebCrypto-backed localStorage; native uses the OS keychain/keystore.
///
/// The active Desktop keeps its original key (older builds read it); every
/// Desktop this phone is paired with is also listed under [_listKey], so the
/// person can switch between them without pairing again.
class DesktopConnectionStore {
  static const _key = 'specrails-companion.desktop';
  static const _listKey = 'specrails-companion.desktops';

  final FlutterSecureStorage _storage;

  DesktopConnectionStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  static DesktopConnection? _parse(Object? m) {
    if (m is! Map) return null;
    // A pre-WebRTC (cert-pinned) pairing carried baseUrl/wsUrl/fingerprint and
    // has no usable transport now — treat it as not-paired so the user re-pairs
    // over WebRTC.
    if (m['baseUrl'] != null || m['token'] == null) return null;
    try {
      return DesktopConnection.fromJson(Map<String, dynamic>.from(m));
    } catch (_) {
      return null;
    }
  }

  Future<DesktopConnection?> load() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    try {
      return _parse(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  /// Every paired Desktop (the active one included, even from an older build).
  Future<List<DesktopConnection>> loadAll() async {
    final out = <DesktopConnection>[];
    try {
      final raw = await _storage.read(key: _listKey);
      if (raw != null) {
        for (final m in (jsonDecode(raw) as List)) {
          final conn = _parse(m);
          if (conn != null && conn.hubInstanceId.isNotEmpty && !out.any((c) => c.hubInstanceId == conn.hubInstanceId)) out.add(conn);
        }
      }
    } catch (_) {/* a corrupt list starts empty */}
    final active = await load();
    if (active != null && !out.any((c) => c.hubInstanceId == active.hubInstanceId)) out.insert(0, active);
    return out;
  }

  Future<void> _writeAll(List<DesktopConnection> all) =>
      _storage.write(key: _listKey, value: jsonEncode([for (final c in all) c.toJson()]));

  /// Makes [conn] the active Desktop and remembers it (replacing an older entry for the same Desktop).
  Future<void> save(DesktopConnection conn) async {
    // Read before the active one changes: what an older build paired is only there.
    final all = await loadAll();
    await _storage.write(key: _key, value: jsonEncode(conn.toJson()));
    await _writeAll([conn, ...all.where((c) => c.hubInstanceId != conn.hubInstanceId)]);
  }

  /// Updates what is remembered of a paired Desktop, without changing which one
  /// is active. A Desktop that was forgotten meanwhile stays forgotten.
  Future<void> remember(DesktopConnection conn) async {
    final active = await load();
    if (active?.hubInstanceId == conn.hubInstanceId && active?.deviceId == conn.deviceId) {
      await _storage.write(key: _key, value: jsonEncode(conn.toJson()));
    }
    final all = await loadAll();
    if (!all.any((c) => c.hubInstanceId == conn.hubInstanceId && c.deviceId == conn.deviceId)) return;
    await _writeAll([for (final c in all) c.hubInstanceId == conn.hubInstanceId ? conn : c]);
  }

  /// Forgets one Desktop; when it was the active one, no Desktop stays active.
  Future<void> remove(String hubInstanceId) async {
    final all = await loadAll();
    await _writeAll(all.where((c) => c.hubInstanceId != hubInstanceId).toList());
    final active = await load();
    if (active?.hubInstanceId == hubInstanceId) await _storage.delete(key: _key);
  }

  /// Clears the active Desktop only (the others stay remembered).
  Future<void> clear() async {
    await _storage.delete(key: _key);
  }
}
