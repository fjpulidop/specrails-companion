import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/data/mission_drafts.dart';
import 'package:specrails_companion/data/prefs_cache.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/features/specs/spec_merge.dart' show SpecMergeRow;
import 'package:specrails_companion/features/missions/mission_event_cards.dart' show cardTime;
import 'package:specrails_companion/features/specs/spec_panel.dart';
import 'package:specrails_companion/features/specs/spec_ui.dart';
import 'package:specrails_companion/features/specs/spec_words.dart';
import 'package:specrails_companion/widgets/adaptive.dart' show AppSegmented;
import 'spec_test_support.dart';

/// A Spec that changes as the test says ([now]); every change is recorded.
class _Desk {
  Map<String, dynamic> now;
  Map<String, dynamic> Function(String op, Map<String, dynamic> args)? onChange;
  late final FakeSpecMcp mcp = FakeSpecMcp((op, args) => op == 'state' ? now : (onChange?.call(op!, args) ?? {}));
  _Desk(this.now);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 7; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<_Desk> _panel(WidgetTester tester, Map<String, dynamic> standing, {String? missionId, ValueChanged<String>? onOpenMission}) async {
  tester.view.physicalSize = const Size(430, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final desk = _Desk(standing);
  await tester.pumpWidget(specApp(desk.mcp, SpecPanel(projectId: 'p1', specId: 7, missionId: missionId, onOpenMission: onOpenMission)));
  await _settle(tester);
  return desk;
}

Map<String, dynamic> _intent({Map<String, dynamic> over = const {}}) => recordJson(state: 'intent', over: {
  'criteria': [criterionJson('C1', 'The export is fast.', accepted: false, by: 'agent'), criterionJson('C2', 'It looks tidy.', kind: 'judgement')],
  ...over,
});

void main() {
  testWidgets('an Intent says what is missing and keeps Save off until nothing is', (tester) async {
    final desk = await _panel(tester, standingJson(_intent(over: {'openQuestions': [{'question': 'Comma or semicolon?'}]})));
    expect(find.byKey(const ValueKey('spec-panel-intent')), findsOneWidget);
    expect(find.text('C1 is worded by the agent and waits for you to accept it.'), findsOneWidget);
    expect(find.text('1 open question is neither answered nor left to the agent.'), findsOneWidget);
    expect(find.text('Can be checked · Worded by the agent'), findsOneWidget);
    expect(find.text('For you to judge'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.descendant(of: find.byKey(const ValueKey('spec-intent-save')), matching: find.byType(FilledButton))).onPressed, isNull);

    // Accepting the criterion and leaving the question to the agent are two calls of their own.
    desk.onChange = (op, args) {
      final record = Map<String, dynamic>.from(desk.now['record'] as Map);
      if (op == 'accept') record['criteria'] = [criterionJson('C1', 'The export is fast.', by: 'agent'), criterionJson('C2', 'It looks tidy.', kind: 'judgement')];
      if (op == 'item') record['openQuestions'] = [{'question': 'Comma or semicolon?', 'delegated': true}];
      if (op == 'save') record['state'] = 'saved';
      desk.now = standingJson(record);
      return {};
    };
    await tester.tap(find.byKey(const ValueKey('spec-intent-accept-C1')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-intent-accept-C1')), findsNothing);
    await tester.tap(find.text('Let the agent decide'));
    await _settle(tester);
    expect(find.text('Left to the agent: it will decide and record why.'), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-intent-ready')), findsOneWidget);
    expect(find.text('Nothing is missing. Saving it first shows it to Auto Check, which has not seen this conversation.'), findsOneWidget);
    // Before Save as Spec the reader has not read it: the check is not offered yet.
    expect(find.byKey(const ValueKey('spec-intent-check')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('spec-intent-save')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-panel-saved')), findsOneWidget);
    expect(desk.mcp.changes, [
      {'op': 'accept', 'criteria': ['C1'], 'ref': '7'},
      {'op': 'item', 'question': 0, 'delegated': true, 'ref': '7'},
      {'op': 'save', 'ref': '7'},
    ]);
  });

  testWidgets('the person corrects an Intent: a text, a criterion, an answer, a new criterion', (tester) async {
    final desk = await _panel(tester, standingJson(_intent(over: {'openQuestions': [{'question': 'Comma or semicolon?'}]})));
    await tester.tap(find.byKey(const ValueKey('spec-intent-problem')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-text-field')), 'Nobody can take the list out.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-text-done')));
    await _settle(tester);
    // Each change names only its own part: the phone never sends the others back.
    await tester.tap(find.text('The export is fast.'));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-criterion-text')), '10,000 customers export in under 5 seconds.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-criterion-done')));
    await _settle(tester);
    await tester.tap(find.text('Answer'));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-text-field')), 'Semicolon.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-text-done')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-intent-add-criterion')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-criterion-text')), 'An empty list exports only the header.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-criterion-done')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-intent-remove-C2')));
    await _settle(tester);
    expect(desk.mcp.changes, [
      {'op': 'edit', 'ref': '7', 'patch': {'problem': 'Nobody can take the list out.'}},
      {'op': 'item', 'criterion': 'C1', 'text': '10,000 customers export in under 5 seconds.', 'ref': '7'},
      {'op': 'item', 'question': 0, 'answer': 'Semicolon.', 'ref': '7'},
      {'op': 'item', 'text': 'An empty list exports only the header.', 'kind': 'checkable', 'ref': '7'},
      {'op': 'item', 'criterion': 'C2', 'remove': true, 'ref': '7'},
    ]);
  });

  testWidgets('a text the phone holds with the paths of the computer taken out is not changed from here', (tester) async {
    final desk = await _panel(tester, standingJson(_intent(over: {
      'problem': 'The export in [path] is stale.',
      'criteria': [criterionJson('C1', 'It writes [path] again.', accepted: false, by: 'agent'), criterionJson('C2', 'It looks tidy.', kind: 'judgement')],
      'constraints': ['Keep [path] as it is.'],
      'openQuestions': [{'question': 'Is [path] fine for the draft?'}],
      'marks': [{'id': 'M1', 'about': 'criterion', 'criterionId': 'C2', 'text': 'Tidy how?', 'suggestion': 'It matches [path].', 'state': 'open'}],
    })));
    const told = 'This text names places of your computer that the phone does not see. Change it on Desktop.';
    // From the top of the screen down: the problem, the criterion, the question, the constraints.
    Future<void> refused(Finder what, Key editor) async {
      await tester.ensureVisible(what);
      await tester.pump();
      await tester.tap(what);
      await _settle(tester);
      expect(find.text(told), findsOneWidget);
      expect(find.byKey(editor), findsNothing);
    }

    expect(find.descendant(of: find.byKey(const ValueKey('spec-intent-problem')), matching: find.byIcon(Icons.lock_outline)), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('spec-intent-outcome')), matching: find.byIcon(Icons.lock_outline)), findsNothing);
    await refused(find.byKey(const ValueKey('spec-intent-problem')), const ValueKey('spec-text-field'));
    await refused(find.text('It writes [path] again.'), const ValueKey('spec-criterion-text'));
    // A suggestion with a hole in it is not taken as the wording either.
    await tester.ensureVisible(find.byKey(const ValueKey('spec-mark-use-M1')));
    expect(tester.widget<SpecButton>(find.byKey(const ValueKey('spec-mark-use-M1'))).onPressed, isNull);
    // What needs none of that text still works: accept it, answer the question.
    await tester.ensureVisible(find.byKey(const ValueKey('spec-intent-accept-C1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-intent-accept-C1')));
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('spec-intent-answer-0')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-intent-answer-0')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-text-field')), 'Yes.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-text-done')));
    await _settle(tester);
    await refused(find.byKey(const ValueKey('spec-intent-constraints')), const ValueKey('spec-text-field'));
    expect(desk.mcp.changes, [
      {'op': 'accept', 'criteria': ['C1'], 'ref': '7'},
      {'op': 'item', 'question': 0, 'answer': 'Yes.', 'ref': '7'},
    ]);
  });

  testWidgets('what a fresh reader marked sits by what it is about: use its suggestion, or say it is fine', (tester) async {
    final desk = await _panel(tester, standingJson(_intent(over: {
      'criteria': [criterionJson('C1', 'The export is fast.'), criterionJson('C2', 'It looks tidy.', kind: 'judgement')],
      'marks': [
        {'id': 'M1', 'about': 'criterion', 'criterionId': 'C1', 'text': '"Fast" cannot be observed.', 'suggestion': '10,000 customers export in under 5 seconds.', 'state': 'open'},
        {'id': 'M2', 'about': 'coverage', 'text': 'Nothing says what an empty list does.', 'suggestion': 'An empty list exports only the header.', 'state': 'open'},
        {'id': 'M3', 'about': 'coverage', 'text': 'Nothing says who may export.', 'state': 'open'},
      ],
      'readerSeen': {'body': 'x'},
    }), over: {'unread': true}));
    expect(find.text('"Fast" cannot be observed.'), findsOneWidget);
    expect(find.text('Suggested: 10,000 customers export in under 5 seconds.'), findsOneWidget);
    expect(find.text('What Auto Check marked'.toUpperCase()), findsOneWidget);
    expect(find.text('3 marks of the reader are neither settled nor dismissed.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-mark-use-M1')));
    await _settle(tester);
    // A criterion that was missing: adding it, as suggested or reworded, answers the mark.
    await tester.ensureVisible(find.byKey(const ValueKey('spec-mark-add-M2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-mark-add-M2')));
    await _settle(tester);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('spec-criterion-text'))).controller!.text, 'An empty list exports only the header.');
    await tester.tap(find.byKey(const ValueKey('spec-criterion-done')));
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('spec-mark-dismiss-M3')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-mark-dismiss-M3')));
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('spec-intent-check')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-intent-check')));
    await _settle(tester);
    expect(desk.mcp.changes, [
      {'op': 'item', 'criterion': 'C1', 'text': '10,000 customers export in under 5 seconds.', 'ref': '7'},
      {'op': 'item', 'text': 'An empty list exports only the header.', 'kind': 'checkable', 'ref': '7'},
      {'op': 'dismiss', 'mark': 'M2', 'ref': '7'},
      {'op': 'dismiss', 'mark': 'M3', 'ref': '7'},
      {'op': 'check', 'ref': '7'},
    ]);
    // Read before, and something changed since: saving shows the reader what changed.
    desk.now = standingJson(_intent(over: {'criteria': [criterionJson('C1', 'A.')], 'readerSeen': {'body': 'x'}}), over: {'unread': true});
    await tester.tap(find.byKey(const ValueKey('spec-intent-check')));
    await _settle(tester);
    expect(find.text('Nothing is missing. Saving it first shows Auto Check what changed since it was read.'), findsOneWidget);
    desk.now = standingJson(_intent(over: {'criteria': [criterionJson('C1', 'A.')], 'readerSeen': {'body': 'x'}}), over: {'unread': false});
    await tester.tap(find.byKey(const ValueKey('spec-intent-check')));
    await _settle(tester);
    expect(find.text('Nothing is missing and Auto Check has read it.'), findsOneWidget);
  });

  testWidgets('the check with a fresh reader appears once Save as Spec has had it read', (tester) async {
    final settled = _intent(over: {'criteria': [criterionJson('C1', 'A.')]});
    final desk = await _panel(tester, standingJson(settled));
    expect(find.byKey(const ValueKey('spec-intent-check')), findsNothing);
    desk.onChange = (op, args) {
      if (op == 'save') desk.now = standingJson(_intent(over: {'criteria': [criterionJson('C1', 'A.')], 'readerSeen': {'body': 'x'}}));
      return {};
    };
    await tester.ensureVisible(find.byKey(const ValueKey('spec-intent-save')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-intent-save')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-intent-check')), findsOneWidget);
  });

  testWidgets('a saved Spec is built live, or launched on a rail with its limit', (tester) async {
    final opened = <String>[];
    final desk = await _panel(tester, standingJson(recordJson(over: {'conversationId': 'conv-1'})), onOpenMission: opened.add);
    expect(find.text('Saved. Build it with the agent, or let the agent build it alone.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-build-alone')));
    await _settle(tester);
    expect(find.text('Leave it to build alone, on a rail'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('spec-rule-minutes')), '20');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-rule-spend-none')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('spec-rule-spend')), '3');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-launch-confirm')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-launch-sheet')), findsNothing);
    expect(desk.mcp.changes, [
      {'op': 'rule', 'rule': 'budget', 'value': {'minutes': 20.0, 'spendUsd': 3.0}, 'ref': '7'},
      {'op': 'start', 'mode': 'alone', 'conversation': 'conv-1', 'ref': '7'},
    ]);
    expect(opened, ['conv-1']);
    desk.mcp.calls.clear();
    await tester.tap(find.byKey(const ValueKey('spec-build-live')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'start', 'mode': 'live', 'conversation': 'conv-1', 'ref': '7'}]);
  });

  testWidgets('built live from its own mission, the Spec sends the person back to it; launched alone, it keeps them here', (tester) async {
    final opened = <String>[];
    final desk = await _panel(tester, standingJson(recordJson(over: {'conversationId': 'conv-1'})), missionId: 'conv-1', onOpenMission: opened.add);
    await tester.tap(find.byKey(const ValueKey('spec-build-live')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'start', 'mode': 'live', 'conversation': 'conv-1', 'ref': '7'}]);
    expect(opened, ['conv-1']);
  });

  testWidgets('a saved Spec is read in the order of the card they agreed to', (tester) async {
    await _panel(tester, standingJson(recordJson(over: {'decisions': [{'id': 'D1', 'text': 'Commas between the columns.', 'reason': '', 'by': 'agent'}]})));
    final places = [for (final text in ['The list can be exported as CSV.', 'There is an Export button.', 'Commas between the columns.', 'People copy the list by hand.', 'RULES AND LIMIT']) tester.getTopLeft(find.textContaining(text).first).dy];
    expect(places, [...places]..sort());
  });

  testWidgets('whoever hears a saved Spec hears each thing apart and in its place, and knows its headings', (tester) async {
    final reader = tester.ensureSemantics();
    await _panel(tester, standingJson(recordJson()));
    final heard = [for (final node in find.semantics.byPredicate((node) => node.label.isNotEmpty).evaluate()) (node.label, node.flagsCollection.isHeader)];
    expect(heard, containsAllInOrder([('Export customers', true), ('#7', false), ('Saved', false), ('CRITERIA', true), ('PROBLEM', true), ('People copy the list by hand.', false), ('RULES AND LIMIT', true)]));
    reader.dispose();
  });

  testWidgets('what the person can do next is the last thing on a saved Spec, after its criteria and rules', (tester) async {
    await _panel(tester, standingJson(recordJson(over: {'conversationId': 'conv-1'})));
    final buttons = tester.getTopLeft(find.byKey(const ValueKey('spec-build-live'))).dy;
    expect(buttons, greaterThan(tester.getTopLeft(find.text('RULES AND LIMIT')).dy));
    expect(buttons, greaterThan(tester.getTopLeft(find.text('CRITERIA')).dy));
  });

  testWidgets('the launch waits while a figure is not one, tells a refusal in the sheet, and can set the rules for the project', (tester) async {
    final desk = await _panel(tester, standingJson(recordJson(over: {'conversationId': 'conv-1', 'rules': {'keepTheBar': false}}), over: {'rules': {...rulesJson, 'keepTheBar': false}}), missionId: 'conv-1');
    await tester.tap(find.byKey(const ValueKey('spec-build-alone')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-rule-minutes')), '0');
    await tester.pump();
    FilledButton confirm() => tester.widget<FilledButton>(find.descendant(of: find.byKey(const ValueKey('spec-launch-confirm')), matching: find.byType(FilledButton)));
    expect(confirm().onPressed, isNull);
    // A figure is kept short enough to stand beside its unit.
    await tester.enterText(find.byKey(const ValueKey('spec-rule-minutes')), '1234567');
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const ValueKey('spec-rule-minutes'))).controller!.text, '12345');
    await tester.enterText(find.byKey(const ValueKey('spec-rule-minutes')), '90');
    await tester.pump();
    expect(confirm().onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('spec-launch-more')));
    await _settle(tester);
    expect(find.text('These two are changed on Desktop.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-rule-keep-the-bar')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-rule-retries-more')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-launch-for-project')));
    await tester.pump();
    desk.onChange = (op, args) => op == 'start' ? {'error': {'code': 'conflict', 'message': 'Another rail holds this checkout.'}} : {};
    await tester.tap(find.byKey(const ValueKey('spec-launch-confirm')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-launch-failure')), findsOneWidget);
    expect(find.text('Another rail holds this checkout.'), findsOneWidget);
    // As the project's own: each rule that moved, and the Spec's own value of it dropped.
    expect(desk.mcp.changes, [
      {'op': 'rule', 'rule': 'budget', 'value': {'minutes': 90.0, 'spendUsd': null}},
      {'op': 'rule', 'rule': 'keepTheBar', 'value': true},
      {'op': 'rule', 'rule': 'keepTheBar', 'ref': '7'},
      {'op': 'rule', 'rule': 'specrailsFailure', 'value': {'retries': 2}},
      {'op': 'start', 'mode': 'alone', 'conversation': 'conv-1', 'ref': '7'},
    ]);
  });

  testWidgets('limits they are writing are not thrown away by a touch outside their sheet', (tester) async {
    await _panel(tester, standingJson(recordJson()));
    await tester.tap(find.byKey(const ValueKey('spec-build-alone')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-rule-minutes')), '20');
    await tester.pump();
    await tester.tapAt(const Offset(200, 20));
    await _settle(tester);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('spec-rule-minutes'))).controller!.text, '20');
  });

  testWidgets('with large letters, its sheets are still read whole and used', (tester) async {
    // The letters of the tests are as wide as they are high: these take more room than real ones twice as large.
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final desk = await _panel(tester, standingJson(recordJson(over: {'conversationId': 'conv-1'})), missionId: 'conv-1');
    tester.view.physicalSize = const Size(390, 3600);
    await _settle(tester);
    void readWhole() {
      final texts = tester.renderObjectList<RenderParagraph>(find.descendant(of: find.byType(BottomSheet), matching: find.byType(RichText)));
      expect(texts, isNotEmpty);
      expect([for (final text in texts) if (text.didExceedMaxLines) text.text.toPlainText()], isEmpty);
    }

    await tester.tap(find.byKey(const ValueKey('spec-build-alone')));
    await _settle(tester);
    readWhole();
    await tester.enterText(find.byKey(const ValueKey('spec-rule-minutes')), '90');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-launch-confirm')));
    await _settle(tester);
    expect(desk.mcp.changes.last['op'], 'start');

    await tester.tap(find.byKey(const ValueKey('spec-add-criterion')));
    await _settle(tester);
    readWhole();
    await tester.enterText(find.byKey(const ValueKey('spec-criterion-text')), 'It opens in a spreadsheet.');
    await tester.enterText(find.byKey(const ValueKey('spec-criterion-reason')), 'Asked for.');
    await tester.tap(find.text('For you to judge'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-criterion-done')));
    await _settle(tester);
    expect(desk.mcp.changes.last['kind'], 'judgement');
  });

  testWidgets('a limit is read whole on any phone, and its two boxes are one under the other', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final desk = await _panel(tester, standingJson(recordJson(over: {'conversationId': 'conv-1'})), missionId: 'conv-1');
    for (final (width, letters, isBeside) in [(320.0, 1.0, false), (390.0, 1.0, false), (600.0, 1.0, true), (320.0, 1.5, false)]) {
      final at = '$width $letters';
      tester.platformDispatcher.textScaleFactorTestValue = letters;
      tester.view.physicalSize = Size(width, 3600);
      await tester.pumpWidget(specApp(desk.mcp, SpecPanel(key: ValueKey(at), projectId: 'p1', specId: 7, missionId: 'conv-1')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('spec-build-alone')));
      await _settle(tester);
      final sheet = find.byType(BottomSheet);
      for (final words in ['Time', 'Spend', 'No limit']) {
        for (final text in tester.renderObjectList<RenderParagraph>(find.descendant(of: find.descendant(of: sheet, matching: find.text(words)), matching: find.byType(RichText)))) {
          expect(text.didExceedMaxLines, isFalse, reason: '$at $words');
          expect(text.size.width, greaterThanOrEqualTo(text.getMinIntrinsicWidth(double.infinity)), reason: '$at $words');
        }
      }
      final minutes = tester.getRect(find.byKey(const ValueKey('spec-rule-minutes'))), spend = tester.getRect(find.byKey(const ValueKey('spec-rule-spend')));
      expect(minutes.top < tester.getRect(find.descendant(of: sheet, matching: find.text('Time'))).bottom, isBeside, reason: at);
      expect((minutes.left, minutes.width), (spend.left, spend.width), reason: at);
      await tester.tap(find.descendant(of: sheet, matching: find.text('Cancel')));
      await _settle(tester);
    }
  });

  testWidgets('a Spec on a rail shows how it goes: criteria, what is left, the verification, the review, rules and the supervisor', (tester) async {
    final record = recordJson(state: 'building', over: {
      'mode': 'alone',
      'conversationId': 'conv-1',
      'criteria': [criterionJson('C1', 'There is an Export button.'), criterionJson('C2', 'The CSV has the visible columns.'), criterionJson('C3', 'It looks tidy.', kind: 'judgement'), criterionJson('C4', 'Old.', retiredBy: 'A1')],
      'proofs': [{'criterionId': 'C1', 'kind': 'test', 'command': {'command': 'npm', 'args': ['test']}, 'passedOn': 'now'}],
      'decisions': [{'id': 'D1', 'text': 'Semicolon as separator.', 'reason': 'Excel opens it.', 'by': 'agent', 'outsideSpec': true}],
      'amendments': [{'id': 'A1', 'change': 'retired', 'criterionId': 'C4', 'before': 'Old.', 'reason': 'No longer wanted.', 'by': 'person', 'state': 'applied'}],
      'findings': [{'id': 'R1', 'blocking': true, 'about': 'criterion', 'text': 'The header row is missing.', 'file': 'src/export.ts', 'line': 12, 'state': 'open'}, {'id': 'R2', 'blocking': false, 'about': 'defect', 'text': 'x', 'state': 'closed'}],
      'reviews': [{'round': 1, 'kind': 'full', 'approved': false, 'summary': 'One thing blocks.'}],
      'rules': {'budget': {'minutes': 60, 'spendUsd': 4}},
    });
    await _panel(tester, standingJson(record, over: {
      'candidateHash': 'now',
      'rules': {...rulesJson, 'budget': {'minutes': 60, 'spendUsd': 4}},
      'gaps': [{'kind': 'proof', 'refs': ['C2']}, {'kind': 'findings', 'refs': ['R1']}, {'kind': 'review'}, {'kind': 'verification'}],
      'usage': {'workedMs': 3000000, 'spentUsd': 1.5, 'turns': 4, 'turnLive': true},
      'lastVerification': {'status': 'failed', 'deliverable': false, 'at': '2026-12-19T10:00:00Z', 'candidateHash': 'now', 'checks': [{'criterion': 'C1', 'kind': 'proof', 'command': 'npm test', 'repository': 'web', 'class': 'passed'}, {'kind': 'check', 'command': 'npm run lint', 'repository': 'web', 'class': 'new', 'detail': 'Two errors.'}, {'kind': 'check', 'command': 'npm run e2e', 'repository': 'web', 'class': 'preexisting'}]},
      'standing': 'working',
      'supervisor': {'log': [{'at': '2026-12-19T10:00:00Z', 'code': 'started'}, {'at': '2026-12-19T10:20:00Z', 'code': 'warned-budget'}]},
      'workspace': {'repositories': [{'id': 'web', 'name': 'web', 'branch': 'feat/7-export-customers'}]},
    }), missionId: 'conv-1');
    for (final text in [
      'Export customers',
      'Working alone',
      'feat/7-export-customers',
      'The agent decides, records each decision and delivers by itself. Write in the conversation to step in.',
      '1/3 shown',
      'Verified on the current content',
      'Nothing shows it yet',
      'For you to judge',
      'Retired',
      'C2 has no proof yet.',
      'R1 is a review finding that blocks.',
      'The content changed after the last review.',
      'The last verification of this content did not pass.',
      'Did not pass.',
      '1/3 passed',
      'A failure of this change',
      'Two errors.',
      'It was already failing before',
      '1 review',
      'Not approved.',
      'One thing blocks.',
      'Blocks',
      'src/export.ts:12',
      '1 finding settled',
      'D1  Semicolon as separator.',
      'the agent · repair outside the Spec',
      'Retired C4: “Old.”',
      '50 min of 1 h',
      'Limit: 1 h of work and \$4.00.  changed for this Spec',
      'Most of the limit is used: it told the agent to get to a delivery.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.byKey(const ValueKey('spec-tasks')), findsNothing);
    expect(find.byKey(const ValueKey('spec-go-live')), findsOneWidget);
  });

  testWidgets('whatever Specrails writes in the log of a rail is said in words', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (here) {
      context = here;
      return const SizedBox();
    })));
    const codes = [
      'started', 'continued', 'warned-budget', 'warned-no-progress', 'woken-ci', 'woken-conflict', 'stopped', 'finished', //
      'ended-budget', 'ended-failure', 'ended-mission', 'waiting-quota', 'waiting-network', 'waiting-limit', 'waiting-ci', 'waiting-queue',
    ];
    expect([for (final code in codes) if (logLineText(context, RailLogLine(code: code))?.endsWith('.') != true) code], isEmpty);
    // It ends without a check when nobody can say that they passed: nobody reads that they did.
    expect(logLineText(context, const RailLogLine(code: 'finished', unchecked: true)), isNot(logLineText(context, const RailLogLine(code: 'finished'))));
    // One of a newer Desktop has no words here, and its code is not shown.
    expect(logLineText(context, const RailLogLine(code: 'waiting-moon')), isNull);
  });

  testWidgets('a Spec whose rail waits says when it is tried again and what was said, and its log what happened with nobody there', (tester) async {
    final next = DateTime.now().add(const Duration(minutes: 5));
    Map<String, dynamic> waits(Map<String, dynamic> wait) => standingJson(recordJson(state: 'building', over: {'mode': 'alone', 'conversationId': 'conv-1'}), over: {
      'standing': wait['next'] == null ? 'paused-signin' : 'paused-provider',
      'wait': wait,
      'supervisor': {'log': [
        {'at': '2026-12-19T10:00:00Z', 'code': 'slept', 'detail': '2026-03-02T01:10:00Z/2026-03-02T03:40:00Z'},
        {'at': '2026-12-19T10:20:00Z', 'code': 'waiting-provider', 'detail': 'API Error: 500'},
      ]},
    });
    await _panel(tester, waits({'since': '2026-12-19T10:20:00Z', 'next': next.toUtc().toIso8601String(), 'said': 'API Error: 529 Overloaded'}));
    final context = tester.element(find.byType(SpecPanel));
    List<String> line() => [for (final text in tester.widgetList<Text>(find.descendant(of: find.byKey(const ValueKey('spec-wait')), matching: find.byType(Text)))) text.data ?? text.textSpan!.toPlainText()];
    expect(line(), ['Next try at ${cardTime(context, next)}', 'API Error: 529 Overloaded']);
    expect(find.text('Paused: service down'), findsOneWidget);
    // In the log what was said is under its line; the hours that were lost, in it.
    expect(find.text('API Error: 500'), findsOneWidget);
    String at(String hour) => cardTime(context, DateTime.parse('2026-03-02T$hour:00Z').toLocal());
    expect(find.text('The computer slept from ${at('01:10')} to ${at('03:40')}.'), findsOneWidget);
    // Nothing is tried until the person signs in.
    await tester.pumpWidget(specApp(_Desk(waits({'since': '2026-12-19T10:20:00Z', 'said': 'API Error: 401'})).mcp, const SpecPanel(key: ValueKey('signin'), projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(line(), ['API Error: 401']);
    expect(find.text('Paused: sign-in needed'), findsOneWidget);
    // At work it waits for nothing.
    await tester.pumpWidget(specApp(_Desk(standingJson(recordJson(state: 'building', over: {'mode': 'alone'}), over: {'standing': 'working'})).mcp, const SpecPanel(key: ValueKey('works'), projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-wait')), findsNothing);
  });

  testWidgets('a rail that the person wrote to says that it goes back by itself, and can be kept or let go now', (tester) async {
    final desk = await _panel(tester, standingJson(recordJson(state: 'building', over: {'mode': 'live', 'conversationId': 'conv-1'}), over: {'goesBack': true, 'gaps': [{'kind': 'review'}]}), missionId: 'conv-1');
    expect(find.text('If nobody writes for half an hour, the agent goes on alone.'), findsOneWidget);
    expect(find.textContaining('The agent asks you before'), findsNothing);
    expect(find.byKey(const ValueKey('spec-go-alone')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-go-live')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'start', 'mode': 'live', 'conversation': 'conv-1', 'ref': '7'}]);
    // One that the person builds with it from the beginning stays theirs.
    await _panel(tester, standingJson(recordJson(state: 'building', over: {'mode': 'live', 'conversationId': 'conv-1'}), over: {'gaps': [{'kind': 'review'}]}), missionId: 'conv-1');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('spec-go-live')), findsNothing);
    expect(find.byKey(const ValueKey('spec-go-alone')), findsOneWidget);
  });

  testWidgets('what waits for the person is a card with its decision on it', (tester) async {
    final asked = recordJson(state: 'building', over: {
      'mode': 'live',
      'conversationId': 'conv-1',
      'amendments': [{'id': 'A1', 'change': 'changed', 'criterionId': 'C2', 'before': 'The CSV has the visible columns.', 'after': 'The CSV has every column.', 'reason': 'The filter hides too much.', 'by': 'agent', 'state': 'pending'}],
    });
    final desk = await _panel(tester, standingJson(asked, over: {'gaps': [{'kind': 'amendment', 'refs': ['A1']}]}), missionId: 'conv-1');
    expect(find.text('The agent asks to change C2'), findsOneWidget);
    expect(find.text('− The CSV has the visible columns.'), findsOneWidget);
    expect(find.text('+ The CSV has every column.'), findsOneWidget);
    expect(find.text('The filter hides too much.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-amendment-accept-A1')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'answer', 'amendment': 'A1', 'accept': true, 'ref': '7'}]);

    // Everything passes with the person present: their go-ahead, and how it ended.
    desk.mcp.calls.clear();
    desk.now = standingJson(recordJson(state: 'building', over: {'mode': 'live', 'conversationId': 'conv-1'}));
    desk.onChange = (op, _) => op == 'deliver' ? {'delivered': false, 'step': 'review', 'reason': 'The reviewer found something.'} : {};
    await tester.tap(find.byKey(const ValueKey('spec-panel-more')));
    await _settle(tester);
    await tester.tapAt(const Offset(10, 10));
    await _settle(tester);
    await tester.pumpWidget(specApp(desk.mcp, const SpecPanel(key: ValueKey('again'), projectId: 'p1', specId: 7, missionId: 'conv-1')));
    await _settle(tester);
    expect(find.text('Everything passes. Deliver it?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-deliver')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'deliver', 'ref': '7'}]);
    expect(find.text('It was not delivered: The reviewer found something.'), findsOneWidget);
  });

  testWidgets('a stopped Spec says which rule stopped it and what can be done', (tester) async {
    final opened = <String>[];
    final stopped = recordJson(state: 'stopped', over: {'mode': 'alone', 'conversationId': 'conv-9', 'stop': {'rule': 'budget', 'reason': 'Out of time.', 'at': ''}});
    final desk = await _panel(tester, standingJson(stopped, over: {'standing': 'stopped', 'gaps': [{'kind': 'verification'}]}), onOpenMission: opened.add);
    expect(find.text('Stopped: Limit'), findsOneWidget);
    expect(find.text('Stopped by: Limit'), findsOneWidget);
    expect(find.text('The time or the spend set for this Spec is used up. Its work is where it was.'), findsOneWidget);
    expect(find.text('The current content has not been verified.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-stopped-relaunch')));
    await _settle(tester);
    expect(find.text('Relaunch with more margin'), findsOneWidget);
    expect(find.text('It goes on where it stopped: the same work, decisions and findings. Give it what it lacked.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-stopped-resume')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'start', 'mode': 'live', 'conversation': 'conv-9', 'ref': '7'}]);
    expect(opened, ['conv-9']);
    // Discarding asks first.
    desk.mcp.calls.clear();
    await tester.tap(find.byKey(const ValueKey('spec-stopped-discard')));
    await _settle(tester);
    expect(find.text('Discard this Spec?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-confirm')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'discard', 'ref': '7'}]);
    // A stop the agent or the person wrote keeps their own words.
    await tester.pumpWidget(specApp(_Desk(standingJson(recordJson(state: 'stopped', over: {'stop': {'rule': 'personOnly', 'reason': 'I need the API key of the staging account.', 'at': ''}}))).mcp, const SpecPanel(key: ValueKey('other'), projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(find.text('Stopped by: What only a person has'), findsOneWidget);
    expect(find.text('I need the API key of the staging account.'), findsOneWidget);
    // One whose turns kept failing says what was said to the last one.
    await tester.pumpWidget(specApp(_Desk(standingJson(recordJson(state: 'stopped', over: {'stop': {'rule': 'specrailsFailure', 'reason': 'r', 'at': '', 'said': 'API Error: 400 prompt is too long'}}))).mcp, const SpecPanel(key: ValueKey('failed'), projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(find.text('Specrails itself kept failing. The agent does not work around that.'), findsOneWidget);
    expect(find.text('Its last turn failed: API Error: 400 prompt is too long'), findsOneWidget);
  });

  testWidgets('a saved Spec of a chain keeps the chain\'s order: only the first of a chain not launched offers to start', (tester) async {
    Map<String, dynamic> chain(String state, List<(int, String)> members) => {
      'id': 'K3', 'name': 'Tetris 3D', 'state': state, 'standing': state == 'running' ? 'working' : 'ready', 'total': members.length, 'done': 0,
      'members': [for (final (id, st) in members) {'id': id, 'title': 'Spec $id', 'state': st, 'criteria': {'total': 1, 'proven': 0}, 'finished': false}],
    };
    final cases = [
      (chain('draft', [(7, 'saved'), (8, 'saved')]), 'It is the first of its chain “Tetris 3D”: building it gets the chain going, and the next Specs follow on the same branch.', true),
      (chain('draft', [(6, 'saved'), (7, 'saved')]), 'It comes after #6 in its chain “Tetris 3D”: its Specs are built in order.', false),
      (chain('running', [(6, 'building'), (7, 'saved')]), 'The chain “Tetris 3D” starts it when its turn comes.', false),
    ];
    for (final (index, (plan, words, offers)) in cases.indexed) {
      tester.view.physicalSize = const Size(430, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final desk = _Desk(standingJson(recordJson(state: 'saved')))..onChange = (op, _) => op == 'chains' ? {'chains': [plan]} : {};
      await tester.pumpWidget(specApp(desk.mcp, SpecPanel(key: ValueKey(index), projectId: 'p1', specId: 7)));
      await _settle(tester);
      expect(find.text(words), findsOneWidget);
      expect(find.byKey(const ValueKey('spec-build-alone')), offers ? findsOneWidget : findsNothing);
      expect(find.byKey(const ValueKey('spec-build-live')), offers ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('a delivered Spec of a chain is merged with its chain: from its own panel once all finished, saying so until then', (tester) async {
    const url = 'https://github.com/acme/app/pull/28';
    final delivered = recordJson(state: 'delivered', over: {'mode': 'alone', 'delivery': {'prUrl': url, 'pullRequests': [{'repositoryId': 'app', 'branch': 'feat/k1', 'prUrl': url}]}});
    Map<String, dynamic> chain(String state, String standing) => {
      'id': 'K1', 'name': 'Synthwave', 'state': state, 'standing': standing, 'total': 2, 'done': standing == 'done' ? 2 : 1, 'prUrl': url,
      'members': [
        {'id': 6, 'title': 'First', 'state': 'delivered', 'criteria': {'total': 1, 'proven': 1}, 'finished': true},
        {'id': 7, 'title': 'Second', 'state': 'delivered', 'criteria': {'total': 2, 'proven': 2}, 'finished': standing == 'done'},
      ],
    };
    for (final (state, standing) in [('running', 'checks'), ('done', 'done')]) {
      tester.view.physicalSize = const Size(430, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final desk = _Desk(standingJson(delivered, over: {'standing': 'delivered'}))
        ..onChange = (op, args) => switch (op) {
          'chains' => {'chains': [chain(state, standing)]},
          'merge_state' => {'merge': (args['options'] as Map)['chain'] == 'K1' ? {'state': 'ready', 'chain': 'K1', 'pullRequests': [{'url': url, 'number': 28, 'state': 'ready', 'draft': true, 'base': 'main'}]} : {'state': 'none', 'reason': 'in-chain', 'pullRequests': []}},
          _ => {},
        };
      await tester.pumpWidget(specApp(desk.mcp, SpecPanel(key: ValueKey(state), projectId: 'p1', specId: 7)));
      await _settle(tester);
      if (standing == 'done') {
        expect(find.text('With its chain “Synthwave”: one pull request for all its Specs.'), findsOneWidget);
        expect(find.text('#28 can be merged into main'), findsOneWidget);
        expect(find.byKey(const ValueKey('spec-merge-with-chain')), findsNothing);
        expect([for (final c in desk.mcp.calls) if ((c['options'] as Map?)?['op'] == 'merge_state') (c['options'] as Map)['chain']], everyElement('K1'));
      } else {
        expect(find.text('It is merged with its chain “Synthwave” once every Spec of it has finished.'), findsOneWidget);
        expect(find.byKey(const ValueKey('spec-merge-action')), findsNothing);
      }
    }
  });

  testWidgets('a delivered Spec links its pull request, which closes it when it goes in, and can be taken back', (tester) async {
    final delivered = recordJson(state: 'delivered', over: {
      'mode': 'alone',
      'conversationId': 'conv-1',
      'proofs': [{'criterionId': 'C1', 'kind': 'test', 'passedOn': 'now'}, {'criterionId': 'C2', 'kind': 'note', 'note': 'Open the export and look at the columns.'}],
      'reviews': [{'round': 1, 'kind': 'full', 'approved': true, 'summary': 'It does what the Spec asks.'}],
      'delivery': {'pullRequests': [{'repositoryId': 'web', 'branch': 'feat/7', 'prUrl': 'https://example.test/pr/1'}, {'repositoryId': 'api', 'branch': 'feat/7-api', 'local': true}], 'unreviewedChanges': true},
    });
    final desk = await _panel(tester, standingJson(delivered, over: {'candidateHash': 'now', 'standing': 'delivered', 'usage': {'workedMs': 120000, 'spentUsd': null, 'turns': 3, 'turnLive': false}}), missionId: 'conv-1');
    expect(find.text('Delivered'), findsOneWidget);
    expect(find.text('Pull request'), findsOneWidget);
    // The row that merges it names it.
    expect(find.textContaining('the work is committed on the branch'), findsNothing);
    expect(find.text('Some changes were made after the last review.'), findsOneWidget);
    expect(find.text('Approved.'), findsOneWidget);
    expect(find.text('Open the export and look at the columns.'), findsOneWidget);
    expect(find.text('Not reported'), findsOneWidget);
    expect(find.text('Nothing has been verified yet.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-panel-more')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-more-rules')), findsNothing);
    expect(find.byKey(const ValueKey('spec-more-open')), findsNothing);
    expect(find.byKey(const ValueKey('spec-more-close')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('spec-more-take-back')));
    await _settle(tester);
    expect(find.text('Take the delivery back?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-confirm')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-text-field')), 'It went to the wrong branch.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-text-done')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'take_back', 'reason': 'It went to the wrong branch.', 'ref': '7'}]);
  });

  testWidgets('one whose work stayed on the computer says where, until there is a row to merge it, and is closed by hand', (tester) async {
    final delivered = recordJson(state: 'delivered', over: {'mode': 'alone', 'delivery': {'pullRequests': [{'repositoryId': 'app', 'branch': 'feat/7', 'local': true}]}});
    const said = 'This repository has no remote: the work is committed on the branch feat/7.';
    final desk = await _panel(tester, standingJson(delivered));
    expect([find.text(said).evaluate().length, find.byType(SpecMergeRow).evaluate().length], [0, 1]);
    await tester.tap(find.byKey(const ValueKey('spec-panel-more')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-more-close')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'close', 'ref': '7'}]);
    // In a chain still at work there is nothing to merge yet.
    desk
      ..now = standingJson({...delivered, 'delivery': {'pullRequests': [for (final repository in ['app', 'docs']) {'repositoryId': repository, 'branch': 'feat/7', 'local': true}, {'repositoryId': 'web', 'branch': 'feat/7', 'prUrl': 'https://example.test/pr/1'}]}}, over: {
        'repositories': [{'id': 'app', 'name': 'app'}, {'id': 'docs', 'name': 'The guide'}, {'id': 'web', 'name': 'web'}],
      })
      ..onChange = (op, _) => op == 'chains' ? {'chains': [{'id': 'K1', 'name': 'Reports', 'state': 'running', 'standing': 'working', 'total': 2, 'done': 1, 'members': [{'id': 7, 'title': 'One', 'state': 'delivered'}, {'id': 8, 'title': 'Two', 'state': 'building'}]}]} : {};
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(specApp(desk.mcp, const SpecPanel(projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect([find.text('No remote in app, The guide: the work is committed on the branch feat/7.').evaluate().length, find.byType(SpecMergeRow).evaluate().length], [1, 0]);
  });

  testWidgets('a saved Spec is amended with its reason, its rules change, and a discarded one is restored', (tester) async {
    final opened = <String>[];
    final desk = await _panel(tester, standingJson(recordJson(over: {'conversationId': 'conv-3'})), onOpenMission: opened.add);
    await tester.tap(find.byKey(const ValueKey('spec-criterion-C2')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-criterion-change')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-criterion-text')), 'The CSV has every column.');
    await tester.enterText(find.byKey(const ValueKey('spec-criterion-reason')), 'The filter hides too much.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-criterion-done')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-criterion-C1')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-criterion-retire')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-criterion-reason')), 'Not wanted any more.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-criterion-done')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-add-criterion')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-criterion-text')), 'An empty list exports only the header.');
    await tester.enterText(find.byKey(const ValueKey('spec-criterion-reason')), 'It was left out.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-criterion-done')));
    await _settle(tester);
    expect(desk.mcp.changes, [
      {'op': 'amend', 'change': 'changed', 'criterion': 'C2', 'text': 'The CSV has every column.', 'kind': 'checkable', 'reason': 'The filter hides too much.', 'ref': '7'},
      {'op': 'amend', 'change': 'retired', 'criterion': 'C1', 'reason': 'Not wanted any more.', 'ref': '7'},
      {'op': 'amend', 'change': 'added', 'text': 'An empty list exports only the header.', 'kind': 'checkable', 'reason': 'It was left out.', 'ref': '7'},
    ]);
    // Its conversation is one tap away when the panel is shown elsewhere, and its rules can change before it goes.
    desk.mcp.calls.clear();
    await tester.tap(find.byKey(const ValueKey('spec-panel-more')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-more-open')));
    await _settle(tester);
    expect(opened, ['conv-3']);
    await tester.tap(find.byKey(const ValueKey('spec-panel-more')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-more-rules')));
    await _settle(tester);
    expect(find.text('The rules of this Spec'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-rule-minutes-none')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-launch-confirm')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'rule', 'rule': 'budget', 'value': {'minutes': null, 'spendUsd': null}, 'ref': '7'}]);
    // Discarded: it can come back.
    desk.mcp.calls.clear();
    desk.now = standingJson(recordJson(state: 'discarded'));
    await tester.pumpWidget(specApp(desk.mcp, const SpecPanel(key: ValueKey('discarded'), projectId: 'p1', specId: 7)));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('spec-panel-more')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-more-discard')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('spec-more-restore')));
    await _settle(tester);
    expect(desk.mcp.changes, [{'op': 'restore', 'ref': '7'}]);
  });

  group('without the criterion they have just written, there goes on neither', () {
    for (final (what, record, goes, op) in [
      ('a Spec that stopped', recordJson(state: 'stopped', over: {'mode': 'alone', 'conversationId': 'conv-1', 'stop': {'rule': 'noProgress', 'reason': '', 'at': ''}}), 'spec-stopped-resume', 'start'),
      ('its delivery', recordJson(state: 'building', over: {'mode': 'live', 'conversationId': 'conv-1'}), 'spec-deliver', 'deliver'),
    ]) {
      testWidgets(what, (tester) async {
        final desk = await _panel(tester, standingJson(record), missionId: 'conv-1'), answer = desk.mcp.busy = Completer();
        Future<List<Object?>> press(String key) async {
          await tester.tap(find.byKey(ValueKey(key)), warnIfMissed: false);
          await _settle(tester);
          return [for (final change in desk.mcp.changes) change['op']];
        }

        await press('spec-add-criterion');
        await tester.enterText(find.byKey(const ValueKey('spec-criterion-text')), 'An empty list exports only the header.');
        await tester.enterText(find.byKey(const ValueKey('spec-criterion-reason')), 'It was left out.');
        await tester.pump();
        await press('spec-criterion-done');
        expect(await press(goes), ['amend'], reason: 'it is on its way');
        desk.onChange = (op, _) => op == 'amend' ? {'error': {'code': 'conflict', 'message': 'Specrails is closing.'}} : {};
        answer.complete();
        await _settle(tester);
        expect(await press(goes), ['amend'], reason: 'it could not be written');
        expect(tester.getTopLeft(find.text('Something you wrote is not saved')).dy, lessThan(tester.getTopLeft(find.byKey(ValueKey(goes))).dy), reason: 'why, over what it turns off');
        desk.onChange = null;
        await press('intent-unwritten-drop');
        expect(await press(goes), ['amend', op]);
      });
    }
  });

  group('what they wrote stays in front of them until Desktop has it:', () {
    for (final (what, record, opens, done, typed) in [
      ('why a delivery is taken back', recordJson(state: 'delivered', over: {'delivery': {'pullRequests': []}}), ['spec-panel-more', 'spec-more-take-back', 'spec-confirm'], 'spec-text-done', {'spec-text-field': 'It went to the wrong branch.'}),
      ('a text of an Intent', _intent(), ['spec-intent-problem'], 'spec-text-done', {'spec-text-field': 'Nobody can take the list out.'}),
      ('a criterion more of an Intent', _intent(), ['spec-intent-add-criterion'], 'spec-criterion-done', {'spec-criterion-text': 'An empty list exports only the header.'}),
    ]) {
      testWidgets(what, (tester) async {
        final desk = await _panel(tester, standingJson(record));
        desk.onChange = (_, _) => {'error': {'code': 'conflict', 'message': 'Specrails is closing.'}};
        for (final key in [...opens, done]) {
          if (key == done) {
            for (final MapEntry(key: field, value: text) in typed.entries) {
              await tester.enterText(find.byKey(ValueKey(field)), text);
            }
            await tester.pump();
          }
          await tester.tap(find.byKey(ValueKey(key)));
          await _settle(tester);
        }
        expect(find.text('Specrails is closing.'), findsOneWidget);
        expect([for (final field in typed.keys) tester.widget<TextField>(find.byKey(ValueKey(field))).controller!.text], typed.values);
        desk.onChange = null;
        await tester.tap(find.byKey(ValueKey(done)));
        await _settle(tester);
        expect(find.byKey(ValueKey(done)), findsNothing);
        expect('${desk.mcp.changes.last}', allOf([for (final text in typed.values) contains(text)]));
      });
    }

    testWidgets('nothing in it changes meanwhile', (tester) async {
      final desk = await _panel(tester, standingJson(_intent()));
      await tester.tap(find.byKey(const ValueKey('spec-intent-add-criterion')));
      await _settle(tester);
      await tester.enterText(find.byKey(const ValueKey('spec-criterion-text')), 'An empty list exports only the header.');
      await tester.pump();
      final reader = tester.ensureSemantics(), answer = desk.mcp.busy = Completer(), fields = find.semantics.byPredicate((node) => node.flagsCollection.isTextField);
      expect(fields, findsOne);
      await tester.tap(find.byKey(const ValueKey('spec-criterion-done')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('spec-criterion-text')), warnIfMissed: false);
      await tester.tap(find.text('For you to judge').last, warnIfMissed: false);
      await _settle(tester);
      expect([tester.testTextInput.hasAnyClients, fields.evaluate().length], [false, 0]);
      expect(tester.widget<AppSegmented<bool>>(find.byKey(const ValueKey('spec-criterion-kind'))).value, false);
      reader.dispose();
      answer.complete();
      await _settle(tester);
      expect(find.byKey(const ValueKey('spec-criterion-done')), findsNothing);
    });

    for (final (how, isDone) in [('and hears that it was not done', false), ('and stays where they were when it is', true)]) {
      testWidgets('whoever does not wait for it leaves, $how', (tester) async {
        final desk = await _panel(tester, standingJson(recordJson(state: 'delivered', over: {'delivery': {'pullRequests': []}})));
        for (final key in ['spec-panel-more', 'spec-more-take-back', 'spec-confirm']) {
          await tester.tap(find.byKey(ValueKey(key)));
          await _settle(tester);
        }
        await tester.enterText(find.byKey(const ValueKey('spec-text-field')), 'It went to the wrong branch.');
        await tester.pump();
        if (!isDone) desk.onChange = (_, _) => {'error': {'code': 'conflict', 'message': 'Specrails is closing.'}};
        final answer = desk.mcp.busy = Completer();
        await tester.tap(find.byKey(const ValueKey('spec-text-done')));
        await _settle(tester);
        await tester.tap(find.text('Close'));
        await tester.pump(const Duration(milliseconds: 50));
        answer.complete();
        await _settle(tester);
        expect([find.byKey(const ValueKey('spec-text-field')), find.byType(SpecPanel), find.text('Specrails is closing.')], [findsNothing, findsOneWidget, isDone ? findsNothing : findsOneWidget]);
      });
    }

    testWidgets('whoever does not wait for a launch leaves it going, and hears that it did not go', (tester) async {
      final desk = await _panel(tester, standingJson(recordJson(over: {'conversationId': 'conv-1'})));
      for (final closes in ['Close', null]) {
        await tester.tap(find.byKey(const ValueKey('spec-build-alone')));
        await _settle(tester);
        desk.onChange = (_, _) => {'error': {'code': 'conflict', 'message': 'Specrails is closing.'}};
        final answer = desk.mcp.busy = Completer();
        await tester.tap(find.byKey(const ValueKey('spec-launch-confirm')));
        await _settle(tester);
        closes == null ? await tester.tapAt(const Offset(200, 10)) : await tester.tap(find.text(closes));
        await _settle(tester);
        expect([find.byKey(const ValueKey('spec-launch-sheet')), find.text('Specrails is closing.')], [findsNothing, findsNothing]);
        answer.complete();
        await _settle(tester);
        expect(find.text('Specrails is closing.'), findsOneWidget);
        ScaffoldMessenger.of(tester.element(find.byType(SpecPanel))).removeCurrentSnackBar();
        await _settle(tester);
      }
    });

    testWidgets('why a delivery is taken back is there when the phone closes the app, until they leave it or it is done', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final drafts = await PrefsCache.create(), desk = _Desk(standingJson(recordJson(state: 'delivered', over: {'delivery': {'pullRequests': []}})));
      Future<String> why() async {
        tester.view.physicalSize = const Size(430, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(specApp(desk.mcp, const SpecPanel(projectId: 'p1', specId: 7), overrides: [draftStoreProvider.overrideWithValue(drafts), missionsOwnerProvider.overrideWithValue('desk-1')]));
        await _settle(tester);
        for (final key in ['spec-panel-more', 'spec-more-take-back', 'spec-confirm']) {
          await tester.tap(find.byKey(ValueKey(key)));
          await _settle(tester);
        }
        return tester.widget<TextField>(find.byKey(const ValueKey('spec-text-field'))).controller!.text;
      }

      expect(await why(), '');
      await tester.enterText(find.byKey(const ValueKey('spec-text-field')), 'It went to the wrong branch.');
      await tester.pump();
      expect(await why(), 'It went to the wrong branch.');
      // Leaving it is said: the next time it begins empty.
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(await why(), '');
      await tester.enterText(find.byKey(const ValueKey('spec-text-field')), 'It is not what I asked for.');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('spec-text-done')));
      await _settle(tester);
      expect(desk.mcp.changes.last, containsPair('reason', 'It is not what I asked for.'));
      expect(await why(), '');
    });

    testWidgets('it is not told as done when what asked for it has gone', (tester) async {
      final desk = await _panel(tester, standingJson(_intent()));
      await tester.tap(find.byKey(const ValueKey('spec-intent-problem')));
      await _settle(tester);
      await tester.enterText(find.byKey(const ValueKey('spec-text-field')), 'Nobody can take the list out.');
      await tester.pump();
      desk.onChange = (_, _) => {'error': {'code': 'conflict', 'message': 'It is a Spec now.'}};
      final answer = desk.mcp.busy = Completer();
      await tester.tap(find.byKey(const ValueKey('spec-text-done')));
      await _settle(tester);
      desk.now = standingJson(recordJson());
      refreshSpecsWith(ProviderScope.containerOf(tester.element(find.byType(SpecPanel)), listen: false).invalidate, 'p1');
      await _settle(tester);
      expect(find.byKey(const ValueKey('spec-intent-problem')), findsNothing);
      answer.complete();
      await _settle(tester);
      expect(find.text('Update failed'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('spec-text-field'))).controller!.text, 'Nobody can take the list out.');
    });
  });

  testWidgets('a refusal is told with Desktop\'s own reason, and a Spec that cannot be read says so', (tester) async {
    final desk = await _panel(tester, standingJson(_intent(over: {'criteria': [criterionJson('C1', 'A.')]})));
    desk.onChange = (op, _) => {'error': {'code': 'conflict', 'message': 'M1: Nothing covers an empty list.'}};
    await tester.tap(find.byKey(const ValueKey('spec-intent-save')));
    await _settle(tester);
    expect(find.text('M1: Nothing covers an empty list.'), findsOneWidget);
    final broken = FakeSpecMcp((_, _) => {'error': {'code': 'not_found', 'message': 'gone'}});
    await tester.pumpWidget(specApp(broken, const SpecPanel(key: ValueKey('broken'), projectId: 'p1', specId: 9)));
    await _settle(tester);
    expect(find.text('The Spec could not be read'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(broken.calls.length, greaterThan(1));
  });
}
