import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/missions/conversation_frame.dart';
import 'package:specrails_companion/features/missions/follow_scroll.dart';

void main() {
  late FollowController controller;
  setUp(() => controller = FollowController());
  tearDown(() => controller.dispose());

  Future<void> show(WidgetTester tester, {required double head, required double foot, double height = 600}) async {
    tester.view
      ..physicalSize = Size(400, height)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ConversationFrame(
            head: SizedBox(key: const ValueKey('head'), height: head),
            foot: SizedBox(key: const ValueKey('foot'), height: foot),
            conversation: (_, covered) => ConversationView(
              controller: controller,
              padding: covered,
              items: [for (var i = 0; i < 40; i++) ConversationItem('m$i', (_) => SizedBox(height: 50, child: Text('m$i')))],
            ),
          ),
        ),
      ),
    );
  }

  double at(WidgetTester tester, String text) => tester.getTopLeft(find.text(text)).dy;

  testWidgets('the end is over the foot in the same frame in which it grows, goes or the keyboard comes', (tester) async {
    for (final (:head, :foot, :height) in [
      (head: 60.0, foot: 100.0, height: 600.0),
      (head: 60.0, foot: 180.0, height: 600.0),
      (head: 100.0, foot: 180.0, height: 600.0),
      (head: 100.0, foot: 120.0, height: 300.0),
      (head: 60.0, foot: 100.0, height: 600.0),
    ]) {
      await show(tester, head: head, foot: foot, height: height);
      expect(tester.getSize(find.byKey(const ValueKey('foot'))), Size(400, foot));
      expect(tester.getBottomLeft(find.byKey(const ValueKey('foot'))).dy, height);
      expect(at(tester, 'm39') + 50, height - foot);
    }
  });

  testWidgets('what one reads does not move when the title gets longer or something comes over the foot', (tester) async {
    await show(tester, head: 60, foot: 100);
    await tester.drag(find.byType(ConversationView), const Offset(0, 700));
    await tester.pumpAndSettle();
    final before = at(tester, 'm25');
    expect(before, inInclusiveRange(60, 500));
    for (final (:head, :foot) in [(head: 100.0, foot: 100.0), (head: 100.0, foot: 180.0), (head: 60.0, foot: 100.0)]) {
      await show(tester, head: head, foot: foot);
      expect(at(tester, 'm25'), before, reason: '$head $foot');
    }
  });
}
