import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/qr_payload.dart';

void main() {
  group('QrPayload.tryParse', () {
    final sample = {
      'v': 1,
      // FROZEN: 'hub'/'name' QR payload field names — desktop pairing wire contract
      'hub': 'hub-1',
      'name': 'Mac',
      'addrs': ['192.168.1.10', '10.0.0.5'],
      'port': 4202,
      'fp': 'ABCDEF',
      'secret': 'sec',
      'claimId': 'cid',
      'exp': 123,
    };

    test('parses raw JSON', () {
      final qr = QrPayload.tryParse(jsonEncode(sample));
      expect(qr, isNotNull);
      expect(qr!.hubName, 'Mac');
      expect(qr.addrs, ['192.168.1.10', '10.0.0.5']);
      expect(qr.port, 4202);
      expect(qr.fingerprint, 'abcdef'); // lowercased
      expect(qr.secret, 'sec');
      expect(qr.claimId, 'cid');
    });

    test('parses a specrails://pair?d=<base64url> deep link', () {
      final d = base64Url.encode(utf8.encode(jsonEncode(sample))).replaceAll('=', '');
      final qr = QrPayload.tryParse('specrails://pair?d=$d');
      expect(qr, isNotNull);
      expect(qr!.hubInstanceId, 'hub-1');
    });

    test('returns null on garbage or missing fields', () {
      expect(QrPayload.tryParse('not json'), isNull);
      expect(QrPayload.tryParse(jsonEncode({'v': 1, 'name': 'x'})), isNull);
    });
  });
}
