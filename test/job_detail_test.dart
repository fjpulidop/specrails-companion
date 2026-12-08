import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/demo_mcp_client.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/jobs/job_detail_screen.dart';

class _DemoOn extends DemoModeNotifier {
  @override
  bool build() => true;
}

/// Desktop answering a run's moves: a continue goes on as a new attempt.
class _Runs extends DemoMcpClient {
  _Runs() : super(language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    if (tool == 'specrails_runs' && args['action'] == 'steer') {
      calls.add(args);
      return McpEnvelope.fromJson({'ok': true, 'summary': 'Steer accepted.', 'data': {'ref': 'run:p1/demo-job-2'}});
    }
    if (tool == 'specrails_runs' && args['action'] == 'remedy') {
      calls.add(args);
      return McpEnvelope.fromJson({'ok': true, 'summary': 'Continue accepted.', 'data': {'ref': 'run:p1/demo-job-f', 'run': 'run:p1/demo-job-2', 'mode': 'fork'}});
    }
    return super.call(tool, args, timeout: timeout);
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('a live run takes a word for its agent (steer) without stopping', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1200);
    addTearDown(tester.view.reset);
    final client = _Runs();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        demoModeProvider.overrideWith(_DemoOn.new),
        mcpClientProvider.overrideWithValue(client),
        mobileCapabilitiesProvider.overrideWith((ref) async => const MobileCapabilities(version: 2, mcp: {'specrails_runs': {'get', 'steer'}})),
      ],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const JobDetailScreen(projectId: 'p1', jobId: 'demo-job-2')),
    ));
    await _settle(tester);
    await tester.tap(find.text('Tell the agent'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('run-instruction')), 'Use the staging API keys');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('run-instruction-send')));
    await _settle(tester);
    expect(client.calls.single, allOf(containsPair('action', 'steer'), containsPair('ref', 'demo-job-2'), containsPair('message', 'Use the staging API keys')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed run offers its way out: the recommended move first, an instruction, and a new attempt opens', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1600);
    addTearDown(tester.view.reset);
    final client = _Runs();
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new), mcpClientProvider.overrideWithValue(client)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const JobDetailScreen(projectId: 'p1', jobId: 'demo-job-f')),
    ));
    await _settle(tester);
    // Desktop's offers, its recommendation filled and first, with what it does.
    expect(find.byKey(const ValueKey('run-moves')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('run-move-remedy.continue')), matching: find.text('Continue')), findsOneWidget);
    expect(tester.widget(find.byKey(const ValueKey('run-move-remedy.continue'))), isA<FilledButton>());
    expect(find.text('Resumes from the failed step with the same spec.'), findsOneWidget);
    expect(find.byKey(const ValueKey('run-move-remedy.continue-to-review')), findsOneWidget);
    expect(find.byKey(const ValueKey('run-move-remedy.retry')), findsOneWidget);
    // Continue with an instruction: the words go with the call.
    await tester.tap(find.text('Continue with an instruction'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('run-instruction')), 'Skip the flaky e2e suite');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('run-instruction-send')));
    await _settle(tester);
    expect(client.calls.single, containsPair('choice', 'continue'));
    expect(client.calls.single['options'], {'instruction': 'Skip the flaky e2e suite'});
    // The run went on as a new attempt: the screen follows it there.
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('run-moves')), findsNothing, reason: 'the new attempt is running, with nothing to recover');
    expect(tester.takeException(), isNull);
  });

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
      // (Below the run's moves: scroll to them.)
      await tester.scrollUntilVisible(find.text('derive'), 200, scrollable: find.descendant(of: find.byKey(const ValueKey('job-log')), matching: find.byType(Scrollable)).first);
      expect(find.text('derive'), findsOneWidget);
      await tester.ensureVisible(find.text('Show in log'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show in log'));
      await tester.pumpAndSettle();
      // The Log view with the blocked step open and its reason in words.
      expect(find.text('Blocked at check'), findsOneWidget);
      expect(find.text('Expand all'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
