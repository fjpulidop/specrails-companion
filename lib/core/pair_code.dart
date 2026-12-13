import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';

// Pairing with a short code (8 letters and digits), the phone's side of what Desktop computes in
// `server/mobile/mobile-pair-code.ts`. FROZEN: both sides must derive the same
// room, commitment and check number (pinned by the same vectors in both tests).
//
// The code only names a room in the public signaling mailbox. What makes the
// pairing safe is the 4-digit check: both sides derive it from this very
// connection (its two DTLS fingerprints) and a nonce each, the phone's
// committed before Desktop's is known, and the person confirms on Desktop that
// both screens show the same number.

List<int> _sha256(String text) => sha256.convert(utf8.encode(text)).bytes;

/// The symbols of a code: digits and capital letters, without the ones people
/// confuse (0/O, 1/I/L). FROZEN: Desktop makes its codes from the same.
const pairCodeAlphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
const pairCodeLength = 8;

/// `k7m2 9qxa`, `K7M2-9QXA` → `K7M29QXA`; null when it is not a code (eight
/// symbols of the alphabet, typed in either case and however spaced).
String? normalizePairCode(String raw) {
  final code = raw.replaceAll(RegExp(r'[\s\-.·]'), '').toUpperCase();
  return RegExp('^[$pairCodeAlphabet]{$pairCodeLength}\$').hasMatch(code) ? code : null;
}

/// The mailbox room of a code.
String pairRoom(String code) =>
    'pair-${base64Url.encode(_sha256('specrails-pair-v1:$code')).replaceAll('=', '').substring(0, 32)}';

/// A fresh nonce for one pairing.
String newPairNonce([Random? random]) {
  final source = random ?? Random.secure();
  return base64Url.encode(List.generate(16, (_) => source.nextInt(256))).replaceAll('=', '');
}

/// What the phone sends first: the hash of its nonce.
String pairCommit(String phoneNonce) =>
    _sha256('specrails-pair-commit-v1:$phoneNonce').map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// The DTLS certificate fingerprint an SDP carries, normalized; null when it has none.
String? sdpFingerprint(String sdp) {
  final match = RegExp(r'^a=fingerprint:sha-256\s+([0-9A-Fa-f:]{95})\s*$', multiLine: true).firstMatch(sdp);
  return match?.group(1)!.toUpperCase();
}

/// The 4-digit number both screens show.
String pairCheck({
  required String offerFingerprint,
  required String answerFingerprint,
  required String desktopNonce,
  required String phoneNonce,
}) {
  final d = _sha256('specrails-pair-check-v1\n$offerFingerprint\n$answerFingerprint\n$desktopNonce\n$phoneNonce');
  // The first four bytes as an unsigned big-endian number (kept below 2^53 for the web).
  final n = d[0] * 16777216 + d[1] * 65536 + d[2] * 256 + d[3];
  return (n % 10000).toString().padLeft(4, '0');
}

/// `K7M29QXA` → `K7M2 9QXA`, `4821` → `48 21`.
String inHalves(String digits) {
  final half = (digits.length / 2).ceil();
  return '${digits.substring(0, half)} ${digits.substring(half)}';
}

// ── Reconnecting: Desktop proves who it is before we send our token ─────────
//
// A reconnect goes through the public mailbox, and the token is what
// authorizes it. Whoever controls the mailbox could hand us an offer of their
// own to collect that token. So we first ask the other side to prove it holds
// the pairing's key over this very connection (see Desktop's
// `mobile-pair-code.ts`): an HMAC, keyed with the hash of our token, of the
// connection's two DTLS fingerprints and a nonce from each side.

/// The proof Desktop must send. FROZEN: Desktop computes the same.
String reconnectProof({
  required String token,
  required String offerFingerprint,
  required String answerFingerprint,
  required String phoneNonce,
  required String desktopNonce,
}) {
  // Desktop keeps only the hash of the token: that hash (as hex text) is the key.
  final key = utf8.encode(sha256.convert(utf8.encode(token)).toString());
  return Hmac(sha256, key)
      .convert(utf8.encode('specrails-reconnect-v1\n$offerFingerprint\n$answerFingerprint\n$phoneNonce\n$desktopNonce'))
      .toString();
}

/// Whether [proof] is Desktop's proof for this connection. Compared in
/// constant time.
bool isReconnectProof(Object? proof, {required String token, required String offerSdp, required String answerSdp, required String phoneNonce, required Object? desktopNonce}) {
  final offerFingerprint = sdpFingerprint(offerSdp);
  final answerFingerprint = sdpFingerprint(answerSdp);
  if (proof is! String || desktopNonce is! String || desktopNonce.isEmpty || offerFingerprint == null || answerFingerprint == null) return false;
  final expected = reconnectProof(token: token, offerFingerprint: offerFingerprint, answerFingerprint: answerFingerprint, phoneNonce: phoneNonce, desktopNonce: desktopNonce);
  if (proof.length != expected.length) return false;
  var diff = 0;
  for (var i = 0; i < expected.length; i++) {
    diff |= proof.codeUnitAt(i) ^ expected.codeUnitAt(i);
  }
  return diff == 0;
}
