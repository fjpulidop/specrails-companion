import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'package:specrails_companion/features/missions/mission_content.dart' show CopyTurnButton;
import 'package:specrails_companion/features/missions/missions_screen.dart';
import 'package:specrails_companion/features/missions/turn_lines.dart';
import 'package:specrails_companion/features/missions/turn_status.dart';
import 'package:specrails_companion/widgets/adaptive.dart' show Pressable;
import 'package:specrails_companion/widgets/common.dart' show LinkHalo;

import '../connection_manager_test.dart' show FakeTransport;
import '../support/said_twice.dart';
import '../support/test_clock.dart';
import 'mission_feed_test.dart' show recordedTurns, Recorded;

/// A Desktop with one mission, that says what each test puts in it.
class _Desktop extends MissionRepository {
  _Desktop() : super(RpcChannel((_) {}));
  List<Object?> messages = const [_asked], pending = const [], subagents = const [];
  List<MissionProcess> apps = const [];
  Map<String, Object?> live = const {'isStreaming': false, 'turn': null};
  List<McpOffer> offers = const [];
  double? cost;
  int reads = 0;
  final sent = <String>[];
  Object? refuses;
  Completer<void>? answers, takes;

  /// How many of the reads that come have no answer.
  int unread = 0;

  bool isAway = false;
  @override
  Future<MobileCapabilities> capabilities() async => isAway
      ? throw MissionRequestException(0, 'offline')
      : MobileCapabilities(version: 3, missions: true, control: true, processes: apps.isNotEmpty, mcp: const {
          'specrails_missions': {'get', 'branch', 'retry'},
        });
  @override
  Future<List<Mission>> missions(String pid) async => const [Mission(id: 'mission-1', title: 'Cancellations')];
  @override
  Future<List<MissionProcess>> processes(String pid, String cid) async => apps;
  @override
  Future<MissionSnapshot> snapshot(String pid, String cid, {MissionSnapshot? known}) async {
    reads++;
    if (unread-- > 0) throw MissionRequestException(408, 'timeout');
    final said = MissionSnapshot.fromJson({'conversation': const {'id': 'mission-1', 'title': 'Cancellations'}, 'cards': const <Object>[], 'messages': messages, 'pendingMessages': pending, 'subagents': subagents, 'live': live, if (cost != null) 'usage': {'costUsd': cost}}, offers: offers);
    if (answers case final wait?) await wait.future;
    return said;
  }

  @override
  Future<void> send(String pid, String cid, String text, String queueId, {String? mode, List<String> attachmentIds = const [], String? questionId}) async {
    sent.add(queueId);
    if (takes case final wait?) await wait.future;
    if (refuses case final error?) throw error;
  }

  bool aborted = false;
  @override
  Future<void> abort(String pid, String cid) async => aborted = true;
  @override
  Future<void> edit(String pid, String cid, String id, String text) async => refuses == null ? null : throw refuses!;
}

const _asked = {'id': '0', 'role': 'user', 'content': 'Which rules contradict each other?', 'created_at': '2026-12-25 00:00:00.000', 'delivery_status': 'started'};
Map<String, Object?> _said(String id, String text, {String at = '00:00:01.000', String turn = 'turn-0'}) => {'id': id, 'role': 'assistant', 'content': text, 'created_at': '2026-12-25 $at', 'core_turn_id': turn};
Map<String, Object?> _end(String status, String code, {String? detail}) => {
  'id': 'end', 'role': 'system', 'content': '', 'created_at': '2026-12-25 01:00:00.000', 'core_turn_id': 'turn-1',
  'card': {'kind': 'turn-end', 'status': status, 'code': code, 'turnId': 'turn-1', 'provider': 'claude', 'detail': ?detail},
};
Map<String, Object?> _workOf(String id, {required int read}) => {'id': id, 'role': 'system', 'content': '', 'created_at': '2026-12-25 00:00:03.000', 'core_turn_id': 'turn-1', 'card': {..._done(read: read), 'endedAt': '2026-12-25T00:01:03.000Z'}};
Map<String, Object?> _live({Map<String, Object?>? piece, String text = ''}) => {
  'isStreaming': true, 'streamingText': text, 'background': null,
  'turn': {'id': 'turn-1', 'origin': 'user', 'startedAt': '2026-12-25T00:00:59.000Z', 'piece': piece},
};
const _atRest = {'isStreaming': false, 'streamingText': '', 'turn': null, 'background': null};

/// More than what a phone shows.
final _long = [
  _asked,
  for (var i = 1; i < 12; i++) _said('$i', 'Answer $i. ${'It was decided some time ago. ' * 4}', at: '00:00:${'$i'.padLeft(2, '0')}.000', turn: 'turn-old-$i'),
];

Map<String, dynamic> _news(String event, [Map<String, dynamic> more = const {}]) => {'type': 'mission.updated', 'projectId': 'p', 'conversationId': 'mission-1', 'event': event, ...more};
Map<String, dynamic> _grows(String id, int offset, String delta) => _news('agent_stream', {'messageId': id, 'offset': offset, 'delta': delta, 'turnId': 'turn-1', 'origin': 'user', if (offset == 0) 'startedAt': '2026-12-25T00:01:00.000Z'});
Map<String, dynamic> _closes(String id, int length) => _news('agent_message', {
  'complete': true,
  'message': {'id': id, 'role': 'assistant', 'created_at': '2026-12-25 00:01:00.000', 'core_turn_id': 'turn-1', 'length': length},
});
Map<String, dynamic> _works(String id, {int running = 1, int read = 0}) => _news(running > 0 ? 'agent_tool' : 'agent_tool_result', {
  if (running > 0) 'tool': 'Read',
  'do': 'read', 'turnId': 'turn-1', 'origin': 'user', 'workId': id, 'startedAt': '2026-12-25T00:01:01.000Z',
  'work': _done(read: read, running: running),
});
Map<String, Object?> _done({int read = 0, int running = 0}) => {
  'kind': 'turn-work', 'turnId': 'turn-1', 'startedAt': '2026-12-25T00:01:01.000Z', 'calls': read + running, 'running': running, 'did': [if (read > 0) {'do': 'read', 'n': read}],
};
Map<String, dynamic> _closesWork(String id, {required int read}) => _news('agent_message', {
  'complete': true,
  'message': {'id': id, 'role': 'system', 'created_at': '2026-12-25 00:01:01.000', 'core_turn_id': 'turn-1', 'card': {..._done(read: read), 'endedAt': '2026-12-25T00:01:03.000Z'}},
});

