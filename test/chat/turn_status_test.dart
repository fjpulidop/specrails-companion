import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/mission_feed.dart';
import 'package:specrails_companion/features/missions/mission_stage.dart';
import 'package:specrails_companion/features/missions/turn_lines.dart';
import 'package:specrails_companion/features/missions/turn_status.dart';

import 'page.dart';

MissionSnapshot _view(Map<String, Object?> live, {bool inPieces = true}) => MissionSnapshot.fromJson({
  'conversation': const {'id': 'mission-1', 'title': 'Cancellations'},
  'messages': const <Object>[],
  'live': {if (inPieces) 'turn': null, ...live},
});
Map<String, dynamic> _says(String id, String words) => {'event': 'agent_stream', 'messageId': id, 'offset': 0, 'delta': words, 'turnId': 'turn-1', 'origin': 'user', 'startedAt': '2026-12-25T00:00:00.000Z'};
Map<String, dynamic> _call(String id, {required int running, int calls = 1}) => {
  'event': running > 0 ? 'agent_tool' : 'agent_tool_result', 'tool': 'Bash', 'do': 'run', 'turnId': 'turn-1', 'workId': id,
  'work': {'kind': 'turn-work', 'turnId': 'turn-1', 'startedAt': '2026-12-25T00:00:00.000Z', 'calls': calls, 'running': running, 'did': [{'do': 'run', 'n': 1}]},
};

