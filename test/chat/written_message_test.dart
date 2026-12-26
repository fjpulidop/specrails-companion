import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/missions/mission_content.dart';

import 'page.dart';

const _long = 'The cancellation rules say twenty-four hours, the price list says nothing about them and the holidays page '
    'closes a day that the opening hours keep open, so each one has to be read beside the others before anything is '
    'written down about how a booking can be moved, changed or cancelled by the person who made it, and by whom else. '
    'It would be asked at the desk, so it is better to settle it here, once, and to say it in the same words.';

void main() {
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
