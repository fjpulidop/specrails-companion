import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:specrails_companion/data/signaling_reconnect.dart';

void main() {
  test(
    'failed request publication surfaces immediately instead of waiting for an offer',
    () async {
      final reconnect = SignalingReconnect(
        room: 'device-1',
        deviceName: 'Phone',
        platform: 'web',
        token: 't',
        client: MockClient((_) async => http.Response('', 503)),
      );
      await expectLater(reconnect.attempt(), throwsStateError);
      reconnect.close();
    },
  );

  test(
    'returns null when the desktop never posts an offer (it is offline)',
    () async {
      final mock = MockClient((req) async => http.Response('', 204));
      final r = SignalingReconnect(
        room: 'dev-1',
        deviceName: 'iPhone',
        platform: 'web',
        token: 't',
        signalBase: 'http://h/companion-signal.php',
        client: mock,
      );
      expect(
        await r.attempt(timeout: const Duration(milliseconds: 60)),
        isNull,
      );
      r.close();
    },
  );

  test('drops a reconnect request into the mailbox', () async {
    final postedSlots = <String>[];
    final mock = MockClient((req) async {
      if (req.method == 'POST') {
        postedSlots.add(req.url.queryParameters['slot'] ?? '');
      }
      expect(req.url.queryParameters['room'], 'dev-1');
      return http.Response('', 204);
    });
    final r = SignalingReconnect(
      room: 'dev-1',
      deviceName: 'x',
      platform: 'web',
      token: 't',
      signalBase: 'http://h/companion-signal.php',
      client: mock,
    );
    await r.attempt(timeout: const Duration(milliseconds: 60));
    expect(postedSlots, contains('req'));
    r.close();
  });
}
