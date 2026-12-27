import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/mission_content.dart';
import 'package:specrails_companion/features/missions/mission_images.dart';

import 'page.dart';

const _long = 'The cancellation rules say twenty-four hours, the price list says nothing about them and the holidays page '
    'closes a day that the opening hours keep open, so each one has to be read beside the others before anything is '
    'written down about how a booking can be moved, changed or cancelled by the person who made it, and by whom else. '
    'It would be asked at the desk, so it is better to settle it here, once, and to say it in the same words.';

void main() {
  /// The style that [words] are drawn with.
  TextStyle styleOf(WidgetTester tester, String words) {
    late TextStyle style;
    for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
      text.text.visitChildren((span) {
        if (span is TextSpan && (span.text ?? '').contains(words)) style = span.style!;
        return true;
      });
    }
    return style;
  }

  testWidgets('a link is its words until its address is there, and then nothing moves', (tester) async {
    const text = 'I read [cancel.ts](/work/shop/src/bookings/cancel.ts) and it is right.', whole = 'I read cancel.ts and it is right.';
    final address = text.indexOf('/');
    for (var end = 1; end <= text.length; end++) {
      final beginning = text.substring(0, end);
      await showOnPhone(tester, MissionContent(text: beginning, live: end < text.length));
      final seen = wordsSeen(tester).trim();
      expect(whole, startsWith(seen), reason: beginning);
      if (end > address) expect(seen, contains('cancel.ts'), reason: beginning);
      if (end > address && end < text.indexOf(')')) {
        expect(styleOf(tester, 'cancel.ts').decoration, isNot(TextDecoration.underline), reason: beginning);
      }
    }
    expect(styleOf(tester, 'cancel.ts').decoration, TextDecoration.underline);

    Future<Rect> place(String text) async {
      await showOnPhone(tester, MissionContent(text: text, live: true));
      return tester.getRect(find.textContaining('cancel.ts', findRichText: true));
    }

    expect(await place('I read [cancel.ts](/work/shop'), await place('I read [cancel.ts](/work/shop/src/bookings/cancel.ts)'));
  });

  test('the address of a picture as a path of the computer', () {
    final cases = jsonDecode(File('test/chat/written-picture-cases.json').readAsStringSync()) as Map;
    for (final Map one in cases['paths'] as List) {
      expect(writtenPath(one['address'] as String), one['path'], reason: one['of'] as String);
    }
  });

  testWidgets('a picture that was anywhere on a Windows computer is seen in its place', (tester) async {
    // As the computer sends it: of the whole path, only the name of the file.
    final asked = <String>[];
    await showOnPhone(
      tester,
      MessageFiles(
        scope: 'shop/mission-2',
        files: const [MissionAttachment(id: 'w', name: 'c3d4.png', mimeType: 'image/png', size: 245760, writtenAs: 'pictures/077112d6/World 1.png')],
        load: (id) async {
          asked.add(id);
          return base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=');
        },
        child: const MissionContent(text: 'Here: ![The world](<pictures/077112d6/World%201.png>) and done.'),
      ),
    );
    await tester.pumpAndSettle();
    expect(asked, ['w']);
    expect(tester.widget<Image>(find.byType(Image)).semanticLabel, 'The world · World 1.png');
    expect(wordsSeen(tester), isNot(contains('![')));
  });

  testWidgets('a picture is seen in its place, one of the internet is a link, and nothing is asked of any other place', (tester) async {
    const text = 'It is like this:\n\n![Sign in](docs/sign%20in.png "As it is now")\n\n'
        '- One that is not here: ![](docs/other.png)\n- ![Logo](https://example.com/logo.png)\n- ![](//example.com/pages/start.png)\n- ![Drawn](data:image/png;base64,iVBORw0KGgo=)\n\n'
        '[![The page](docs/sign%20in.png)](https://example.com/sign-in) and [![Checks](https://example.com/checks.svg)](https://example.com/checks)';
    final asked = <String>[];
    await showOnPhone(
      tester,
      MessageFiles(
        scope: 'shop/mission-1',
        files: const [MissionAttachment(id: 'a', name: 'a1b2.png', mimeType: 'image/png', size: 245760, writtenAs: 'docs/sign in.png')],
        load: (id) async {
          asked.add(id);
          return base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=');
        },
        child: const MissionContent(text: text),
      ),
    );
    await tester.pumpAndSettle();
    expect(asked, ['a']);
    expect(tester.widget<Image>(find.byType(Image)).semanticLabel, 'Sign in · sign in.png');
    expect([for (final name in tester.widgetList<FileName>(find.byType(FileName))) (name.name, name.size)], [
      ('other.png', 0),
    ]);
    for (final words in ['Logo', 'start.png', 'The page · sign in.png', 'Checks']) {
      expect(styleOf(tester, words).decoration, TextDecoration.underline, reason: words);
    }
    expect(styleOf(tester, 'Drawn').decoration, isNot(TextDecoration.underline));
    expect(find.bySemanticsLabel('other.png: this picture is not here'), findsOneWidget);
    await tester.tap(find.text('other.png'));
    await tester.pumpAndSettle();
    expect(find.text('other.png: this picture is not here'), findsOneWidget);
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(asked, ['a']);
    expect(find.byType(InteractiveViewer), findsOneWidget);

    // While it is written nobody knows yet which files it has.
    await showOnPhone(tester, const MessageFiles(scope: 'shop/mission-1', files: null, load: null, child: MissionContent(text: '![](docs/other.png)', live: true)));
    await tester.tap(find.text('other.png'));
    await tester.pumpAndSettle();
    expect(find.textContaining('is not here'), findsNothing);
  });

  testWidgets('a table never cuts a word: it moves sideways, and the page does not', (tester) async {
    const path = 'src/bookings/cancel-with-refund.ts';
    await showOnPhone(tester, const MissionContent(text: '| File | What |\n|---|---|\n| $path | It gives the money back, whole or in part, when they say so in time. |\n'));
    final cell = tester.getSize(find.text(path, findRichText: true));
    expect(cell.height, tester.getSize(find.text('File', findRichText: true)).height, reason: 'in one line');
    final sideways = tester.state<ScrollableState>(find.descendant(of: find.byType(MissionMarkdown), matching: find.byType(Scrollable)));
    expect(sideways.position.maxScrollExtent, greaterThan(0));
    expect(tester.getSize(find.byType(MissionContent)).width, 390);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what is copied of a conversation is as it is read: each thing in its line', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    tester.view
      ..physicalSize = const Size(390, 2000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? asked;
    final controller = AskAsideController((quote, phase) async => asked = quote);
    addTearDown(controller.dispose);
    await showOnPhone(
      tester,
      ConversationSelection(
        controller: controller,
        child: ListView(
          children: const [
            MissionContent(text: 'Which rules contradict each other?', user: true),
            SizedBox(height: 12),
            MissionContent(text: 'I read three pages.\n\n1. The rules.\n2. The prices.\n\n- Holidays, which close a day that is open, and nobody says why.\n\n| Page | Hours |\n|---|---|\n| Rules | 24 |\n| Prices | none |\n\nAnd nothing else.\n\n```sh\nnpm test\n```\n'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    // In front, and held by a finger: from then on, the text loses its selection with the focus.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final region = tester.state<SelectableRegionState>(find.byType(SelectableRegion));
    await tester.longPress(find.textContaining('rules contradict', findRichText: true));
    await tester.pumpAndSettle();
    region.selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    // As a screen reader presses it: the focus goes to it first.
    Focus.of(tester.element(find.text('Copy'))).requestFocus();
    await tester.pump();
    await tester.tap(find.text('Copy'));
    await tester.pump();
    const passage = 'Which rules contradict each other?\n\n'
        'I read three pages.\n1. The rules.\n2. The prices.\n• Holidays, which close a day that is open, and nobody says why.\n\n'
        'Page\tHours\nRules\t24\nPrices\tnone\n\nAnd nothing else.\n\nnpm test';
    expect(copied, passage);
    region.selectAll();
    await tester.pumpAndSettle();
    region.selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ask aside'));
    await tester.pump();
    expect(asked, passage);
  });

  testWidgets('of a long message only the block that is being written is made and painted again', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = AskAsideController(null);
    addTearDown(controller.dispose);
    Future<void> write(String text) => showOnPhone(tester, ConversationSelection(controller: controller, child: ListView(children: [MissionContent(text: text, live: true)])));
    const finished = '$_long\n\n$_long\n\n- One rule for all.\n- The same words.\n\n$_long\n\n';
    await write('$finished${'It is settled. ' * 3}');
    await tester.pumpAndSettle();
    final blocks = find.byType(MissionMarkdown);
    expect(blocks.evaluate().length, greaterThan(3));
    RenderRepaintBoundary boundaryOf(int at) => tester.renderObject(find.ancestor(of: blocks.at(at), matching: find.byType(RepaintBoundary)).first);
    final first = boundaryOf(0), last = boundaryOf(blocks.evaluate().length - 1);
    // What was painted of each, which is another each time that it is painted.
    Object? paintedOf(RenderRepaintBoundary boundary) => boundary.debugLayer!.firstChild;
    final before = (paintedOf(first), paintedOf(last));
    for (var times = 4; times < 12; times++) {
      await write('$finished${'It is settled. ' * times}');
      await tester.pump();
    }
    expect(paintedOf(first), same(before.$1));
    expect(paintedOf(last), isNot(same(before.$2)));
    // What it is for selecting them: the bubble has its blocks in order, and not each of its texts.
    final bubble = tester.widget<SelectionContainer>(find.descendant(of: find.byType(SelectionListener), matching: find.byType(SelectionContainer)).first);
    expect((bubble.delegate! as MultiSelectableSelectionContainerDelegate).selectables, hasLength(blocks.evaluate().length));
  });
}
