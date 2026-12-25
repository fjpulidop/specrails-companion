import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/reconnect_controller.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'connection_manager_test.dart' show FakeTransport;

void main() {
  testWidgets(
    'Desktop restart reconnects without reopening Companion and restores subscriptions',
    (tester) async {
      final session = ConnectionManager();
      final original = FakeTransport();
      session.adopt(original);
      session.subscribe({'project'}, {'missions'});
      final replacement = FakeTransport();
      var attempts = 0;
      final controller = ReconnectController(
        session: session,
        cancel: () {},
        firstDelay: const Duration(milliseconds: 10),
        delays: const [Duration(milliseconds: 10), Duration(milliseconds: 20)],
        connect: () async {
          attempts++;
          return attempts < 3 ? null : replacement;
        },
      );
      original.emitState(PeerState.closed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(attempts, 1);
      await tester.pump(const Duration(milliseconds: 10));
      expect(attempts, 2);
      await tester.pump(const Duration(milliseconds: 20));
      expect(session.isOnline, isTrue);
      expect(replacement.sent.singleWhere((frame) => frame['type'] == 'subscribe')['topics'], ['missions']);
      controller.dispose();
      session.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'concurrent retry requests do not overlap and stale identity cannot adopt',
    (tester) async {
      final session = ConnectionManager();
      final pending = Completer<PeerTransport?>();
      var attempts = 0;
      final controller = ReconnectController(
        session: session,
        cancel: () {},
        connect: () {
          attempts++;
          return pending.future;
        },
      );
      final first = controller.retryNow();
      await controller.retryNow();
      expect(attempts, 1);
      controller.dispose();
      final stale = FakeTransport();
      pending.complete(stale);
      await first;
      expect(stale.disposed, isTrue);
      expect(session.isOnline, isFalse);
      session.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'foreground probes bypass a stale online state before reconnecting',
    (tester) async {
      final session = ConnectionManager();
      session.adopt(FakeTransport());
      var attempts = 0;
      final controller = ReconnectController(
        session: session,
        cancel: () {},
        checkHealth: () async => false,
        connect: () async {
          attempts++;
          return FakeTransport();
        },
      );
      controller.suspend();
      await tester.pump(const Duration(minutes: 1));
      expect(attempts, 0);
      controller.resume();
      await tester.pump();
      expect(attempts, 1);
      expect(session.isOnline, isTrue);
      controller.dispose();
      session.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'one slow health request during launch does not tear down the channel',
    (tester) async {
      final session = ConnectionManager();
      final transport = FakeTransport();
      session.adopt(transport);
      var probes = 0;
      var reconnects = 0;
      final controller = ReconnectController(
        session: session,
        cancel: () {},
        checkHealth: () async => ++probes > 1,
        connect: () async {
          reconnects++;
          return FakeTransport();
        },
      );
      await controller.retryNow(verify: true);
      expect(probes, 2);
      expect(reconnects, 0);
      expect(session.isOnline, isTrue);
      expect(transport.disposed, isFalse);
      controller.dispose();
      session.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'health probes preserve a pending launch and resume after its deadline',
    (tester) async {
      final session = ConnectionManager();
      final transport = FakeTransport();
      session.adopt(transport);
      var probes = 0;
      var reconnects = 0;
      final controller = ReconnectController(
        session: session,
        cancel: () {},
        healthInterval: const Duration(minutes: 1),
        checkHealth: () async {
          probes++;
          return false;
        },
        connect: () async {
          reconnects++;
          return FakeTransport();
        },
      );
      final launch = session.rpc.request(
        'POST',
        '/v1/projects/p/rails/0/launch',
        timeout: const Duration(seconds: 30),
      );
      await controller.retryNow(verify: true);
      expect(probes, 0);
      expect(session.rpc.hasPendingMutations, isTrue);
      expect(transport.disposed, isFalse);
      await tester.pump(const Duration(seconds: 30));
      expect((await launch).status, 408);
      expect(session.rpc.hasPendingMutations, isFalse);
      await controller.retryNow(verify: true);
      expect(probes, 2);
      expect(reconnects, 1);
      controller.dispose();
      session.dispose();
      await tester.pump();
    },
  );

  testWidgets('a message on its way does not hold back the link that takes the place of a dead one', (tester) async {
    final session = ConnectionManager()..adopt(FakeTransport());
    final next = FakeTransport();
    final controller = ReconnectController(session: session, cancel: () {}, checkHealth: () async => false, connect: () async => next);
    final repository = MissionRepository(session.rpc);
    final refused = expectLater(repository.send('p', 'm', 'Ship it on Friday', 'id-1'), throwsA(isA<MissionRequestException>().having((error) => error.unreachable, 'unreachable', isTrue)));
    await controller.retryNow(verify: true);
    expect(session.isOnline, isTrue);
    await refused;
    expect(next.sent.where((frame) => frame['type'] == 'rpc'), isEmpty, reason: 'whoever sent it knows whether to send it again');
    controller.dispose();
    session.dispose();
    await tester.pump();
  });

  testWidgets('a launch admitted during a health probe is not cancelled', (
    tester,
  ) async {
    final session = ConnectionManager();
    final transport = FakeTransport();
    session.adopt(transport);
    final probe = Completer<bool>();
    var reconnects = 0;
    final controller = ReconnectController(
      session: session,
      cancel: () {},
      checkHealth: () => probe.future,
      connect: () async {
        reconnects++;
        return FakeTransport();
      },
    );
    final checking = controller.retryNow(verify: true);
    final launch = session.rpc.request('POST', '/v1/projects/p/rails/0/launch');
    probe.complete(false);
    await checking;
    expect(reconnects, 0);
    expect(transport.disposed, isFalse);
    final frame = transport.sent.last;
    transport.emit({
      'type': 'rpc_result',
      'id': frame['id'],
      'status': 200,
      'json': {},
    });
    await tester.pump();
    expect((await launch).status, 200);
    expect(session.rpc.hasPendingMutations, isFalse);
    controller.dispose();
    session.dispose();
    await tester.pump();
  });

  testWidgets('an interrupted link that heals by itself is left alone', (tester) async {
    final session = ConnectionManager();
    final transport = FakeTransport();
    session.adopt(transport);
    var probes = 0, reconnects = 0;
    final controller = ReconnectController(
      session: session,
      cancel: () {},
      grace: const Duration(seconds: 6),
      checkHealth: () async {
        probes++;
        return false;
      },
      connect: () async {
        reconnects++;
        return FakeTransport();
      },
    );
    transport.emitState(PeerState.interrupted);
    await tester.pump(const Duration(seconds: 5));
    transport.emitState(PeerState.connected);
    await tester.pump(const Duration(seconds: 5));
    expect((probes, reconnects), (0, 0));
    expect(transport.disposed, isFalse);
    controller.dispose();
    session.dispose();
    await tester.pump();
  });

  testWidgets('an interrupted link that does not come back is replaced without going offline', (tester) async {
    final session = ConnectionManager();
    final transport = FakeTransport();
    session.adopt(transport);
    final states = <LinkState>[];
    session.linkState.listen(states.add);
    final replacement = FakeTransport();
    final controller = ReconnectController(session: session, cancel: () {}, checkHealth: () async => false, connect: () async => replacement);
    transport.emitState(PeerState.interrupted);
    await tester.pump(const Duration(seconds: 7));
    await tester.pump();
    expect(session.isOnline, isTrue);
    expect(transport.disposed, isTrue);
    expect(replacement.disposed, isFalse);
    expect(states, [LinkState.online]);
    controller.dispose();
    session.dispose();
    await tester.pump();
  });

  testWidgets('a link that speaks while its replacement is made is kept', (tester) async {
    final session = ConnectionManager();
    final transport = FakeTransport();
    session.adopt(transport);
    final pending = Completer<PeerTransport?>();
    final controller = ReconnectController(session: session, cancel: () {}, checkHealth: () async => false, connect: () => pending.future);
    final checking = controller.retryNow(verify: true);
    await tester.pump();
    transport.lastHeard = DateTime.now().add(const Duration(seconds: 1));
    final spare = FakeTransport();
    pending.complete(spare);
    await checking;
    expect(transport.disposed, isFalse);
    expect(spare.disposed, isTrue);
    controller.dispose();
    session.dispose();
    await tester.pump();
  });

  testWidgets('a busy link is not asked whether it is alive', (tester) async {
    final session = ConnectionManager();
    final transport = FakeTransport()..lastHeard = DateTime.now().add(const Duration(minutes: 5));
    session.adopt(transport);
    var probes = 0;
    final controller = ReconnectController(session: session, cancel: () {}, checkHealth: () async {
      probes++;
      return true;
    }, connect: () async => null);
    await tester.pump(const Duration(minutes: 1));
    expect(probes, 0);
    controller.dispose();
    session.dispose();
    await tester.pump();
  });

  group('while an agent is at work on the screen', () {
    late ConnectionManager session;
    late FakeTransport link;
    late ReconnectController controller;
    int pings(FakeTransport link) => link.sent.where((frame) => frame['type'] == 'ping').length;
    void begin([Future<PeerTransport?>? another]) {
      session = ConnectionManager()..adopt(link = FakeTransport());
      controller = ReconnectController(session: session, cancel: () {}, healthInterval: const Duration(hours: 1), connect: () async => await another);
    }

    Future<void> end(WidgetTester tester) async {
      controller.dispose();
      session.dispose();
      await tester.pump();
    }

    testWidgets('a link that goes silent is noticed in eight seconds, and another takes its place', (tester) async {
      final other = FakeTransport(), told = <bool>[], states = <LinkState>[];
      begin(Future.value(other));
      session.silences.listen(told.add);
      session.linkState.listen(states.add);
      session.followWork('screen', true);
      await tester.pump();
      expect(pings(link), 1);
      link.emit({'type': 'pong'});
      link.lastHeard = DateTime(2026);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 6));
      expect(pings(link), 2, reason: 'it is asked before it is given up');
      expect(session.isSilent, isFalse);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(told, [true, false]);
      expect((link.disposed, other.disposed, session.isOnline), (true, false, true));
      expect(states, [LinkState.online]);
      expect(pings(other), 1, reason: 'the new one is followed too');
      await end(tester);
    });

    testWidgets('one that answers late is kept', (tester) async {
      final spare = FakeTransport(), slow = Completer<PeerTransport?>();
      begin(slow.future);
      session.followWork('screen', true);
      await tester.pump();
      link.emit({'type': 'pong'});
      await tester.pump(const Duration(seconds: 8));
      expect(session.isSilent, isTrue);
      link
        ..lastHeard = DateTime.now().add(const Duration(seconds: 1))
        ..emit({'type': 'pong'});
      await tester.pump();
      expect(session.isSilent, isFalse);
      slow.complete(spare);
      await tester.pump();
      expect((link.disposed, spare.disposed), (false, true));
      await end(tester);
    });

    testWidgets('an older Desktop, which does not answer, is not taken for lost', (tester) async {
      begin();
      session.followWork('screen', true);
      await tester.pump(const Duration(seconds: 1));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(session.isSilent, isFalse);
      expect(link.disposed, isFalse);
      expect(pings(link), 2, reason: 'nor asked over and over');
      await end(tester);
    });

    testWidgets('nothing is asked at rest, nor with the app out of sight', (tester) async {
      begin();
      await tester.pump(const Duration(minutes: 1));
      expect(pings(link), 0);
      session.followWork('screen', true);
      await tester.pump();
      controller.suspend();
      await tester.pump(const Duration(minutes: 1));
      expect(pings(link), 1);
      controller.resume();
      session.followWork('screen', false);
      await tester.pump();
      final asked = pings(link);
      link.lastHeard = DateTime.now().add(const Duration(minutes: 5));
      await tester.pump(const Duration(minutes: 1));
      expect(pings(link), asked);
      await end(tester);
    });
  });

  testWidgets('a phone without network knows at once that nothing is heard, until it is', (tester) async {
    final session = ConnectionManager(), link = FakeTransport();
    session.adopt(link);
    final controller = ReconnectController(session: session, cancel: () {}, connect: () async => null);
    controller.networkGone();
    expect(session.isSilent, isTrue);
    expect(session.isOnline, isTrue);
    expect(link.sent.last, {'type': 'ping'});
    link.emit({'type': 'mission.updated'});
    await tester.pump();
    expect(session.isSilent, isFalse);
    controller
      ..networkGone()
      ..dispose();
    link.emitState(PeerState.closed);
    await tester.pump();
    expect((session.isOnline, session.isSilent), (false, false), reason: 'without a link there is nobody to be silent');
    session.dispose();
    await tester.pump();
  });

  testWidgets('revoked credentials stop retries until a new pairing', (
    tester,
  ) async {
    final session = ConnectionManager();
    var attempts = 0;
    final controller = ReconnectController(
      session: session,
      cancel: () {},
      connect: () async {
        attempts++;
        throw ReconnectDenied();
      },
    );
    await controller.retryNow();
    await tester.pump();
    expect(session.currentLink, LinkState.revoked);
    controller.resume();
    await tester.pump(const Duration(minutes: 1));
    expect(attempts, 1);
    controller.dispose();
    session.dispose();
    await tester.pump();
  });

  testWidgets(
    'health check uses live RPC and detects an unresponsive open channel',
    (tester) async {
      final session = ConnectionManager();
      final old = FakeTransport();
      session.adopt(old);
      var attempts = 0;
      final controller = ReconnectController(
        session: session,
        cancel: () {},
        connect: () async {
          attempts++;
          return FakeTransport();
        },
      );
      final checking = controller.retryNow(verify: true);
      expect(old.sent.last['path'], '/v1/capabilities');
      await tester.pump(const Duration(seconds: 5));
      expect(old.disposed, isFalse);
      await tester.pump(const Duration(seconds: 5));
      await checking;
      expect(attempts, 1);
      expect(old.disposed, isTrue);
      controller.dispose();
      session.dispose();
      await tester.pump();
    },
  );
}
