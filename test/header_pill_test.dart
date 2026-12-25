import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/features/missions/header_pill.dart';
import 'package:specrails_companion/widgets/adaptive.dart';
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

  testWidgets('a title and the line under it fit in the bar whatever the size of the text', (tester) async {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(platform: platform),
        home: const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: Scaffold(appBar: AppNavBar(title: Text('Cancellations'), subtitle: 'Working…')),
        ),
      ));
      expect(MediaQuery.textScalerOf(tester.element(find.text('Working…'))).scale(100), closeTo(134, .1));
    }
  });

  testWidgets('a pill shown again is already there: full width and buttons lit on the first frame', (tester) async {
    Future<void> pill({required bool born}) => tester.pumpWidget(ProviderScope(
      key: ValueKey(born),
      child: MaterialApp(
        theme: buildAppTheme(platform: TargetPlatform.iOS),
        home: Scaffold(body: Center(child: MissionHeaderPill(usage: null, context: null, more: () {}, born: born))),
      ),
    ));
    double lit() => tester.widget<Opacity>(find.ancestor(of: find.byKey(const ValueKey('mission-actions')), matching: find.byType(Opacity)).first).opacity;
    await pill(born: false);
    expect(lit(), 0, reason: 'a first appearance grows from the dot');
    await pill(born: true);
    expect(lit(), 1);
  });
}
