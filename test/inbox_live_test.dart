import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/notifications.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/inbox_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'package:specrails_companion/features/home/home_screen.dart';

import 'inbox_test_support.dart';

class _Transport implements PeerTransport {
  final _msg = StreamController<Map<String, dynamic>>.broadcast();
  final _state = StreamController<PeerState>.broadcast();
  final sent = <Map<String, dynamic>>[];
  @override
  Stream<Map<String, dynamic>> get messages => _msg.stream;
  @override
  Stream<PeerState> get state => _state.stream;
  @override
  bool get isOpen => true;
  @override
  DateTime? get lastHeard => null;
  @override
  void send(Map<String, dynamic> msg) => sent.add(msg);
  @override
  Future<void> dispose() async {}
  void emit(Map<String, dynamic> m) => _msg.add(m);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('subscribeInbox merges into the per-project subscription instead of replacing it', () {
    final mgr = ConnectionManager();
    final t = _Transport();
    mgr.adopt(t);
    mgr.subscribe({'p1'}, {'queue', 'rails'});
    mgr.subscribeInbox({'p1', 'p2'});
    var sub = t.sent.lastWhere((m) => m['type'] == 'subscribe');
    expect(sub['projects'], containsAll(['p1', 'p2']));
    expect(sub['topics'], containsAll(['queue', 'rails', 'inbox']));
    // A project screen re-subscribing keeps the inbox alive for every project.
    mgr.subscribe({'p2'}, {'queue'});
    sub = t.sent.lastWhere((m) => m['type'] == 'subscribe');
    expect(sub['projects'], containsAll(['p1', 'p2']));
    expect(sub['topics'], containsAll(['queue', 'inbox']));
    mgr.dispose();
  });

  test('without an inbox subscription the topic is not requested', () {
    final mgr = ConnectionManager();
    final t = _Transport();
    mgr.adopt(t);
    mgr.subscribe({'p1'}, {'queue'});
    expect(t.sent.lastWhere((m) => m['type'] == 'subscribe')['topics'], isNot(contains('inbox')));
    mgr.dispose();
  });

  test('inbox notification payloads round-trip to the row id', () {
    expect(inboxItemFromPayload('inbox:p1:question:r1'), 'p1:question:r1');
    expect(inboxItemFromPayload('inbox:'), isNull);
    expect(inboxItemFromPayload('job:3'), isNull);
    expect(inboxItemFromPayload(null), isNull);
  });

