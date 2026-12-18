import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/header_pill.dart';
import 'package:specrails_companion/features/missions/usage_pill.dart';

/// The `usage` a Desktop with consumption by agent sends with the mission
/// (MCP v2 `specrails_missions(get, view mobile, cards all)`).
const _summaryJson = {
  'headline': 'tokens',
  'processedTokens': 36123,
  'costUsd': 0.0799,
  'plan': 'Max',
  'shares': {'main': .329, 'subagent': .647, 'unitemized': .024},
  'context': {'usedTokens': 160000, 'windowTokens': 200000, 'percent': 80, 'level': 'warning'},
  'counts': {'subagents': 1, 'running': 1, 'listed': 1},
};

/// `specrails_missions(usage)` for the same mission (the recorded Claude session's figures).
const _detailJson = {
  'headline': 'tokens',
  'totals': {'processedTokens': 36123, 'allTokens': 243048, 'tokens': {'input': 82, 'cacheRead': 206925, 'cacheWrite': 34540, 'output': 1501}, 'costUsd': 0.0799},
  'mainContext': {'usedTokens': 160000, 'windowTokens': 200000, 'percent': 80, 'level': 'warning'},
  'billing': [{'provider': 'claude', 'billing': 'plan', 'plan': 'Max'}],
  'agents': [
    {'id': 'main', 'role': 'main', 'state': 'background', 'model': 'claude-haiku-4-5', 'processedTokens': 11892, 'tokens': {'input': 38, 'cacheRead': 118555, 'cacheWrite': 11204, 'output': 650}, 'itemized': 'full', 'usd': 0.03, 'estimated': true},
    {'id': 'bg', 'role': 'subagent', 'state': 'running', 'description': 'Run the build', 'model': 'claude-haiku-4-5', 'processedTokens': 23380, 'tokens': {'input': 44, 'cacheRead': 88370, 'cacheWrite': 23336}, 'itemized': 'prompt-only', 'usd': 0.0498, 'estimated': true, 'context': {'usedTokens': 184000, 'windowTokens': 200000, 'percent': 92, 'level': 'danger'}},
    {'id': 'cx', 'role': 'delegated', 'state': 'done', 'description': 'Sound design', 'provider': 'codex', 'model': 'gpt-6.1-sol', 'processedTokens': 3800, 'tokens': {'input': 3000, 'cacheRead': 6000, 'output': 800}, 'itemized': 'full', 'usd': 0.42},
    {'id': 'unitemized', 'role': 'unitemized', 'state': 'done', 'processedTokens': 851, 'tokens': {'input': 0, 'cacheRead': 0, 'cacheWrite': 0, 'output': 851}, 'itemized': 'full'},
  ],
  'counts': {'subagents': 2, 'running': 1, 'listed': 2},
  'coverage': {'tokens': 'partial', 'notes': ['legacy-turns']},
};

Widget _app(Widget child) => ProviderScope(
  child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: Scaffold(body: Center(child: child))),
);

