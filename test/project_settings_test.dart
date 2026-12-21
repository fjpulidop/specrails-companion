import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/demo_mcp_client.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/features/project/project_settings_screen.dart';

void main() {
  testWidgets('the project settings screen shows the project\'s own settings from Desktop', (tester) async {
    tester.view.physicalSize = const Size(400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        mcpClientProvider.overrideWithValue(DemoMcpClient(language: () => 'en')),
        missionRepositoryProvider.overrideWithValue(DemoMissionRepository()),
      ],
      child: const MaterialApp(home: ProjectSettingsScreen(projectId: 'demo', projectName: 'acme-storefront')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Project settings'), findsOneWidget);
    // The project's settings, not the app's (no language, theme or pairing here).
    expect(find.text('Language'), findsNothing);
    for (final label in ['Instructions', 'Verification commands', 'Allow sub-agents', 'Integration branch', 'Agent environment', 'Spend limits', 'Per day', 'Per week', 'Per month', 'Agent audit retention (days)']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    // The per-run cap and the cost alert are gone.
    for (final label in ['Per run', 'Alert above']) {
      expect(find.text(label), findsNothing, reason: label);
    }
    expect(find.text('\$20'), findsOneWidget); // the daily limit
    // Sections and fields a phone no longer reaches: they stay on Desktop.
    for (final label in ['Pre-prompt', 'Agent runtime', 'Review limit', 'Pipeline telemetry', 'Baseline on touch', 'Budget']) {
      expect(find.text(label), findsNothing, reason: label);
    }
  });
}
