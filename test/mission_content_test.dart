import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/missions/mission_content.dart';
import 'package:specrails_companion/widgets/common.dart';

void main() {
  test('accepts Desktop option fences including incomplete closing fence', () {
    for (final content in [
      'Choose```options["A","B"]',
      'Choose\n```options\n["A","B"]\n```',
    ]) {
      final result = parseMissionOptions(content);
      expect(result.body, 'Choose');
      expect(result.options, ['A', 'B']);
    }
  });
  test('malformed or quoted protocols stay readable', () {
    for (final content in [
      '```options["A"]',
      '```options["A",1]',
      '```options["A","B"] more',
      '````options["A","B"]',
    ]) {
      final result = parseMissionOptions(content);
      expect(result.body, content);
      expect(result.options, isEmpty);
    }
  });
  testWidgets('options are touch targets and only respond when enabled', (
    tester,
  ) async {
    String? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MissionContent(
            text: 'Choose\n```options\n["First","Second"]\n```',
            onChoose: (v) => choice = v,
          ),
        ),
      ),
    );
    final button = find.widgetWithText(OutlinedButton, 'First');
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    await tester.tap(button);
    expect(choice, 'First');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MissionContent(
            text: '```options["First","Second"]',
            live: true,
            onChoose: (v) => choice = v,
          ),
        ),
      ),
    );
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'First'))
          .onPressed,
      isNull,
    );
  });
  testWidgets('options that nobody can choose from here are read as they are written', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MissionContent(text: 'Choose\n```options\n["*First*","Second"]\n```'))));
    expect([find.text('*First*').evaluate(), find.text('Second').evaluate()], everyElement(hasLength(1)));
    expect(find.byType(OutlinedButton), findsNothing);
  });
  testWidgets('a fenced command fills the turn, names itself and copies as written', (tester) async {
    const command = 'open "index.html" "propuestas/calido.html"';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: MissionMarkdown(text: 'Run:\n```bash\n$command\n```\nDone.'),
          ),
        ),
      ),
    );
    expect(find.text('Command'), findsOneWidget);
    expect(find.text(command), findsOneWidget);
    expect(tester.getSize(find.byType(MissionCodeBlock)).width, 358); // the full width inside its 1px border
    expect(find.byType(CopyTurnButton), findsOneWidget);
  });
  testWidgets('a message that ends with a code block, or is one, draws it whole', (tester) async {
    for (final text in ['Here it is:\n\n```js\nconst a = 1\n```', '```\nnpm test\n```']) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 360, child: MissionMarkdown(text: text)))));
      expect(tester.takeException(), isNull, reason: text);
      expect(find.byType(MissionCodeBlock), findsOneWidget, reason: text);
    }
    expect(find.text('npm test'), findsOneWidget);
  });

  testWidgets('a message selects natively; a streaming one does not', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MissionContent(text: 'Hello there'))));
    expect(find.byType(SelectionArea), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MissionContent(text: 'Working…', live: true))));
    expect(find.byType(SelectionArea), findsNothing);
  });
  testWidgets('Ask aside from a selection: the message breathes a violet halo, holds it, then lets it go', (tester) async {
    String? asked;
    late ValueNotifier<AskPhase> phase;
    final answer = Completer<void>(), closed = Completer<void>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MissionContent(
          text: 'Hello there friend',
          onAskAside: (quote, p) async {
            asked = quote;
            phase = p;
            p.value = AskPhase.asking;
            await answer.future;
            p.value = AskPhase.answered;
            await closed.future;
          },
        ),
      ),
    ));
    final region = tester.state<SelectableRegionState>(find.byType(SelectableRegion));
    region.selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    expect(region.contextMenuButtonItems.map((i) => i.type), contains(ContextMenuButtonType.copy));
    await tester.tap(find.text('Ask aside'));
    await tester.pump();
    expect(asked, 'Hello there friend');
    BreathingHalo halo() => tester.widget<BreathingHalo>(find.byType(BreathingHalo));
    expect((halo().visible, halo().breathing), (true, true)); // the answer is on its way
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.hasRunningAnimations, isTrue);
    answer.complete();
    await tester.pump();
    expect((halo().visible, halo().breathing), (true, false)); // the answer is open
    closed.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(halo().visible, isFalse); // closed: the halo faded
    expect(phase.value, AskPhase.idle);
  });

  testWidgets('a selection across two messages: Ask aside lights both', (tester) async {
    final closed = Completer<void>();
    String? asked;
    final controller = AskAsideController((quote, phase) async {
      asked = quote;
      phase.value = AskPhase.asking;
      await closed.future;
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConversationSelection(
          controller: controller,
          child: ListView(children: const [
            MissionContent(text: 'First message'),
            MissionContent(text: 'Second message'),
            MissionContent(text: 'Working…', live: true),
          ]),
        ),
      ),
    ));
    final region = tester.state<SelectableRegionState>(find.byType(SelectableRegion));
    // A list lays its selection out a frame later: select, then show the menu.
    region.selectAll();
    await tester.pumpAndSettle();
    region.selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ask aside'));
    await tester.pump();
    expect(asked, contains('First message'));
    expect(asked, contains('Second message'));
    expect(asked, isNot(contains('Working')), reason: 'live text stays out of the selection');
    final halos = tester.widgetList<BreathingHalo>(find.byType(BreathingHalo)).toList();
    expect(halos.length, 2);
    expect(halos.every((h) => h.visible && h.breathing), isTrue);
    closed.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.widgetList<BreathingHalo>(find.byType(BreathingHalo)).every((h) => !h.visible), isTrue);
  });
}
