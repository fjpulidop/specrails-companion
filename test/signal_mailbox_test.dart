import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

// The signaling mailbox (web/signal.php), run by PHP's own server. Skipped
// where PHP is not installed. Uses dart:io directly: flutter_test stubs the
// `http` package's client.
void main() {
  final hasPhp = () {
    try {
      return Process.runSync('php', ['-v']).exitCode == 0;
    } catch (_) {
      return false;
    }
  }();
  final skip = hasPhp ? null : 'PHP is not installed';
  final port = 5800 + DateTime.now().microsecond % 90;
  late Process server;
  late Directory temp;
  late HttpClient client;

  Future<({int status, String text, String? retryAfter})> mailbox(String room, String slot, [String? body]) async {
    final uri = Uri.parse('http://127.0.0.1:$port/signal.php?room=$room&slot=$slot');
    final request = body == null ? await client.getUrl(uri) : await client.postUrl(uri);
    if (body != null) request.write(body);
    final response = await request.close();
    final text = await response.transform(const SystemEncoding().decoder).join();
    return (status: response.statusCode, text: text, retryAfter: response.headers.value('retry-after'));
  }

  setUpAll(() async {
    if (!hasPhp) return;
    HttpOverrides.global = null; // real sockets: the test binding blocks them by default
    client = HttpClient();
    temp = Directory.systemTemp.createTempSync('signal-');
    server = await Process.start('php', ['-d', 'sys_temp_dir=${temp.path}', '-S', '127.0.0.1:$port', '-t', 'web']);
    for (var i = 0; i < 50; i++) {
      try {
        await mailbox('device-0000', 'offer');
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    fail('php server did not start');
  });

  tearDownAll(() {
    if (!hasPhp) return;
    client.close(force: true);
    server.kill();
    temp.deleteSync(recursive: true);
  });

  test('hands a blob over once, per room and slot, and refuses rooms and slots that are not', () async {
    expect((await mailbox('device-0001', 'offer', 'OFFER')).status, 204);
    expect((await mailbox('device-0001', 'answer')).status, 204);
    expect((await mailbox('device-0001', 'offer')).text, 'OFFER');
    expect((await mailbox('device-0001', 'offer')).status, 204);
    expect((await mailbox('bad', 'offer')).status, 400);
    expect((await mailbox('..%2F..%2Fetc', 'offer')).status, 400);
    expect((await mailbox('device-0001', 'other')).status, 400);
  }, skip: skip);

  test('a pairing code\'s offer goes to whoever knows its room; guessing rooms is cut off', () async {
    const room = 'pair-RightRoomRightRoomRightRoom00';
    await mailbox(room, 'offer', 'DESKTOP_OFFER');
    expect((await mailbox(room, 'offer')).text, 'DESKTOP_OFFER');

    // Asking about pairing rooms with no offer is allowed 40 times in five minutes…
    for (var i = 0; i < 40; i++) {
      expect((await mailbox('pair-guess${i.toString().padLeft(4, '0')}guessguessguess', 'offer')).status, 204, reason: 'guess $i');
    }
    // …then refused, even for a room that does hold an offer.
    await mailbox(room, 'offer', 'DESKTOP_OFFER');
    final refused = await mailbox(room, 'offer');
    expect(refused.status, 429);
    expect(int.parse(refused.retryAfter!), inInclusiveRange(1, 300));

    // Nothing else is limited: Desktop waiting for the answer and leaving its
    // offer, and every paired device's reconnect.
    for (var i = 0; i < 60; i++) {
      expect((await mailbox(room, 'answer')).status, 204);
    }
    expect((await mailbox(room, 'offer', 'AGAIN')).status, 204);
    expect((await mailbox('device-0001', 'req', '1')).status, 204);
    expect((await mailbox('device-0001', 'req')).text, '1');
  }, skip: skip);
}
