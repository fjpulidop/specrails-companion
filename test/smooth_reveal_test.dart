import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';
import 'package:specrails_companion/widgets/common.dart';

import 'support/said_twice.dart';

void main() {
  testWidgets('live words arrive as a steady flow, not as the chunk that came', (tester) async {
    String text = 'Hello';
    late StateSetter set;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, setter) {
        set = setter;
        return SmoothText(text: text, builder: (shown) => Text(shown, key: const ValueKey('shown')));
      }),
    ));
    String shown() => tester.widget<Text>(find.byKey(const ValueKey('shown'))).data!;
    expect(shown(), 'Hello'); // what was there when it mounted shows at once
    set(() => text = 'Hello${' word' * 60}');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(shown().length, greaterThan(5));
    expect(shown().length, lessThan(text.length));
    expect(shown().endsWith('word'), isTrue); // whole words only
    await tester.pumpAndSettle();
    expect(shown(), text);
  });

  testWidgets('the link reads as a light: dot when live or down, spinner while connecting', (tester) async {
    var retried = 0;
    Future<void> show(LinkState state) => tester.pumpWidget(MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: Scaffold(body: Center(child: LinkIndicator(state: state, onRetry: () => retried++))),
        ));
    await show(LinkState.online);
    expect(find.byKey(const ValueKey('link-dot-online')), findsOneWidget);
    expect(find.bySemanticsLabel('Live'), findsOneWidget);
    await show(LinkState.reconnecting);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    await show(LinkState.offline);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('link-dot-offline')));
    expect(retried, 1);
  });

  testWidgets('the header pill wears the link as a halo; connecting animates', (tester) async {
    Future<void> show(LinkState? state) => tester.pumpWidget(MaterialApp(
          home: Scaffold(body: Center(child: LinkHalo(state: state, child: const SizedBox(width: 90, height: 44)))),
        ));
    await show(LinkState.online);
    expect(find.bySemanticsLabel('Live'), findsOneWidget);
    expect(saidTwice, findsNothing);
    await tester.pumpAndSettle(); // the arrival pulse ends; steady after
    await show(LinkState.reconnecting);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.hasRunningAnimations, isTrue); // the running light
    await show(LinkState.offline);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Offline'), findsOneWidget);
    await show(null);
    expect(find.bySemanticsLabel('Offline'), findsNothing);
  });

  testWidgets('a live halo breathes while the agent works, and rests when it stops', (tester) async {
    Future<void> show(bool working) => tester.pumpWidget(MaterialApp(
          home: Scaffold(body: Center(child: LinkHalo(state: LinkState.online, working: working, child: const SizedBox(width: 90, height: 44)))),
        ));
    await show(false);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    await show(true);
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.hasRunningAnimations, isTrue);
    expect(find.bySemanticsLabel('Live · the agent is working'), findsOneWidget);
    await show(false);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });
}
