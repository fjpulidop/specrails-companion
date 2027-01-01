import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/missions/mission_event_cards.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';

import 'connection_manager_test.dart' show FakeTransport;

/// A Desktop whose mission lost its provider's network (Desktop's mission-network-wait).
class _Desktop extends MissionRepository {
  _Desktop(this.json, {this.offers = const []}) : super(RpcChannel((_) {}));
  Map<String, dynamic> json;
  List<McpOffer> offers;
  @override
  Future<MobileCapabilities> capabilities() async => const MobileCapabilities(version: 3, missions: true, control: true, processes: true, mcp: {
    'specrails_missions': {'get', 'card_decide', 'network_wait', 'limit_continue'},
  });
  @override
  Future<List<Mission>> missions(String pid) async => const [Mission(id: 'm', title: 'Importer')];
  @override
  Future<List<MissionProcess>> processes(String pid, String cid) async => const [];
  @override
  Future<MissionSnapshot> snapshot(String pid, String cid, {MissionSnapshot? known}) async => MissionSnapshot.fromJson(Map<String, dynamic>.from(json), offers: offers);
}

class _Tools extends McpClient {
  _Tools() : super(RpcChannel((_) {}), language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': '', 'data': <String, dynamic>{}, 'state': <String, dynamic>{}}, tool: tool);
  }
}

Future<void> _open(WidgetTester tester, _Desktop desktop, _Tools tools) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(700, 1800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final transport = FakeTransport(), manager = ConnectionManager();
  manager.adopt(transport);
  addTearDown(manager.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      missionRepositoryProvider.overrideWithValue(desktop),
      connectionManagerProvider.overrideWithValue(manager),
      desktopSessionProvider.overrideWithValue(manager),
      mcpClientProvider.overrideWithValue(tools),
    ],
    child: MaterialApp(
      theme: buildAppTheme(),
      home: const Scaffold(body: MissionsScreen(projectId: 'p', projectName: 'Shop', initialMissionId: 'm', detailOnly: true)),
    ),
  ));
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _unreachable = "API Error: Can't reach the API server — check your internet or DNS (ENOTFOUND)";

Map<String, dynamic> _row(String id, Map<String, dynamic> card) => {'id': id, 'role': 'system', 'content': '', 'card': card};

Map<String, dynamic> _mission({List<Map<String, dynamic>> rows = const [], Map<String, dynamic>? wait, Map<String, dynamic>? plan, List<Map<String, dynamic>> more = const []}) => {
  'snapshotId': 's1',
  'conversation': {'id': 'm', 'title': 'Importer', 'provider': 'claude'},
  'messages': [
    {'id': 'u1', 'role': 'user', 'content': 'Build the importer'},
    {'id': 'a1', 'role': 'assistant', 'content': _unreachable},
    ...rows,
    ...more,
  ],
  'live': {'isStreaming': false},
  'cards': <Map<String, dynamic>>[],
  'networkWait': ?wait,
  'plan': ?plan,
};

McpOffer _offer(String op, String label) => McpOffer(id: 'network.$op', label: label, tool: 'specrails_missions', args: {'action': 'network_wait', 'ref': 'mission:m', 'options': {'op': op}});

final _lost = _row('n1', {'kind': 'mission-network-wait', 'status': 'lost', 'key': 'network:m:1', 'provider': 'claude', 'reason': _unreachable, 'since': '2026-12-13T09:15:18.000Z', 'at': '2026-12-13T09:15:18.000Z'});

