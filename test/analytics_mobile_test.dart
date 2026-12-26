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
          estimatedUsd: 2.5,
          totalRuns: 18,
          totalTokens: 1200000,
          deltaPct: -12,
          byCategory: [
            SurfaceSpend(surface: 'missions', count: 0, costUsd: 20),
            SurfaceSpend(surface: 'specs', count: 0, costUsd: 4.7),
          ],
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
        // Spend only: tokens and the estimated part, no run count, per-run average or failure rate.
        expect(find.text('Estimated'), findsOneWidget);
        expect(find.text('\$2.50'), findsOneWidget);
        for (final gone in ['Runs', 'Average per run', 'Failure rate']) {
          expect(find.text(gone), findsNothing, reason: gone);
        }
        await tester.scrollUntilVisible(
          find.byType(Slider),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final slider = tester.widget<Slider>(find.byType(Slider));
        slider.onChanged!(0);
        await tester.pump();
        expect(find.text('Mon, Sep 21'), findsOneWidget);
        expect(slider.semanticFormatterCallback!(0), 'Mon, Sep 21: \$5.00');
        expect(find.text('\$5.00'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Missions'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('By category'), findsOneWidget);
        expect(find.text('Specs'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
