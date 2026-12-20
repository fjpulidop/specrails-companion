import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/specs/spec_panel.dart';
import 'spec_test_support.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('a question the reader asked is answered on the phone, or left to the agent', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final record = recordJson(state: 'intent', over: {
      'marks': [
        {'id': 'M1', 'about': 'question', 'text': 'Comma or semicolon?', 'state': 'open', 'at': ''},
        {'id': 'M2', 'about': 'question', 'text': 'Which columns?', 'state': 'open', 'at': ''},
        {'id': 'M3', 'about': 'criterion', 'criterionId': 'C1', 'text': 'Cannot be observed.', 'state': 'open', 'at': ''},
      ],
    });
    final mcp = FakeSpecMcp((op, args) => op == 'state' ? standingJson(record) : {});
    await tester.pumpWidget(specApp(mcp, const SpecPanel(projectId: 'p1', specId: 7)));
    await _settle(tester);
    // A mark about a criterion keeps its own ways: no answer of its own.
    expect(find.byKey(const ValueKey('spec-mark-answer-M3')), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('spec-mark-answer-M1')));
    await tester.tap(find.byKey(const ValueKey('spec-mark-answer-M1')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-text-field')), 'Comma.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-text-done')));
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('spec-mark-delegate-M2')));
    await tester.tap(find.byKey(const ValueKey('spec-mark-delegate-M2')));
    await _settle(tester);
    expect(mcp.changes, [
      {'op': 'answer_mark', 'mark': 'M1', 'answer': 'Comma.', 'ref': '7'},
      {'op': 'answer_mark', 'mark': 'M2', 'delegated': true, 'ref': '7'},
    ]);
  });
}
