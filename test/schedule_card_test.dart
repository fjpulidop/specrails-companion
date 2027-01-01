import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/live_markdown.dart';
import 'package:specrails_companion/features/missions/mission_protocol.dart';
import 'package:specrails_companion/features/schedule/schedule_card.dart';
import 'schedule_test_support.dart';

Finder _key(String key) => find.byKey(ValueKey(key));
const _plan = '{"specs":["#51","#54"],"at":"23:30"}', _id = 'm1:schedule-plan:0';

Map<String, dynamic> _card({int count = 4, String where = 'Tonight, 23:30 · leaves 20% of your plan free'}) => {
  'count': count,
  'rows': [
    {'ref': 'chain:shop/K3', 'title': 'Order notices', 'line': '3 in a chain: #51, #52 and #53', 'isChain': true},
    {'ref': 'spec:shop/54', 'title': 'Filter orders by date', 'line': '4 criteria'},
  ],
  'where': where,
  'start': startOf('2027-01-01T22:30:00.000Z', 'Tonight, 23:30'),
};

void main() {
  late int decided;
  setUp(() => decided = 0);
  Widget card({bool canDecide = true, String? status, Map<String, dynamic> data = const {}}) => Scaffold(
    body: SingleChildScrollView(
      child: SchedulePlanCard(
        missionId: 'c1',
        part: parseMissionProtocol('```schedule-plan\n$_plan\n```').single,
        card: MissionCardState(id: _id, kind: schedulePlanKind, messageId: 'm1', pending: status == null, decided: status, data: data),
        canDecide: canDecide,
        onDecided: () => decided++,
      ),
    ),
  );

  testWidgets('it says which, when and with what limits, and one tap accepts it', (tester) async {
    final tools = ScheduleTools((_, args) => args['confirm'] == null ? held(args, card: _card()) : ok());
    await pumpSchedule(tester, tools, card());
    expect(find.text('4 Specs'), findsOneWidget);
    expect(find.text('Order notices'), findsOneWidget);
    expect(find.text('#54 Filter orders by date'), findsOneWidget);
    expect(find.text('Tonight, 23:30 · leaves 20% of your plan free'), findsOneWidget);
    expect(decided, 0);
    await tester.tap(_key('schedule-plan-accept'));
    await tester.pumpAndSettle();
    expect(tools.calls.last, {'tool': 'specrails_missions', 'action': 'card_decide', 'ref': 'mission:c1', 'cardId': _id, 'decision': 'approve', 'confirm': 't1'});
    expect(decided, 1);
  });

  testWidgets('a yes that is too old is given again for the same; for another thing it is shown first', (tester) async {
    var now = _card();
    final tools = ScheduleTools((_, args) => switch (args['confirm']) { null => held(args, card: _card()), 't1' => held(args, token: 't2', card: now, stale: true), _ => ok() });
    await pumpSchedule(tester, tools, card());
    await tester.tap(_key('schedule-plan-accept'));
    await tester.pumpAndSettle();
    expect(tools.calls.map((one) => one['confirm']), [null, 't1', 't2']);
    expect(decided, 1);

    await tester.pumpWidget(const SizedBox());
    tools.calls.clear();
    now = _card(count: 1, where: 'Tomorrow, 23:30');
    await pumpSchedule(tester, tools, card());
    await tester.tap(_key('schedule-plan-accept'));
    await tester.pumpAndSettle();
    expect(decided, 1);
    expect(find.text('This changed on Desktop. Review it again.'), findsOneWidget);
    expect(find.text('Tomorrow, 23:30'), findsOneWidget);
    await tester.tap(_key('schedule-plan-accept'));
    await tester.pumpAndSettle();
    expect(tools.calls.last['confirm'], 't2');
    expect(decided, 2);
  });

  testWidgets('changed before it is accepted, it is decided with what they chose', (tester) async {
    final tools = ScheduleTools((tool, args) {
      if (tool == 'specrails_specs') return ok(choices());
      return args['confirm'] == null ? held(args, card: _card()) : ok();
    });
    await pumpSchedule(tester, tools, card());
    await tester.tap(_key('schedule-plan-change'));
    await tester.pumpAndSettle();
    await tester.tap(_key('schedule-choice-chain:shop/K3'));
    await tester.tap(_key('schedule-share'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nothing'));
    await tester.pumpAndSettle();
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    expect(tools.calls.last, {
      'tool': 'specrails_missions', 'action': 'card_decide', 'ref': 'mission:c1', 'cardId': _id, 'decision': 'approve', 'confirm': 't1', //
      'options': {'at': '2027-01-01T22:30:00.000Z', 'until': '07:00', 'keepFree': null, 'spendUsd': null, 'refs': ['spec:shop/54']},
    });
    expect(decided, 1);
  });

  testWidgets('no, thanks; and what was decided stays said', (tester) async {
    final tools = ScheduleTools((_, args) => args['decision'] == 'approve' ? held(args, card: _card()) : ok());
    await pumpSchedule(tester, tools, card());
    await tester.tap(_key('schedule-plan-dismiss'));
    await tester.pumpAndSettle();
    expect(tools.calls.last['decision'], 'dismiss');
    expect(decided, 1);
    await pumpSchedule(tester, tools, card(status: 'dismissed'));
    expect(find.text('You did not schedule it.'), findsOneWidget);
    expect(_key('schedule-plan'), findsNothing);
  });

  testWidgets('where it cannot be decided it says which ones they are, and asks nothing', (tester) async {
    final tools = ScheduleTools((_, _) => ok());
    await pumpSchedule(tester, tools, card(canDecide: false));
    expect(find.text('#51, #54'), findsOneWidget);
    expect(_key('schedule-plan-accept'), findsNothing);
    expect(tools.calls, isEmpty);
  });

  test('each proposal of a message has its number, also after one that cannot be read, and as it is written', () {
    const text = 'Here.\n\n```schedule-plan\n{"specs":\n```\n\nAnd:\n\n```schedule-plan\n$_plan\n```\n\n```json\n$_plan\n```';
    final parts = parseMissionProtocol(text);
    expect([for (final part in parts) (part.kind, part.proposalIndex)], [('markdown', 0), ('invalid', 0), ('markdown', 0), ('schedule-plan', 1), ('schedule-plan', 2)]);
    final live = SaidReader();
    List<MissionPart> seen = const [];
    for (var i = 1; i <= text.length; i++) {
      seen = live.read(text.substring(0, i), whole: i == text.length);
      // It is never drawn as code first.
      expect(seen.where((part) => part.text.contains('"specs"') && part.kind == 'markdown'), isEmpty);
    }
    expect(seen.where((part) => part.kind == 'schedule-plan').last.proposalIndex, greaterThanOrEqualTo(1));
  });

  test('what only says what would be done is a read', () {
    Map<String, dynamic> decide(String card, String decision, [String? confirm]) => {'action': 'card_decide', 'cardId': card, 'decision': decision, 'confirm': ?confirm};
    expect(isMcpRead({'action': 'schedule', 'options': {'view': 'mobile'}}), isTrue);
    expect(isMcpRead({'action': 'schedule', 'options': {'op': 'add'}}), isFalse);
    expect(isMcpRead(decide(_id, 'approve')), isTrue);
    expect(isMcpRead(decide(_id, 'dismiss')), isFalse);
    expect(isMcpRead(decide(_id, 'approve', 't1')), isFalse);
    expect(isMcpRead(decide('m1:workspace-plan:0', 'approve')), isFalse);
  });
}
