import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/analytics/analytics_tab.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'analytics remains legible and touchable at 320px in $brightness',
      (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final data = SpendingSummary(
          totalCostUsd: 24.7,
          totalRuns: 18,
          totalTokens: 1200000,
          failureRate: 0.05,
          avgCostPerRun: 1.37,
          deltaPct: -12,
          bySurface: [],
          byModel: [],
          daily: [
            DailyPoint(date: '2026-09-21', costUsd: 5),
            DailyPoint(date: '2026-09-22', costUsd: 10),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              projectProvidersProvider('p').overrideWith(
                (ref) async => ['claude', 'codex', 'gemini', 'lmstudio'],
              ),
              spendingProvider((
                pid: 'p',
                provider: null,
                period: '30d',
              )).overrideWith((ref) async => data),
            ],
            child: MaterialApp(
              theme: buildAppTheme(brightness: brightness),
              home: const Scaffold(body: AnalyticsTab(projectId: 'p')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('\$24.70'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byType(Slider),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final slider = tester.widget<Slider>(find.byType(Slider));
        slider.onChanged!(0);
        await tester.pump();
        expect(find.text('2026-09-21'), findsOneWidget);
        expect(find.text('\$5.00'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