  testWidgets('an inbox.changed nudge re-reads the inbox once (debounced) and announces only new rows', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1')];
    final transport = _Transport();
    final mgr = ConnectionManager()..adopt(transport);
    final announced = <String>[];
    final container = ProviderContainer(overrides: [
      repoProvider.overrideWithValue(repo),
      connectionManagerProvider.overrideWithValue(mgr),
      inboxAnnouncerProvider.overrideWithValue((item) => announced.add(item.id)),
    ]);
    container.listen(inboxProvider, (_, _) {});
    await tester.pump();
    await tester.pump();
    expect(announced, isEmpty, reason: 'the first read seeds silently');
    expect(repo.calls.where((c) => c == 'inbox').length, 1);

    repo.items = [inboxItem('p1:question:r1'), inboxItem('p1:delivery:d2', kind: InboxKind.delivery)];
    for (var i = 0; i < 3; i++) {
      transport.emit({'type': 'inbox.changed', 'projectId': 'p1'});
    }
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(repo.calls.where((c) => c == 'inbox').length, 2, reason: 'three nudges, one read');
    expect(announced, ['p1:delivery:d2']);
    expect(container.read(inboxCountProvider), 2);

    // An unrelated frame does nothing.
    transport.emit({'type': 'mission.updated', 'projectId': 'p1'});
    await tester.pump(const Duration(milliseconds: 500));
    expect(repo.calls.where((c) => c == 'inbox').length, 2);

    // What is scheduled may begin to wait for the person, or stop.
    transport.emit({'type': 'desktop.schedule'});
    await tester.pump(const Duration(milliseconds: 500));
    expect(repo.calls.where((c) => c == 'inbox').length, 3);
    container.dispose();
    mgr.dispose();
  });

  testWidgets('an Intent that waits is announced to whoever is away, and not over its own card', (tester) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    final repo = FakeInboxRepo(), announced = <String>[];
    final container = ProviderContainer(overrides: [
      repoProvider.overrideWithValue(repo),
      inboxAnnouncerProvider.overrideWithValue((item) => announced.add(item.id)),
    ]);
    container.listen(inboxProvider, (_, _) {});
    await tester.pump();
    Future<void> comes(String id, InboxKind kind) async {
      repo.items = [inboxItem(id, kind: kind), ...repo.items];
      await container.read(inboxProvider.notifier).refresh();
    }

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await comes('p1:intent:7', InboxKind.intent);
    await comes('p1:stopped:12', InboxKind.stopped);
    expect(announced, ['p1:stopped:12']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await comes('p1:intent:8', InboxKind.intent);
    expect(announced, ['p1:stopped:12', 'p1:intent:8']);
    container.dispose();
  });

  testWidgets('an engine that has to be signed in is announced once, whichever project waits for it', (tester) async {
    final repo = FakeInboxRepo(), announced = <String>[];
    final container = ProviderContainer(overrides: [
      repoProvider.overrideWithValue(repo),
      inboxAnnouncerProvider.overrideWithValue((item) => announced.add(item.id)),
    ]);
    container.listen(inboxProvider, (_, _) {});
    await tester.pump();
    Future<void> asks(List<(String, String)> engines) async {
      repo.items = [for (final (project, of) in engines) inboxItem('$project:engine:$of', projectId: project, kind: InboxKind.engine, engine: InboxEngine(of: of, why: 'signin'))];
      await container.read(inboxProvider.notifier).refresh();
    }

    await asks([('p1', 'claude')]);
    // The Spec that asked for all was stopped: another one does.
    await asks([('p2', 'claude')]);
    expect(announced, ['p1:engine:claude']);
    await asks([('p2', 'claude'), ('p2', 'git')]);
    expect(announced, ['p1:engine:claude', 'p2:engine:git']);
    // Signed in, and later signed out again: it is new.
    await asks([]);
    await asks([('p2', 'claude')]);
    expect(announced, ['p1:engine:claude', 'p2:engine:git', 'p2:engine:claude']);
    container.dispose();
  });

  testWidgets('a snoozed new row is not announced', (tester) async {
    final repo = FakeInboxRepo()..items = [];
    final announced = <String>[];
    final container = ProviderContainer(overrides: [
      repoProvider.overrideWithValue(repo),
      inboxAnnouncerProvider.overrideWithValue((item) => announced.add(item.id)),
    ]);
    container.listen(inboxProvider, (_, _) {});
    await tester.pump();
    await tester.pump();
    final item = inboxItem('p1:question:r1');
    container.read(inboxSnoozeProvider.notifier).snooze(item, DateTime.now().add(const Duration(hours: 1)));
    repo.items = [item];
    await container.read(inboxProvider.notifier).refresh();
    expect(announced, isEmpty);
    expect(container.read(visibleInboxProvider), isEmpty);
    container.dispose();
  });

  group('Home', () {
    Future<void> pumpHome(WidgetTester tester, FakeInboxRepo repo, {Size? size}) async {
      tester.view.physicalSize = size ?? const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(inboxApp(repo: repo, home: const HomeScreen(), overrides: [demoModeProvider.overrideWith(() => _Demo())]));
      await tester.pump();
      await tester.pump();
      addTearDown(() async => tester.pumpWidget(const SizedBox()));
    }

    testWidgets('the Inbox destination carries the count badge and opens the inbox', (tester) async {
      final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1'), inboxItem('p1:question:r2')];
      await pumpHome(tester, repo);
      expect(find.descendant(of: find.byKey(const ValueKey('inbox-badge')), matching: find.text('2')), findsOneWidget);
      // Icon-only bar: the destination is found by its spoken label.
      await tester.tap(find.bySemanticsLabel('Inbox'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('inbox-row-p1:question:r1')), findsOneWidget);
    });

    testWidgets('no badge when nothing needs the person', (tester) async {
      await pumpHome(tester, FakeInboxRepo());
      expect(find.byKey(const ValueKey('inbox-badge')), findsNothing);
    });

    testWidgets('tapping an inbox notification opens the Inbox on that row', (tester) async {
      final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1'), inboxItem('p1:delivery:d2', kind: InboxKind.delivery)];
      await pumpHome(tester, repo);
      expect(find.byKey(const ValueKey('inbox-more-p1:delivery:d2')).hitTestable(), findsNothing, reason: 'starts on Projects');
      tappedInboxItem.value = 'p1:delivery:d2';
      await tester.pump();
      await tester.pump();
      expect(tappedInboxItem.value, isNull, reason: 'consumed');
      expect(find.byKey(const ValueKey('inbox-more-p1:delivery:d2')).hitTestable(), findsOneWidget);
      final container = ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));
      expect(container.read(homeTabProvider), 1);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a tablet gets the navigation rail with the same destinations', (tester) async {
      final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1')];
      await pumpHome(tester, repo, size: const Size(900, 1200));
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await tester.tap(find.text('Inbox'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('inbox-row-p1:question:r1')), findsOneWidget);
    });
  });
}

class _Demo extends DemoModeNotifier {
  @override
  bool build() => false;
}
