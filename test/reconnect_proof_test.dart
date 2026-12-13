import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/core/pair_code.dart';
import 'package:specrails_companion/data/reconnect_controller.dart';
import 'package:specrails_companion/data/signaling_reconnect.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'connection_manager_test.dart' show FakeTransport;

final fpA = List.generate(32, (i) => (i + 16).toRadixString(16).toUpperCase()).join(':');
final fpB = List.generate(32, (i) => (i + 80).toRadixString(16).toUpperCase()).join(':');
String sdpWith(String fingerprint) => 'v=0\r\na=fingerprint:sha-256 $fingerprint\r\na=setup:active\r\n';
const token = 'device-token-0001';

/// Runs the handshake on a fake channel; [desktop] answers each frame the phone sends.
Future<({Object? outcome, FakeTransport channel, int verified})> reconnect({
  required List<Map<String, dynamic>> Function(Map<String, dynamic> frame) desktop,
  bool requireProof = false,
  bool open = true,
}) async {
  final channel = FakeTransport(open: open);
  var verified = 0;
  var seen = 0;
  final pump = Stream<void>.periodic(const Duration(milliseconds: 2)).listen((_) {
    while (seen < channel.sent.length) {
      for (final reply in desktop(channel.sent[seen++])) {
        channel.emit(reply);
      }
    }
  });
  Object? outcome;
  try {
    outcome = await reconnectHandshake(
      channel,
      token: token,
      deviceName: 'iPhone',
      platform: 'ios',
      secret: '',
      offerSdp: sdpWith(fpA),
      answerSdp: sdpWith(fpB),
      requireProof: requireProof,
      onVerifies: () => verified++,
      legacyWait: const Duration(milliseconds: 60),
      proofWait: const Duration(milliseconds: 120),
      welcomeWait: const Duration(milliseconds: 600),
    );
  } catch (e) {
    outcome = e;
  } finally {
    await pump.cancel();
  }
  return (outcome: outcome, channel: channel, verified: verified);
}

/// The paired Desktop: proves itself with the pairing's key, then welcomes a hello that carries the token.
List<Map<String, dynamic>> realDesktop(Map<String, dynamic> frame, {String key = token, List<String> features = const ['ping', 'auth']}) {
  if (frame['type'] == 'auth_start') {
    const desktopNonce = 'ZGVza3RvcC1ub25jZS0wMQ';
    return [
      {'type': 'auth_proof', 'n': desktopNonce, 'p': reconnectProof(token: key, offerFingerprint: fpA, answerFingerprint: fpB, phoneNonce: frame['n'] as String, desktopNonce: desktopNonce)},
    ];
  }
  if (frame['type'] == 'hello') {
    return [frame['token'] == token ? {'type': 'welcome', 'deviceId': 'dev-1', 'token': token, 'features': features} : {'type': 'pair_denied'}];
  }
  return [];
}

bool sentToken(FakeTransport channel) => channel.sent.any((f) => f['type'] == 'hello' || f.containsValue(token));

