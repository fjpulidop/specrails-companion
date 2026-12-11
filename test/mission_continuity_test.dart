import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'package:specrails_companion/features/missions/agent_activity.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';
import 'package:specrails_companion/features/missions/status_pills.dart';
import 'connection_manager_test.dart' show FakeTransport;

/// A Desktop that draws the whole mission screen in one read.
class _Desktop extends MissionRepository {
  _Desktop() : super(RpcChannel((_) {}));
  Map<String, dynamic> json = {
    'snapshotId': 's1',
    'conversation': {'id': 'm', 'title': 'Checkout', 'provider': 'claude'},
    'messages': [
      {'id': 'u1', 'role': 'user', 'content': 'Write the spec'},
      {'id': 'a1', 'role': 'assistant', 'content': 'Here it is.\n```spec-draft\n{"title":"Dark mode","description":"Add it","acceptanceCriteria":["It is dark"]}\n```'},
    ],
    'live': {'isStreaming': false},
    'cards': <Map<String, dynamic>>[],
  };
  int reads = 0;
  Duration? slow;
  final sends = <String>[];
  Object? sendError;

  @override
  Future<MobileCapabilities> capabilities() async => const MobileCapabilities(version: 3, missions: true, control: true, processes: true, mcp: {
    'specrails_missions': {'get', 'card_decide', 'subagents_stop'},
    'specrails_deliveries': {'get', 'decide'},
    'specrails_runs': {'get', 'remedy'},
  });
  @override
  Future<List<Mission>> missions(String pid) async => const [Mission(id: 'm', title: 'Checkout')];
  @override
  Future<List<MissionProcess>> processes(String pid, String cid) async => const [];
  @override
  Future<MissionSnapshot> snapshot(String pid, String cid, {MissionSnapshot? known}) async {
    reads++;
    final now = Map<String, dynamic>.from(json);
    if (slow != null) await Future<void>.delayed(slow!);
    return MissionSnapshot.fromJson(now);
  }

  @override
  Future<void> send(String pid, String cid, String text, String queueId, {String mode = 'queue', List<String> attachmentIds = const []}) async {
    sends.add(queueId);
    if (sendError != null) throw sendError!;
  }
}

/// Desktop's tools, answering what each test scripts.
class _Tools extends McpClient {
  _Tools(this.answer) : super(RpcChannel((_) {}), language: () => 'en');
  final Map<String, dynamic> Function(String tool, Map<String, dynamic> args) answer;
  final calls = <Map<String, dynamic>>[];
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    return McpEnvelope.fromJson(answer(tool, args), tool: tool);
  }
}

Map<String, dynamic> _ok([Map<String, dynamic> data = const {}, Map<String, dynamic> state = const {}]) => {'v': 2, 'ok': true, 'summary': '', 'data': data, 'state': state};

Future<(FakeTransport, ConnectionManager)> _open(WidgetTester tester, _Desktop desktop, {_Tools? tools, List<Override> also = const []}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(700, 1600);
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
      mcpClientProvider.overrideWithValue(tools ?? _Tools((_, _) => _ok())),
      ...also,
    ],
    child: MaterialApp(
      theme: buildAppTheme(),
      home: const Scaffold(body: MissionsScreen(projectId: 'p', projectName: 'Shop', initialMissionId: 'm', detailOnly: true)),
    ),
  ));
  await _rest(tester);
  return (transport, manager);
}

