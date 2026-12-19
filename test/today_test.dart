import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/today/spend_limits_screen.dart';
import 'package:specrails_companion/features/today/today_screen.dart';

const _caps = MobileCapabilities(mcp: {
  'specrails_overview': {'app', 'project'},
  'specrails_insights': {'spend', 'usage', 'quota', 'limits', 'limits_set'},
});

class _FakeMcp extends McpClient {
  _FakeMcp() : super(RpcChannel((_) {}), language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    final data = switch ('$tool.${args['action']}') {
      'specrails_overview.app' => {
        'counts': {'needsYou': 1, 'building': 2, 'delivered': 3},
        'needsYou': [{'ref': 'inbox:p1:stopped:12', 'kind': 'stopped', 'project': 'shop', 'title': 'Checkout totals', 'why': 'Stopped by its limit.'}],
        'building': [{'ref': 'spec:shop/15', 'title': 'Cart badge', 'standing': 'paused-limit', 'proven': '2/4'}],
        'delivered': [],
        'spend': {'todayUsd': 4.5},
      },
      'specrails_insights.spend' => {'usd': 4.5, 'byProvider': [{'provider': 'claude', 'runs': 3, 'usd': 4.5}], 'top': []},
      'specrails_insights.usage' => {
        'providers': [
          {'provider': 'claude', 'plan': 'Max', 'windows': [{'id': '5h', 'label': '5-hour window', 'usedPct': 82, 'resetsAt': '2026-12-06T18:00:00Z'}]},
        ],
      },
      'specrails_insights.quota' => {'providers': []},
      'specrails_insights.limits' => {
        'scope': args['scope'],
        'limits': {'day': 20, 'week': null, 'month': null},
        'caps': [{'period': 'day', 'budgetUsd': 20, 'spentUsd': 21, 'exhausted': true}],
        'held': [{'title': 'Cart badge', 'detail': 'Waits until the daily limit resets.'}],
      },
      _ => <String, dynamic>{},
    };
    final summary = args['action'] == 'limits_set' ? 'Limit saved.' : 'ok';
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
  testWidgets('the Today card counts what needs you, what is being built and what was delivered, from overview(app)', (tester) async {
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(mcp, const TodayCard()));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('\$4.50'), findsOneWidget);
    expect(mcp.calls.map((c) => '${c['tool']}.${c['action']}'), containsAll(['specrails_overview.app', 'specrails_insights.spend']));
    expect(mcp.calls.where((c) => c['action'] == 'live' || c['action'] == 'budget_get'), isEmpty, reason: 'gone from Desktop');
  });

  testWidgets('Today shows what waits, the Specs built alone, usage windows and the spend limits, and sets one', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 2000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final mcp = _FakeMcp();
    await tester.pumpWidget(ProviderScope(
      overrides: [mcpClientProvider.overrideWithValue(mcp), mobileCapabilitiesProvider.overrideWith((ref) async => _caps)],
      child: MaterialApp(theme: buildAppTheme(), home: const TodayScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Checkout totals'), findsOneWidget);
    expect(find.textContaining('Stopped by its limit.'), findsOneWidget);
    expect(find.textContaining('Paused: spend limit reached'), findsOneWidget, reason: 'a rail waits while a limit is used up');
    expect(find.text('5-hour window'), findsOneWidget);
    expect(find.text('82%'), findsOneWidget);
    expect(find.text('\$20.00'), findsOneWidget);
    expect(find.text('Reached'), findsOneWidget);
    expect(find.text('Cart badge'), findsWidgets);
    expect(mcp.calls.firstWhere((c) => c['action'] == 'limits'), containsPair('scope', 'app'));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('limit-day')), 200);
    await tester.tap(find.byKey(const ValueKey('limit-day')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('limit-amount')), '30');
    await tester.tap(find.byKey(const ValueKey('limit-amount-save')));
    await tester.pumpAndSettle();
    final set = mcp.calls.firstWhere((c) => c['action'] == 'limits_set');
    expect(set['scope'], 'app');
    expect(set['options'], {'limits': {'day': 30.0}});
  });

  testWidgets('a project\'s spend limits: an empty amount clears one', (tester) async {
    final mcp = _FakeMcp();
    await tester.pumpWidget(ProviderScope(
      overrides: [mcpClientProvider.overrideWithValue(mcp), mobileCapabilitiesProvider.overrideWith((ref) async => _caps)],
      child: MaterialApp(theme: buildAppTheme(), home: const SpendLimitsScreen(projectId: 'p1', projectName: 'Shop')),
    ));
    await tester.pumpAndSettle();
    expect(mcp.calls.first, allOf(containsPair('scope', 'project'), containsPair('project', 'p1')));
    // Day, week and month only: the per-run cap is gone.
    expect(find.byKey(const ValueKey('limit-month')), findsOneWidget);
    expect(find.byKey(const ValueKey('limit-run')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('limit-day')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('limit-amount')), '');
    await tester.tap(find.byKey(const ValueKey('limit-amount-save')));
    await tester.pumpAndSettle();
    final set = mcp.calls.firstWhere((c) => c['action'] == 'limits_set');
    expect((set['scope'], set['project']), ('project', 'p1'));
    expect(set['options'], {'limits': {'day': null}});
  });
}
