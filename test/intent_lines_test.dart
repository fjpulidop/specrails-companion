import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';

void main() {
  test('a turn Desktop wrote for the agent says so', () {
    expect(MissionMessage.fromJson({'id': 'a', 'role': 'user', 'content': 'The rail goes on.', 'automatic': 'rail'}).automatic, 'rail');
    expect(MissionMessage.fromJson({'id': 'b', 'role': 'user', 'content': 'hi'}).automatic, isNull);
  });

  testWidgets('an automatic turn is a quiet line that opens what the agent was told', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: AutomaticTurnLine(label: "Automatic turn · The rail's supervisor", text: 'The checks of the pull request failed.')),
    ));
    expect(find.text("Automatic turn · The rail's supervisor"), findsOneWidget);
    expect(find.text('The checks of the pull request failed.'), findsNothing);
    await tester.tap(find.text("Automatic turn · The rail's supervisor"));
    await tester.pumpAndSettle();
    expect(find.text('The checks of the pull request failed.'), findsOneWidget);
  });
}
