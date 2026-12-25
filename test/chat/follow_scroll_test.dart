import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/missions/follow_scroll.dart';
import 'package:specrails_companion/widgets/common.dart' show textSelectionActive;

void main() {
  late FollowController controller;
  setUp(() => controller = FollowController());
  tearDown(() => controller.dispose());

  void renew(FollowController other) {
    controller.dispose();
    controller = other;
  }

  /// 400 × 600, with blocks of a height each.
  Future<void> show(WidgetTester tester, List<(String, double)> blocks, {EdgeInsets padding = EdgeInsets.zero, void Function(String)? onBuild, double height = 600}) async {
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

  testWidgets('selecting something in it lets go', (tester) async {
    await show(tester, long(80));
    textSelectionActive.value = true;
    addTearDown(() => textSelectionActive.value = false);
    expect(controller.following.value, isFalse);
  });
}