void main() {
  // FROZEN vector: Desktop's test (mobile-pair-code.test.ts) pins the same value.
  test('the proof matches the value Desktop computes', () {
    expect(
      reconnectProof(token: token, offerFingerprint: fpA, answerFingerprint: fpB, phoneNonce: 'cGhvbmUtbm9uY2UtMDAwMQ', desktopNonce: 'ZGVza3RvcC1ub25jZS0wMQ'),
      '5cae498cfefed461fcd018e19b27fb486cb7a81acbf4a6b0b759a8e18ef16d7e',
    );
  });

  test('the paired Desktop proves itself, and only then gets the token', () async {
    final r = await reconnect(desktop: realDesktop);
    expect(r.outcome, isTrue);
    expect(r.channel.sent.map((f) => f['type']).toList(), ['auth_start', 'hello']);
    expect(r.channel.sent[0].containsValue(token), isFalse);
    expect(r.channel.sent[1]['token'], token);
    // The welcome says this Desktop proves itself: remembered for next time.
    expect(r.verified, 1);
  });

  test('someone in the middle never gets the token', () async {
    // A proof made with another key (they do not hold the pairing's).
    final wrongKey = await reconnect(desktop: (f) => realDesktop(f, key: 'another-token'), requireProof: true);
    expect(wrongKey.outcome, isFalse);
    expect(sentToken(wrongKey.channel), isFalse);

    // A real proof replayed from another connection (other fingerprints).
    final replayed = await reconnect(
      desktop: (f) => f['type'] == 'auth_start'
          ? [{'type': 'auth_proof', 'n': 'ZGVza3RvcC1ub25jZS0wMQ', 'p': reconnectProof(token: token, offerFingerprint: fpB, answerFingerprint: fpA, phoneNonce: f['n'] as String, desktopNonce: 'ZGVza3RvcC1ub25jZS0wMQ')}]
          : [],
    );
    expect(replayed.outcome, isFalse);
    expect(sentToken(replayed.channel), isFalse);

    // A malformed proof, even to a phone that would accept an older Desktop.
    final malformed = await reconnect(desktop: (f) => f['type'] == 'auth_start' ? [{'type': 'auth_proof', 'n': 7, 'p': null}] : []);
    expect(malformed.outcome, isFalse);
    expect(sentToken(malformed.channel), isFalse);

    // Pretending to be an older Desktop, to a phone whose Desktop proved itself before.
    final downgrade = await reconnect(desktop: (f) => f['type'] == 'auth_start' ? [{'type': 'auth_none'}] : [{'type': 'welcome'}], requireProof: true);
    expect(downgrade.outcome, isFalse);
    expect(sentToken(downgrade.channel), isFalse);
    final silent = await reconnect(desktop: (f) => f['type'] == 'hello' ? [{'type': 'welcome'}] : [], requireProof: true);
    expect(silent.outcome, isFalse);
    expect(sentToken(silent.channel), isFalse);

    // A welcome nobody asked for does not count as connected.
    final eager = await reconnect(desktop: (f) => [{'type': 'welcome', 'features': ['auth']}], requireProof: true);
    expect(eager.outcome, isFalse);
    expect(eager.verified, 0);
  });

  test('an older Desktop, which cannot prove itself, still reconnects a phone that never saw it do so', () async {
    List<Map<String, dynamic>> older(Map<String, dynamic> f) => f['type'] == 'hello' ? [{'type': 'welcome', 'deviceId': 'dev-1', 'features': ['ping']}] : [];
    // It ignores the question: after a moment the phone goes on as before.
    final ignores = await reconnect(desktop: older);
    expect(ignores.outcome, isTrue);
    expect(ignores.channel.sent.map((f) => f['type']).toList(), ['auth_start', 'hello']);
    expect(ignores.verified, 0);
    // A newer Desktop that has no key for this device says so at once.
    final says = await reconnect(desktop: (f) => f['type'] == 'auth_start' ? [{'type': 'auth_none'}] : older(f));
    expect(says.outcome, isTrue);
  });

  test('a Desktop that no longer knows the device denies it; a channel that closes fails', () async {
    final denied = await reconnect(desktop: (f) => f['type'] == 'auth_start' ? [{'type': 'auth_none'}] : [{'type': 'pair_denied'}]);
    expect(denied.outcome, isA<ReconnectDenied>());

    final channel = FakeTransport();
    final closing = reconnectHandshake(channel, token: token, deviceName: 'iPhone', platform: 'ios', secret: '', offerSdp: sdpWith(fpA), answerSdp: sdpWith(fpB));
    channel.emitState(PeerState.closed);
    expect(await closing, isFalse);
  });

  test('waits for the channel to open before asking', () async {
    final channel = FakeTransport(open: false);
    final run = reconnectHandshake(channel, token: token, deviceName: 'iPhone', platform: 'ios', secret: '', offerSdp: sdpWith(fpA), answerSdp: sdpWith(fpB), legacyWait: const Duration(milliseconds: 30), welcomeWait: const Duration(milliseconds: 300));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(channel.sent, isEmpty);
    channel.open = true;
    channel.emitState(PeerState.connected);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(channel.sent.map((f) => f['type']).toList(), ['auth_start', 'hello']);
    channel.emit({'type': 'welcome'});
    expect(await run, isTrue);
  });

  test('a pairing remembers that its Desktop proves itself, also from an older stored one', () {
    const paired = DesktopConnection(token: 't', hubName: 'Mac', hubInstanceId: 'hub', deviceId: 'dev', verifies: true);
    expect(DesktopConnection.fromJson(paired.toJson()).verifies, isTrue);
    expect(DesktopConnection.fromJson({'token': 't', 'hubInstanceId': 'hub', 'deviceId': 'dev'}).verifies, isFalse);
    expect(paired.copyWith(hubName: 'Other').verifies, isTrue);
    expect(const DesktopConnection(token: 't', hubName: 'Mac', hubInstanceId: 'hub', deviceId: 'dev').copyWith(verifies: true).verifies, isTrue);
  });
}
