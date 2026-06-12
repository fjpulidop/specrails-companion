import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A paired hub: everything needed to talk to the gateway. Persisted in the OS
/// keychain/keystore via flutter_secure_storage. The token is a per-device
/// bearer credential (NOT the master hub token).
class HubConnection {
  final String baseUrl; // https://<addr>:<port>
  final String wsUrl; // wss://<addr>:<port>/mws
  final String token;
  final String fingerprint; // sha256 hex of the gateway cert DER (pin target)
  final String hubName;
  final String hubInstanceId;
  final String deviceId;

  HubConnection({
    required this.baseUrl,
    required this.wsUrl,
    required this.token,
    required this.fingerprint,
    required this.hubName,
    required this.hubInstanceId,
    required this.deviceId,
  });

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'wsUrl': wsUrl,
        'token': token,
        'fingerprint': fingerprint,
        'hubName': hubName,
        'hubInstanceId': hubInstanceId,
        'deviceId': deviceId,
      };

  static HubConnection fromJson(Map<String, dynamic> m) => HubConnection(
        baseUrl: m['baseUrl'] as String,
        wsUrl: m['wsUrl'] as String,
        token: m['token'] as String,
        fingerprint: m['fingerprint'] as String,
        hubName: m['hubName'] as String,
        hubInstanceId: m['hubInstanceId'] as String,
        deviceId: m['deviceId'] as String,
      );

  HubConnection withHost(String addr, int port) => HubConnection(
        baseUrl: 'https://$addr:$port',
        wsUrl: 'wss://$addr:$port/mws',
        token: token,
        fingerprint: fingerprint,
        hubName: hubName,
        hubInstanceId: hubInstanceId,
        deviceId: deviceId,
      );
}

class HubConnectionStore {
  static const _key = 'specrails-companion.hub';
  final FlutterSecureStorage _storage;

  HubConnectionStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  Future<HubConnection?> load() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    try {
      return HubConnection.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(HubConnection conn) async {
    await _storage.write(key: _key, value: jsonEncode(conn.toJson()));
  }

  Future<void> clear() async {
    await _storage.delete(key: _key);
  }
}