void main() {
  test('the mission carries the header\'s usage summary, and an older Desktop none', () {
    final snapshot = MissionSnapshot.fromJson({'conversation': {'id': 'm'}, 'usage': _summaryJson});
    final usage = snapshot.usage!;
    expect((usage.headline, usage.processedTokens, usage.onPlan, usage.plan, usage.subagents, usage.running), ('tokens', 36123, true, 'Max', 1, 1));
    expect(usage.shares, {'main': .329, 'subagent': .647, 'unitemized': .024});
    expect((usage.context!.percent, usage.context!.level, usage.context!.high), (80.0, 'warning', true));
    expect(usage.shown, isTrue);
    expect(MissionSnapshot.fromJson({'conversation': {'id': 'm'}}).usage, isNull);
    expect(MissionUsageSummary.fromJson({'processedTokens': 0, 'counts': {}})!.shown, isFalse);
  });

  test('a difference keeps the newest usage (it is sent whole on every read)', () {
    final first = MissionSnapshot.fromJson({'conversation': {'id': 'm'}, 'snapshotId': 's1', 'messages': [], 'usage': _summaryJson});
    final next = first.updatedBy({'base': 's1', 'snapshotId': 's2', 'drop': 0, 'messages': [], 'usage': {..._summaryJson, 'processedTokens': 40000}});
    expect(next!.usage!.processedTokens, 40000);
  });

  test('the sheet\'s detail reads every agent and what was not covered', () {
    final detail = MissionUsageDetail.fromJson(Map<String, dynamic>.from(_detailJson));
    expect(detail.agents.map((a) => a.role), ['main', 'subagent', 'delegated', 'unitemized']);
    expect((detail.cacheRead, detail.allTokens), (206925, 243048));
    expect(detail.notes, ['legacy-turns']);
    expect(detail.summary.onPlan, isTrue);
    expect(detail.summary.shares['subagent'], closeTo(23380 / 36123, 1e-9));
    final bg = detail.agents[1];
    expect((bg.live, bg.itemized, bg.output, bg.context!.percent), (true, 'prompt-only', null, 92.0));
    expect(detail.agents.first.live, isTrue, reason: 'a main agent with sub-agents at work is live');
  });

  testWidgets('the header shows the figure and who did the work instead of the ring, and says the memory aloud', (tester) async {
    var opened = 0;
    await tester.pumpWidget(_app(MissionHeaderPill(
      usage: const ContextUsage(used: 160000, window: 200000, percent: 80),
      consumption: MissionUsageSummary.fromJson(_summaryJson),
      context: () => opened++,
      more: () {},
      born: true,
    )));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('usage-slot')), findsOneWidget);
    expect(find.byKey(const ValueKey('context-ring')), findsNothing);
    expect(find.text('36.1k'), findsOneWidget);
    expect(find.bySemanticsLabel("Usage: 36.1k. The main agent's memory is 80% full"), findsOneWidget);
    final figure = tester.widget<Text>(find.byKey(const ValueKey('usage-figure')));
    expect(figure.style!.color, isNot(equals(tester.element(find.byKey(const ValueKey('usage-figure'))).colors.textPrimary)));
    await tester.tap(find.byKey(const ValueKey('usage-slot')));
    expect(opened, 1);
  });

  testWidgets('reads the usage a real Desktop sent (captured from a Claude mission with two sub-agents)', (tester) async {
    // MCP v2 specrails_missions(get, view mobile, cards all) → data.usage, verbatim.
    const captured = {
      'headline': 'tokens', 'processedTokens': 47615, 'costUsd': 0.0179, 'plan': 'max',
      'shares': {'main': 0.705, 'others': 0.244, 'unitemized': 0.051},
      'context': {'usedTokens': 32781, 'windowTokens': 1000000, 'percent': 3, 'level': 'normal'},
      'counts': {'subagents': 2, 'running': 0, 'listed': 0},
    };
    final usage = MissionSnapshot.fromJson({'conversation': {'id': 'm'}, 'usage': captured}).usage!;
    expect((usage.onPlan, usage.plan, usage.subagents, usage.context!.high), (true, 'max', 2, false));
    await tester.pumpWidget(_app(UsageSlot(usage: usage)));
    expect(find.text('47.6k'), findsOneWidget);
  });

  testWidgets('the share bar draws one visible segment per kind of agent, in proportion', (tester) async {
    await tester.pumpWidget(_app(const SizedBox(width: 200, child: UsageShareBar(shares: {'main': .25, 'subagent': .5, 'unitemized': .25}, height: 6))));
    final segments = tester.widgetList<ColoredBox>(find.descendant(of: find.byType(UsageShareBar), matching: find.byType(ColoredBox))).skip(1).toList();
    expect(segments, hasLength(3));
    final sizes = [for (final box in find.descendant(of: find.byType(UsageShareBar), matching: find.byType(ColoredBox)).evaluate().skip(1)) tester.getSize(find.byWidget(box.widget))];
    expect(sizes.map((s) => s.height), everyElement(6));
    expect(sizes.map((s) => s.width.round()), [50, 100, 50]);
  });

  testWidgets('an older Desktop keeps the context ring', (tester) async {
    await tester.pumpWidget(_app(MissionHeaderPill(usage: const ContextUsage(used: 18600, window: 200000, percent: 9), context: () {}, more: () {}, born: true)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('context-ring')), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-slot')), findsNothing);
  });

  testWidgets('a provider billing per token leads with the cost', (tester) async {
    await tester.pumpWidget(_app(UsageSlot(usage: MissionUsageSummary.fromJson({..._summaryJson, 'headline': 'cost', 'costUsd': 3.4, 'plan': null}..remove('plan'))!)));
    expect(find.text('\$3.40'), findsOneWidget);
  });

  testWidgets('the sheet lists every agent, a running sub-agent\'s own memory and the main agent\'s', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(
        onPressed: () => showUsageSheet(context, usage: MissionUsageSummary.fromJson(_summaryJson)!, load: () async => MissionUsageDetail.fromJson(Map<String, dynamic>.from(_detailJson))),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Usage'), findsOneWidget);
    expect(find.text('36.1k tokens processed · +206.9k read from cache'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-sheet-cost')), findsOneWidget);
    expect(find.text('List-price value \$0.08, included in your Max plan'), findsOneWidget);
    for (final id in ['main', 'bg', 'cx', 'unitemized']) {
      expect(find.byKey(ValueKey('usage-agent-$id')), findsOneWidget);
    }
    expect(find.text('Run the build'), findsOneWidget);
    expect(find.text('Not itemized'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-agent-memory-bg')), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-agent-memory-main')), findsNothing);
    expect(find.textContaining('on Codex'), findsOneWidget);
    expect(find.textContaining('does not itemize each sub-agent'), findsOneWidget);
    expect(find.text('Turns from before this view have no per-agent total.'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-main-memory')), findsOneWidget);
    expect(find.text('160k of 200k tokens'), findsOneWidget);
    // What each figure measures is said under it; a Desktop that does not say whose conversation it is gets the plain title.
    expect(find.byKey(const ValueKey('usage-agents-hint')), findsOneWidget);
    expect(find.text('Conversation size now'), findsOneWidget);
  });

  testWidgets('the sheet names whose conversation the size is, and shows the other agents\' own in their rows (an Intent at work)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final detail = {
      ..._detailJson,
      'mainContext': {'usedTokens': 166484, 'windowTokens': 1000000, 'percent': 17, 'level': 'normal'},
      'mainContextAgent': 'intent:f1',
      'agents': [
        {'id': 'main', 'role': 'main', 'state': 'idle', 'processedTokens': 67100, 'itemized': 'full', 'context': {'usedTokens': 61519, 'windowTokens': 1000000, 'percent': 6, 'level': 'normal'}},
        {'id': 'intent:f1', 'role': 'intent', 'state': 'idle', 'processedTokens': 216400, 'itemized': 'full', 'context': {'usedTokens': 166484, 'windowTokens': 1000000, 'percent': 17, 'level': 'normal'}},
      ],
    };
    expect(MissionUsageDetail.fromJson(Map<String, dynamic>.from(detail)).summary.contextRole, 'intent');
    expect(MissionUsageSummary.fromJson({..._summaryJson, 'contextRole': 'intent'})!.contextRole, 'intent');
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(
        onPressed: () => showUsageSheet(context, usage: MissionUsageSummary.fromJson(_summaryJson)!, load: () async => MissionUsageDetail.fromJson(Map<String, dynamic>.from(detail))),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Intent agent: conversation size now'), findsOneWidget);
    // The mission's own agent keeps its smaller conversation in its row; the Intent's is the foot, not repeated.
    expect(find.byKey(const ValueKey('usage-agent-memory-main')), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-agent-memory-intent:f1')), findsNothing);
  });

  testWidgets('a Desktop without the agent list still shows the summary', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(
        onPressed: () => showUsageSheet(context, usage: MissionUsageSummary.fromJson(_summaryJson)!, load: () => Future.error(Exception('unknown action'))),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Desktop does not list the agents yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-main-memory')), findsOneWidget);
  });

  testWidgets('names each provider\'s row when an agent worked on several, and a sub-agent\'s provider when its model is unknown', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // What Desktop sends after a mission's Intent moved from Claude to Codex (mission ce702085, 2026-12-13).
    final detail = MissionUsageDetail.fromJson({
      'headline': 'tokens',
      'totals': {'processedTokens': 12416000, 'tokens': {}, 'costUsd': 797.93},
      'billing': [{'provider': 'claude', 'billing': 'plan', 'plan': 'Ultra'}, {'provider': 'codex', 'billing': 'plan', 'plan': 'Plus'}],
      'agents': [
        {'id': 'main', 'role': 'main', 'state': 'idle', 'provider': 'claude', 'model': 'claude-opus-5-5', 'processedTokens': 345728, 'itemized': 'full', 'usd': 4.83},
        {'id': 'intent:f1', 'role': 'intent', 'state': 'running', 'intent': 'intent:zorrito/f1', 'provider': 'codex', 'model': 'gpt-6.3-astra', 'processedTokens': 62762, 'itemized': 'full'},
        {'id': 'intent:f1:claude', 'role': 'intent', 'state': 'idle', 'intent': 'intent:zorrito/f1', 'provider': 'claude', 'model': 'claude-opus-5-5', 'processedTokens': 12007368, 'itemized': 'full', 'usd': 271.0, 'estimated': true},
        {'id': 'rhino', 'role': 'subagent', 'state': 'done', 'description': 'Rhino boss Don Cornelio', 'provider': 'claude', 'itemized': 'none', 'usd': 38.43, 'estimated': true},
        {'id': 'sound', 'role': 'delegated', 'state': 'done', 'description': 'Sound design', 'provider': 'codex', 'model': 'gpt-6.1-sol', 'processedTokens': 3800, 'itemized': 'full', 'usd': 0.42},
        {'id': 'unitemized', 'role': 'unitemized', 'state': 'done', 'processedTokens': 851, 'itemized': 'full'},
      ],
      'counts': {'subagents': 2, 'running': 0, 'listed': 2},
      'coverage': {'tokens': 'complete'},
    });
    expect(detail.agents[1].intent, 'intent:zorrito/f1');
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(
        onPressed: () => showUsageSheet(context, usage: detail.summary, load: () async => detail),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // One agent on one provider keeps its plain name; an Intent that spans two names each part.
    expect(find.text('Main agent'), findsOneWidget);
    expect(find.text('Intent agent · Codex'), findsOneWidget);
    expect(find.text('Intent agent · Claude'), findsOneWidget);
    expect(find.textContaining('gpt-6.3-astra'), findsOneWidget);
    // A sub-agent whose model was not reported shows its provider; a delegated one where it ran.
    expect(find.text('Claude · ≈ \$38.43'), findsOneWidget);
    expect(find.textContaining('on Codex'), findsOneWidget);
    expect(find.textContaining('null'), findsNothing);
  });

  test('provider names read as people say them, any future provider capitalised', () {
    expect([providerName('claude'), providerName('codex'), providerName('gemini'), providerName('mistral')], ['Claude', 'Codex', 'Gemini', 'Mistral']);
  });
}
