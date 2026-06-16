import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/signaling.dart';

void main() {
  group('SignalCodec', () {
    test('round-trips arbitrary text (empty, small, large, repetitive SDP)', () {
      final samples = [
        '',
        'hi',
        '{"a":1}',
        'v=0\r\no=- 4611731400430051336 2 IN IP4 127.0.0.1\r\n' * 40,
      ];
      for (final s in samples) {
        expect(SignalCodec.decode(SignalCodec.encode(s)), s);
      }
    });

    test('compresses a realistic SDP into a far smaller token', () {
      final sdp = 'a=candidate:1 1 udp 2122260223 192.168.1.50 54321 typ host\r\n' * 20;
      final token = SignalCodec.encode(sdp);
      expect(token.length, lessThan(sdp.length));
      expect(token[0], 'D'); // deflate was the smaller encoding
    });

    test('throws on an unknown codec tag', () {
      expect(() => SignalCodec.decode('Zabc'), throwsFormatException);
    });
  });

  group('OfferPayload', () {
    test('encode/parse round-trip', () {
      const o = OfferPayload(hubInstanceId: 'hub-1', hubName: 'Mac', sdp: 'v=0\r\nSDP', secret: 'sec');
      final p = OfferPayload.tryParse(o.encode())!;
      expect(p.hubInstanceId, 'hub-1');
      expect(p.hubName, 'Mac');
      expect(p.sdp, 'v=0\r\nSDP');
      expect(p.secret, 'sec');
    });

    test('parses a specrails://pair?o=<token> wrapper', () {
      const o = OfferPayload(hubInstanceId: 'h', hubName: 'N', sdp: 'S', secret: 'x');
      final p = OfferPayload.tryParse('specrails://pair?o=${o.encode()}');
      expect(p, isNotNull);
      expect(p!.hubInstanceId, 'h');
    });

    test('returns null on garbage or the wrong kind', () {
      expect(OfferPayload.tryParse('not a token'), isNull);
      const answer = AnswerPayload(sdp: 'a', deviceName: 'd', platform: 'web', secret: 's');
      expect(OfferPayload.tryParse(answer.encode()), isNull);
    });
  });

  group('AnswerPayload', () {
    test('encode/parse round-trip', () {
      const a = AnswerPayload(sdp: 'ANS', deviceName: 'iPhone', platform: 'web', secret: 's');
      final p = AnswerPayload.tryParse(a.encode())!;
      expect(p.sdp, 'ANS');
      expect(p.deviceName, 'iPhone');
      expect(p.platform, 'web');
      expect(p.secret, 's');
    });

    test('returns null when handed an offer token', () {
      const o = OfferPayload(hubInstanceId: 'h', hubName: 'n', sdp: 's', secret: 'x');
      expect(AnswerPayload.tryParse(o.encode()), isNull);
    });
  });
}
