import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/demo_mcp_client.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/jobs/rails_zone.dart';

/// Desktop holding launch_all for the person's yes (it spends), then launching.
class _Rails extends DemoMcpClient {
  _Rails() : super(language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    if (tool == 'specrails_runs' && args['action'] == 'launch_all') {
      calls.add(args);
      if (args['confirm'] == null) {
        return McpEnvelope.fromJson({
          'ok': false,
          'summary': 'Launches 2 rails.',
          'error': {
            'code': 'confirmation_required',
            'confirmToken': 't1',
            'preview': {'effect': 'Launches 2 rails (about \$1.20).'},
            'resend': {'tool': 'specrails_runs', 'args': {'action': 'launch_all', 'project': 'shop'}},
          },
        }, tool: tool);
      }
      return McpEnvelope.fromJson({'ok': true, 'summary': 'Launched 2 rails.'});
    }
    return super.call(tool, args, timeout: timeout);
  }
}

void main() {
  testWidgets('two ready rails launch at once, after Desktop says what it costs', (tester) async {
    final client = _Rails();
    final rails = [
      {'railIndex': 0, 'status': 'idle', 'ticketIds': [1]},
      {'railIndex': 1, 'status': 'idle', 'ticketIds': [2, 3]},
      {'railIndex': 2, 'status': 'running', 'jobId': 'j1', 'ticketIds': [4]},
      {'railIndex': 3, 'status': 'idle', 'ticketIds': <int>[]},
    ];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        mcpClientProvider.overrideWithValue(client),
        railsProvider('shop').overrideWith((ref) async => rails),
        mobileCapabilitiesProvider.overrideWith((ref) async => const MobileCapabilities(version: 2, mcp: {'specrails_runs': {'launch_all'}})),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: SingleChildScrollView(child: RailsZone(projectId: 'shop')))),
    ));
    await tester.pumpAndSettle();
    // Only the idle rails with specs count.
    expect(find.text('Launch all 2 rails'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rails-launch-all')));
    await tester.pumpAndSettle();
    expect(find.textContaining('about \$1.20'), findsOneWidget, reason: 'the cost before anything runs');
    expect(client.calls.single, isNot(contains('confirm')));
  });
}
