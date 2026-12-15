import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/missions/pending_cards.dart';
import 'package:specrails_companion/features/missions/scribe_pill.dart';

/// What Desktop sends in the mission's read (`intent.spec`).
Map<String, dynamic> _spec([Map<String, dynamic> over = const {}]) => {
  'state': 'current',
  'checking': false,
  'held': false,
  'open': 3,
  'checks': {
    'verdict': 'failed',
    'current': true,
    'commands': [
      {'command': 'tools/test.sh', 'ok': false, 'seconds': 2, 'failures': ['Identifier "Hud" not declared'], 'repository': 'game'},
      {'command': 'tools/docs.sh --check', 'ok': true, 'seconds': 6},
    ],
  },
  'health': {
    'decisions': {'total': 4, 'accounted': 3, 'missing': [{'id': 'D-004', 'text': 'the menu shrinks'}]},
    'requirements': {'touched': 4, 'tagged': 3, 'untested': [{'id': 'ui/the-menu-fits', 'name': 'The menu fits'}], 'unknownTags': 0},
    'unexplained': <String>[],
  },
  ...over,
};

Widget _app(Widget child, {_Mcp? mcp}) => ProviderScope(
  overrides: [
    if (mcp != null) mcpClientProvider.overrideWithValue(mcp),
    if (mcp != null) mobileCapabilitiesProvider.overrideWith((ref) async => const MobileCapabilities(mcp: {'specrails_missions': {'intent_hand_off', 'intent_pause'}})),
  ],
  child: MaterialApp(theme: buildAppTheme(), home: Scaffold(body: SingleChildScrollView(child: child))),
);

class _Mcp extends McpClient {
  _Mcp() : super(RpcChannel((_) {}), language: () => 'en');
  final calls = <Map<String, dynamic>>[];

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': '', 'data': {}});
  }
}

void main() {
  test('the mission\'s read carries the living spec of its Intent, and none without a scribe', () {
    Map<String, dynamic> read(Object? intent) => {'conversation': {'id': 'c1'}, 'snapshotId': 's1', 'intent': intent};
    final snapshot = MissionSnapshot.fromJson(read({'ref': 'intent:p/f1', 'state': 'active', 'spec': _spec()}));
    expect(snapshot.intent, 'active');
    final spec = snapshot.spec!;
    expect((spec.state, spec.open, spec.verdict, spec.current, spec.held), ('current', 3, 'failed', true, false));
    expect(spec.commands.map((c) => (c.command, c.ok, c.seconds, c.repository)), [('tools/test.sh', false, 2, 'game'), ('tools/docs.sh --check', true, 6, null)]);
    expect(spec.commands.first.failures, ['Identifier "Hud" not declared']);
    expect((spec.requirementsTagged, spec.requirementsTouched, spec.untested.single.name), (3, 4, 'The menu fits'));
    expect((spec.decisionsAccounted, spec.decisionsTotal, spec.missingDecisions.single.id), (3, 4, 'D-004'));
    // An older Desktop, an Intent without a scribe, a mission without an Intent.
    expect(MissionSnapshot.fromJson(read({'ref': 'intent:p/f1', 'state': 'active'})).spec, isNull);
    expect(MissionSnapshot.fromJson(read(null)).spec, isNull);
    expect(MissionSpec.fromJson({'checking': true}), isNull);
  });

  test('the pill says in a few words where the scribe stands', () {
    String label(Map<String, dynamic> over) => scribeLabel(MissionSpec.fromJson(_spec(over))!).key;
    expect(label({'checking': true}), 'Scribe · checking…');
    expect(label({'state': 'syncing'}), 'Scribe · writing the spec…');
    final open = scribeLabel(MissionSpec.fromJson(_spec())!);
    expect((open.key, open.values['count']), ('Scribe · {count} open', 3));
    expect(label({'open': 0, 'checks': {'verdict': 'blocked', 'commands': []}}), 'Scribe · checks could not run');
    expect(label({'open': 0, 'checks': {'verdict': 'passed', 'current': true, 'commands': []}}), 'Scribe · ready');
    expect(label({'open': 0, 'checks': {'verdict': 'passed', 'current': false, 'commands': []}}), 'Scribe · passed, files changed since');
    expect(label({'open': 0, 'state': 'never', 'checks': null, 'health': null}), 'Scribe');
  });

  testWidgets('the pill opens on a tap and its list names what failed and what the spec misses', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var taps = 0;
    final spec = MissionSpec.fromJson(_spec())!;
    await tester.pumpWidget(_app(Column(children: [SizedBox(height: 42, child: ScribePill(spec: spec, onTap: () => taps++)), ScribeList(spec: spec)])));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Scribe · 3 open'), findsNWidgets(2));
    await tester.tap(find.byType(ScribePill));
    expect(taps, 1);
    expect(find.text('game · tools/test.sh'), findsOneWidget);
    expect(find.text('Identifier "Hud" not declared'), findsOneWidget);
    expect(find.text('tools/docs.sh --check'), findsOneWidget);
    expect(find.text('3 of 4 requirements have a test'), findsOneWidget);
    expect(find.text('The menu fits'), findsOneWidget);
    expect(find.text('3 of 4 decisions are in the spec'), findsOneWidget);
    expect(find.text('D-004 · the menu shrinks'), findsOneWidget);
    expect(find.textContaining('Hand off waits'), findsNothing);
  });

  testWidgets('an empty scribe says nothing was checked yet, and a held one that Hand off waits', (tester) async {
    await tester.pumpWidget(_app(ScribeList(spec: MissionSpec.fromJson({'state': 'never', 'checking': false, 'held': false, 'open': 0})!)));
    expect(find.textContaining('Nothing has been checked yet'), findsOneWidget);
    await tester.pumpWidget(_app(ScribeList(spec: MissionSpec.fromJson(_spec({'checking': true, 'held': true}))!)));
    expect(find.textContaining('Hand off waits for it'), findsOneWidget);
  });

  testWidgets('Hand off waits while the agent\'s own check runs, and the person may hand off anyway', (tester) async {
    final mcp = _Mcp();
    const handOff = McpOffer(id: 'intent.hand_off', label: 'Hand off', tool: 'specrails_missions', args: {'action': 'intent_hand_off', 'ref': 'intent:p/f1'}, tier: 'spend');
    const pause = McpOffer(id: 'intent.pause', label: 'Pause', tool: 'specrails_missions', args: {'action': 'intent_pause', 'ref': 'intent:p/f1'});
    expect((isHandOff(handOff), isHandOff(pause)), (true, false));
    Widget panel({required bool hold}) => _app(
      PendingCardsPanel(missionId: 'c1', revision: 1, offers: const [handOff, pause], holdHandOff: hold),
      mcp: mcp,
    );
    await tester.pumpWidget(panel(hold: false));
    await tester.pumpAndSettle();
    expect(find.text('Hand off'), findsOneWidget);
    expect(find.byKey(const ValueKey('mission-offer-hand-off-held')), findsNothing);
    await tester.pumpWidget(panel(hold: true));
    await tester.pumpAndSettle();
    // The plain button gives way to a line that says why, and to the choice to go ahead.
    expect(find.text('Hand off'), findsNothing);
    expect(find.text('Checking before the hand-off…'), findsOneWidget);
    expect(find.text('Hand off anyway'), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);
    // The waiting line is not a button.
    await tester.tap(find.byKey(const ValueKey('mission-offer-hand-off-held')));
    await tester.pumpAndSettle();
    expect(mcp.calls.where((c) => c['action'] == 'intent_hand_off'), isEmpty);
  });
}
