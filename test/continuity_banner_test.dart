import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/demo_mcp_client.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/features/today/continuity_banner.dart';

/// Desktop just restarted: two missions interrupted, one run paused.
class _Restarted extends DemoMcpClient {
  _Restarted() : super(language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  var settled = false;
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    if (tool == 'specrails_system' && args['action'] == 'continuity') {
      calls.add(args);
      if (args['op'] == 'settle') {
        settled = true;
        return McpEnvelope.fromJson({'ok': true, 'summary': 'Dismissed.'});
      }
      return McpEnvelope.fromJson({'ok': true, 'data': settled ? {'offers': [], 'pausedRuns': []} : {
        'offers': [
          {'mission': 'mission:m1', 'title': 'Checkout polish', 'trigger': 'update'},
          {'mission': 'mission:m2', 'title': 'Search fix', 'trigger': 'update'},
        ],
        'pausedRuns': ['run:shop/r9'],
      }});
    }
    return super.call(tool, args, timeout: timeout);
  }
}

void main() {
  testWidgets('after a Desktop restart the home screen says what was interrupted; Dismiss settles exactly those', (tester) async {
    final client = _Restarted();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        mcpClientProvider.overrideWithValue(client),
        mobileCapabilitiesProvider.overrideWith((ref) async => const MobileCapabilities(version: 2, mcp: {'specrails_system': {'continuity'}, 'specrails_runs': {'resume'}})),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: ContinuityBanner())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Desktop restarted: 2 missions were interrupted'), findsOneWidget);
    expect(find.text('Checkout polish · Search fix'), findsOneWidget);
    expect(find.byKey(const ValueKey('continuity-resume')), findsOneWidget);
    expect(find.byKey(const ValueKey('continuity-run-run:shop/r9')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('continuity-settle')));
    await tester.pumpAndSettle();
    final settle = client.calls.singleWhere((c) => c['op'] == 'settle');
    expect(settle['options'], {'ids': ['m1', 'm2'], 'runs': true});
    expect(find.byKey(const ValueKey('continuity-banner')), findsNothing);
  });
}
