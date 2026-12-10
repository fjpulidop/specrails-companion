import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/jobs/run_diagnosis_sheet.dart';
import 'package:specrails_companion/features/today/today_screen.dart';

const _caps = MobileCapabilities(mcp: {
  'specrails_overview': {'live'},
  'specrails_insights': {'spend', 'usage', 'quota', 'budget_get', 'budget_set'},
  'specrails_runs': {'diagnose'},
});

class _FakeMcp extends McpClient {
  _FakeMcp() : super(RpcChannel((_) {}), language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    final data = switch ('$tool.${args['action']}') {
      'specrails_overview.live' => {
        'counts': {'needs': 1, 'working': 2, 'done': 3},
        'needs': [{'ref': 'delivery:shop/d1', 'title': 'Checkout totals', 'status': 'ready_for_review'}],
        'working': [],
        'done': [],
        'costTodayUsd': 4.5,
      },
      'specrails_insights.spend' => {'usd': 4.5, 'byProvider': [{'provider': 'claude', 'runs': 3, 'usd': 4.5}], 'top': []},
      'specrails_insights.usage' => {
        'providers': [
          {'provider': 'claude', 'plan': 'Max', 'windows': [{'id': '5h', 'label': '5-hour window', 'usedPct': 82, 'resetsAt': '2026-12-06T18:00:00Z'}]},
        ],
      },
      'specrails_insights.quota' => {'providers': []},
      'specrails_insights.budget_get' => {'limits': {'day': 20, 'week': null, 'month': null, 'run': null}},
      'specrails_runs.diagnose' => {
        'diagnosis': {'kind': 'tests_failed', 'detail': 'Unit tests failed', 'failingTests': ['totals.test.ts']},
        'analysis': null,
      },
      _ => <String, dynamic>{},
    };
    final summary = args['action'] == 'budget_set' ? 'Daily cap set to 30.' : (args['action'] == 'diagnose' ? 'The run failed in Verify.' : 'ok');
    return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': summary, 'data': data});
  }
}

Widget _app(_FakeMcp mcp, Widget child) => ProviderScope(
  overrides: [
    mcpClientProvider.overrideWithValue(mcp),
    mobileCapabilitiesProvider.overrideWith((ref) async => _caps),
  ],
  child: MaterialApp(theme: buildAppTheme(), home: Scaffold(body: child)),
);

void main() {
  testWidgets('the Today card counts what needs you, what runs and what landed', (tester) async {
    await tester.pumpWidget(_app(_FakeMcp(), const TodayCard()));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('\$4.50'), findsOneWidget);
  });

  testWidgets('Today shows the board, spend, usage windows and lets the person set a daily cap', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 1600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final mcp = _FakeMcp();
    await tester.pumpWidget(ProviderScope(
      overrides: [mcpClientProvider.overrideWithValue(mcp), mobileCapabilitiesProvider.overrideWith((ref) async => _caps)],
      child: MaterialApp(theme: buildAppTheme(), home: const TodayScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Checkout totals'), findsOneWidget);
    expect(find.text('5-hour window'), findsOneWidget);
    expect(find.text('82%'), findsOneWidget);
    expect(find.text('\$20.00'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('budget-day')), 200);
    await tester.tap(find.byKey(const ValueKey('budget-day')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('budget-field')), '30');
    await tester.tap(find.byKey(const ValueKey('budget-save')));
    await tester.pumpAndSettle();
    final set = mcp.calls.firstWhere((c) => c['action'] == 'budget_set');
    expect(set['options'], {'limits': {'day': 30.0}});
  });

  testWidgets('a failed run explains why it stopped', (tester) async {
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(
      mcp,
      Consumer(builder: (context, ref, _) => TextButton(onPressed: () => showRunDiagnosis(context, ref, projectId: 'p1', jobId: 'j9'), child: const Text('why'))),
    ));
    await tester.pump();
    await tester.tap(find.text('why'));
    await tester.pumpAndSettle();
    expect(mcp.calls.last, allOf(containsPair('ref', 'j9'), containsPair('project', 'p1')));
    expect(find.text('The run failed in Verify.'), findsOneWidget);
    expect(find.text('Unit tests failed'), findsOneWidget);
    expect(find.textContaining('totals.test.ts'), findsOneWidget);
  });
}
