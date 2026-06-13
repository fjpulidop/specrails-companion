import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/data/connection_manager.dart';

DesktopConnection _conn(String wsUrl) => DesktopConnection(
      baseUrl: 'https://127.0.0.1:9/',
      wsUrl: wsUrl,
      token: 't',
      fingerprint: '00',
      hubName: 'X',
      hubInstanceId: 'i',
      deviceId: 'd',
    );

void main() {
  test('connect never reports a false "online" on a failing socket, and ends offline', () async {
    // 127.0.0.1:9 (discard) refuses immediately → the TLS WS upgrade fails fast,
    // so `channel.ready` rejects and the manager must go connecting → offline
    // WITHOUT ever painting the old optimistic "online".
    final mgr = ConnectionManager(_conn('wss://127.0.0.1:9/mws'));
    final seen = <LinkState>[];
    final sub = mgr.linkState.listen(seen.add);
    mgr.connect();
    await Future.delayed(const Duration(milliseconds: 500));

    expect(seen, contains(LinkState.connecting));
    expect(
      seen.contains(LinkState.online),
      isFalse,
      reason: 'must not optimistically report online before the socket is proven live',
    );
    expect(seen.last, LinkState.offline);

    await sub.cancel();
    mgr.dispose();
  });

  test('dispose stops the retry loop (no online/offline churn after dispose)', () async {
    final mgr = ConnectionManager(_conn('wss://127.0.0.1:9/mws'));
    final seen = <LinkState>[];
    final sub = mgr.linkState.listen(seen.add);
    mgr.connect();
    await Future.delayed(const Duration(milliseconds: 300));
    mgr.dispose();
    final countAtDispose = seen.length;
    // Past the first backoff step — a leaked timer would add more transitions.
    await Future.delayed(const Duration(milliseconds: 1300));
    expect(seen.length, countAtDispose, reason: 'no reconnect attempts after dispose');
    await sub.cancel();
  });
}
