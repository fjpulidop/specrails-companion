import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/mission_feed.dart';
import 'package:specrails_companion/features/missions/turn_reader.dart';

import 'page.dart';

MissionSnapshot _view({List<Map<String, Object?>> messages = const [], bool working = false}) => MissionSnapshot.fromJson({
  'conversation': const {'id': 'mission-1', 'title': 'Cancellations'},
  'messages': messages,
  'live': {'isStreaming': working, 'turn': working ? {'id': 'turn-1', 'origin': 'user', 'startedAt': '2026-12-25T00:00:00.000Z', 'piece': null} : null},
});
const _said = {'id': '1', 'role': 'assistant', 'content': 'I look at the **notes**.', 'created_at': '2026-12-25 00:00:01.000', 'core_turn_id': 'turn-1'};
Map<String, Object?> _end(String status, String code) => {
  'id': '9', 'role': 'system', 'content': '', 'created_at': '2026-12-25 00:00:09.000', 'core_turn_id': 'turn-1',
  'card': {'kind': 'turn-end', 'status': status, 'code': code, 'turnId': 'turn-1'},
};
Map<String, dynamic> _closes(String id, int length) => {
  'event': 'agent_message', 'complete': true,
  'message': {'id': id, 'role': 'assistant', 'created_at': '2026-12-25 00:00:01.000', 'core_turn_id': 'turn-1', 'length': length},
};

void main() {
  Future<BuildContext> page(WidgetTester tester, {String language = 'en'}) async {
    await showOnPhone(tester, const SizedBox(), language: language);
    return tester.element(find.byType(Scaffold));
  }

  testWidgets('says that it works, each thing when it is said, and how it ended', (tester) async {
    final context = await page(tester);
    final feed = MissionFeed(_view(messages: [_said])), reader = TurnReader(feed);
    expect(reader.says(context, feed), isEmpty, reason: 'what was there is not said');
    feed.begin();
    expect(reader.says(context, feed), ['Agent is working…']);
    feed.hear({'event': 'agent_stream', 'messageId': '2', 'offset': 0, 'delta': 'They say *24 hours*.', 'turnId': 'turn-2', 'origin': 'user', 'startedAt': '2026-12-25T00:00:02.000Z'});
    expect(reader.says(context, feed), isEmpty, reason: 'it grows');
    feed.hear(_closes('2', 20));
    expect(reader.says(context, feed), ['They say 24 hours.']);
    feed.hear({'event': 'agent_done'});
    expect(reader.says(context, feed), isEmpty, reason: 'how it ended is not known yet');
    feed.read(_view(messages: [_said, {..._said, 'id': '2', 'content': 'They say *24 hours*.', 'core_turn_id': 'turn-2'}]));
    expect(reader.says(context, feed, settled: true), ['Agent replied']);
    expect(reader.says(context, feed, settled: true), isEmpty);
  });

  testWidgets('a stop and a cut are said once, and the end in its own words', (tester) async {
    final context = await page(tester, language: 'es');
    final feed = MissionFeed(_view(working: true)), reader = TurnReader(feed);
    expect(reader.says(context, feed, away: true), ['Sin conexión. Reintentando…']);
    expect(reader.says(context, feed, away: true), isEmpty);
    expect(reader.says(context, feed, stopping: true), ['Deteniendo…']);
    expect(reader.says(context, feed, stopping: true), isEmpty);
    feed.hear({'event': 'agent_done'});
    expect(reader.says(context, feed), isEmpty);
    feed.read(_view(messages: [_end('stopped', 'stopped')]));
    expect(reader.says(context, feed, settled: true), ['Lo detuviste tú']);
  });

  test('the words of what it said, without marks, cards nor more than one listens to', () {
    expect(spokenWords('## Rules\n\n- **24 hours** of `notice`\n- a [link](https://example.com)\n\n| Case | Fee |\n|---|---|\n| late | 10 % |'), 'Rules\n24 hours of notice\na link\nCase, Fee\nlate, 10 %');
    expect(spokenWords('1. First\n   - inside *it*\n2. Second'), 'First\ninside it\nSecond');
    expect(spokenWords('Shall I?\n```options\n["Yes","No"]\n```'), 'Shall I?');
    final long = spokenWords('word ' * 400);
    expect(long.length, lessThanOrEqualTo(601));
    expect(long, endsWith('word…'));
  });

  test('what it asks is its last question, whatever is said around it', () {
    const answers = '\n```options\n["Yes","No"]\n```';
    for (final (said, asked) in [
      ('I have read `src/calendar.js`. It needs your OK. May I run it?', 'May I run it?'),
      ('Is it v1.2? Shall I run `npm test` in 3.5 s? I will tell you how it went.', 'Shall I run npm test in 3.5 s?'),
      ('Lo he leído.\n\nSi quieres, ¿lo ejecuto?', 'Si quieres, ¿lo ejecuto?'),
      ('読みました。実行しますか？', '実行しますか？'),
      ('Why does it fail? The date is wrong.\n\nChoose what to do:', 'Choose what to do:'),
      ('${'A long text. ' * 80}Which one?', 'Which one?'),
    ]) {
      expect(askedIn('$said$answers'), asked);
    }
  });
}
