import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A paired Specrails Desktop identity. With the serverless WebRTC transport
/// there is no host/URL/cert to remember — pairing re-establishes a peer
/// connection by QR. We persist only the durable identity, the device bearer
/// token (the desktop's revocation handle), and the pairing secret (reused to
/// re-authorize a future reconnect).
class DesktopConnection {
  final String token;
  final String hubName;
  final String hubInstanceId;
  final String deviceId;
  final String secret;

  const DesktopConnection({
    required this.token,
    required this.hubName,
    required this.hubInstanceId,
    required this.deviceId,
    this.secret = '',
  });

  // FROZEN: 'hubName'/'hubInstanceId' field names — desktop pairing wire contract.
  Map<String, dynamic> toJson() => {
        'token': token,
        'hubName': hubName,
        'hubInstanceId': hubInstanceId,
        'deviceId': deviceId,
        'secret': secret,
      };

  static DesktopConnection fromJson(Map<String, dynamic> m) => DesktopConnection(
        token: (m['token'] ?? '') as String,
        hubName: (m['hubName'] ?? 'Specrails Desktop') as String,
        hubInstanceId: (m['hubInstanceId'] ?? '') as String,
        deviceId: (m['deviceId'] ?? '') as String,
        secret: (m['secret'] ?? '') as String,
      );

  DesktopConnection copyWith({String? token, String? hubName, String? hubInstanceId, String? deviceId, String? secret}) =>
      DesktopConnection(
        token: token ?? this.token,
        hubName: hubName ?? this.hubName,
        hubInstanceId: hubInstanceId ?? this.hubInstanceId,
        deviceId: deviceId ?? this.deviceId,
        secret: secret ?? this.secret,
      );
}

/// Persists the paired identity. Web uses flutter_secure_storage's
/// WebCrypto-backed localStorage; native uses the OS keychain/keystore.
class DesktopConnectionStore {
  static const _key = 'specrails-companion.desktop';

  final FlutterSecureStorage _storage;

  DesktopConnectionStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  Future<DesktopConnection?> load() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      // A pre-WebRTC (cert-pinned) pairing carried baseUrl/wsUrl/fingerprint and
      // has no usable transport now — treat it as not-paired so the user re-pairs
      // over WebRTC.
      if (m['baseUrl'] != null || m['token'] == null) return null;
      return DesktopConnection.fromJson(m);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(DesktopConnection conn) async {
    await _storage.write(key: _key, value: jsonEncode(conn.toJson()));
  }

  Future<void> clear() async {
    await _storage.delete(key: _key);
  }
}
