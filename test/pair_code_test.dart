import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_scanner/mobile_scanner.dart' show BarcodeCapture, MobileScannerErrorCode, MobileScannerPlatform, MobileScannerViewAttributes, StartOptions, TorchState;
import 'package:specrails_companion/core/pair_code.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/code_pairing_service.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'package:specrails_companion/features/pairing/pairing_screen.dart';
import 'connection_manager_test.dart' show FakeTransport;

final fpA = List.generate(32, (i) => (i + 16).toRadixString(16).toUpperCase()).join(':');
final fpB = List.generate(32, (i) => (i + 80).toRadixString(16).toUpperCase()).join(':');
String sdpWith(String fingerprint) => 'v=0\r\na=group:BUNDLE 0\r\na=fingerprint:sha-256 $fingerprint\r\na=setup:active\r\n';

/// companion-signal.php: one blob per room and slot, handed over once.
class Mailbox {
  final store = <String, String>{};
  final posts = <String, String>{};
  int status = 0; // non-zero: every request fails with it
  late final client = MockClient((req) async {
    if (status != 0) return http.Response('', status);
    final key = '${req.url.queryParameters['room']}:${req.url.queryParameters['slot']}';
    if (req.method == 'POST') {
      posts[key] = req.body;
      return http.Response('', 204);
    }
    final value = store.remove(key);
    return value == null ? http.Response('', 204) : http.Response(value, 200);
  });
}

/// A camera whose permission nobody has answered yet.
class _SlowCamera extends MobileScannerPlatform {
  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) => Completer<MobileScannerViewAttributes>().future;
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

/// Desktop on the other end of the channel: answers the commitment with its
/// nonce, then the hello with [outcome] (null: says nothing).
class Desktop {
  final FakeTransport transport = FakeTransport();
  final String nonce;
  Map<String, dynamic>? Function(Map<String, dynamic> hello)? outcome;
  final bool askStillThere;
  Map<String, dynamic>? pendingWelcome;
  Desktop({this.nonce = 'ZGVza3RvcC1ub25jZS0wMQ', this.outcome, this.askStillThere = true});

  /// Plays Desktop's part as frames arrive.
  void serve() {
    var seen = 0;
    Timer.periodic(const Duration(milliseconds: 2), (timer) {
      if (transport.disposed) return timer.cancel();
      while (seen < transport.sent.length) {
        final frame = transport.sent[seen++];
        if (frame['type'] == 'pair_start') transport.emit({'type': 'pair_nonce', 'n': nonce});
        if (frame['type'] == 'hello') {
          final reply = outcome?.call(frame);
          if (reply == null) continue;
          // Before a welcome, Desktop asks whether the phone is still there.
          if (reply['type'] == 'welcome' && askStillThere) {
            pendingWelcome = reply;
            transport.emit({'type': 'pair_confirm'});
          } else {
            transport.emit(reply);
          }
        }
        if (frame['type'] == 'pair_ack' && pendingWelcome != null) {
          transport.emit(pendingWelcome!);
          pendingWelcome = null;
        }
      }
    });
  }
}

CodePairingSession session(Mailbox mailbox, Desktop desktop, {String code = 'K7M29QXA', Duration offerWait = const Duration(milliseconds: 60), Duration confirmWait = const Duration(seconds: 5), Future<String> Function(String)? accept}) =>
    CodePairingSession.over(
      desktop.transport,
      accept ?? (_) async => sdpWith(fpB),
      code: code,
      deviceName: 'iPhone de Javi',
      platform: 'ios',
      client: mailbox.client,
      offerWait: offerWait,
      offerPoll: const Duration(milliseconds: 20),
      openWait: const Duration(milliseconds: 200),
      confirmWait: confirmWait,
    );

Matcher failsWith(CodePairingFailure failure) => throwsA(isA<CodePairingException>().having((e) => e.failure, 'failure', failure));

