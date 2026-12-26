import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/missions/follow_scroll.dart';
import 'package:specrails_companion/widgets/common.dart' show textSelectionActive;
import 'package:specrails_companion/widgets/opening.dart';

/// What a test says that has come whole.
class _Arrivals implements Arrivals {
  @override
  List<String> whole = [];
  int settles = 0;
  @override
  void settled() => settles++;
  @override
  void forget() => whole = [];
}

/// Something that the person opens, [tall] then.
class _Details extends StatefulWidget {
  final double tall;
  const _Details({required this.tall});
  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  bool _isOpen = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () {
      setState(() => _isOpen = true);
      Opening.atOnce(this);
    },
    child: SizedBox(height: _isOpen ? 50 + widget.tall : 50, width: double.infinity, child: const Align(alignment: Alignment.topLeft, child: Text('Details'))),
  );
}

void main() {
  late FollowController controller;
  setUp(() => controller = FollowController());
  tearDown(() => controller.dispose());

  void renew(FollowController other) {
    controller.dispose();
    controller = other;
  }

  /// 400 × 600, with blocks of a height each.
  Future<void> show(WidgetTester tester, List<(String, double)> blocks, {EdgeInsets padding = EdgeInsets.zero, EdgeInsets covered = EdgeInsets.zero, void Function(String)? onBuild, double height = 600}) async {
    tester.view
      ..physicalSize = Size(400, height)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ConversationView(
            controller: controller,
            padding: padding,
            covered: covered,
            items: [
              for (final (id, height) in blocks)
                ConversationItem(id, (_) {
                  onBuild?.call(id);
                  return SizedBox(height: height, child: Text(id));
                }),
            ],
          ),
        ),
      ),
    );
  }

  List<(String, double)> long(int count) => [for (var i = 0; i < count; i++) ('m$i', 40.0 + i * 37 % 200)];
  double top(WidgetTester tester, String id) => tester.getTopLeft(find.text(id)).dy;
  double bottom(WidgetTester tester, String id) => tester.getBottomLeft(find.byKey(ValueKey(id))).dy;
  double left() => controller.position.maxScrollExtent - controller.position.pixels;

  /// The first block that is seen whole, and where.
  (String, double) read(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(find.byType(Text)))
      if (top(tester, text.data!) >= 0) (text.data!, top(tester, text.data!)),
  ].reduce((one, other) => one.$2 <= other.$2 ? one : other);

  Future<void> wheel(WidgetTester tester, double dy) async {
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(const Offset(200, 300));
    await tester.sendEventToBinding(mouse.scroll(Offset(0, dy)));
    await tester.pump();
  }

  testWidgets('opens at its end in the first frame, without drawing what goes before', (tester) async {
    for (final blocks in [long(600), [...long(600), ('last', 2400.0)]]) {
      for (final center in [null, 'm597', 'm599']) {
        final built = <String>{};
        await tester.pumpWidget(const SizedBox());
        renew(FollowController(center: center));
        await show(tester, blocks, padding: const EdgeInsets.only(top: 100, bottom: 72), onBuild: built.add);
        expect(bottom(tester, blocks.last.$1), 600 - 72, reason: '$center');
        expect(controller.following.value, isTrue);
        expect(built.length, lessThan(30), reason: '$center');
        await tester.pump(const Duration(seconds: 1));
        expect(bottom(tester, blocks.last.$1), 600 - 72, reason: 'it does not move afterwards');
      }
    }
  });

  testWidgets('one that fits begins at the top, wherever it is entered, and is not dragged', (tester) async {
    for (final center in ['m0', 'm2', null]) {
      await tester.pumpWidget(const SizedBox());
      renew(FollowController(center: center));
      await show(tester, const [('m0', 60), ('m1', 60), ('m2', 60)], padding: const EdgeInsets.only(top: 100, bottom: 72));
      expect(top(tester, 'm0'), 100, reason: '$center');
      await tester.drag(find.text('m1'), const Offset(0, 200));
      await tester.pump();
      expect(top(tester, 'm0'), 100);
      expect(controller.following.value, isTrue);
    }
  });

  testWidgets('it fills the screen from the top, and then follows its end in the frame in which it grows', (tester) async {
    var blocks = [('m0', 60.0)];
    for (var i = 1; i < 30; i++) {
      blocks = [...blocks, ('m$i', 23.0)];
      await show(tester, blocks, padding: const EdgeInsets.only(bottom: 72));
      final all = 60 + 23.0 * i + 72;
      expect(bottom(tester, 'm$i'), all < 600 ? all - 72 : 600 - 72, reason: 'block $i');
    }
    // The last one grows, as a text that is being written.
    for (var height = 23.0; height < 1500; height += 23) {
      await show(tester, [...blocks.take(29), ('m29', height)], padding: const EdgeInsets.only(bottom: 72));
      expect(bottom(tester, 'm29'), 600 - 72);
      expect(controller.position.isScrollingNotifier.value, isFalse, reason: 'nothing glides');
    }
  });

  testWidgets('a step of the wheel upwards lets go, however small, and what one reads stays', (tester) async {
    final blocks = long(80);
    await show(tester, blocks);
    await wheel(tester, -8);
    expect(controller.following.value, isFalse);
    expect(left(), 8);
    final (id, at) = read(tester);
    // It grows, more comes, and what covers its foot gets taller.
    Future<void> grown(double last) => show(tester, [...blocks.take(79), ('m79', 900.0), ('m80', 300.0), ('m81', last)], padding: const EdgeInsets.only(bottom: 120));
    await grown(60);
    expect(top(tester, id), at);
    await tester.pump(const Duration(seconds: 1));
    expect(top(tester, id), at);
    // Down, but not near the end; and then near it.
    while (left() > 80) {
      await wheel(tester, (left() - 80).clamp(1, 200));
      expect(controller.following.value, isFalse);
    }
    await wheel(tester, 30);
    expect(controller.following.value, isTrue);
    await tester.pumpAndSettle();
    expect(left(), 0);
    await grown(400);
    expect(left(), 0);
  });

  testWidgets('nothing moves under a finger, and a slow one upwards goes as far as it goes', (tester) async {
    var last = 60.0;
    final blocks = long(80);
    Future<void> grow() => show(tester, [...blocks, ('last', last += 23)]);
    await grow();
    final finger = await tester.startGesture(const Offset(200, 200)), at = top(tester, 'm78');
    await grow();
    await grow();
    expect(top(tester, 'm78'), at, reason: 'the finger is down');
    for (var i = 0; i < 100; i++) {
      await finger.moveBy(const Offset(0, 2));
      if (i % 4 == 0) await grow();
    }
    await tester.pump();
    expect(controller.following.value, isFalse);
    final moved = top(tester, 'm78');
    expect(moved - at, 200);
    await finger.up();
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      await grow();
    }
    expect(top(tester, 'm78'), moved, reason: 'nobody takes it back');
  });

  testWidgets('a touch that moves nothing goes on following', (tester) async {
    final blocks = long(80);
    await show(tester, [...blocks, ('last', 60)]);
    final finger = await tester.startGesture(const Offset(200, 200));
    await show(tester, [...blocks, ('last', 90)]);
    expect(left(), 30);
    await finger.up();
    await tester.pumpAndSettle();
    expect(controller.following.value, isTrue);
    expect(left(), 0);
  });

  testWidgets('letting the finger go near the end takes it there', (tester) async {
    await show(tester, long(80));
    await tester.drag(find.byType(ConversationView), const Offset(0, 240));
    await tester.pump();
    expect(controller.following.value, isFalse);
    await tester.drag(find.byType(ConversationView), Offset(0, -left() + 40));
    expect(controller.following.value, isTrue);
    await tester.pumpAndSettle();
    expect(left(), 0);
  });

  testWidgets('goes back to the end when it is asked to, and follows it again', (tester) async {
    final blocks = long(80);
    for (final still in [false, true]) {
      await tester.pumpWidget(const SizedBox());
      renew(FollowController()..still = still);
      await show(tester, blocks);
      await wheel(tester, -200);
      expect(left(), 200);
      controller.toEnd();
      await tester.pump();
      if (still) expect(left(), 0);
      await tester.pumpAndSettle();
      expect(left(), 0);
      await show(tester, [...blocks, ('more', 200)]);
      expect(left(), 0);
    }
  });

  testWidgets('from far it goes to the end without drawing what is between', (tester) async {
    final built = <String>{};
    await show(tester, long(600), onBuild: built.add);
    controller.jumpTo(controller.position.minScrollExtent / 2);
    await tester.pump();
    expect(controller.following.value, isFalse);
    expect(find.text('m599'), findsNothing);
    built.clear();
    controller.toEnd();
    await tester.pump();
    expect(bottom(tester, 'm599'), 600);
    expect(built.length, lessThan(30));
    await show(tester, [...long(600), ('more', 90)]);
    expect(bottom(tester, 'more'), 600);
  });

  testWidgets('is entered where it was left, also with more in it', (tester) async {
    await show(tester, long(600));
    await wheel(tester, -3000);
    final before = read(tester), center = controller.center, at = controller.offset;
    await tester.pumpWidget(const SizedBox());
    renew(FollowController(center: center, at: at, following: false));
    await show(tester, [...long(600), ('more', 900)]);
    expect(read(tester), before);
    expect(controller.following.value, isFalse);
  });

  testWidgets('one that gets smaller keeps its end in view, or what one reads', (tester) async {
    final blocks = long(80);
    await show(tester, blocks, height: 800);
    await show(tester, blocks, height: 460);
    expect(bottom(tester, 'm79'), 460, reason: 'the keyboard is up');
    await show(tester, blocks, height: 800);
    expect(bottom(tester, 'm79'), 800);
    await wheel(tester, -400);
    final before = read(tester);
    await show(tester, blocks, height: 460);
    expect(read(tester), before, reason: 'who reads above stays there');
  });

  testWidgets('older ones that arrive do not move what one reads', (tester) async {
    final blocks = long(60);
    await show(tester, blocks.skip(40).toList());
    await wheel(tester, -900);
    final before = read(tester);
    await show(tester, blocks);
    expect(read(tester), before);
  });

  testWidgets('leaves above each one what it asks for, and nothing above one that has nothing to see', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ConversationView(
            controller: controller,
            padding: EdgeInsets.zero,
            items: [
              for (final (id, height, gap) in [('a', 40.0, 0.0), ('b', 40.0, 8.0), ('empty', 0.0, 16.0), ('c', 40.0, 16.0)])
                ConversationItem(id, (_) => SizedBox(height: height, child: Text(id)), gap: gap),
            ],
          ),
        ),
      ),
    );
    expect([for (final id in ['a', 'b', 'empty', 'c']) top(tester, id) - top(tester, 'a')], [0, 48, 88, 104]);
  });

  testWidgets('a block that changes its place keeps its element', (tester) async {
    await show(tester, const [('a', 60), ('b', 60), ('sent', 60)]);
    final sent = tester.element(find.text('sent'));
    await show(tester, const [('a', 60), ('b', 60), ('c', 60), ('d', 60), ('sent', 60)]);
    expect(tester.element(find.text('sent')), sent);
  });

  group('a text that comes whole', () {
    final cases = jsonDecode(File('test/chat/followed-cases.json').readAsStringSync()) as Map;
    ({double top, bool isFollowing}) goes(double top, double height, Object? length, Object? whole) => followed(
      top: top,
      height: height,
      length: (length as num).toDouble(),
      whole: [for (final Map text in whole as List) (top: (text['top'] as num).toDouble(), bottom: (text['bottom'] as num).toDouble())],
    );
    ({double top, bool isFollowing}) said(Object? to) => (top: ((to as Map)['top'] as num).toDouble(), isFollowing: to['isFollowing'] as bool);

    test('goes where it goes on the computer', () {
      for (final Map one in cases['followed'] as List) {
        final view = one['view'] as Map;
        expect(goes((view['top'] as num).toDouble(), (view['height'] as num).toDouble(), view['length'], one['whole']), said(one['to']), reason: one['of'] as String);
      }
      for (final Map one in cases['written'] as List) {
        var top = (one['top'] as num).toDouble();
        for (final Map step in one['steps'] as List) {
          final to = goes(top, (one['height'] as num).toDouble(), step['length'], step['whole']);
          expect(to, said(step['to']), reason: '${one['of']}: ${step['length']}');
          top = to.top;
        }
      }
    });

    const padding = EdgeInsets.only(top: 100, bottom: 72);
    late _Arrivals arrivals;
    setUp(() => renew(FollowController(arrivals: arrivals = _Arrivals())));

    /// What covers its head and its foot is not where it is read.
    Future<void> covered(WidgetTester tester, List<(String, double)> blocks) => show(tester, blocks, padding: padding, covered: padding);

    testWidgets('and does not fit is followed until its first line is at the top, and there it lets go', (tester) async {
      final blocks = long(80);
      await covered(tester, blocks);
      arrivals.whole = ['answer'];
      // It is written out, a few words a frame.
      for (var height = 23.0; height <= 428; height += 27) {
        await covered(tester, [...blocks, ('answer', height)]);
        expect(bottom(tester, 'answer'), 600 - 72, reason: '$height');
        expect(controller.following.value, isTrue);
      }
      for (var height = 429.0; height <= 1000; height += 27) {
        await covered(tester, [...blocks, ('answer', height)]);
        expect(top(tester, 'answer'), 100, reason: 'it is read from its first line: $height');
        expect(controller.following.value, isFalse);
      }
      expect(controller.position.isScrollingNotifier.value, isFalse, reason: 'nothing glides');
      expect(arrivals.whole, isEmpty, reason: 'it has nothing else to stop at');
      // What comes under it does not move it, until the end is asked for.
      await covered(tester, [...blocks, ('answer', 1000), ('next', 300)]);
      expect(top(tester, 'answer'), 100);
      controller.toEnd();
      await tester.pumpAndSettle();
      expect(bottom(tester, 'next'), 600 - 72);
      expect(controller.following.value, isTrue);
    });

    testWidgets('and is there in one frame is seen from its first line in that frame', (tester) async {
      final blocks = long(80);
      await covered(tester, blocks);
      arrivals.whole = ['answer'];
      await covered(tester, [...blocks, ('answer', 1000)]);
      expect(top(tester, 'answer'), 100);
      expect(controller.following.value, isFalse);
    });

    testWidgets('and fits is followed to its end, and so are several that fit', (tester) async {
      final blocks = long(80);
      await covered(tester, blocks);
      arrivals.whole = ['answer', 'other', 'last'];
      await covered(tester, [...blocks, ('answer', 300), ('work', 40), ('other', 300), ('last', 300)]);
      expect(bottom(tester, 'last'), 600 - 72);
      expect(controller.following.value, isTrue);
      expect(arrivals.settles, greaterThan(0), reason: 'those that are over have their place');
    });

    testWidgets('with another: it stops at the first one that does not fit, however far it is', (tester) async {
      final blocks = long(80);
      for (final before in [('short', 200.0), ('work', 3000.0)]) {
        await tester.pumpWidget(const SizedBox());
        renew(FollowController(arrivals: arrivals = _Arrivals()));
        await covered(tester, blocks);
        arrivals.whole = [if (before.$1 == 'short') 'short', 'answer', 'other'];
        await covered(tester, [...blocks, before, ('answer', 1000), ('other', 2000)]);
        expect(top(tester, 'answer'), 100, reason: before.$1);
        expect(controller.following.value, isFalse);
      }
    });

    testWidgets('that turns out to flow is followed as what flows', (tester) async {
      final blocks = long(80);
      await covered(tester, blocks);
      arrivals.whole = ['answer'];
      await covered(tester, [...blocks, ('answer', 300)]);
      arrivals.whole = [];
      for (var height = 300.0; height < 1200; height += 23) {
        await covered(tester, [...blocks, ('answer', height)]);
        expect(bottom(tester, 'answer'), 600 - 72);
      }
      expect(controller.following.value, isTrue);
    });

    testWidgets('under a finger waits, and is read from its first line when it is lifted', (tester) async {
      final blocks = long(80);
      await covered(tester, blocks);
      final finger = await tester.startGesture(const Offset(200, 200)), at = top(tester, 'm78');
      arrivals.whole = ['answer'];
      await covered(tester, [...blocks, ('answer', 1000)]);
      expect(top(tester, 'm78'), at, reason: 'nothing moves under a finger');
      await finger.up();
      await tester.pumpAndSettle();
      expect(top(tester, 'answer'), 100);
      expect(controller.following.value, isFalse);
    });
  });

  testWidgets('one notch of the wheel lets go, also just after it stops fitting', (tester) async {
    await show(tester, const [('m0', 300), ('m1', 290)]);
    expect(left(), 0);
    await show(tester, const [('m0', 300), ('m1', 310)]);
    expect(left(), 0);
    await wheel(tester, -100);
    expect(controller.following.value, isFalse);
    expect(top(tester, 'm0'), 0);
    await show(tester, const [('m0', 300), ('m1', 500)]);
    expect(top(tester, 'm0'), 0);
  });

  testWidgets('to its first line in one go lets go, and so does what a screen reader scrolls', (tester) async {
    final semantics = tester.ensureSemantics(), blocks = long(20);
    await show(tester, blocks);
    controller.jumpTo(controller.position.minScrollExtent);
    await tester.pump();
    expect(controller.following.value, isFalse);
    controller.toEnd();
    await tester.pumpAndSettle();
    expect(left(), 0);
    final scrollable = tester.getSemantics(find.byType(ConversationView));
    SemanticsNode? scrolls(SemanticsNode node) {
      if (node.getSemanticsData().hasAction(SemanticsAction.scrollDown)) return node;
      SemanticsNode? found;
      node.visitChildren((child) => (found ??= scrolls(child)) == null);
      return found;
    }

    tester.binding.performSemanticsAction(SemanticsActionEvent(type: SemanticsAction.scrollDown, viewId: tester.view.viewId, nodeId: scrolls(scrollable)!.id));
    await tester.pumpAndSettle();
    expect(controller.following.value, isFalse);
    expect(left(), greaterThan(0));
    semantics.dispose();
  });

  testWidgets('selecting something in it lets go, until nothing is selected and the end is still there', (tester) async {
    addTearDown(() => textSelectionActive.value = false);
    await show(tester, long(80));
    textSelectionActive.value = true;
    expect(controller.following.value, isFalse);
    textSelectionActive.value = false;
    expect(controller.following.value, isTrue);
    textSelectionActive.value = true;
    await show(tester, [...long(80), ('more', 300)]);
    textSelectionActive.value = false;
    expect(controller.following.value, isFalse, reason: 'something came meanwhile, and it was not gone after');
  });

  group('what is opened in it', () {
    /// Details of [tall], in the item [at] of [count] that are 50 high each, with [foot] under them in it.
    Future<void> opens(WidgetTester tester, {required int at, required int count, required double tall, double foot = 0}) async {
      tester.view
        ..physicalSize = const Size(400, 600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: ConversationView(
              controller: controller,
              padding: const EdgeInsets.only(top: 116, bottom: 88),
              covered: const EdgeInsets.only(top: 100, bottom: 72),
              items: [
                for (var i = 0; i < count; i++)
                  ConversationItem('m$i', (_) => i == at ? Column(mainAxisSize: MainAxisSize.min, children: [_Details(tall: tall), SizedBox(height: foot)]) : SizedBox(height: 50, child: Text('m$i'))),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
    }

    double end(WidgetTester tester) => tester.getBottomLeft(find.byType(_Details)).dy;

    testWidgets('at its end is brought into view, and the end is followed as before', (tester) async {
      await opens(tester, at: 39, count: 40, tall: 200);
      expect(end(tester), 600 - 88);
      expect((controller.following.value, controller.goesOn.value), (true, false));
    });

    testWidgets('close to its end takes nothing of the end out of view', (tester) async {
      // What goes on under it in the same card.
      await opens(tester, at: 39, count: 40, tall: 30, foot: 120);
      expect(end(tester), 600 - 88 - 120);
      expect((controller.following.value, controller.goesOn.value), (true, false));
      // And something small after it.
      await tester.pumpWidget(const SizedBox());
      renew(FollowController());
      await opens(tester, at: 38, count: 40, tall: 30);
      expect(end(tester), 600 - 88 - 50);
      expect((controller.following.value, controller.goesOn.value), (true, false));
    });

    testWidgets('in the middle moves nothing if it fits, and there is more under it', (tester) async {
      await opens(tester, at: 34, count: 40, tall: 100);
      expect(tester.getTopLeft(find.text('Details')).dy, 600 - 88 - 6 * 50, reason: 'it is where it was pressed');
      expect((controller.following.value, controller.goesOn.value), (false, true));
      // And only as much as it takes if it does not.
      await tester.pumpWidget(const SizedBox());
      renew(FollowController());
      await opens(tester, at: 34, count: 40, tall: 300);
      expect(end(tester), 600 - 72 - 12);
      expect((controller.following.value, controller.goesOn.value), (false, true));
    });

    testWidgets('and is taller than what is seen is read from its beginning', (tester) async {
      await opens(tester, at: 39, count: 40, tall: 900);
      expect(tester.getTopLeft(find.text('Details')).dy, 100);
      expect((controller.following.value, controller.goesOn.value), (false, true));
    });

    testWidgets('with all of it still in view lets go of nothing', (tester) async {
      await opens(tester, at: 1, count: 3, tall: 100);
      expect(tester.getTopLeft(find.text('Details')).dy, 116 + 50);
      expect((controller.following.value, controller.goesOn.value), (true, false));
    });
  });
}
