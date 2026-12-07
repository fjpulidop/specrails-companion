import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/features/missions/header_pill.dart';
import 'package:specrails_companion/widgets/common.dart';
import 'package:specrails_companion/widgets/menu_back_icon.dart';

void main() {
  testWidgets('a swipe Forward folds the pill\'s "…" into a forward chevron, and back on release', (tester) async {
    addTearDown(() => navigationMorph.value = 0);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: buildAppTheme(platform: TargetPlatform.iOS),
        home: Scaffold(body: Center(child: MissionHeaderPill(usage: null, context: null, more: () {}))),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(MoreForwardIcon), findsNothing);
    navigationMorph.value = -.6;
    await tester.pump();
    expect(tester.widget<MoreForwardIcon>(find.byType(MoreForwardIcon)).progress, closeTo(.6, .001));
    // Back is the menu button's side: the pill's dots stay dots.
    navigationMorph.value = .6;
    await tester.pump();
    expect(find.byType(MoreForwardIcon), findsNothing);
    navigationMorph.value = 0;
    await tester.pump();
    expect(find.byType(MoreForwardIcon), findsNothing);
  });
}
