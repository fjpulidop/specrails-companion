import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  testWidgets('a table is as wide as its words, goes on in another line where they are many, and sideways by itself', (tester) async {
    const text = '| File | What is wrong | Who |\n|---|---|---|\n| holidays.md | It closes a day that the opening hours keep open, and nobody says which of them counts. | Ana |\n';
    Future<double> widthOf(double width, String words, {double scale = 1}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: width, child: const MissionMarkdown(text: text)),
              ),
            ),
          ),
        ),
      );
      return tester.getSize(find.ancestor(of: find.text(words, findRichText: true), matching: find.byType(TableCell)).first).width;
    }

    // No column is squeezed so that all of them fit, whatever the width of the bubble.
    final name = await widthOf(900, 'holidays.md'), long = await widthOf(900, 'What is wrong');
    expect(long, 200);
    expect(await widthOf(300, 'holidays.md'), name);
    expect(await widthOf(300, 'What is wrong'), 200);
    expect(tester.widgetList<Scrollable>(find.byType(Scrollable)).any((one) => one.axisDirection == AxisDirection.right), isTrue);
    expect(await widthOf(300, 'What is wrong', scale: 1.5), 300, reason: 'with larger text there is room for the same words');
  });

  group('a message that is being written', () {
    const text = 'The rules say **twenty-four hours**, and the price list says nothing about them. '
        'Each one has to be read beside the others before anything is written down about how a booking can be moved, changed or cancelled.\n\n'
        'Of the three pages, `holidays.md` is the one that disagrees: it closes a day that the opening hours keep open, and nobody says which of them counts. '
        'It would be asked at the desk, so it is better to settle it here, once, and to say it in the same words on every page.\n\n'
        '- One rule for all the services.\n- The price list says it too.\n\n```sh\nnpm test\n```\n';

    Widget page(String text, {required bool live, AskAsideController? controller}) {
      final content = MissionContent(text: text, live: live);
      return MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            child: controller == null ? SingleChildScrollView(child: content) : ConversationSelection(controller: controller, child: ListView(children: [content])),
          ),
        ),
      );
    }

    testWidgets('is drawn by the same elements from its first word to the last, and closing it moves nothing', (tester) async {
      tester.view
        ..physicalSize = const Size(390, 2000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Element? bubble, first;
      var height = 0.0;
      for (var end = 1; end <= text.length; end += 7) {
        await tester.pumpWidget(page(text.substring(0, end), live: true));
        final here = find.byKey(const ValueKey('words-0'));
        if (here.evaluate().isEmpty) continue;
        expect(tester.element(here), bubble ??= tester.element(here));
        final now = tester.getSize(here).height;
        expect(now, greaterThanOrEqualTo(height), reason: 'it never gets shorter: ${text.substring(0, end)}');
        height = now;
        final blocks = find.byType(MissionMarkdown);
        if (blocks.evaluate().length > 1) expect(tester.element(blocks.first), first ??= tester.element(blocks.first));
      }
      expect(first, isNotNull, reason: 'its first blocks are finished before its end');
      await tester.pumpWidget(page(text, live: true));
      height = tester.getSize(find.byKey(const ValueKey('words-0'))).height;
      expect(find.byType(CopyTurnButton).hitTestable(), findsOneWidget);
      await tester.pumpWidget(page(text.trimRight(), live: false));
      expect(tester.getSize(find.byKey(const ValueKey('words-0'))).height, height);
      expect(tester.element(find.byKey(const ValueKey('words-0'))), bubble);
      expect(tester.element(find.byType(MissionMarkdown).first), first);
    });

    testWidgets('has nothing to copy in a block of code that is still open, and keeps its place', (tester) async {
      await tester.pumpWidget(page('Run it:\n\n```sh\nnpm test', live: true));
      expect(find.text('npm test'), findsOneWidget);
      expect(find.byType(CopyTurnButton).hitTestable(), findsNothing);
      final height = tester.getSize(find.byType(MissionCodeBlock)).height;
      final block = tester.element(find.byType(MissionCodeBlock));
      await tester.pumpWidget(page('Run it:\n\n```sh\nnpm test\n```', live: false));
      expect(find.byType(CopyTurnButton).hitTestable(), findsOneWidget);
      expect(tester.getSize(find.byType(MissionCodeBlock)).height, height);
      expect(tester.element(find.byType(MissionCodeBlock)), block);
    });

    testWidgets('can be selected, and what is selected stays while it grows and when it ends', (tester) async {
      final controller = AskAsideController(null);
      addTearDown(controller.dispose);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final region = find.byType(SelectableRegion);
      Future<String?> copy() async {
        copied = null;
        tester.state<SelectableRegionState>(region).contextMenuButtonItems.firstWhere((item) => item.type == ContextMenuButtonType.copy).onPressed!();
        await tester.pump();
        return copied;
      }

      await tester.pumpWidget(page('The rules say twenty-four hours.', live: true, controller: controller));
      await tester.pumpAndSettle();
      await tester.longPressAt(tester.getTopLeft(find.textContaining('The rules')) + const Offset(80, 10));
      await tester.pumpAndSettle();
      expect(textSelectionActive.value, isTrue);
      await tester.pumpWidget(page('The rules say twenty-four hours. And the prices nothing.', live: true, controller: controller));
      await tester.pumpAndSettle();
      expect(find.textContaining('And the prices'), findsNothing, reason: 'it waits until it is let go');
      await tester.pumpWidget(page('The rules say twenty-four hours. And the prices nothing.', live: false, controller: controller));
      await tester.pumpAndSettle();
      expect(textSelectionActive.value, isTrue);
      expect(await copy(), 'rules');
      tester.state<SelectableRegionState>(region).clearSelection();
      await tester.pumpAndSettle();
      expect(find.textContaining('And the prices'), findsOneWidget);
      expect(textSelectionActive.value, isFalse);
    });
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
    // What can be selected of it is known a frame after it is drawn.
    await tester.pumpAndSettle();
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
    final halos = tester.widgetList<BreathingHalo>(find.byType(BreathingHalo)).toList();
    expect(halos.length, 2);
    expect(halos.every((h) => h.visible && h.breathing), isTrue);
    closed.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.widgetList<BreathingHalo>(find.byType(BreathingHalo)).every((h) => !h.visible), isTrue);
  });
}