/// Time, not stillness: the agent at work never stands still.
Future<void> _rest(WidgetTester tester, [int ms = 1500]) async {
  for (var i = 0; i < ms ~/ 50; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Map<String, dynamic> _news(String event, [Map<String, dynamic> more = const {}]) => {'type': 'mission.updated', 'projectId': 'p', 'conversationId': 'm', 'event': event, ...more};

void main() {
  group('reading the mission', () {
    testWidgets('news that keeps coming faster than Desktop answers never hides what it says', (tester) async {
      final desktop = _Desktop();
      final (transport, _) = await _open(tester, desktop);
      desktop.slow = const Duration(milliseconds: 900);
      desktop.json = {
        ...desktop.json,
        'messages': [
          ...desktop.json['messages'] as List,
          {'id': 'a2', 'role': 'assistant', 'content': 'And here is more.'},
        ],
      };
      // A busy turn: news several times a second, for longer than a read takes.
      for (var i = 0; i < 12; i++) {
        transport.emit(_news('agent_system_row'));
        await _rest(tester, 250);
      }
      expect(find.text('And here is more.'), findsOneWidget);
      // One read at a time: they do not pile up.
      expect(desktop.reads, lessThan(9));
      await _rest(tester, 3000);
    });

    testWidgets('what Desktop writes on its own shows without writing anything', (tester) async {
      final desktop = _Desktop();
      final (transport, _) = await _open(tester, desktop);
      desktop.json = {
        ...desktop.json,
        'messages': [
          ...desktop.json['messages'] as List,
          {'id': 'ci', 'role': 'system', 'content': '', 'card': {'kind': 'pr-ci-offer', 'state': 'offered', 'prNumber': 12, 'prUrl': 'https://example.com/pr/12'}},
        ],
        'cards': [
          {'id': 'ci:pr-ci-offer:0', 'kind': 'pr-ci-offer', 'messageId': 'ci', 'pending': true, 'decisions': ['start', 'dismiss'], 'data': {}},
        ],
      };
      transport.emit(_news('agent_system_row'));
      await _rest(tester);
      expect(find.text('Watch and fix the CI of PR #12'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
    });

    test('a difference is laid over what the phone had', () {
      final first = MissionSnapshot.fromJson({
        'snapshotId': 's1',
        'conversation': {'id': 'm', 'title': 'Old'},
        'messages': [for (final id in ['a', 'b', 'c']) {'id': id, 'role': 'assistant', 'content': id}],
        'plan': {'steps': [{'content': 'One', 'status': 'pending'}]},
        'live': {'isStreaming': true},
      });
      final next = first.updatedBy({
        'snapshotId': 's2',
        'base': 's1',
        'drop': 1,
        'messages': [{'id': 'c', 'role': 'assistant', 'content': 'changed'}, {'id': 'd', 'role': 'assistant', 'content': 'new'}],
        'live': {'isStreaming': false},
      })!;
      expect([for (final m in next.messages) '${m.id}:${m.content}'], ['b:b', 'c:changed', 'd:new']);
      expect(next.mission.title, 'Old', reason: 'a section that did not change is not sent');
      expect(next.plan!.steps.single.text, 'One');
      expect(next.running, isFalse);
      // And again over that one; one that is not from it does not fit.
      expect(next.updatedBy({'snapshotId': 's3', 'base': 's2', 'drop': 0, 'messages': [], 'live': {}})!.messages, hasLength(3));
      expect(first.updatedBy({'base': 'other', 'drop': 0, 'messages': []}), isNull);
      expect(first.updatedBy({'base': 's1', 'drop': 9, 'messages': []}), isNull);
    });
  });

  testWidgets('from draft to rail: each step\'s card follows the last, with nothing to write in between', (tester) async {
    final desktop = _Desktop();
    Map<String, dynamic> card(String kind, {bool pending = true, List<String> decisions = const [], String? decided, Map<String, dynamic> data = const {}}) =>
        {'id': 'a1:$kind:0', 'kind': kind, 'messageId': 'a1', 'pending': pending, 'decisions': decisions, 'decided': ?decided, 'data': data};
    desktop.json = {...desktop.json, 'cards': [card('spec-draft', decisions: ['create'])]};
    final tools = _Tools((tool, args) {
      if (tool == 'specrails_missions' && args['action'] == 'card_decide') {
        desktop.json = {
          ...desktop.json,
          'cards': args['decision'] == 'create'
              ? [card('spec-draft', pending: false, decided: 'created', data: {'specId': 12}), card('spec-created', decisions: ['assign', 'dismiss'], data: {'specId': 12})]
              : [
                  card('spec-draft', pending: false, decided: 'created', data: {'specId': 12}),
                  card('spec-created', pending: false, decided: 'assigned', data: {'specId': 12}),
                  card('rail-launch', decisions: ['launch', 'dismiss'], data: {'ticketIds': [12], 'mode': 'implement', 'fromSpecDraft': true}),
                ],
        };
      }
      return _ok({'items': []});
    });
    await _open(tester, desktop, tools: tools);
    await tester.tap(find.text('Create the spec'));
    await _rest(tester);
    expect(tools.calls.last, allOf(containsPair('cardId', 'a1:spec-draft:0'), containsPair('decision', 'create')));
    expect(find.text('Spec #12 created'), findsOneWidget);
    expect(find.text('Assign spec #12 to a rail?'), findsOneWidget);
    expect(find.text('Create the spec'), findsNothing);
    await tester.tap(find.text('Assign to a rail'));
    await _rest(tester);
    expect(find.text('Implementation proposal'), findsOneWidget, reason: 'the launch that Desktop opens for the spec');
    expect(find.text('Dismiss'), findsOneWidget);
    expect(find.text('Assign spec #12 to a rail?'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 31)); // the rail editor's reads, unanswered here
  });

  testWidgets('from draft to rail on an older Desktop, which tells its cards apart from the conversation', (tester) async {
    final desktop = _Desktop();
    desktop.json = {...desktop.json}..remove('cards')..remove('snapshotId');
    Map<String, dynamic> card(String kind, {List<String>? decisions, String? decided, Map<String, dynamic> data = const {}}) =>
        {'id': 'a1:$kind:0', 'kind': kind, 'decisions': ?decisions, 'decided': ?decided, 'data': data};
    var cards = [card('spec-draft', decisions: ['create'])];
    final tools = _Tools((tool, args) {
      if (tool == 'specrails_missions' && args['action'] == 'card_decide') {
        final draft = card('spec-draft', decided: 'created', data: {'specId': 12});
        cards = args['decision'] == 'create'
            ? [draft, card('spec-created', decisions: ['assign', 'dismiss'], data: {'specId': 12})]
            : [draft, card('spec-created', decided: 'assigned', data: {'specId': 12}), card('rail-launch', decisions: ['launch', 'dismiss'], data: {'ticketIds': [12], 'mode': 'implement'})];
      }
      // As 3.9 answers: what waits by id, and every card with what it holds.
      if (tool == 'specrails_missions' && args['action'] == 'get') {
        return _ok({'pendingCards': [for (final c in cards) if (c['decisions'] != null) {...c}..remove('data')], 'cards': cards});
      }
      return _ok({'items': []});
    });
    await _open(tester, desktop, tools: tools);
    await tester.tap(find.text('Create the spec'));
    await _rest(tester);
    expect(find.text('Assign spec #12 to a rail?'), findsOneWidget);
    await tester.tap(find.text('Assign to a rail'));
    await _rest(tester);
    expect(find.text('Implementation proposal'), findsOneWidget, reason: 'the launch card, with nothing to write for it');
    expect(find.text('#12'), findsWidgets);
    expect(find.text('Assign spec #12 to a rail?'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('a decision of another kind on the same message does not close a launch', (tester) async {
    final desktop = _Desktop();
    desktop.json = {
      ...desktop.json,
      'messages': [
        {'id': 'a1', 'role': 'assistant', 'content': 'Go?\n```rail-launch\n{"ticketIds":[4],"railIndex":1,"mode":"implement"}\n```', 'intents': [{'kind': 'spec-draft-created', 'proposalIndex': 0, 'status': 'created'}]},
      ],
      'cards': [
        {'id': 'a1:rail-launch:0', 'kind': 'rail-launch', 'messageId': 'a1', 'pending': true, 'decisions': ['launch', 'dismiss'], 'data': {'ticketIds': [4]}},
      ],
    };
    await _open(tester, desktop, tools: _Tools((_, _) => _ok({'items': []})));
    expect(find.text('Dismiss'), findsOneWidget);
    expect(find.byKey(const ValueKey('card-outcome')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('a delivery on review takes every decision Desktop offers, on its card', (tester) async {
    final desktop = _Desktop();
    desktop.json = {
      ...desktop.json,
      'messages': [
        {'id': 'd', 'role': 'system', 'content': '', 'card': {'kind': 'pr_decision', 'decision': 'on_review', 'prDeliveryId': 'del-1', 'ticketIds': [12], 'branch': 'feat/dark', 'baseBranch': 'main'}},
      ],
    };
    Map<String, dynamic> offer(String decision, String label, [String tier = 'destructive']) => {'id': 'decide.$decision', 'label': label, 'tier': tier, 'call': {'tool': 'specrails_deliveries', 'args': {'action': 'decide', 'ref': 'delivery:p/del-1', 'decision': decision}}};
    final tools = _Tools((tool, args) {
      if (args['action'] == 'get' && tool == 'specrails_deliveries') {
        return _ok({}, {'offers': [offer('merge_local', 'Merge into main'), offer('create_pr', 'Open a pull request'), offer('request_changes', 'Request changes', 'write'), offer('discard', 'Discard')]});
      }
      if (args['action'] == 'decide' && args['confirm'] == null) {
        return {'v': 2, 'ok': false, 'summary': 'Confirm', 'error': {'code': 'confirmation_required', 'confirmToken': 'tok', 'preview': {'effect': 'Merges feat/dark into main.', 'reversible': false}, 'resend': {'tool': tool, 'args': args}}};
      }
      return _ok();
    });
    await _open(tester, desktop, tools: tools);
    expect(find.text('Merge into main'), findsOneWidget);
    expect(find.text('Request changes'), findsOneWidget);
    await tester.tap(find.text('More options'));
    await _rest(tester, 600);
    expect(find.text('Open a pull request'), findsOneWidget);
    expect(find.text('Discard'), findsOneWidget);
    await tester.tapAt(const Offset(350, 40));
    await _rest(tester, 600);
    await tester.tap(find.text('Merge into main'));
    await _rest(tester, 600);
    // Desktop's own preview and yes, never skipped.
    expect(find.text('Merges feat/dark into main.'), findsOneWidget);
    expect(find.text('This cannot be undone.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
    await _rest(tester);
    expect(tools.calls.where((c) => c['confirm'] == 'tok').single, containsPair('decision', 'merge_local'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a run that failed offers the way on first, never only the bin', (tester) async {
    final desktop = _Desktop();
    desktop.json = {
      ...desktop.json,
      'messages': [
        {'id': 'd', 'role': 'system', 'content': '', 'card': {'kind': 'pr_decision', 'decision': 'implementation_failed', 'statusCode': 'stalled', 'prDeliveryId': 'del-1', 'ticketIds': [12], 'runIds': ['run-1']}},
        {'id': 'f', 'role': 'system', 'content': '', 'card': {'kind': 'run-failure', 'runId': 'run-1', 'railIndex': 1, 'code': 'stalled'}},
      ],
    };
    final tools = _Tools((tool, args) => switch ((tool, args['action'])) {
      ('specrails_runs', 'get') => _ok({}, {'offers': [
        {'id': 'remedy.retry', 'label': 'Start over', 'call': {'tool': 'specrails_runs', 'args': {'action': 'remedy', 'ref': 'run:p/run-1', 'choice': 'start_over'}}},
        {'id': 'limit.switch', 'label': 'Switch provider', 'needs': ['provider'], 'call': {'tool': 'specrails_runs', 'args': {'action': 'limit', 'ref': 'run:p/run-1'}}},
      ]}),
      ('specrails_deliveries', 'get') => _ok({}, {'offers': [
        {'id': 'decide.discard', 'label': 'Discard', 'call': {'tool': 'specrails_deliveries', 'args': {'action': 'decide', 'ref': 'delivery:p/del-1', 'decision': 'discard'}}},
      ]}),
      _ => _ok(),
    });
    await _open(tester, desktop, tools: tools);
    expect(find.widgetWithText(FilledButton, 'Start over'), findsOneWidget);
    expect(find.text('Switch provider'), findsNothing, reason: 'it needs a word the button cannot take');
    expect(find.text('The run stalled'), findsOneWidget);
    expect(find.text('Rail 2 · The run stalled'), findsOneWidget, reason: 'one line says when, the card above says what now');
    await tester.tap(find.text('More options'));
    await _rest(tester, 600);
    expect(find.text('Discard'), findsOneWidget);
    await tester.tapAt(const Offset(350, 40));
    await _rest(tester, 600);
    await tester.tap(find.text('Start over'));
    await _rest(tester);
    expect(tools.calls.where((c) => c['action'] == 'remedy').single, containsPair('choice', 'start_over'));
    await tester.pumpWidget(const SizedBox());
  });

  group('a card asks before it acts', () {
    Map<String, dynamic> held(String token, String effect, {String code = 'confirmation_required'}) =>
        {'v': 2, 'ok': false, 'summary': 'Confirm', 'error': {'code': code, 'confirmToken': token, 'preview': {'effect': effect, 'reversible': true}, 'resend': {'tool': 'specrails_missions', 'args': {'action': 'card_decide', 'cardId': 'a1:spec-draft:0', 'decision': 'create'}}}};
    _Desktop draft() {
      final desktop = _Desktop();
      desktop.json = {...desktop.json, 'cards': [{'id': 'a1:spec-draft:0', 'kind': 'spec-draft', 'messageId': 'a1', 'pending': true, 'decisions': ['create'], 'data': {}}]};
      return desktop;
    }

    testWidgets('what changed on Desktop meanwhile is asked again, not thrown as an error', (tester) async {
      final tools = _Tools((_, args) => switch (args['confirm']) {
        null => held('one', 'Creates the spec.'),
        'one' => held('two', 'Creates the spec, now with a label.', code: 'stale'),
        _ => _ok(),
      });
      await _open(tester, draft(), tools: tools);
      await tester.tap(find.text('Create the spec'));
      await _rest(tester, 600);
      await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
      await _rest(tester, 600);
      expect(find.text('Creates the spec, now with a label.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
      await _rest(tester);
      expect(tools.calls.last, containsPair('confirm', 'two'));
      expect(find.byKey(const ValueKey('mcp-confirm-sheet')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an Intent nobody answered is said to the person, not in the agent\'s words', (tester) async {
      final tools = _Tools((_, _) => {'v': 2, 'ok': false, 'summary': 'specrails_missions(card_decide): Refused. Emit ONE fenced block', 'error': {'code': 'invalid_input', 'backendCode': 'intent_incomplete', 'message': 'Refused. Emit ONE fenced block'}});
      await _open(tester, draft(), tools: tools);
      await tester.tap(find.text('Create the spec'));
      await _rest(tester, 600);
      expect(find.textContaining('Answer the Intent before creating the spec'), findsOneWidget);
      expect(find.textContaining('fenced'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a reader who went up stays there while the mission goes on', (tester) async {
    final desktop = _Desktop();
    Map<String, dynamic> turn(int i) => {'id': 'a$i', 'role': 'assistant', 'content': 'Turn $i ${'word ' * 60}'};
    desktop.json = {...desktop.json, 'messages': [for (var i = 0; i < 30; i++) turn(i)]};
    final (transport, _) = await _open(tester, desktop);
    final list = tester.state<ScrollableState>(find.descendant(of: find.byKey(const ValueKey('mission-conversation')), matching: find.byType(Scrollable)).first);
    // A flick: most of the way is the fling after the finger left.
    await tester.fling(find.byKey(const ValueKey('mission-conversation')), const Offset(0, 60), 2500);
    await _rest(tester, 2500);
    final at = list.position.pixels;
    expect(list.position.extentAfter, greaterThan(300));
    desktop.json = {...desktop.json, 'snapshotId': 's2', 'messages': [for (var i = 0; i < 32; i++) turn(i)]};
    transport.emit(_news('turn_done'));
    await _rest(tester, 2500);
    expect(list.position.pixels, closeTo(at, 1));
    await tester.pumpWidget(const SizedBox());
  });

  group('what the agent is doing', () {
    testWidgets('the halo and the pills say it while it works, and go when it ends', (tester) async {
      final desktop = _Desktop();
      desktop.json = {
        ...desktop.json,
        'live': {'isStreaming': true, 'tool': 'Bash'},
        'plan': {'title': 'Ship it', 'steps': [{'content': 'Read the code', 'status': 'completed'}, {'content': 'Write the fix', 'status': 'in_progress'}, {'content': 'Test it', 'status': 'pending'}]},
        'subagents': [
          {'id': 'x', 'description': 'Check the API', 'phase': 'running', 'startedAt': DateTime.now().toUtc().toIso8601String()},
          {'id': 'y', 'parentId': 'x', 'description': 'List the endpoints', 'phase': 'idle'},
        ],
      };
      final tools = _Tools((_, _) => _ok());
      final (transport, _) = await _open(tester, desktop, tools: tools);
      expect(find.byKey(const ValueKey('composer-halo')), findsOneWidget);
      expect(find.text('Terminal'), findsOneWidget);
      expect(find.text('2 agents'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      transport.emit(_news('agent_tool', {'tool': 'Grep'}));
      await _rest(tester, 500);
      expect(find.text('Searching'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pill-plan')));
      await _rest(tester, 800);
      expect(find.text('Write the fix'), findsOneWidget);
      expect(find.text('Now: Write the fix'), findsOneWidget);
      // The sheet follows the plan as it goes.
      desktop.json = {
        ...desktop.json,
        'plan': {'title': 'Ship it', 'steps': [for (final t in ['Read the code', 'Write the fix', 'Test it']) {'content': t, 'status': 'completed'}]},
      };
      transport.emit(_news('agent_system_row'));
      await _rest(tester);
      expect(find.text('All steps done.'), findsOneWidget);
      await tester.tapAt(const Offset(350, 40));
      await _rest(tester, 600);

      await tester.tap(find.byKey(const ValueKey('pill-agents')));
      await _rest(tester, 800);
      expect(find.text('Check the API'), findsOneWidget);
      expect(find.text('List the endpoints'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('stop-agent-x')));
      await _rest(tester, 400);
      expect(tools.calls.where((c) => c['action'] == 'subagents_stop').single['options'], {'subagentIds': ['x']});
      await tester.tapAt(const Offset(350, 40));
      await _rest(tester, 600);

      desktop.json = {...desktop.json, 'live': {'isStreaming': false}};
      transport.emit(_news('agent_live'));
      await _rest(tester, 2500);
      expect(find.byKey(const ValueKey('composer-halo')), findsNothing);
      expect(find.byKey(const ValueKey('pill-activity')), findsNothing);
      expect(find.byKey(const ValueKey('pill-agents')), findsOneWidget, reason: 'what was launched stays to be read');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a turn started on Desktop shows at once', (tester) async {
      final desktop = _Desktop();
      final (transport, _) = await _open(tester, desktop);
      expect(find.byKey(const ValueKey('pill-activity')), findsNothing);
      desktop.json = {...desktop.json, 'live': {'isStreaming': true}};
      transport.emit(_news('agent_input_started'));
      await _rest(tester, 250);
      expect(find.text('Thinking…'), findsOneWidget);
      expect(find.byKey(const ValueKey('composer-halo')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    test('tools read as Desktop names them', () {
      String say(String? tool, {String? agent}) {
        final a = agentActivity(tool, agent: agent);
        return a.values.entries.fold(a.key, (s, e) => s.replaceAll('{${e.key}}', '${e.value}'));
      }

      expect(say(null), 'Thinking…');
      expect([for (final t in ['Bash', 'Read', 'Grep', 'Edit', 'WebSearch', 'TodoWrite']) say(t)], ['Terminal', 'Reading', 'Searching', 'Editing', 'Web', 'Working']);
      expect([for (final t in ['mcp__specrails__specrails_specs', 'mcp__specrails__specrails_runs', 'mcp__specrails__specrails_overview', 'mcp__linear__list_issues']) say(t)], ['Specs', 'Rails', 'Reading', 'MCP · list_issues']);
      // Codex's own names.
      expect([for (final t in ['commandExecution', 'fileChange', 'webSearch', 'specrails.specrails_specs']) say(t)], ['Terminal', 'Editing', 'Web', 'Specs']);
      expect(say('Task', agent: 'Check the API'), 'Agent · Check the API');
    });

    test('elapsed times read short', () {
      expect([12, 185, 3840].map((s) => shortDuration(Duration(seconds: s))), ['12s', '3m 5s', '1h 4m']);
    });
  });

  testWidgets('a message sent out of reach waits, and goes once when the link is back', (tester) async {
    final desktop = _Desktop()..sendError = MissionRequestException(0, 'offline');
    final (transport, manager) = await _open(tester, desktop);
    transport.emitState(PeerState.closed);
    await _rest(tester, 200);
    await tester.enterText(find.byKey(const ValueKey('mission-composer')), 'Ship it');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mission-send')));
    await _rest(tester, 400);
    expect(find.text('Ship it'), findsOneWidget);
    expect(find.text('Goes out when the connection is back'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('mission-composer'))).controller!.text, isEmpty, reason: 'the box is free for the next message');
    desktop.sendError = null;
    manager.adopt(FakeTransport());
    await _rest(tester);
    expect(desktop.sends.toSet(), hasLength(1), reason: 'the same id: Desktop takes it once');
    expect(desktop.sends.length, 2);
    expect(find.text('Goes out when the connection is back'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
