import 'dart:ui' as ui;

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

  testWidgets('SplashMark moves a few times and rests, until it is touched or somebody comes back to it', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const Center(child: SplashMark())));
    Future<void> rests() async {
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(milliseconds: 3 * 3400));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
    }

    await rests();
    await tester.tap(find.byType(SplashMark));
    await rests();
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await rests();
    navigator.currentState!.push(PageRouteBuilder<void>(transitionDuration: Duration.zero, reverseTransitionDuration: Duration.zero, pageBuilder: (_, _, _) => const Placeholder()));
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pump();
    await rests();
  });

  testWidgets('SplashMark is static when animate is false', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(child: SplashMark(animate: false))));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.bySemanticsLabel('Specrails'), findsOneWidget);
  });

  testWidgets('SplashMark rests when the system asks to reduce motion', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: MediaQuery(data: MediaQueryData(disableAnimations: true), child: Center(child: SplashMark()))));
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.hasRunningAnimations, isFalse);
    final painter = tester
        .widget<CustomPaint>(find.descendant(of: find.byType(SplashMark), matching: find.byType(CustomPaint)))
        .painter! as MarkPainter;
    expect(painter.cutOffset, 0);
  });

  testWidgets('SplashMark is white on dark themes and near-black on light ones', (tester) async {
    Color markColor() => (tester
            .widget<CustomPaint>(find.descendant(of: find.byType(SplashMark), matching: find.byType(CustomPaint)))
            .painter! as MarkPainter)
        .color;

    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const Center(child: SplashMark(animate: false))));
    expect(markColor(), SplashPalette.mark);
    await tester.pumpWidget(Container()); // fresh tree, so the theme does not animate between the two
    await tester.pumpWidget(MaterialApp(theme: ThemeData.light(), home: const Center(child: SplashMark(animate: false))));
    expect(markColor(), SplashPalette.tile);
  });

  test('MarkPainter paints a flat white pill with a see-through chevron hole', () async {
    const w = 384.0, h = w / SplashMark.aspectRatio;
    final recorder = ui.PictureRecorder();
    const MarkPainter().paint(Canvas(recorder), const Size(w, h));
    final image = await recorder.endRecording().toImage(w.toInt(), h.toInt());
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    List<int> px(double x, double y) {
      final i = (y.round() * w.toInt() + x.round()) * 4;
      return [for (var k = 0; k < 4; k++) bytes.getUint8(i + k)];
    }

    // Box -> mark units: the pill starts at x=16 and is 352 px wide for 372 units.
    const s = 352 / 372;
    final top = (h - 84 * s) / 2;
    double mx(double u) => 16 + u * s;
    double my(double u) => top + u * s;

    expect(px(mx(80), my(42)), [255, 255, 255, 255]); // pill body: pure white, opaque
    expect(px(mx(300), my(42)), [255, 255, 255, 255]);
    expect(px(mx(234 - 4), my(42))[3], 0); // chevron tip: a real hole
    expect(px(mx(5), 2)[3], 0); // outside the pill: no glow
    expect(px(mx(186), my(84) + 6)[3], 0); // below the pill: no bloom
  });
}