void main() {
  group('what both sides derive', () {
    // FROZEN vectors: Desktop's test (mobile-pair-code.test.ts) pins the same values.
    test('room, commitment and check match the values Desktop computes', () {
      expect(pairRoom('K7M29QXA'), 'pair-0Wb-fSm4gR3wZvyG_l_Thn_BpTkxIFUv');
      expect(pairCommit('cGhvbmUtbm9uY2UtMDAwMQ'), '1d207f71f4190a6d8ab7eaf55a642638e1b082ec067bd9796bbaeeafcc6f87d9');
      expect(pairCheck(offerFingerprint: fpA, answerFingerprint: fpB, desktopNonce: 'ZGVza3RvcC1ub25jZS0wMQ', phoneNonce: 'cGhvbmUtbm9uY2UtMDAwMQ'), '0109');
    });

    test('a typed code is eight letters and digits, in either case and however spaced', () {
      expect(normalizePairCode('K7M29QXA'), 'K7M29QXA');
      expect(normalizePairCode(' k7m2 9qxa '), 'K7M29QXA');
      expect(normalizePairCode('K7M2-9QXA'), 'K7M29QXA');
      // Too short, too long, or with a symbol no code has (0, O, 1, I, L).
      expect(normalizePairCode('K7M29QX'), isNull);
      expect(normalizePairCode('K7M29QXAB'), isNull);
      expect(normalizePairCode('K7M29QX0'), isNull);
      expect(normalizePairCode('K7M29QXO'), isNull);
      expect(normalizePairCode('K7M29QX1'), isNull);
      expect(normalizePairCode('K7M29QXI'), isNull);
      expect(normalizePairCode('K7M29QXL'), isNull);
      // Six digits, as an earlier build showed, are not a code any more.
      expect(normalizePairCode('483' '921'), isNull);
      // The long code an older Desktop copies is not one.
      expect(normalizePairCode('RAbc123def456ghi789'), isNull);
      expect(pairCodeAlphabet.length, 31);
    });

    test('the code field shows capitals as typed, and leaves a pasted long code alone', () {
      TextEditingValue typed(String text) => pairCodeInput.formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)));
      expect(typed('k7m2 9qxa').text, 'K7M2 9QXA');
      expect(typed('k7m2 9qxa').selection.baseOffset, 9);
      expect(typed('RAbc123def456ghi789').text, 'RAbc123def456ghi789');
    });

    test('nonces are fresh, and fit what Desktop accepts', () {
      final nonces = {for (var i = 0; i < 50; i++) newPairNonce()};
      expect(nonces.length, 50);
      for (final nonce in nonces) {
        expect(RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(nonce), isTrue);
      }
    });

    test('reads the fingerprint of an SDP, and none from one without it', () {
      expect(sdpFingerprint(sdpWith(fpA.toLowerCase())), fpA);
      expect(sdpFingerprint('v=0\r\na=setup:active\r\n'), isNull);
    });

    test('shows numbers in two halves', () {
      expect(inHalves('K7M29QXA'), 'K7M2 9QXA');
      expect(inHalves('4821'), '48 21');
    });
  });

  group('pairing with a code', () {
    test('takes the offer of the code, answers it, shows the number Desktop derives and pairs when Desktop welcomes', () async {
      final mailbox = Mailbox();
      final room = pairRoom('K7M29QXA');
      mailbox.store['$room:offer'] = jsonEncode({'v': 1, 'sdp': sdpWith(fpA), 'hub': 'hub-1', 'name': 'MacBook de Javi'});
      final desktop = Desktop(outcome: (_) => {'type': 'welcome', 'deviceId': 'dev-9', 'token': 'tok-9', 'hubName': 'MacBook de Javi', 'hubInstanceId': 'hub-1'})..serve();
      String? shown;
      String? shownHub;
      final conn = await session(mailbox, desktop).run(onCheck: (check, hub) { shown = check; shownHub = hub; });

      expect(conn.deviceId, 'dev-9');
      expect(conn.token, 'tok-9');
      expect(conn.hubInstanceId, 'hub-1');
      expect(conn.hubName, 'MacBook de Javi');
      expect(shownHub, 'MacBook de Javi');
      // The answer went to the code's room, and nothing but the SDP.
      expect(jsonDecode(mailbox.posts['$room:answer']!), {'sdp': sdpWith(fpB)});
      // Commitment first, then the hello that reveals the committed nonce.
      final start = desktop.transport.sent.firstWhere((f) => f['type'] == 'pair_start');
      final hello = desktop.transport.sent.firstWhere((f) => f['type'] == 'hello');
      expect(desktop.transport.sent.indexOf(start), lessThan(desktop.transport.sent.indexOf(hello)));
      expect(pairCommit(hello['pairNonce'] as String), start['c']);
      expect(hello['deviceName'], 'iPhone de Javi');
      expect(hello['platform'], 'ios');
      // A code pairing carries no token or secret of an earlier pairing.
      expect(hello.containsKey('token'), isFalse);
      expect(hello.containsKey('sec'), isFalse);
      // The number is the one Desktop derives from the same fingerprints and nonces.
      expect(shown, pairCheck(offerFingerprint: fpA, answerFingerprint: fpB, desktopNonce: desktop.nonce, phoneNonce: hello['pairNonce'] as String));
      // The code never leaves the phone.
      expect(mailbox.posts.toString().contains('K7M29QXA'), isFalse);
      // It answered Desktop's "still there?" before the welcome.
      expect(desktop.transport.sent.where((f) => f['type'] == 'pair_ack').length, 1);
    });

    test('cancelling while Desktop asks tells Desktop first, then closes', () async {
      final mailbox = Mailbox()..store['${pairRoom('K7M29QXA')}:offer'] = jsonEncode({'sdp': sdpWith(fpA)});
      final desktop = Desktop()..serve();
      final pairing = session(mailbox, desktop);
      final shown = Completer<void>();
      final run = pairing.run(onCheck: (_, _) => shown.complete());
      final failed = expectLater(run, failsWith(CodePairingFailure.declined));
      await shown.future;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await pairing.abort();
      expect(desktop.transport.sent.last, {'type': 'pair_cancel'});
      expect(desktop.transport.disposed, isTrue);
      await failed;

      // Before the hello there is nobody to tell.
      final early = session(Mailbox(), Desktop());
      await early.abort();
      expect((early.transport as FakeTransport).sent, isEmpty);
    });

    test('waits a little for the offer Desktop leaves again', () async {
      final mailbox = Mailbox();
      final desktop = Desktop(outcome: (_) => {'type': 'welcome', 'deviceId': 'd', 'token': 't'})..serve();
      Timer(const Duration(milliseconds: 500), () => mailbox.store['${pairRoom('K7M29QXA')}:offer'] = jsonEncode({'sdp': sdpWith(fpA)}));
      final conn = await session(mailbox, desktop, offerWait: const Duration(seconds: 5)).run(onCheck: (_, _) {});
      expect(conn.deviceId, 'd');
    });

    test('a code no Desktop shows is "not valid or expired"; an unreachable mailbox is "no connection"', () async {
      final mailbox = Mailbox();
      await expectLater(session(mailbox, Desktop()).run(onCheck: (_, _) {}), failsWith(CodePairingFailure.unknownCode));
      mailbox.status = 503;
      await expectLater(session(mailbox, Desktop()).run(onCheck: (_, _) {}), failsWith(CodePairingFailure.offline));
      // The mailbox cuts off an address that keeps trying codes: say so at once.
      mailbox.status = 429;
      await expectLater(session(mailbox, Desktop(), offerWait: const Duration(seconds: 30)).run(onCheck: (_, _) {}).timeout(const Duration(seconds: 2)), failsWith(CodePairingFailure.tooManyAttempts));
    });

    test('a Desktop that declines, or closes the connection, is "declined"; one that never answers the hello is "unconfirmed"', () async {
      Mailbox withOffer() => Mailbox()..store['${pairRoom('K7M29QXA')}:offer'] = jsonEncode({'sdp': sdpWith(fpA)});
      await expectLater(session(withOffer(), Desktop(outcome: (_) => {'type': 'pair_denied'})..serve()).run(onCheck: (_, _) {}), failsWith(CodePairingFailure.declined));

      final closing = Desktop()..serve();
      String? shown;
      final run = session(withOffer(), closing).run(onCheck: (check, _) { shown = check; closing.transport.emitState(PeerState.closed); });
      await expectLater(run, failsWith(CodePairingFailure.declined));
      expect(shown, isNotNull);

      await expectLater(session(withOffer(), Desktop()..serve(), confirmWait: const Duration(milliseconds: 80)).run(onCheck: (_, _) {}), failsWith(CodePairingFailure.unconfirmed));
    });

    test('never shows a number it cannot bind to the connection', () async {
      Mailbox withOffer(String sdp) => Mailbox()..store['${pairRoom('K7M29QXA')}:offer'] = jsonEncode({'sdp': sdp});
      var shown = 0;
      // An offer or an answer without a fingerprint.
      await expectLater(session(withOffer('v=0'), Desktop()..serve()).run(onCheck: (_, _) => shown++), failsWith(CodePairingFailure.noCheck));
      await expectLater(session(withOffer(sdpWith(fpA)), Desktop()..serve(), accept: (_) async => 'v=0').run(onCheck: (_, _) => shown++), failsWith(CodePairingFailure.noCheck));
      // A Desktop that answers the commitment with a refusal.
      final refusing = Desktop();
      Timer.periodic(const Duration(milliseconds: 2), (timer) {
        if (refusing.transport.disposed) return timer.cancel();
        if (refusing.transport.sent.any((f) => f['type'] == 'pair_start')) {
          refusing.transport.emit({'type': 'pair_denied'});
          timer.cancel();
        }
      });
      await expectLater(session(withOffer(sdpWith(fpA)), refusing).run(onCheck: (_, _) => shown++), failsWith(CodePairingFailure.noCheck));
      expect(shown, 0);
      // The hello was never sent: nothing asked the person on Desktop.
      expect(refusing.transport.sent.any((f) => f['type'] == 'hello'), isFalse);
    });

    test('a connection that cannot be made is "could not connect"', () async {
      final mailbox = Mailbox()..store['${pairRoom('K7M29QXA')}:offer'] = jsonEncode({'sdp': sdpWith(fpA)});
      await expectLater(session(mailbox, Desktop(), accept: (_) async => throw StateError('no webrtc')).run(onCheck: (_, _) {}), failsWith(CodePairingFailure.noConnection));
      final never = Desktop();
      never.transport.open = false;
      final mailbox2 = Mailbox()..store['${pairRoom('K7M29QXA')}:offer'] = jsonEncode({'sdp': sdpWith(fpA)});
      await expectLater(session(mailbox2, never).run(onCheck: (_, _) {}), failsWith(CodePairingFailure.noConnection));
    });

    test('every way it ends has its own words', () {
      final messages = {for (final failure in CodePairingFailure.values) codePairingMessage(CodePairingException(failure))};
      expect(messages.length, CodePairingFailure.values.length);
      for (final message in messages) {
        expect(message.length, greaterThan(20));
      }
      expect(codePairingMessage(StateError('x')), contains('x'));
    });
  });

  test('why the camera shows nothing is said in every language, without a word of the browser', () {
    final said = {for (final code in MobileScannerErrorCode.values) cameraMessage(code)};
    expect(said, hasLength(3));
    for (final language in translations.keys) {
      expect(said.map((words) => translations[language]![words]).toSet(), allOf(hasLength(3), isNot(contains(null))), reason: language);
    }
    expect(cameraMessage(MobileScannerErrorCode.unsupported), isNot(contains('Retry')));
  });

  testWidgets('a camera that takes more than a moment to open says so', (tester) async {
    final real = MobileScannerPlatform.instance;
    MobileScannerPlatform.instance = _SlowCamera();
    addTearDown(() => MobileScannerPlatform.instance = real);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: buildAppTheme(), home: const PairingScreen())));
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('Opening the camera…'), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Opening the camera…'), findsOneWidget);
  });

  testWidgets('on its side the page has none of its words under the notch, nor where the system draws', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(844, 390)
      ..padding = const FakeViewPadding(left: 47, right: 47, bottom: 21);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: buildAppTheme(), home: const PairingScreen())));
    await tester.pumpAndSettle();
    final words = find.descendant(of: find.byType(PairingScreen), matching: find.byType(RichText));
    expect(words, findsAtLeastNWidgets(4));
    for (final one in words.evaluate()) {
      final place = tester.getRect(find.byWidget(one.widget));
      expect((place.left >= 47, place.right <= 844 - 47, place.bottom <= 390 - 21), (true, true, true), reason: (one.widget as RichText).text.toPlainText());
    }
    // It has no camera to scan with.
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