void main() {
  test('says what happens now, and does not go to another word between two calls', () {
    final feed = MissionFeed(_view({'isStreaming': false}))..begin(), watch = TurnWatch();
    final start = DateTime.now();
    String says(int ms, {bool writing = false}) => watch.says(feed, writing: writing, now: start.add(Duration(milliseconds: ms))).key;
    expect(says(0), 'Thinking…');
    feed.hear(_says('1', 'I look at the notes.'));
    expect(says(1000, writing: true), 'Writing…');
    feed.hear(_call('2', running: 1));
    expect(says(2000, writing: true), 'Working…', reason: 'a call runs while the last words come out');
    expect(says(2800), 'Working…');
    feed.hear(_call('2', running: 0));
    expect(says(2900), 'Working…');
    expect(says(3800), 'Working…', reason: 'the next one may take most of a second to begin');
    feed.hear(_call('2', running: 1, calls: 2));
    expect(says(3850), 'Working…');
    feed.hear(_call('2', running: 0, calls: 2));
    expect(says(4000), 'Working…');
    expect(says(4999), 'Working…');
    expect(says(5001), 'Thinking…');
  });

  test('says in how long it would be another thing', () {
    final feed = MissionFeed(_view({'isStreaming': false}))..begin(), watch = TurnWatch(), now = DateTime.now();
    expect(watch.says(feed, writing: false, now: now).until!.inSeconds, closeTo(45, 1));
    expect(watch.says(feed, writing: true, now: now).until, const Duration(milliseconds: 700), reason: 'the word that is there can be read');
    expect(watch.says(feed, writing: true, now: now.add(const Duration(milliseconds: 700))).key, 'Writing…');
    expect(watch.says(feed, writing: false, now: now.add(const Duration(seconds: 1))).until, const Duration(seconds: 1));
    expect(watch.says(feed, writing: false, stopping: true, now: now).until, isNull);
  });

  test('with no news for long it says that it goes on, and a cut or a stop above everything', () {
    final feed = MissionFeed(_view({'isStreaming': false}))..begin(), watch = TurnWatch();
    final later = DateTime.now().add(const Duration(seconds: 46));
    expect(watch.says(feed, writing: false, now: later).key, 'Still thinking…');
    feed.hear(_call('2', running: 1));
    expect(watch.says(feed, writing: false, now: later.add(const Duration(seconds: 1))).key, 'Still working…');
    expect(watch.says(feed, writing: true, away: true, now: later).key, 'Connection lost. Trying again…');
    expect(watch.says(feed, writing: true, away: true, stopping: true, now: later).key, 'Stopping…');
    feed.hear({'event': 'agent_session_notice', 'code': 'provider.retrying'});
    expect(watch.says(feed, writing: false, now: later).key, 'Connection lost. Trying again…');
    feed.hear(_says('1', 'Here it is.'));
    expect(watch.says(feed, writing: true, now: later.add(const Duration(seconds: 2))).key, 'Writing…');
  });

  test('each word stays for long enough to be read', () {
    final cases = jsonDecode(File('test/chat/status-word-cases.json').readAsStringSync()) as List;
    const words = {
      'sending': 'Sending…', 'thinking': 'Thinking…', 'writing': 'Writing…', 'working': 'Working…', //
      'retrying': 'Connection lost. Trying again…', 'stopping': 'Stopping…',
    };
    final start = DateTime(2026);
    DateTime at(int ms) => start.add(Duration(milliseconds: ms));
    for (final one in cases.cast<Map<String, dynamic>>()) {
      final said = ReadableWord(), changes = <List<Object>>[], facts = [for (final [ms, word] in one['is'] as List) (ms as int, words[word]!)];
      // Asked again each time that something is another thing, and when it said it would be.
      final asks = SplayTreeSet<int>.of([for (final (ms, _) in facts) ms]);
      while (asks.isNotEmpty) {
        final ms = asks.first;
        asks.remove(ms);
        final now = facts.lastWhere((word) => word.$1 <= ms).$2, says = said.after((key: now, values: const {}, until: null), at(ms));
        if (changes.isEmpty || changes.last[1] != says.key) changes.add([ms, says.key]);
        if (says.until case final until?) asks.add(ms + until.inMilliseconds);
      }
      expect(changes, [for (final [ms, word] in one['says'] as List) [ms, words[word]!]], reason: one['of'] as String);
    }
  });

  test('nobody thinks about a message that has not arrived', () {
    final feed = MissionFeed(_view({'isStreaming': false}))..begin(), watch = TurnWatch(), sent = feed.lastNews!;
    TurnSays says(int ms, {bool away = false}) => watch.says(feed, writing: false, away: away, sentAt: sent, now: sent.add(Duration(milliseconds: ms)));
    expect(says(100), (key: 'Thinking…', values: const <String, Object>{}, until: const Duration(milliseconds: 1900)), reason: 'it nearly always takes less than one sees');
    expect(says(2000).key, 'Sending…');
    expect(says(7000, away: true).key, 'Connection lost. Trying again…');
    feed.hear(_call('2', running: 1));
    expect(says(8000).key, 'Working…', reason: 'its first news say it too');
  });

  test('a turn nobody asked for says what it is for', () {
    final feed = MissionFeed(_view({'isStreaming': false}))..hear({'event': 'agent_turn_started'});
    expect(TurnWatch().says(feed, writing: false, now: DateTime.now()).key, 'Agent is reviewing background results…');
  });

  test('where the work has no line of its own it says which tool runs', () {
    final feed = MissionFeed(_view({'isStreaming': false}, inPieces: false))..begin(), watch = TurnWatch();
    String says() => watch.says(feed, writing: false, now: DateTime.now().add(const Duration(seconds: 1))).key;
    feed.hear({'event': 'agent_tool', 'tool': 'Read'});
    expect(says(), 'Reading');
    feed.hear({'event': 'agent_tool_result', 'tool': 'Read'});
    says();
    expect(watch.says(feed, writing: false, now: DateTime.now().add(const Duration(seconds: 2))).key, 'Thinking…');
  });

  test('everything it can say has its words in every language', () {
    final keys = [
      for (final kind in workKinds.values) ...[kind.one, kind.many],
      for (final key in ['Thinking…', 'Writing…', 'Working…', 'Still thinking…', 'Still working…', 'Stopping…', 'Connection lost. Trying again…', 'Agent is reviewing background results…']) key,
      for (final key in ['1 asked for your OK', '{n} asked for your OK', '1 failed', '{n} failed', 'Agent is working…', 'Agent replied', '1 new message', '{n} new messages']) key,
    ];
    for (final language in languageNames.keys) {
      for (final key in keys) {
        expect(translations[language], contains(key), reason: language);
        if (language != 'en') expect(translations[language]![key], isNot(key), reason: '$language: $key');
      }
    }
  });

  testWidgets('its clock is of this phone, and a screen reader does not hear it', (tester) async {
    final semantics = tester.ensureSemantics();
    final began = DateTime.now().subtract(const Duration(seconds: 72)).toUtc().toIso8601String();
    final feed = MissionFeed(_view({'isStreaming': true, 'startedAt': began, 'turn': {'id': 'turn-1', 'origin': 'user', 'startedAt': began, 'piece': null}}));
    final stage = MissionStage()..take(feed.rows);
    Widget status({bool stopping = false}) => TurnStatus(feed: feed, stage: stage, stopping: stopping, style: const TextStyle(fontSize: 13));
    await showOnPhone(tester, status());
    expect(wordsSeen(tester), matches(r'^Thinking… 1m 1\ds$'));
    expect(find.bySemanticsLabel('Thinking…'), findsOneWidget);
    await showOnPhone(tester, status(stopping: true), language: 'es');
    expect(wordsSeen(tester), startsWith('Deteniendo…'));
    // At twice the size, on a narrow phone, it is all read.
    await showOnPhone(tester, status(), language: 'de', scale: 2, width: 200);
    expect(tester.takeException(), isNull);
    expect(wordsSeen(tester), matches(r'1m 1\ds$'));
    semantics.dispose();
  });

  testWidgets('with less motion it writes while words come, and thinks a second after the last', (tester) async {
    final feed = MissionFeed(_view({'isStreaming': false}))..begin(), stage = MissionStage()..take(const []);
    await showOnPhone(tester, TurnStatus(feed: feed, stage: stage, style: const TextStyle(fontSize: 13)));
    expect(wordsSeen(tester), startsWith('Thinking…'));
    Future<void> wait(int ms) async {
      await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
      await tester.pump(Duration(milliseconds: ms));
    }

    await wait(710);
    feed.hear(_says('1', 'I look at the notes.'));
    stage.take(feed.rows, whole: true);
    await tester.pump();
    expect(wordsSeen(tester), startsWith('Writing…'));
    await wait(800);
    expect(wordsSeen(tester), startsWith('Writing…'));
    await wait(210);
    expect(wordsSeen(tester), startsWith('Thinking…'));
  });

  testWidgets('it goes to another word when its time comes, without any news', (tester) async {
    final feed = MissionFeed(_view({'isStreaming': false}))..begin()..hear(_call('2', running: 1)), stage = MissionStage()..take(const []);
    Widget status() => TurnStatus(feed: feed, stage: stage, style: const TextStyle(fontSize: 13));
    await showOnPhone(tester, status());
    expect(wordsSeen(tester), startsWith('Working…'));
    feed.hear(_call('2', running: 0));
    await showOnPhone(tester, status());
    expect(wordsSeen(tester), startsWith('Working…'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1010)));
    await tester.pump(const Duration(milliseconds: 1010));
    expect(wordsSeen(tester), startsWith('Thinking…'));
  });
}
