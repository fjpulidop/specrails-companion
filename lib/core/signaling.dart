import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';

/// Compresses a string into a compact, QR-friendly token and back.
///
/// Format: a 1-char codec tag + unpadded base64url body.
///  - `D` = raw DEFLATE (RFC 1951), byte-compatible with the browser's
///    `CompressionStream('deflate-raw')` used by Specrails Desktop, so an offer
///    encoded on the desktop decodes here and our answer decodes there.
///  - `G` = gzip (accepted on decode for resilience if the desktop falls back).
///  - `R` = raw UTF-8 (used when DEFLATE would grow a tiny payload).
///
/// Mirrors `webrtc-prototype/doubleqr.html`.
class SignalCodec {
  static String encode(String text) {
    final raw = utf8.encode(text);
    final deflated = Deflate(raw).getBytes();
    if (deflated.length < raw.length) return 'D${_b64u(deflated)}';
    return 'R${_b64u(raw)}';
  }

  static String decode(String token) {
    final t = token.trim();
    if (t.isEmpty) throw const FormatException('empty signal token');
    final body = _unb64u(t.substring(1));
    switch (t[0]) {
      case 'D':
        return utf8.decode(Inflate(body).getBytes());
      case 'G':
        return utf8.decode(GZipDecoder().decodeBytes(body));
      case 'R':
        return utf8.decode(body);
      default:
        throw FormatException('unknown signal codec tag: ${t[0]}');
    }
  }

  static String _b64u(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List _unb64u(String s) {
    final pad = s.length % 4;
    return base64Url.decode(pad == 0 ? s : s + ('=' * (4 - pad)));
  }
}

/// The desktop's pairing offer, encoded into the FIRST QR (the one the user
/// scans). Carries the WebRTC offer SDP plus the desktop identity and a
/// single-use pairing secret used to authorize the device on connect.
class OfferPayload {
  final String? language;
  final int v;
  final String hubInstanceId;
  final String hubName;
  final String sdp;
  final String secret;

  const OfferPayload({
    this.language,
    this.v = 2,
    required this.hubInstanceId,
    required this.hubName,
    required this.sdp,
    required this.secret,
  });

  String encode() => SignalCodec.encode(jsonEncode({
        'language': language,
        'k': 'offer',
        'v': v,
        'hub': hubInstanceId,
        'name': hubName,
        'sdp': sdp,
        'sec': secret,
      }));

  /// Parses a scanned/pasted offer. Tolerates a `specrails://pair?o=<token>`
  /// wrapper as well as the bare token. Returns null if not a valid offer.
  static OfferPayload? tryParse(String raw) {
    try {
      var token = raw.trim();
      if (token.startsWith('specrails://')) {
        final uri = Uri.parse(token);
        token = uri.queryParameters['o'] ?? uri.queryParameters['d'] ?? '';
      }
      final m = jsonDecode(SignalCodec.decode(token)) as Map<String, dynamic>;
      if (m['k'] != 'offer' || m['sdp'] == null) return null;
      return OfferPayload(
        language: m['language'] is String ? m['language'] as String : null,
        v: (m['v'] ?? 2) as int,
        hubInstanceId: (m['hub'] ?? '') as String,
        hubName: (m['name'] ?? 'Specrails Desktop') as String,
        sdp: m['sdp'] as String,
        secret: (m['sec'] ?? '') as String,
      );
    } catch (_) {
      return null;
    }
  }
}

/// The companion's answer, encoded into the SECOND QR (the one the desktop
/// scans back with its webcam). Echoes the pairing secret so the desktop can
/// bind the answer to the offer session it issued.
class AnswerPayload {
  final int v;
  final String sdp;
  final String deviceName;
  final String platform;
  final String secret;

  const AnswerPayload({
    this.v = 2,
    required this.sdp,
    required this.deviceName,
    required this.platform,
    required this.secret,
  });

  String encode() => SignalCodec.encode(jsonEncode({
        'k': 'answer',
        'v': v,
        'sdp': sdp,
        'dev': deviceName,
        'plat': platform,
        'sec': secret,
      }));

  static AnswerPayload? tryParse(String raw) {
    try {
      final m = jsonDecode(SignalCodec.decode(raw.trim())) as Map<String, dynamic>;
      if (m['k'] != 'answer' || m['sdp'] == null) return null;
      return AnswerPayload(
        v: (m['v'] ?? 2) as int,
        sdp: m['sdp'] as String,
        deviceName: (m['dev'] ?? 'Mobile device') as String,
        platform: (m['plat'] ?? 'web') as String,
        secret: (m['sec'] ?? '') as String,
      );
    } catch (_) {
      return null;
    }
  }
}
