import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/features/missions/mission_cards.dart';
import 'package:specrails_companion/features/missions/mission_protocol.dart';

const plan = {
  'project': {'name': 'Tienda de demo'},
  'repositories': [
    {'name': 'long-repository-name-with-many-words-that-must-wrap'},
    {'name': 'api'},
  ],
};
String fence(String tag, Object value) => '```$tag\n${jsonEncode(value)}\n```';
void main() {
  test('promotes the plan payload and preserves surrounding prose', () {
    final parts = parseMissionProtocol('Before\n${fence('json', plan)}\nAfter');
    expect(parts.map((p) => p.kind), ['markdown', 'workspace-plan', 'markdown']);
    expect(parts.last.text, 'After');
    expect((parts[1].data['project'] as Map)['name'], 'Tienda de demo');
  });
  test('the last plan wins', () {
    final second = {...plan, 'project': {'name': 'Second'}};
    final parts = parseMissionProtocol('${fence('workspace-plan', plan)}\n${fence('workspace-plan', second)}');
    expect(parts.where((p) => p.kind == 'workspace-plan').length, 1);
    expect((parts.singleWhere((p) => p.kind == 'workspace-plan').data['project'] as Map)['name'], 'Second');
  });
  test('does not expose partial protocol JSON or turn code examples into cards', () {
    for (final tag in ['workspace-plan', 'json']) {
      final result = parseMissionProtocol('Hello\n```$tag\n{"project":', live: true);
      expect(result.map((p) => p.kind), ['markdown', 'pending']);
    }
    expect(parseMissionProtocol('````markdown\n${fence('workspace-plan', plan)}\n````').single.kind, 'markdown');
    expect(parseMissionProtocol(fence('json', {'hello': 'world'})).single.kind, 'markdown');
    expect(parseMissionProtocol('```workspace-plan\n{bad}\n```').single.kind, 'invalid');
  });
  for (final brightness in Brightness.values) {
    testWidgets('mobile cards wrap at 320px with large text in $brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final cards = [
        const MissionPart('workspace-plan', data: plan),
        const MissionPart('invalid', text: '{"project": "half'),
        const MissionPart('pending'),
      ];
      for (final part in cards) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(brightness: brightness),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: MissionCard(part: part, actions: [CardAction('Approve the plan', () {}, primary: true)]),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: part.kind);
      }
    });
  }
}
