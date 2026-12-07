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
    for (final label in ['Pre-prompt', 'Agent runtime', 'Allow sub-agents', 'Integration branch', 'Agent environment', 'Daily cap', 'Review limit', 'Pipeline telemetry', 'Baseline on touch']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('\$20'), findsOneWidget); // daily cap
    expect(find.text('No secrets in diff'), findsOneWidget); // a guardrail, by name
  });
}
