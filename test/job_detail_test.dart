import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/jobs/job_detail_screen.dart';

class _DemoOn extends DemoModeNotifier {
  @override
  bool build() => true;
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('a stopped run ($platform) leads with where and why, then its steps; Show in log opens the step', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
        child: MaterialApp(theme: buildAppTheme(platform: platform), home: const JobDetailScreen(projectId: 'p1', jobId: 'demo-job-f')),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Title without the engine prefix; no empty metric tiles.
      expect(find.text('Intent → Spec #9'), findsOneWidget);
      expect(find.text('—'), findsNothing);
      expect(find.text('Turns'), findsNothing, reason: 'a Core run reports no turns');
      expect(find.text('codex/gpt-6.2-sol'), findsOneWidget);
      // The outcome first: where it stopped and the way out.
      expect(find.byKey(const ValueKey('job-outcome')), findsOneWidget);
      expect(find.text('Stopped at check'), findsOneWidget);
      expect(find.textContaining('Add a test script'), findsOneWidget);
      // Summary: one row per step.
      expect(find.text('derive'), findsOneWidget);
      await tester.tap(find.text('Show in log'));
      await tester.pumpAndSettle();
      // The Log view with the blocked step open and its reason in words.
      expect(find.text('Blocked at check'), findsOneWidget);
      expect(find.text('Expand all'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
