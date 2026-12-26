import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/status_pills.dart';

MissionSubagent _one(String id, {String? type, String phase = 'running', String description = ''}) => MissionSubagent(id: id, description: description, phase: phase, type: type);

Widget _app(Widget child) => MaterialApp(theme: buildAppTheme(), home: Scaffold(body: Material(child: child)));

void main() {
  testWidgets('a command that an agent left running is told as what it is', (tester) async {
    for (final (agents, says, icon) in [
      ([_one('a', phase: 'idle')], '1 agent', Icons.smart_toy_outlined),
      ([_one('a', phase: 'idle'), _one('b', type: 'shell', phase: 'idle'), _one('c', type: 'shell', phase: 'idle')], '1 agent · 2 commands in the background', Icons.smart_toy_outlined),
      ([_one('b', type: 'shell', phase: 'idle')], '1 command in the background', Icons.terminal),
    ]) {
      await tester.pumpWidget(_app(MissionStatusPills(key: UniqueKey(), agents: agents)));
      expect(find.text(says), findsOneWidget);
      expect(find.byIcon(icon), findsOneWidget);
    }
    await tester.pumpWidget(_app(SubagentList(agents: [_one('b', type: 'shell'), _one('a', type: 'reviewer', description: 'Read the change')], onStop: (_) async {})));
    expect(find.descendant(of: find.byKey(const ValueKey('agent-b')), matching: find.textContaining('Command')), findsNWidgets(2));
    expect(find.textContaining('shell'), findsNothing);
    expect(find.textContaining('reviewer'), findsOneWidget);
    expect(find.text('Stop all'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