const _conversation = ValueKey('mission-conversation');

void main() {
  Future<(FakeTransport, ConnectionManager)> open(WidgetTester tester, _Desktop desktop, {Size size = const Size(390, 844), String language = 'en', bool still = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    useTestClock(tester);
    final transport = FakeTransport(), manager = ConnectionManager();
    if (!desktop.isAway) manager.adopt(transport);
    addTearDown(manager.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        missionRepositoryProvider.overrideWithValue(desktop),
        connectionManagerProvider.overrideWithValue(manager),
        desktopSessionProvider.overrideWithValue(manager),
      ],
      child: MaterialApp(
        locale: Locale(language),
        supportedLocales: languageNames.keys.map(Locale.new).toList(),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: still), child: child!),
        home: const Scaffold(body: MissionsScreen(projectId: 'p', projectName: 'Shop', initialMissionId: 'mission-1', detailOnly: true, asPage: true)),
      ),
    ));
    await _rest(tester, 600);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return (transport, manager);
  }

  /// The turn as it was, a frame every 40 ms, and [each] after each one.
  Future<void> play(WidgetTester tester, FakeTransport transport, _Desktop desktop, Recorded turn, {void Function()? each}) async {
    var next = 0;
    for (var t = 0; next < turn.frames.length; t += 40) {
      while (next < turn.frames.length && turn.frames[next].t <= t) {
        if (next == turn.frames.length - 2) {
          desktop
            ..live = Map<String, Object?>.from(turn.end['live'] as Map)
            ..messages = [_asked, ...turn.end['messages'] as List];
        }
        transport.emit({...turn.frames[next++].frame, 'projectId': 'p'});
      }
      await tester.pump(const Duration(milliseconds: 40));
      each?.call();
    }
  }

  for (final turn in recordedTurns) {
    testWidgets('${turn.name}: each thing in its own bubble, the work between them, and nothing jumps', (tester) async {
      final desktop = _Desktop()..live = _live();
      final (transport, _) = await open(tester, desktop);
      final reads = desktop.reads, said = [for (final m in turn.end['messages'] as List) if (m['role'] == 'assistant') m];
      final order = <String>[];
      final lowest = <String, double>{};
      await play(tester, transport, desktop, turn, each: () {
        // Following the end, what is there only goes up.
        for (final MapEntry(:key, value: at) in _bubbles(tester).entries) {
          if (at.top > (lowest[key] ?? double.infinity) + .6) order.add('$key went down from ${lowest[key]} to ${at.top}');
          lowest[key] = at.top;
        }
      });
      expect(order, isEmpty);
      expect(desktop.reads, reads + 1, reason: 'the one of its beginning, and none while it was being said');
      await _rest(tester, 2500);
      expect(desktop.reads, lessThanOrEqualTo(reads + 2));
      expect(find.textContaining('Working…'), findsNothing);
      // From the first to the last, each once, with a line of work wherever it did something.
      final (:words, :lines) = await _readUp(tester);
      for (final one in said) {
        final start = spokenStart(one['content'] as String);
        expect(words.split(start).length - 1, 1, reason: '$start\n$words');
      }
      expect(lines, [for (final m in turn.end['messages'] as List) if (m['card'] != null) m].length);
    });
  }

  testWidgets('a message sent is there with the state of its turn in the same frame, and does not move when the computer has it', (tester) async {
    for (final before in [const <Object?>[], _long]) {
      final desktop = _Desktop()
        ..messages = before
        ..takes = Completer();
      final (transport, _) = await open(tester, desktop);
      await tester.enterText(find.byKey(const ValueKey('mission-composer')), 'Ship it on Friday');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('mission-send')));
      await tester.pump();
      final mine = find.text('Ship it on Friday', findRichText: true), at = tester.getRect(mine);
      expect(find.text('Thinking…'), findsOneWidget);
      expect(find.text('Sending…'), findsOneWidget);
      Future<void> stays(int frames) async {
        for (var i = 0; i < frames; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getRect(mine), rectMoreOrLessEquals(at, epsilon: .6), reason: 'frame $i');
          expect(find.text('Thinking…'), findsOneWidget);
        }
      }

      await stays(20);
      DateTime? leftAt() => tester.widget<TurnStatus>(find.byType(TurnStatus)).sentAt;
      expect(leftAt(), isNotNull);
      transport.emit(_news('agent_input_started'));
      desktop
        ..messages = [...before, {'id': 'm1', 'role': 'user', 'content': 'Ship it on Friday', 'created_at': DateTime.now().toUtc().toIso8601String(), 'queue_id': desktop.sent.single, 'delivery_status': 'sent'}]
        ..live = _live()
        ..takes!.complete();
      await stays(60);
      expect(leftAt(), isNull, reason: 'the computer has it');
      expect(find.text('Sending…'), findsNothing);
      expect(desktop.sent, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a message that does not go out begins nothing: its words go back to the box', (tester) async {
    final desktop = _Desktop()..refuses = MissionRequestException(500, 'The mission could not take it');
    await open(tester, desktop);
    await tester.enterText(find.byKey(const ValueKey('mission-composer')), 'Ship it on Friday');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mission-send')));
    await _rest(tester, 400);
    expect(find.text('Thinking…'), findsNothing);
    expect(find.text('Sending…'), findsNothing);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('mission-composer'))).controller!.text, 'Ship it on Friday');
  });

  testWidgets('what waited is answered without a pause between the two turns', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live();
    final (transport, _) = await open(tester, desktop);
    transport.emit(_grows('m1', 0, 'It is done.'));
    await _rest(tester, 400);
    await tester.enterText(find.byKey(const ValueKey('mission-composer')), 'And the tests?');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mission-send')));
    await _rest(tester, 400);
    final id = desktop.sent.single, box = tester.getRect(find.byKey(const ValueKey('dock-summary')));
    transport
      ..emit(_closes('m1', 11))
      ..emit(_news('agent_done'))
      ..emit(_news('agent_dequeued'))
      ..emit(_news('agent_live'));
    desktop
      ..messages = [..._long, _said('m1', 'It is done.', at: '00:01:00.000', turn: 'turn-1'), {'id': 'm2', 'role': 'user', 'content': 'And the tests?', 'created_at': '2026-12-25 00:01:10.000', 'queue_id': id, 'delivery_status': 'sent'}]
      ..live = {..._live(), 'turn': {'id': 'turn-2', 'origin': 'user', 'startedAt': '2026-12-25T00:01:11.000Z', 'piece': null}};
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getRect(find.byKey(const ValueKey('dock-summary'))), box, reason: 'frame $i');
      expect(find.byKey(const ValueKey('mission-stop')), findsOneWidget);
      expect(find.text('And the tests?', findRichText: true), findsOneWidget);
    }
    expect(find.textContaining('Queued'), findsNothing);
  });

  testWidgets('what one goes up to read stays still while it writes, and a button counts what is new and goes back', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live();
    final (transport, _) = await open(tester, desktop);
    transport.emit(_grows('m1', 0, 'First I read the rules. '));
    await _rest(tester, 400);
    expect(find.byKey(const ValueKey('jump-to-latest')).hitTestable(), findsNothing);
    // A small step of the finger is enough.
    await tester.drag(find.byKey(_conversation), const Offset(0, 40));
    await tester.pump();
    final at = _bubbles(tester)['bubble-10']!;
    void still() => expect(_bubbles(tester)['bubble-10'], rectMoreOrLessEquals(at, epsilon: .6));
    for (var i = 1; i < 12; i++) {
      transport.emit(_grows('m1', 24 * i, 'First I read the rules. '));
      await tester.pump(const Duration(milliseconds: 100));
      still();
    }
    transport
      ..emit(_closes('m1', 24 * 12 - 1))
      ..emit(_works('w1'));
    await _rest(tester, 300);
    still();
    transport
      ..emit(_works('w1', running: 0, read: 1))
      ..emit(_closesWork('w1', read: 1))
      ..emit(_grows('m2', 0, 'Two of them contradict each other.'));
    await _rest(tester, 600);
    still();
    expect(find.descendant(of: find.byKey(const ValueKey('jump-to-latest')), matching: find.text('1 new message')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('jump-to-latest')));
    await _rest(tester, 400);
    expect(_position(tester).extentAfter, lessThan(1));
    // And from there it is followed again.
    transport.emit(_grows('m2', 34, ' Which one is right is for you to say. ' * 6));
    await _rest(tester, 1500);
    expect(_position(tester).extentAfter, lessThan(1));
    await tester.tapAt(tester.getCenter(find.byKey(_conversation)));
    await tester.drag(find.byKey(_conversation), const Offset(0, 300));
    await _rest(tester, 300);
    expect(_position(tester).extentAfter, greaterThan(100));
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await _rest(tester, 400);
    expect(_position(tester).extentAfter, lessThan(1));
  });

  testWidgets('nothing moves when a turn ends: what can be done with it takes the place of its state', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live();
    final (transport, _) = await open(tester, desktop);
    transport.emit(_grows('m1', 0, 'Two of them contradict each other.'));
    await _rest(tester, 600);
    final at = _bubbles(tester)['bubble-m1']!;
    expect(find.byIcon(Icons.copy), findsNothing);
    desktop
      ..messages = [..._long, _said('m1', 'Two of them contradict each other.', at: '00:01:00.000', turn: 'turn-1')]
      ..live = _atRest;
    transport
      ..emit(_closes('m1', 34))
      ..emit(_news('agent_done'));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(_bubbles(tester)['bubble-m1'], rectMoreOrLessEquals(at, epsilon: .6), reason: 'frame $i');
    }
    expect(find.byKey(const ValueKey('dock-summary')), findsNothing);
    expect(find.byKey(const ValueKey('jump-to-latest')).hitTestable(), findsNothing);
  });

  testWidgets('stopping is said at once, deletes nothing and is not a failure', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live();
    final (transport, _) = await open(tester, desktop);
    transport.emit(_grows('m1', 0, 'Two of them contradict'));
    await _rest(tester, 400);
    await tester.tap(find.byKey(const ValueKey('mission-stop')));
    await tester.pump();
    expect(find.text('Stopping…'), findsOneWidget);
    expect(desktop.aborted, isTrue);
    desktop
      ..messages = [..._long, _said('m1', 'Two of them contradict', at: '00:01:00.000', turn: 'turn-1'), _end('stopped', 'stopped')]
      ..live = _atRest;
    transport
      ..emit(_closes('m1', 22))
      ..emit(_news('agent_done'));
    await _rest(tester);
    expect(find.textContaining('You stopped it'), findsOneWidget);
    expect(find.text('Two of them contradict', findRichText: true), findsOneWidget);
    expect(find.text('Stopping…'), findsNothing);
    expect(find.byKey(const ValueKey('dock-summary')), findsNothing);
  });

  testWidgets('one that is stopped before it has begun leaves only the line that says it', (tester) async {
    final desktop = _Desktop()..messages = _long;
    final (transport, _) = await open(tester, desktop);
    desktop.live = _live();
    transport.emit(_news('agent_input_started'));
    await _rest(tester, 1000);
    await tester.tap(find.byKey(const ValueKey('mission-stop')));
    await tester.pump();
    expect(find.text('Stopping…'), findsOneWidget);
    desktop
      ..messages = [..._long, _end('stopped', 'stopped')]
      ..live = _atRest;
    transport
      ..emit(_news('agent_system_row'))
      ..emit(_news('agent_live'));
    await _rest(tester, 2000);
    expect(find.textContaining('You stopped it'), findsOneWidget);
    expect(find.byType(TurnStatus), findsNothing);
    expect(find.byKey(const ValueKey('composer-halo')), findsNothing);
  });

  testWidgets('a stop that nobody confirmed says so, and in its place how it ended once that is known', (tester) async {
    final desktop = _Desktop()..messages = [_asked, _said('m1', 'Two of them contradict', turn: 'turn-1'), _end('failed', 'stop_unconfirmed')];
    final (transport, _) = await open(tester, desktop);
    final line = find.byType(TurnEndLine), at = tester.getTopLeft(line);
    expect(find.descendant(of: line, matching: find.textContaining('It did not answer when asked to stop')), findsOneWidget);
    desktop.messages = [_asked, _said('m1', 'Two of them contradict', turn: 'turn-1'), _end('stopped', 'stopped')];
    transport.emit(_news('agent_system_row'));
    await _rest(tester);
    expect(find.descendant(of: line, matching: find.textContaining('You stopped it')), findsOneWidget);
    expect(find.textContaining('It did not answer when asked to stop'), findsNothing);
    expect(tester.getTopLeft(line), at);
  });

  for (final (cost, said) in [(null, null), (.0017, null), (.0079, r'$0.01'), (1.2, r'$1.20')]) {
    testWidgets('beside a turn, what the mission has cost ($cost): $said', (tester) async {
      final desktop = _Desktop()
        ..live = _live()
        ..cost = cost;
      await open(tester, desktop);
      expect(find.byType(TurnStatus), findsOneWidget);
      expect(find.textContaining(r'$'), said == null ? findsNothing : findsOneWidget);
      if (said != null) expect(find.text(said), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a failure says what the provider said, and offers to try again', (tester) async {
    final desktop = _Desktop()..live = _live();
    final (transport, _) = await open(tester, desktop);
    desktop
      ..messages = [_asked, _end('failed', 'other', detail: 'The servers are overloaded')]
      ..live = _atRest
      ..offers = const [McpOffer(id: 'retry', label: 'Try again', tool: 'specrails_missions', args: {'action': 'retry', 'ref': 'mission:mission-1'})];
    transport.emit(_news('agent_done'));
    await _rest(tester);
    final said = find.descendant(of: find.byType(TurnEndLine), matching: find.text('The servers are overloaded'));
    expect(said, findsNothing);
    await tester.tap(find.text('Technical details'));
    await _rest(tester, 300);
    expect(said, findsOneWidget);
    expect(find.byKey(const ValueKey('jump-to-latest')).hitTestable(), findsNothing, reason: 'the end is in view');
    expect(find.descendant(of: find.byKey(const ValueKey('dock-summary')), matching: find.textContaining('The agent turn failed.')), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Try again').hitTestable(), findsOneWidget);
  });

  for (final (name, rest) in [
    ('work', [_workOf('w1', read: 2)]),
    ('a stop', [_end('stopped', 'stopped')]),
    ('work and a failure', [_workOf('w1', read: 2), _end('failed', 'other', detail: 'The servers are overloaded')]),
  ]) {
    testWidgets('each message has its own bar, and a new mission from a turn that ends in $name is under all of it', (tester) async {
      final desktop = _Desktop()..messages = [_asked, _said('m1', 'First I read the rules.', turn: 'turn-1'), _said('m2', 'Two of them contradict each other.', at: '00:00:02.000', turn: 'turn-1'), ...rest];
      await open(tester, desktop);
      for (final (id, words) in [('0', 'Which rules contradict each other?'), ('m1', 'First I read the rules.'), ('m2', 'Two of them contradict each other.')]) {
        final said = tester.getRect(find.text(words, findRichText: true)), copy = tester.getRect(find.byKey(ValueKey('copy-$id'))), more = tester.getRect(find.byKey(ValueKey('more-$id')));
        expect([copy.top >= said.bottom, copy.top < said.bottom + 20, more.left >= copy.right, more.center.dy == copy.center.dy], everyElement(isTrue), reason: '$id: $said, $copy, $more');
      }
      expect(find.byType(CopyTurnButton), findsNWidgets(3));
      final branch = find.byKey(const ValueKey('branch-m2'));
      expect(branch, findsOneWidget);
      final last = rest.last['id'] == 'end' ? find.byType(TurnEndLine) : find.byType(WorkLine);
      expect(tester.getRect(branch).top, greaterThanOrEqualTo(tester.getRect(last).bottom));
    });
  }

  testWidgets('the dots of a message say its day and its time to the second, as the phone tells it', (tester) async {
    final now = DateTime.now(), today = DateTime(now.year, now.month, now.day, 19, 12, 47), yesterday = DateTime(now.year, now.month, now.day - 1, 9, 5, 3);
    final desktop = _Desktop()..messages = [{..._asked, 'created_at': yesterday.toUtc().toIso8601String()}, {..._said('m1', 'Two of them.', turn: 'turn-1'), 'created_at': today.toUtc().toIso8601String()}];
    for (final (is24, language, id, day, time) in [(true, 'en', 'm1', 'Today', '19:12:47'), (false, 'en', 'm1', 'Today', '7:12:47 PM'), (false, 'en', '0', 'Yesterday', '9:05:03 AM'), (true, 'es', '0', 'Ayer', '9:05:03')]) {
      tester.platformDispatcher.alwaysUse24HourFormatTestValue = is24;
      addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
      await tester.pumpWidget(const SizedBox());
      await open(tester, desktop, language: language);
      final dots = find.byKey(ValueKey('more-$id')), said = find.text(time);
      expect(said, findsNothing);
      await tester.tap(dots);
      await _rest(tester, 300);
      expect(said.hitTestable(), findsOneWidget, reason: '$is24 $language');
      // The day is in the conversation too, over its messages.
      expect(find.text(day), findsNWidgets(2));
      final menu = tester.getRect(find.descendant(of: find.byKey(const ValueKey('message-when')), matching: find.byType(DecoratedBox)).first), at = tester.getRect(dots);
      expect(menu.overlaps(at), isFalse);
      expect([menu.left >= 8, menu.right <= 390 - 8, menu.top >= 0], everyElement(isTrue), reason: '$menu');
      await tester.tapAt(const Offset(195, 400));
      await _rest(tester, 300);
      expect(said, findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the last thing said has its bar when the next one comes, in the place of what grew', (tester) async {
    final desktop = _Desktop()
      ..messages = [_asked, _said('m1', 'First I read the rules.', turn: 'turn-1')]
      ..live = _live();
    final (transport, _) = await open(tester, desktop);
    expect(find.byKey(const ValueKey('copy-m1')), findsNothing);
    desktop.messages = [_asked, _said('m1', 'First I read the rules.', turn: 'turn-1'), _said('m2', 'Two of them contradict each other.', at: '00:00:02.000', turn: 'turn-1')];
    transport.emit(_news('agent_message'));
    await _rest(tester, 1500);
    expect(find.byKey(const ValueKey('copy-m1')), findsOneWidget);
    expect(find.byKey(const ValueKey('copy-m2')), findsNothing);
    expect(find.byKey(const ValueKey('branch-m2')), findsNothing);
    desktop.live = _atRest;
    transport.emit(_news('agent_done'));
    await _rest(tester, 1500);
    expect(find.byKey(const ValueKey('copy-m2')), findsOneWidget);
    expect(find.byKey(const ValueKey('branch-m2')), findsOneWidget);
  });

  testWidgets('what is copied of a conversation is what was said in it, without the day or the times', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await open(tester, _Desktop()..messages = [_asked, _said('m1', 'Two of them contradict each other.', turn: 'turn-1'), _end('stopped', 'stopped')]);
    final region = tester.state<SelectableRegionState>(find.byType(SelectableRegion));
    region.selectAll();
    await _rest(tester, 300);
    region.selectAll(SelectionChangedCause.toolbar);
    await _rest(tester, 300);
    await tester.tap(find.text('Copy'));
    await _rest(tester, 300);
    expect(copied, 'Which rules contradict each other?\n\nTwo of them contradict each other.');
  });

  testWidgets('what Specrails has to say to the agent waits in one quiet line, and is not the person\'s to change', (tester) async {
    final desktop = _Desktop()
      ..pending = const [
        {'queueId': 'q1', 'text': 'The checks of its pull request failed: lint', 'deliveryMode': 'queue', 'automatic': 'checks'},
        {'queueId': 'q2', 'text': 'And the tests', 'deliveryMode': 'queue'},
      ]
      ..live = _live();
    await open(tester, desktop, still: true);
    final line = find.text('Specrails · The checks failed'), words = find.text('The checks of its pull request failed: lint');
    expect(line, findsOneWidget);
    expect(words, findsNothing);
    await tester.tap(line);
    await _rest(tester, 300);
    expect(words, findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    await tester.tap(find.text('And the tests', findRichText: true));
    await _rest(tester, 600);
    expect(find.text('Edit'), findsWidgets);
  });

  group('a failure with nothing to press', () {
    final bar = find.byKey(const ValueKey('dock-summary')), line = find.descendant(of: find.byType(TurnEndLine), matching: find.textContaining('The agent turn failed.'));
    late _Desktop desktop;
    late FakeTransport transport;
    Future<void> working(WidgetTester tester) async {
      desktop = _Desktop()
        ..messages = _long
        ..live = _live();
      (transport, _) = await open(tester, desktop);
    }

    Future<void> fails(WidgetTester tester) async {
      desktop
        ..messages = [..._long, _end('failed', 'other', detail: 'The servers are overloaded')]
        ..live = _atRest;
      transport.emit(_news('agent_done'));
      await _rest(tester);
    }

    testWidgets('is told once, where it happened', (tester) async {
      await working(tester);
      await fails(tester);
      expect(line.hitTestable(), findsOneWidget);
      expect(bar, findsNothing);
      await tester.drag(find.byKey(_conversation), const Offset(0, 300));
      await _rest(tester, 300);
      expect(bar, findsNothing, reason: 'they have read it');
    });

    testWidgets('is told over the box to who was not there, until they are', (tester) async {
      await working(tester);
      await tester.drag(find.byKey(_conversation), const Offset(0, 300));
      await _rest(tester, 300);
      await fails(tester);
      expect(line.hitTestable(), findsNothing);
      expect(find.descendant(of: bar, matching: find.textContaining('The agent turn failed.')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('jump-to-latest')));
      await _rest(tester);
      expect(line.hitTestable(), findsOneWidget);
      expect(bar, findsNothing);
    });
  });

  testWidgets('opened in the middle of a text it is all there, and goes on from there', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live(piece: {'id': 'm1', 'startedAt': '2026-12-25T00:01:00.000Z'}, text: 'So far I have read four files');
    final (transport, _) = await open(tester, desktop);
    final piece = find.descendant(of: find.byKey(const ValueKey('bubble-m1')), matching: find.byType(RichText));
    String seen() => tester.widget<RichText>(piece.last).text.toPlainText();
    expect(seen(), 'So far I have read four files');
    expect(_position(tester).extentAfter, lessThan(1));
    transport.emit(_grows('m1', 29, ', and one is missing.'));
    final sizes = <int>{};
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      sizes.add(seen().length);
    }
    expect(seen(), 'So far I have read four files, and one is missing.');
    expect(sizes.length, greaterThan(3), reason: 'it is written, and does not come all at once');
  });

  testWidgets('a cut leaves what there was and says it, and what was missed is there when it is over', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live();
    final (transport, _) = await open(tester, desktop, size: const Size(820, 1180));
    transport.emit(_grows('m1', 0, 'Two of them'));
    await _rest(tester, 400);
    final at = _bubbles(tester)['bubble-m1']!;
    transport.emitState(PeerState.closed);
    await _rest(tester, 5000);
    expect(find.text('Connection lost. Trying again…'), findsOneWidget);
    expect(find.textContaining('Disconnected'), findsOneWidget);
    expect(_bubbles(tester)['bubble-m1'], rectMoreOrLessEquals(at, epsilon: .6), reason: 'what says it moves nothing');
    final answers = Completer<void>();
    desktop
      ..live = _live(piece: {'id': 'm1', 'startedAt': '2026-12-25T00:01:00.000Z'}, text: 'Two of them contradict each other.')
      ..answers = answers;
    transport.emitState(PeerState.connected);
    await _rest(tester, 400);
    expect(find.textContaining('Disconnected'), findsOneWidget, reason: 'what is on the screen is of before the cut until it has been read again');
    expect(find.text('Connection lost. Trying again…'), findsOneWidget);
    answers.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Two of them contradict each other.', findRichText: true), findsOneWidget, reason: 'whole: it was written while nobody saw it');
    expect(find.text('Connection lost. Trying again…'), findsNothing);
    expect(find.textContaining('Disconnected'), findsNothing);
    transport.emit(_grows('m1', 34, ' See R4.'));
    await _rest(tester, 600);
    expect(find.text('Two of them contradict each other. See R4.', findRichText: true), findsOneWidget);
  });

  for (final isAsleep in [false, true]) {
    testWidgets('${isAsleep ? 'back from the background' : 'after a cut'}, a read that does not come is asked for again until it does', (tester) async {
      final desktop = _Desktop()..messages = _long;
      final (transport, _) = await open(tester, desktop);
      if (!isAsleep) {
        transport.emitState(PeerState.closed);
        await _rest(tester, 6000);
      }
      desktop
        ..messages = [..._long, _said('new', 'It is done.', at: '00:09:00.000', turn: 'turn-1')]
        ..unread = 2;
      isAsleep ? _sleepAndWake(tester) : transport.emitState(PeerState.connected);
      await _rest(tester, 1000);
      final old = find.textContaining('showing the last received state');
      expect(_bubbles(tester), isNot(contains('bubble-new')));
      expect(old, isAsleep ? findsNothing : findsOneWidget);
      await _rest(tester, 4000);
      expect(old, findsOneWidget);
      await _rest(tester, 2000);
      expect(_bubbles(tester), contains('bubble-new'));
      expect(old, findsNothing);
      final reads = desktop.reads;
      await tester.pump(const Duration(minutes: 5));
      expect(desktop.reads, reads);
    });
  }

  group('what it asked was answered on the computer', () {
    const first = 'Do I run them all?\n```options\n["Yes","No"]\n```', second = 'They pass. Do I publish it?\n```options\n["Yes","No"]\n```';
    final meanwhile = [_asked, _said('1', first), {..._asked, 'id': '2', 'content': 'Yes', 'created_at': '2026-12-25 00:05:00.000'}, _said('3', second, at: '00:09:00.000', turn: 'turn-2')];
    final yes = find.widgetWithText(OutlinedButton, 'Yes');

    testWidgets('and a tap on its answer, back from the background, says nothing to the next question', (tester) async {
      final desktop = _Desktop()..messages = [_asked, _said('1', first)];
      await open(tester, desktop);
      desktop
        ..messages = meanwhile
        ..answers = Completer();
      _sleepAndWake(tester);
      await _rest(tester, 200);
      await tester.tap(yes);
      await tester.pump();
      expect(tester.widget<OutlinedButton>(yes).onPressed, isNull, reason: 'it was heard');
      desktop.answers!.complete();
      desktop.answers = null;
      await _rest(tester, 600);
      expect(desktop.sent, isEmpty);
      // The next one is read, and answered.
      await tester.tap(yes);
      await _rest(tester, 200);
      expect(desktop.sent, hasLength(1));
    });

    testWidgets('and if it was not, the same tap answers it', (tester) async {
      final desktop = _Desktop()..messages = [_asked, _said('1', first)];
      await open(tester, desktop);
      desktop.answers = Completer();
      _sleepAndWake(tester);
      await _rest(tester, 200);
      await tester.tap(yes);
      await tester.pump();
      expect(desktop.sent, isEmpty);
      desktop.answers!.complete();
      desktop.answers = null;
      await _rest(tester, 200);
      expect(desktop.sent, hasLength(1));
    });

    testWidgets('and without knowing it nothing is said, and that is told', (tester) async {
      final desktop = _Desktop()..messages = [_asked, _said('1', first)];
      await open(tester, desktop);
      desktop.unread = 2;
      _sleepAndWake(tester);
      await _rest(tester, 200);
      await tester.tap(yes);
      await _rest(tester, 200);
      expect(desktop.sent, isEmpty);
      expect(find.descendant(of: find.byType(SnackBar), matching: find.text('Connection lost. Trying again…')), findsOneWidget);
      expect(tester.widget<OutlinedButton>(yes).onPressed, isNotNull);
    });

    testWidgets('and the next question takes no tap that was on its way to the first', (tester) async {
      final desktop = _Desktop()..messages = [_asked, _said('1', first)];
      final (transport, _) = await open(tester, desktop);
      final at = tester.getCenter(yes);
      desktop.messages = meanwhile;
      transport.emit(_news('agent_live'));
      final next = find.text('Decision · Do I publish it?');
      for (var ms = 0; ms < 3000 && !tester.any(next); ms += 16) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(next, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at);
      await _rest(tester, 400);
      expect(desktop.sent, isEmpty);
      await tester.tapAt(at);
      await _rest(tester, 200);
      expect(desktop.sent, hasLength(1));
    });
  });

  testWidgets('a message in the queue that could not be changed does not take the place of what is being written', (tester) async {
    final desktop = _Desktop()
      ..pending = const [{'queueId': 'q1', 'text': 'And the tests', 'deliveryMode': 'queue'}]
      ..live = _live()
      ..refuses = MissionRequestException(409, 'It is being answered already');
    await open(tester, desktop);
    final box = find.byKey(const ValueKey('mission-composer'));
    await tester.enterText(box, 'Wait, let me look');
    await tester.tap(find.text('And the tests', findRichText: true));
    await _rest(tester, 600);
    await tester.tap(find.text('Edit').last);
    await _rest(tester, 600);
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'And the tests, all of them');
    await tester.tap(find.text('Save'));
    await _rest(tester, 600);
    expect(tester.widget<TextField>(box).controller!.text, 'And the tests, all of them\nWait, let me look');
  });

  testWidgets('a message that is too long is kept whole, says so and does not go', (tester) async {
    final desktop = _Desktop();
    await open(tester, desktop);
    final box = find.byKey(const ValueKey('mission-composer')), long = 'x' * messageTextMax, tooLong = find.byKey(const ValueKey('order-too-long'));
    await tester.enterText(box, '$long and this is what matters');
    await tester.pump();
    expect(tester.widget<TextField>(box).controller!.text, endsWith('what matters'));
    expect(tester.widget<Text>(tooLong).data, 'It is too long: 40025 of 40000 characters.');
    await tester.tap(find.byKey(const ValueKey('mission-send')));
    await _rest(tester, 200);
    expect(desktop.sent, isEmpty);
    await tester.enterText(box, long);
    await tester.pump();
    expect(tooLong, findsNothing);
    await tester.tap(find.byKey(const ValueKey('mission-send')));
    await _rest(tester, 200);
    expect(desktop.sent, hasLength(1));
  });

  testWidgets('a computer that stops answering in the middle of a turn is said at once, and what it said meanwhile is there after', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live();
    final (transport, manager) = await open(tester, desktop, size: const Size(820, 1180));
    transport.emit(_grows('m1', 0, 'Two of them'));
    await _rest(tester, 400);
    expect(manager.followsWork, isTrue);
    LinkState light() => tester.widget<LinkHalo>(find.byType(LinkHalo)).state!;
    expect(light(), LinkState.online);
    manager.markSilent();
    await tester.pump();
    await tester.pump();
    expect(find.text('Connection lost. Trying again…'), findsOneWidget);
    expect(light(), LinkState.reconnecting);
    expect(find.textContaining('Disconnected'), findsNothing);
    // Another link takes its place, and the turn ended meanwhile.
    desktop
      ..messages = [..._long, _said('m1', 'Two of them contradict each other.', at: '00:01:00.000', turn: 'turn-1')]
      ..live = _atRest;
    final reads = desktop.reads;
    manager.adopt(FakeTransport());
    await _rest(tester, 400);
    expect(find.text('Two of them contradict each other.', findRichText: true), findsOneWidget);
    expect(desktop.reads, reads + 1, reason: 'one read tells it all');
    expect(find.text('Connection lost. Trying again…'), findsNothing);
    expect(find.byKey(const ValueKey('mission-stop')), findsNothing);
    expect(light(), LinkState.online);
    expect(manager.followsWork, isFalse);
  });

  testWidgets('with the keyboard up the state is one line and the end stays in sight', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live();
    final (transport, _) = await open(tester, desktop);
    transport.emit(_grows('m1', 0, 'Two of them contradict each other. ' * 5));
    await _rest(tester, 1200);
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await _rest(tester, 300);
    final bar = tester.getRect(find.byKey(const ValueKey('dock-summary'))), box = tester.getRect(find.byKey(const ValueKey('mission-composer-pill')));
    expect(box.bottom, lessThanOrEqualTo(844 - 336));
    expect(bar.height, lessThanOrEqualTo(36));
    expect(bar.bottom, lessThanOrEqualTo(box.top));
    void inSight() => expect(_bubbles(tester)['bubble-m1']!.bottom, lessThanOrEqualTo(bar.top));
    inSight();
    transport.emit(_grows('m1', 175, 'Which one is right is for you to say. ' * 5));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      inSight();
    }
    expect(_bubbles(tester)['bubble-m1']!.bottom, greaterThan(bar.top - 40));
  });

  testWidgets('the button beside the message box is in line with its words, whatever the size of the letters', (tester) async {
    // Wide enough for what the box says when it is empty to be one line, with the letters of the tests.
    await open(tester, _Desktop(), size: const Size(700, 844));
    double middle(String key) => tester.getCenter(find.byKey(ValueKey(key))).dy;
    for (final size in [1.0, 1.3, 1.6]) {
      tester.platformDispatcher.textScaleFactorTestValue = size;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _rest(tester, 300);
      expect(middle('mission-send'), closeTo(middle('mission-composer'), 1), reason: 'at $size');
    }
  });

  testWidgets('with less motion words are there as they come and nothing moves by itself', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live();
    final (transport, _) = await open(tester, desktop, still: true);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'it works and says nothing: there is nothing to draw');
    // What it says of itself has been read by now.
    await _rest(tester, 200);
    transport.emit(_grows('m1', 0, 'Two of them contradict each other.'));
    // It comes, and the next frame has it.
    await tester.pump();
    await tester.pump();
    expect(find.text('Two of them contradict each other.', findRichText: true), findsOneWidget);
    expect(find.text('Writing…'), findsOneWidget);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('while it works and says nothing only the halo of the message box moves, and at rest nothing does', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live()
      ..subagents = [{'id': 'x', 'description': 'Check the prices', 'phase': 'running'}]
      ..apps = const [MissionProcess(id: 'r1', pid: 1, status: 'running', command: 'npm run dev')];
    final (transport, _) = await open(tester, desktop);
    transport.emit(_works('w1'));
    await _rest(tester, 1500);
    expect(find.byKey(const ValueKey('pill-agents')), findsOneWidget);
    expect(find.byKey(const ValueKey('mission-activity')), findsOneWidget);
    expect(find.byType(WorkLine), findsOneWidget);
    expect(find.byKey(const ValueKey('composer-halo')), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 1);

    desktop
      ..live = _atRest
      ..subagents = const []
      ..messages = [..._long, _workOf('w1', read: 1), _said('2x', 'Nothing contradicts them.', at: '00:01:04.000', turn: 'turn-1')];
    transport.emit(_news('agent_done'));
    await _rest(tester, 4000);
    expect(find.byKey(const ValueKey('composer-halo')), findsNothing);
    expect(find.byKey(const ValueKey('mission-activity')), findsOneWidget, reason: 'its app goes on');
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('while nothing comes nothing is drawn but the clock, and nothing at all when nobody sees the page', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live();
    final (transport, _) = await open(tester, desktop, still: true);
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    transport.emit(_grows('m1', 0, 'Two of them contradict each other.'));
    await tester.pump(const Duration(seconds: 3));
    expect(tester.binding.hasScheduledFrame, isFalse);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    desktop.live = _live(piece: {'id': 'm1', 'startedAt': '2026-12-25T00:01:00.000Z'}, text: 'Two of them contradict each other. See R4.');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Two of them contradict each other. See R4.', findRichText: true), findsOneWidget);
  });

  testWidgets('what it uses is looked at now and then while it works, and soon once it is at rest', (tester) async {
    final desktop = _Desktop()..live = _live();
    final (transport, _) = await open(tester, desktop);
    Future<int> readsAfter(int seconds) async {
      final before = desktop.reads;
      transport.emit(_news('agent_usage'));
      await tester.pump(Duration(seconds: seconds));
      return desktop.reads - before;
    }

    expect([await readsAfter(10), await readsAfter(10)], [0, 0]);
    expect(await readsAfter(10), 1);
    desktop.live = _atRest;
    transport.emit(_news('agent_live'));
    await tester.pump(const Duration(seconds: 1));
    expect(await readsAfter(3), 1);
  });

  testWidgets('what it asks can be answered once its last word is out, and not before', (tester) async {
    const text = 'I have read them. Which one is right?\n```options\n["The first","The second"]\n```';
    final desktop = _Desktop()
      ..messages = _long
      ..live = _live();
    final (transport, _) = await open(tester, desktop);
    transport.emit(_grows('m1', 0, text));
    await tester.pump(const Duration(milliseconds: 20));
    desktop
      ..messages = [..._long, _said('m1', text, at: '00:01:00.000', turn: 'turn-1')]
      ..live = _atRest;
    transport
      ..emit(_closes('m1', text.length))
      ..emit(_news('agent_done'));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.widgetWithText(OutlinedButton, 'The first'), findsNothing);
    expect(find.textContaining('options', findRichText: true), findsNothing);
    await _rest(tester, 1500);
    expect(find.widgetWithText(OutlinedButton, 'The first').hitTestable(), findsOneWidget);
    expect(find.text('Decision · Which one is right?'), findsOneWidget);
    expect(_bubbles(tester)['bubble-m1']!.bottom, lessThan(tester.getRect(find.widgetWithText(OutlinedButton, 'The first')).top));
  });

  testWidgets('a computer that keeps a whole turn in one message is followed too, and its bubble stays when it is read', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..live = const {'isStreaming': true, 'streamingText': ''};
    final (transport, _) = await open(tester, desktop);
    for (final words in ['Two of them ', 'contradict ', 'each other.']) {
      transport.emit(_news('agent_stream', {'delta': words}));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await _rest(tester, 600);
    final words = find.text('Two of them contradict each other.', findRichText: true), element = tester.element(words), at = tester.getRect(words);
    desktop
      ..messages = [..._long, {'id': 'whole', 'role': 'assistant', 'content': 'Two of them contradict each other.', 'created_at': '2026-12-25 00:01:00.000'}]
      ..live = const {'isStreaming': false, 'streamingText': ''};
    transport.emit(_news('agent_done'));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.element(words), same(element));
      expect(tester.getRect(words), rectMoreOrLessEquals(at, epsilon: .6), reason: 'frame $i');
    }
  });

  testWidgets('opened without a connection it says that, once, and shows the conversation when there is one', (tester) async {
    final desktop = _Desktop()
      ..messages = _long
      ..isAway = true;
    final (transport, manager) = await open(tester, desktop);
    expect(find.text('Connection lost. Trying again…'), findsOneWidget);
    expect(find.textContaining('not available'), findsNothing);
    expect(find.textContaining('showing the last'), findsNothing);
    desktop.isAway = false;
    manager.adopt(transport);
    await _rest(tester, 600);
    expect(find.text('Connection lost. Trying again…'), findsNothing);
    expect(_bubbles(tester), contains('bubble-11'));
  });

  testWidgets('with a keyboard what can be done with an answer is reached and done, and End goes to the end', (tester) async {
    await open(tester, _Desktop()..messages = _long);
    final copies = find.descendant(of: find.byKey(_conversation), matching: find.byType(CopyTurnButton));
    bool isReached() => copies.evaluate().any((button) => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<CopyTurnButton>() == button.widget);
    final toEnd = find.byKey(const ValueKey('jump-to-latest'));
    bool isHiddenReached() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<Pressable>() == toEnd.evaluate().single.widget;
    // Backwards from the message box: what goes just before it.
    await tester.tap(find.byKey(const ValueKey('mission-composer')));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    for (var i = 0; i < 20 && !isReached(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(isHiddenReached(), isFalse, reason: 'at the end there is no button that goes to it');
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(isReached(), isTrue);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(copied, startsWith('Answer '));
    await tester.drag(find.byKey(_conversation), const Offset(0, 400));
    await _rest(tester);
    expect(_position(tester).extentAfter, greaterThan(200));
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await _rest(tester);
    expect(_position(tester).extentAfter, lessThan(1));
  });

  testWidgets('a screen reader hears that it works, each thing it says and that it replied', (tester) async {
    final turn = recordedTurns.first, desktop = _Desktop()..live = _atRest;
    final (transport, _) = await open(tester, desktop);
    tester.takeAnnouncements();
    desktop.live = _live();
    transport.emit(_news('agent_input_started'));
    await play(tester, transport, desktop, turn);
    await _rest(tester, 2500);
    final heard = [for (final one in tester.takeAnnouncements()) one.message];
    expect(heard.first, 'Agent is working…');
    expect(heard.last, 'Agent replied');
    expect(saidTwice, findsNothing);
    final said = [for (final m in turn.end['messages'] as List) if (m['role'] == 'assistant') spokenStart(m['content'] as String)];
    expect(heard, hasLength(said.length + 2));
    for (final (index, start) in said.indexed) {
      expect(heard[index + 1], startsWith(start));
    }
  });
}

/// Where each message is.
Map<String, Rect> _bubbles(WidgetTester tester) => {
  for (final element in find.byWidgetPredicate((widget) => widget is KeyedSubtree && '${widget.key}'.contains('bubble-')).evaluate())
    '${(element.widget.key! as ValueKey).value}': tester.getRect(find.byElementPredicate((one) => identical(one, element))),
};

/// The first words of a message, as they are seen.
String spokenStart(String markdown) => markdown.replaceAll(RegExp(r'[*`#]|^- '), '').trim().split('\n').first.split(' ').take(4).join(' ').trim();

/// Goes up to the beginning. All the words there are, and how many lines of work.
Future<({String words, int lines})> _readUp(WidgetTester tester) async {
  final parts = <String>{}, lines = <Element>{};
  final inside = find.descendant(of: find.byKey(_conversation), matching: find.byType(RichText));
  for (var i = 0; i < 60; i++) {
    parts.addAll([for (final text in tester.widgetList<RichText>(inside)) text.text.toPlainText()]);
    lines.addAll(find.byType(WorkLine).evaluate());
    if (_position(tester).extentBefore <= 0) break;
    await tester.drag(find.byKey(_conversation), const Offset(0, 200));
    await tester.pump(const Duration(milliseconds: 100));
  }
  return (words: parts.join('\n').replaceAll('\u00a0', ' '), lines: lines.length);
}

ScrollPosition _position(WidgetTester tester) => tester.state<ScrollableState>(find.descendant(of: find.byKey(_conversation), matching: find.byType(Scrollable)).first).position;

/// The phone is locked for a while, and unlocked.
void _sleepAndWake(WidgetTester tester) {
  for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

/// Time, not stillness: the agent at work never stands still.
Future<void> _rest(WidgetTester tester, [int ms = 1000]) async {
  for (var i = 0; i < ms ~/ 50; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
