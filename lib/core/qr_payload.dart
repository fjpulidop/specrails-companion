import 'dart:convert';

/// Parsed pairing QR. Mirrors the server's `QrPayload` (server/mobile/mobile-types.ts).
class QrPayload {
  final int v;
  final String hubInstanceId;
  final String hubName;
  final List<String> addrs;
  final int port;
  final String fingerprint;
  final String secret;
  final String claimId;
  final int exp;

  QrPayload({
    required this.v,
    required this.hubInstanceId,
    required this.hubName,
    required this.addrs,
    required this.port,
    required this.fingerprint,
    required this.secret,
    required this.claimId,
    required this.exp,
  });

  /// Accepts either the raw JSON or a `specrails://pair?d=<base64url-json>` URI.
  static QrPayload? tryParse(String raw) {
    try {
      String jsonStr = raw.trim();
      if (jsonStr.startsWith('specrails://')) {
        final uri = Uri.parse(jsonStr);
        final d = uri.queryParameters['d'];
        if (d == null) return null;
        jsonStr = utf8.decode(base64Url.decode(_pad(d)));
      }
      final m = jsonDecode(jsonStr) as Map<String, dynamic>;
      if (m['fp'] == null || m['secret'] == null || m['claimId'] == null) return null;
      return QrPayload(
        v: (m['v'] ?? 1) as int,
        // FROZEN: 'hub'/'name' QR payload field names — desktop pairing wire contract, do not rename
        hubInstanceId: (m['hub'] ?? '') as String,
        hubName: (m['name'] ?? 'Specrails Desktop') as String,
        addrs: ((m['addrs'] ?? []) as List).map((e) => e.toString()).toList(),
        port: (m['port'] ?? 4202) as int,
        fingerprint: (m['fp'] as String).toLowerCase(),
        secret: m['secret'] as String,
        claimId: m['claimId'] as String,
        exp: (m['exp'] ?? 0) as int,
      );
    } catch (_) {
      return null;
    }
  }

  static String _pad(String s) {
    final mod = s.length % 4;
    return mod == 0 ? s : s + '=' * (4 - mod);
  }
}
