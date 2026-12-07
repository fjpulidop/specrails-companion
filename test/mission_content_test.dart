import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/missions/mission_content.dart';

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
      const MaterialApp(
        home: Scaffold(
          body: MissionContent(
            text: '```options["First","Second"]',
            live: true,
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
  testWidgets('a message selects natively; a streaming one does not', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MissionContent(text: 'Hello there'))));
    expect(find.byType(SelectionArea), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MissionContent(text: 'Working…', live: true))));
    expect(find.byType(SelectionArea), findsNothing);
  });
  testWidgets('the selection menu offers Ask aside with the selected text', (tester) async {
    String? asked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: MissionContent(text: 'Hello there friend', onAskAside: (t) => asked = t)),
    ));
    final region = tester.state<SelectableRegionState>(find.byType(SelectableRegion));
    region.selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    final labels = region.contextMenuButtonItems.map((i) => i.type).toList();
    expect(labels, contains(ContextMenuButtonType.copy));
    expect(find.text('Ask aside'), findsOneWidget);
    await tester.tap(find.text('Ask aside'));
    await tester.pumpAndSettle();
    expect(asked, 'Hello there friend');
  });
}
