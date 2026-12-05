import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/widgets/splash_mark.dart';

void main() {
  testWidgets('SplashMark keeps its box aspect and animates the cut', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(child: SplashMark(width: 192))));

    final size = tester.getSize(find.byType(SplashMark));
    expect(size.width, 192);
    expect(size.height, closeTo(192 / SplashMark.aspectRatio, 0.001));

    MarkPainter painter() => tester
        .widget<CustomPaint>(find.descendant(of: find.byType(SplashMark), matching: find.byType(CustomPaint)))
        .painter! as MarkPainter;

    expect(painter().cutOffset, 0); // rests at ~2/3 of the pill
    await tester.pump(const Duration(milliseconds: 900));
    expect(painter().cutOffset, greaterThan(0)); // shooting off to the right
    await tester.pump(const Duration(milliseconds: 300));
    expect(painter().cutOffset, lessThan(0)); // re-entering from the left
    await tester.pump(const Duration(milliseconds: 1000));
    expect(painter().cutOffset, 0); // settled again
    expect(tester.takeException(), isNull);
  });

  testWidgets('SplashMark is static when animate is false', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(child: SplashMark(animate: false))));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.bySemanticsLabel('Specrails'), findsOneWidget);
  });
}