void main() {
  testWidgets('a lost connection shows what happens next, the held messages and Desktop\'s moves on its card', (tester) async {
    final tools = _Tools();
    final desktop = _Desktop(
      _mission(rows: [_lost], wait: {'key': 'network:m:1', 'provider': 'claude', 'reason': _unreachable, 'mode': 'auto', 'paused': false, 'since': '2026-12-13T09:15:18.000Z', 'deadline': '2026-12-13T09:45:18.000Z', 'nextProbeAt': '2026-12-13T09:16:33.000Z', 'queued': 2}),
      offers: [_offer('resume', 'Continue now'), _offer('pause', 'Pause the wait'), _offer('cancel', 'Stop waiting')],
    );
    await _open(tester, desktop, tools);
    expect(find.text('Connection to Claude lost'), findsOneWidget);
    expect(find.textContaining('The mission continues by itself when the network is back. Next check'), findsOneWidget);
    expect(find.text('2 messages held until it continues'), findsOneWidget);
    // Over the message box, why it asks: not the last thing that was said.
    expect(find.text('Decision · Connection to Claude lost'), findsOneWidget);
    // Desktop's moves sit on the card, once (not again among the mission's next steps).
    expect(find.text('Continue now'), findsOneWidget);
    expect(find.text('Pause the wait'), findsOneWidget);
    // The provider's own words, for whoever wants them.
    final reason = find.descendant(of: find.byType(MissionEventCard), matching: find.text(_unreachable));
    expect(reason, findsNothing);
    await tester.tap(find.text('Technical details'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(reason, findsOneWidget);
    await tester.tap(find.text('Continue now'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tools.calls.where((c) => c['action'] == 'network_wait').map((c) => (c['options'] as Map)['op']), ['resume']);
  });

  testWidgets('a usage limit asks how to go on, and says when at the hour of this phone', (tester) async {
    final at = DateTime.now().toUtc().add(const Duration(days: 1)), kept = at.toIso8601String(), tools = _Tools();
    final desktop = _Desktop(
      _mission(more: [
        {'id': 'u2', 'role': 'user', 'content': 'What do the rules lack?'},
        {'id': 'a2', 'role': 'assistant', 'content': 'I will read them first.'},
        _row('l1', {'kind': 'usage-limit', 'provider': 'claude', 'resumeAt': kept, 'message': 'You have hit your limit'}),
      ]),
      offers: [McpOffer(id: 'limit.continue', label: 'Continue at $kept', tool: 'specrails_missions', args: {'action': 'limit_continue', 'ref': 'mission:m', 'options': {'at': kept}})],
    );
    await _open(tester, desktop, tools);
    expect(find.text('Decision · Claude usage limit reached'), findsOneWidget);
    final hour = cardTime(tester.element(find.byType(MissionEventCard)), at.toLocal());
    await tester.tap(find.widgetWithText(FilledButton, 'Continue at $hour'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tools.calls.singleWhere((c) => c['action'] == 'limit_continue')['options'], containsPair('at', kept));
  });

  testWidgets('a resume that failed the same way moves the card after its turn, where it asks the person', (tester) async {
    final desktop = _Desktop(
      _mission(rows: [
        _lost,
        _row('n2', {'kind': 'mission-network-wait', 'status': 'resumed', 'key': 'network:m:1', 'provider': 'claude', 'by': 'person', 'attempt': 1, 'at': '2026-12-13T09:16:00.000Z'}),
      ], more: [
        {'id': 'u2', 'role': 'user', 'content': '[Specrails] Your turn stopped…', 'automatic': 'network'},
        {'id': 'a2', 'role': 'assistant', 'content': _unreachable},
        _row('n3', {'kind': 'mission-network-wait', 'status': 'lost', 'key': 'network:m:1', 'provider': 'claude', 'reason': _unreachable, 'attempt': 1, 'at': '2026-12-13T09:19:00.000Z'}),
      ], wait: {'key': 'network:m:1', 'provider': 'claude', 'reason': _unreachable, 'mode': 'manual', 'paused': false, 'since': '2026-12-13T09:15:18.000Z', 'deadline': '2026-12-13T09:45:18.000Z', 'resumes': 1, 'queued': 0}),
      offers: [_offer('resume', 'Continue now'), _offer('wait', 'Wait for the network again'), _offer('cancel', 'Stop waiting')],
    );
    await _open(tester, desktop, _Tools());
    expect(find.text('Waiting ended. Retry when the network is back.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Continue now'), findsOneWidget);
    // The first loss is a line now; the live card comes after the turn that failed again.
    expect(find.text('Connection to Claude lost'), findsNWidgets(2));
    final card = tester.getTopLeft(find.text('Waiting ended. Retry when the network is back.')).dy;
    expect(card, greaterThan(tester.getTopLeft(find.text('Specrails · Resumes after the outage')).dy));
  });

  testWidgets('once nothing waits, the history says how the wait went and names the turn it continued with', (tester) async {
    final desktop = _Desktop(_mission(rows: [
        _lost,
        _row('n2', {'kind': 'mission-network-wait', 'status': 'resumed', 'key': 'network:m:1', 'provider': 'claude', 'by': 'network', 'attempt': 1, 'at': '2026-12-13T09:17:45.000Z'}),
        _row('c1', {'kind': 'mission-auto-continue', 'status': 'continued', 'reason': 'limit', 'attempt': 1, 'max': 6, 'at': '2026-12-13T10:00:00.000Z'}),
        _row('h1', {'kind': 'mission-healed', 'action': 'delivered-queue', 'at': '2026-12-13T10:01:00.000Z'}),
      ], more: [
        {'id': 'u2', 'role': 'user', 'content': '[Specrails] Your turn stopped…', 'automatic': 'network'},
        {'id': 'a2', 'role': 'assistant', 'content': 'The importer is there.'},
        // What the supervisor of a rail told the agent is named as that, not as a return to the Intent.
        {'id': 'u3', 'role': 'user', 'content': 'Build this Spec alone…', 'automatic': 'rail'},
      ]));
    await _open(tester, desktop, _Tools());
    expect(find.text("Specrails · The rail's supervisor"), findsOneWidget);
    expect(find.text('Specrails · Back to Intent'), findsNothing);
    expect(find.text('Connection to Claude lost'), findsOneWidget);
    expect(find.text('Connection back · continued'), findsOneWidget);
    expect(find.text('Continued on its own (1 of 6 today)'), findsOneWidget);
    expect(find.text('Delivered waiting messages'), findsOneWidget);
    expect(find.text('Specrails · Resumes after the outage'), findsOneWidget);
    expect(find.text('Continue now'), findsNothing);
  });

  testWidgets('what a Spec built alone waits for is a quiet line of its mission, which opens to what was said and tells when it is over', (tester) async {
    Map<String, dynamic> wait(String id, String code, {String? said, bool isOver = false}) => _row(id, {'kind': 'rail-wait', 'code': code, 'since': '2026-12-13T01:00:00.000Z', 'said': ?said, if (isOver) 'isOver': true});
    final desktop = _Desktop(_mission(rows: [
      wait('w1', 'waiting-provider', said: 'API Error: 529 Overloaded', isOver: true),
      wait('w2', 'waiting-limit', said: 'The daily limit of the project (20 USD) is used up.'),
      wait('w3', 'waiting-signin', said: '**API** Error: 401'),
      // One with a word of a newer Desktop, and one that nobody answered anything to.
      wait('w4', 'waiting-moon', said: 'x'),
      wait('w5', 'waiting-network'),
    ]));
    await _open(tester, desktop, _Tools());
    expect(find.byType(AutomaticTurnLine), findsNWidgets(4));
    expect(find.text('Waiting for a spending limit to reset or be raised. The daily limit of the project (20 USD) is used up.'), findsOneWidget);
    expect(find.text('Waiting for the connection to come back.'), findsOneWidget);
    Future<List<String>> opened(String words) async {
      await tester.tap(find.text(words));
      await tester.pump(const Duration(milliseconds: 400));
      return [for (final text in tester.widgetList<Text>(find.descendant(of: find.ancestor(of: find.text(words), matching: find.byType(AutomaticTurnLine)), matching: find.byType(Text)))) text.data!];
    }

    // What a program said is read as it is.
    expect(await opened('Waiting for you to sign in.'), ['Waiting for you to sign in.', '**API** Error: 401']);
    // Over, it says no more than that, and what it was when it is opened.
    expect(await opened('The wait is over'), ['The wait is over', "Waiting for the provider's service to work again.\nAPI Error: 529 Overloaded"]);
    expect(await opened('Waiting for the connection to come back.'), ['Waiting for the connection to come back.']);
  });

  testWidgets('what was said of a wait is in view as soon as it is opened, at the end of a conversation longer than the screen', (tester) async {
    const said = 'Failed to authenticate. API Error: 401 OAuth token has expired. Please obtain a new token or refresh your existing token.';
    final desktop = _Desktop(_mission(rows: [
      for (var i = 0; i < 40; i++) {'id': 'a$i', 'role': 'assistant', 'content': 'Step $i is done.'},
      _row('w1', {'kind': 'rail-wait', 'code': 'waiting-signin', 'since': '2026-12-13T01:00:00.000Z', 'said': said}),
    ]));
    await _open(tester, desktop, _Tools());
    await tester.tap(find.text('Waiting for you to sign in.'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getBottomLeft(find.text(said)).dy, lessThan(tester.getTopLeft(find.byType(TextField)).dy));
  });

  testWidgets('what Specrails told the agent again and again while nobody answered is said once, the last time', (tester) async {
    Map<String, dynamic> told(String id, String words) => {'id': id, 'role': 'user', 'content': words, 'automatic': 'rail'};
    final line = find.text("Specrails · The rail's supervisor");
    final desktop = _Desktop({
      ..._mission(rows: [
        told('t1', 'First try'),
        {'id': 'a2', 'role': 'assistant', 'content': 'I read the importer.'},
        told('t2', 'Second try'),
        _row('w1', {'kind': 'rail-wait', 'code': 'waiting-provider', 'since': '2026-12-13T01:00:00.000Z'}),
        told('t3', 'Third try'),
        told('t4', 'Fourth try'),
      ]),
      // The copied history of a branch ended in one that is not drawn.
      'forkedFrom': {'mission': 'o', 'title': 'Exporter', 'after': 't2'},
    });
    await _open(tester, desktop, _Tools());
    expect(line, findsNWidgets(2));
    expect(find.byKey(const ValueKey('automatic-t1')), findsOneWidget);
    await tester.tap(line.last);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Fourth try'), findsOneWidget);
    // What comes after one that is left out keeps its place.
    final origin = tester.getTopLeft(find.byKey(const ValueKey('fork-origin'))).dy;
    expect(origin, greaterThan(tester.getTopLeft(find.text('I read the importer.')).dy));
    expect(origin, lessThan(tester.getTopLeft(find.byKey(const ValueKey('rail-wait-w1'))).dy));
  });

  testWidgets('the plan says what is stuck, what waits for review and who helps on each step', (tester) async {
    final desktop = _Desktop(_mission(plan: {
      'title': 'Ship it',
      'stale': true,
      'steps': [
        {'id': 's1', 'content': 'Build the API', 'status': 'review', 'agentStatus': 'in_progress', 'helpers': [{'kind': 'subagent', 'label': 'Write the tests', 'state': 'done'}]},
        {'id': 's2', 'content': 'Build the UI', 'status': 'in_progress'},
        {'id': 's3', 'content': 'Run the e2e suite', 'status': 'blocked', 'helpers': [{'kind': 'step', 'label': 'e2e on the simulator', 'state': 'blocked'}]},
        {'id': 's4', 'content': 'Open the PR', 'status': 'pending'},
      ],
    }));
    await _open(tester, desktop, _Tools());
    expect(find.text('1 step blocked'), findsOneWidget);
    await tester.tap(find.text('Plan'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Blocked'), findsOneWidget);
    expect(find.text('Waiting for the agent to check it'), findsOneWidget);
    expect(find.text('Write the tests'), findsOneWidget);
    expect(find.text('e2e on the simulator'), findsOneWidget);
    expect(find.text('The plan may be behind the work: the agent was reminded to update it.'), findsOneWidget);
  });

  test('plan v2 and the network wait parse tolerantly, and an older Desktop\'s plan still reads', () {
    final plan = MissionPlan.fromJson({
      'steps': [
        {'content': 'A', 'status': 'in_progress'},
        {'content': 'B', 'status': 'in_progress'},
        {'content': 'C', 'status': 'blocked', 'helpers': [{'kind': 'step', 'label': 'x', 'state': 'blocked'}, {'label': ''}, 'junk']},
      ],
    })!;
    expect((plan.running, plan.blocked, plan.steps[2].helpers.length, plan.stale), (2, 1, 1, false));
    expect(MissionPlan.fromJson({'steps': [{'content': 'Old', 'status': 'completed'}]})!.finished, isTrue);
    final wait = MissionNetworkWait.fromJson({'key': 'k', 'mode': 'retry_once', 'paused': true, 'queued': 3})!;
    expect((wait.mode, wait.paused, wait.asksPerson, wait.queued), ('retry_once', true, true, 3));
    expect(MissionNetworkWait.fromJson({'mode': 'auto'}), isNull);
    expect(MissionNetworkWait.fromJson({'key': 'k', 'mode': 'later'})!.mode, 'manual');
  });
}
