import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/mission_cards.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';

void main() {
  test('Intent history rows read as plain system lines; Back to Intent stays silent', () {
    expect(intentBoundaryLine({'kind': 'flow-boundary', 'event': 'paused', 'reason': 'paused'})?.text, 'Intent paused');
    expect(intentBoundaryLine({'kind': 'flow-boundary', 'event': 'resumed', 'reason': 'resumed'})?.text, 'Intent resumed');
    expect(intentBoundaryLine({'kind': 'flow-boundary', 'event': 'left', 'reason': 'handed_off'})?.text, 'Handed off to a rail');
    expect(intentBoundaryLine({'kind': 'flow-boundary', 'event': 'left', 'reason': 'discarded'})?.text, 'Intent discarded');
    expect(intentBoundaryLine({'kind': 'flow-boundary', 'event': 'entered', 'reason': 'returned'}), isNull);
  });

  test('a held run says why instead of "In progress"', () {
    expect(runHoldLabel('paused'), 'Paused');
    expect(runHoldLabel('question'), 'Waiting for your answer');
    expect(runHoldLabel('provider_limit'), 'Paused: usage limit reached');
    expect(runHoldLabel('something-new'), 'Paused');
  });

  test('a turn Desktop wrote for the agent says so', () {
    expect(MissionMessage.fromJson({'id': 'a', 'role': 'user', 'content': 'Entered Intent: …', 'automatic': 'opening'}).automatic, 'opening');
    expect(MissionMessage.fromJson({'id': 'b', 'role': 'user', 'content': 'hi'}).automatic, isNull);
  });

  testWidgets('an automatic turn is a quiet line that opens what the agent was told', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: AutomaticTurnLine(label: 'Automatic turn · Back to Intent', text: 'The reviewer asked for tests.')),
    ));
    expect(find.text('Automatic turn · Back to Intent'), findsOneWidget);
    expect(find.text('The reviewer asked for tests.'), findsNothing);
    await tester.tap(find.text('Automatic turn · Back to Intent'));
    await tester.pumpAndSettle();
    expect(find.text('The reviewer asked for tests.'), findsOneWidget);
  });
}
