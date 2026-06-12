import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A paired Specrails Desktop: everything needed to talk to the gateway.
/// Persisted in the OS keychain/keystore via flutter_secure_storage. The token
/// is a per-device bearer credential (NOT the master desktop token).
class DesktopConnection {
  final String baseUrl; // https://<addr>:<port>
  final String wsUrl; // wss://<addr>:<port>/mws
  final String token;
  final String fingerprint; // sha256 hex of the gateway cert DER (pin target)
  final String hubName;
  final String hubInstanceId;
  final String deviceId;

  DesktopConnection({
    required this.baseUrl,
    required this.wsUrl,
    required this.token,
    required this.fingerprint,
    required this.hubName,
    required this.hubInstanceId,
    required this.deviceId,
  });

  // FROZEN: wire/persisted field names (hubName, hubInstanceId) — desktop pairing contract
  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'wsUrl': wsUrl,
        'token': token,
        'fingerprint': fingerprint,
        'hubName': hubName,
        'hubInstanceId': hubInstanceId,
        'deviceId': deviceId,
      };

  // FROZEN: wire/persisted field names (hubName, hubInstanceId) — desktop pairing contract
  static DesktopConnection fromJson(Map<String, dynamic> m) => DesktopConnection(
        baseUrl: m['baseUrl'] as String,
        wsUrl: m['wsUrl'] as String,
        token: m['token'] as String,
        fingerprint: m['fingerprint'] as String,
        hubName: m['hubName'] as String,
        hubInstanceId: m['hubInstanceId'] as String,
        deviceId: m['deviceId'] as String,
      );

  DesktopConnection withHost(String addr, int port) => DesktopConnection(
        baseUrl: 'https://$addr:$port',
        wsUrl: 'wss://$addr:$port/mws',
        token: token,
        fingerprint: fingerprint,
        hubName: hubName,
        hubInstanceId: hubInstanceId,
        deviceId: deviceId,
      );
}

class DesktopConnectionStore {
  static const _key = 'specrails-companion.desktop';

  /// legacy pre-rebrand key — the shipped v1 app persisted pairings under this
  /// name. [load] migrates it forward; never write new data here.
  static const _legacyKey = 'specrails-companion.hub';

  final FlutterSecureStorage _storage;

  DesktopConnectionStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  Future<DesktopConnection?> load() async {
    var raw = await _storage.read(key: _key);
    if (raw == null) {
      // Migrate a pre-rebrand pairing: rewrite it under the new key and drop
      // the legacy entry so existing users stay paired across the rename.
      raw = await _storage.read(key: _legacyKey);
      if (raw == null) return null;
      await _storage.write(key: _key, value: raw);
      await _storage.delete(key: _legacyKey);
    }
    try {
      return DesktopConnection.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(DesktopConnection conn) async {
    await _storage.write(key: _key, value: jsonEncode(conn.toJson()));
  }

  Future<void> clear() async {
    await _storage.delete(key: _key);
    await _storage.delete(key: _legacyKey); // unpair forgets a pre-rebrand entry too
  }
}
