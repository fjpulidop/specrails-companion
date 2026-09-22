import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/widgets/edge_navigation.dart';

void main() {
  testWidgets('edge gestures navigate, ordinary content swipes do not', (
    tester,
  ) async {
    var back = 0, forward = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EdgeNavigation(
            onBack: () => back++,
            onForward: () => forward++,
            child: const SizedBox.expand(child: Text('Content')),
          ),
        ),
      ),
    );
    await tester.dragFrom(const Offset(10, 200), const Offset(110, 0));
    expect(back, 1);
    await tester.dragFrom(const Offset(790, 200), const Offset(-110, 0));
    expect(forward, 1);
    await tester.dragFrom(const Offset(300, 200), const Offset(110, 0));
    expect(back, 1);
    expect(forward, 1);
    await tester.dragFrom(const Offset(10, 200), const Offset(0, 150));
    expect(back, 1);
  });
}
