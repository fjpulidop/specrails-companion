import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/widgets/swipe_back_route.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('a pushed screen goes back with a swipe right from anywhere ($platform)', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: platform),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(AppPageRoute(builder: (_) => const Scaffold(body: Center(child: Text('Review'))))),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Review'), findsOneWidget);

      // A short drag from the middle settles back.
      await tester.dragFrom(const Offset(200, 400), const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(find.text('Review'), findsOneWidget);
      expect(find.text('Open'), findsNothing);

      // Past half the width, from the middle of the screen: back.
      await tester.timedDragFrom(const Offset(120, 400), const Offset(240, 0), const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(find.text('Review'), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });
  }
}
