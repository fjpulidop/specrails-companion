import 'dart:async';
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
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'package:specrails_companion/features/missions/agent_activity.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';
import 'package:specrails_companion/features/missions/status_pills.dart';
import 'package:specrails_companion/widgets/action_dock.dart';
import 'connection_manager_test.dart' show FakeTransport;
import 'support/test_clock.dart';

/// A Desktop that draws the whole mission screen in one read.
class _Desktop extends MissionRepository {
  _Desktop() : super(RpcChannel((_) {}));
  Map<String, dynamic> json = {
    'snapshotId': 's1',
    'conversation': {'id': 'm', 'title': 'Checkout', 'provider': 'claude'},
    'messages': [
      {'id': 'u1', 'role': 'user', 'content': 'Set up the shop'},
      {'id': 'a1', 'role': 'assistant', 'content': 'Here is the plan for its repositories.'},
    ],
    'live': {'isStreaming': false},
    'cards': <Map<String, dynamic>>[],
  };
  bool allowNetwork = false, readsSpecs = false;
  List<McpOffer> offers = const [];
  int reads = 0;
  Duration? slow;
  final sends = <String>[];

  /// The message that each one was said to answer.
  final answered = <String?>[];
  Object? sendError;

  @override
  Future<MobileCapabilities> capabilities() async => MobileCapabilities(version: 3, missions: true, control: true, processes: true, mcp: {
    'specrails_missions': {'get', 'card_decide', 'subagents_stop', if (allowNetwork) 'network_wait'},
    if (readsSpecs) 'specrails_specs': {'record'},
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
    return MissionSnapshot.fromJson(now, offers: offers);
  }

  @override
  Future<void> send(String pid, String cid, String text, String queueId, {String? mode, List<String> attachmentIds = const [], String? questionId}) async {
    sends.add(queueId);
    answered.add(questionId);
    if (sendError != null) throw sendError!;
  }
}

/// Desktop's tools, answering what each test scripts.
class _Tools extends McpClient {
  _Tools(this.answer) : super(RpcChannel((_) {}), language: () => 'en');
  final Map<String, dynamic> Function(String tool, Map<String, dynamic> args) answer;
  final calls = <Map<String, dynamic>>[];

  /// The answer to what is asked from now on waits for this.
  Completer<void>? held;
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    await held?.future;
    return McpEnvelope.fromJson(answer(tool, args), tool: tool);
  }
}

Map<String, dynamic> _ok([Map<String, dynamic> data = const {}, Map<String, dynamic> state = const {}]) => {'v': 2, 'ok': true, 'summary': '', 'data': data, 'state': state};

Future<(FakeTransport, ConnectionManager)> _open(WidgetTester tester, _Desktop desktop, {_Tools? tools, List<Override> also = const []}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(700, 1600);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  useTestClock(tester);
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
  testWidgets('the dock answers only the latest options and leaves the composer draft alone', (tester) async {
    final desktop = _Desktop();
    desktop.json['messages'] = [
      {'id': 'a1', 'role': 'assistant', 'content': 'Where?\n```options\n["North","South"]\n```'},
    ];
    final (transport, _) = await _open(tester, desktop);
    final field = find.byKey(const ValueKey('mission-composer'));
    await tester.enterText(field, 'My draft');
    await _rest(tester);
    expect(find.byKey(const ValueKey('dock-summary')), findsOneWidget);
    desktop.json['messages'] = [
      ...desktop.json['messages'] as List,
      {'id': 'u1', 'role': 'user', 'content': 'North'},
    ];
    await tester.tap(find.widgetWithText(OutlinedButton, 'North'));
    await _rest(tester);
    expect(desktop.sends, hasLength(1));
    transport.emit(_news('agent_done'));
    await _rest(tester);
    expect(find.text('South'), findsNothing);
    expect(tester.widget<TextField>(field).controller!.text, 'My draft');
    await tester.pumpWidget(const SizedBox());
  });

  group('its Spec', () {
    late String? state;
    // The one of the mission; none once it is over.
    final spec = missionSpecProvider.overrideWith((ref, key) async => state == null ? null : SpecSummary.fromJson({'id': 7, 'state': state, 'title': 'Taxes', 'conversationId': 'm'}));
    Future<void> goesOn(WidgetTester tester, String? to) async {
      state = to;
      ProviderScope.containerOf(tester.element(find.byType(MissionsScreen))).invalidate(missionSpecProvider);
      await _rest(tester);
    }

    testWidgets('given out and closed from its own screen, what its agent asked about that is asked no more', (tester) async {
      Map<String, dynamic> asks(bool pending) => {'id': 'a1:options:0', 'kind': 'options', 'messageId': 'a1', 'pending': pending, 'data': {'options': ['Yes, deliver it', 'Not yet']}};
      final desktop = _Desktop();
      desktop.json = {
        ...desktop.json,
        'messages': [{'id': 'a1', 'role': 'assistant', 'content': 'Shall I deliver it?\n```options\n["Yes, deliver it","Not yet"]\n```'}],
        'cards': [asks(true)],
      };
      state = 'building';
      await _open(tester, desktop, also: [spec]);
      expect(find.widgetWithText(OutlinedButton, 'Yes, deliver it'), findsOneWidget);
      // Nothing is said in the mission of what they do on another screen.
      desktop.json = {...desktop.json, 'cards': [asks(false)]};
      await goesOn(tester, null);
      expect(find.widgetWithText(OutlinedButton, 'Yes, deliver it'), findsNothing);
      expect(find.byKey(const ValueKey('dock-summary')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is read again as the plan of its agent moves, and not for anything else that is done', (tester) async {
      var step = 1, reads = 0;
      Map<String, dynamic> plan(int at) => {'steps': [for (var i = 1; i < 4; i++) {'content': 'Step $i', 'status': i < at ? 'completed' : i == at ? 'in_progress' : 'pending'}]};
      final standing = specStandingProvider.overrideWith((ref, key) async {
        reads++;
        return SpecStanding.fromJson({
          'record': {'id': 7, 'state': 'building', 'mode': 'live', 'title': 'Taxes'}, 'summary': {'id': 7, 'state': 'building', 'criteria': {'total': 9, 'proven': 0}},
          'gaps': [{'kind': 'review'}], 'usage': {'workedMs': 60000, 'turns': 0, 'turnLive': true, 'step': {'number': step, 'of': 3, 'text': 'Step $step'}},
        });
      });
      final desktop = _Desktop()..readsSpecs = true;
      desktop.json = {...desktop.json, 'plan': plan(1)};
      state = 'building';
      final (transport, _) = await _open(tester, desktop, also: [spec, standing, specChainsProvider.overrideWith((ref, pid) async => const <SpecChain>[]), specSummariesProvider.overrideWith((ref, pid) async => const <int, SpecSummary>{})]);
      expect(find.textContaining('step 1 of 3'), findsOneWidget);
      step = 2;
      desktop.json = {...desktop.json, 'plan': plan(2)};
      transport.emit(_news('agent_system_row', {'plan': plan(2)}));
      await _rest(tester);
      expect(find.textContaining('step 2 of 3'), findsOneWidget);
      final before = reads;
      transport.emit(_news('agent_system_row', {'plan': plan(2)}));
      await _rest(tester);
      expect(reads, before);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('has one way to it: the row that says how it is, or the offer of Desktop once it is not there', (tester) async {
      final chains = specChainsProvider.overrideWith((ref, pid) async => const <SpecChain>[]), standing = specStandingProvider.overrideWith((ref, key) => Completer<SpecStanding>().future), desktop = _Desktop()
        ..readsSpecs = true
        ..offers = const [McpOffer(id: 'spec', label: 'Open its Spec', tool: 'specrails_specs', tier: 'read', args: {'action': 'record', 'ref': 'spec:shop/7', 'options': {'op': 'state'}})];
      state = 'building';
      await _open(tester, desktop, also: [spec, chains, standing, specSummariesProvider.overrideWith((ref, pid) async => const <int, SpecSummary>{})]);
      expect([tester.any(find.byKey(const ValueKey('pill-spec'))), tester.any(find.text('Open its Spec'))], [true, false]);
      await goesOn(tester, null);
      expect([tester.any(find.byKey(const ValueKey('pill-spec'))), tester.any(find.text('Open its Spec'))], [false, true]);
      await tester.pumpWidget(const SizedBox());
    });
  });

  for (final (size, near, far) in const [(Size(390, 844), 180.0, 320.0), (Size(844, 390), 60.0, 160.0)]) {
    testWidgets('${size.width.toInt()} × ${size.height.toInt()}: what is asked makes room for what is read far from the end, and is back there', (tester) async {
      final desktop = _Desktop();
      desktop.json['messages'] = [
        for (var i = 0; i < 40; i++) {'id': 'u$i', 'role': 'user', 'content': 'What the shop sells, part $i'},
        {'id': 'a1', 'role': 'assistant', 'content': 'Where is it?\n```options\n["North","South"]\n```'},
      ];
      await _open(tester, desktop);
      tester.view.physicalSize = size;
      await _rest(tester);
      final north = find.widgetWithText(OutlinedButton, 'North'), summary = find.byKey(const ValueKey('dock-summary')), asked = find.text('Where is it?');
      // Through what is seen of the conversation, slowly: it stays where the finger leaves it.
      Future<void> read(double by) async {
        await tester.timedDragFrom(Offset(size.width / 2, size.height * .2), Offset(0, by), const Duration(seconds: 1));
        await _rest(tester);
      }

      bool isOpen() => north.hitTestable().evaluate().isNotEmpty;
      expect(isOpen(), isTrue);
      await read(near);
      expect(isOpen(), isTrue, reason: 'a little way up');
      await read(far - near);
      expect(isOpen(), isFalse, reason: 'far from the end');
      expect(summary.hitTestable(), findsOneWidget);
      await read(-far);
      expect(isOpen(), isTrue, reason: 'back at the end');
      expect(tester.getRect(asked).bottom, lessThanOrEqualTo(tester.getRect(find.byType(ActionDock)).top));
      await read(far);
      expect(isOpen(), isFalse);
      await tester.tap(find.byKey(const ValueKey('jump-to-latest')));
      await _rest(tester);
      expect(isOpen(), isTrue, reason: 'taken to the end');
      // Folded with a press, it is so until they open it.
      await tester.tap(summary);
      await _rest(tester);
      await read(far);
      await read(-far * 1.5);
      expect(isOpen(), isFalse);
      await tester.tap(summary);
      await _rest(tester);
      expect(isOpen(), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a timeout keeps the quick reply id only for the same question', (tester) async {
    final desktop = _Desktop()..sendError = MissionRequestException(504, 'timeout');
    Map<String, String> question(String id) => {
      'id': id, 'role': 'assistant', 'content': 'Continue?\n```options\n["Yes","No"]\n```',
    };
    desktop.json['messages'] = [question('a1')];
    final (transport, _) = await _open(tester, desktop);
    final yes = find.widgetWithText(OutlinedButton, 'Yes');
    await tester.tap(yes);
    await _rest(tester, 5000);
    await tester.tap(yes);
    await _rest(tester, 5000);
    expect(desktop.sends, hasLength(2));
    expect(desktop.sends[1], desktop.sends.first);

    desktop.sendError = null;
    desktop.json['messages'] = [
      question('a1'),
      {'id': 'u1', 'role': 'user', 'content': 'Yes'},
      question('a2'),
    ];
    transport.emit(_news('agent_done'));
    await _rest(tester);
    await tester.tap(yes);
    await _rest(tester);
    expect(desktop.sends, hasLength(3));
    expect(desktop.sends.last, isNot(desktop.sends.first));
    // With another question by then, Desktop would not take it.
    expect(desktop.answered, ['a1', 'a1', 'a2']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a quick reply that timed out cannot be retried after a remote answer', (tester) async {
    final desktop = _Desktop()..sendError = MissionRequestException(504, 'timeout');
    desktop.json['messages'] = [
      {'id': 'a1', 'role': 'assistant', 'content': 'Where?\n```options\n["North","South"]\n```'},
    ];
    final (transport, _) = await _open(tester, desktop);
    final field = find.byKey(const ValueKey('mission-composer'));
    await tester.enterText(field, 'My draft');
    await tester.tap(find.widgetWithText(OutlinedButton, 'North'));
    await _rest(tester);
    expect(desktop.sends, hasLength(1));
    expect(find.widgetWithText(OutlinedButton, 'North'), findsOneWidget);
    desktop.json['messages'] = [
      ...desktop.json['messages'] as List,
      {'id': 'u1', 'role': 'user', 'content': 'South'},
    ];
    transport.emit(_news('agent_done'));
    await _rest(tester);
    expect(find.byKey(const ValueKey('mission-retry')), findsNothing);
    expect(find.byKey(const ValueKey('dock-summary')), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'North'), findsNothing);
    expect(tester.widget<TextField>(field).controller!.text, 'My draft');
    expect(desktop.sends, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed turn replaces live activity with its reason and no invented retry', (tester) async {
    final desktop = _Desktop();
    desktop.json['live'] = {'isStreaming':true, 'tool':'Read'};
    final (transport, _) = await _open(tester, desktop);
    expect(find.text('Reading'), findsOneWidget);
    desktop.json['live'] = {};
    desktop.json['messages'] = [
      {'id':'a2','role':'assistant','delivery_status':'failed','content':'Tool unavailable'},
    ];
    transport.emit(_news('agent_done'));
    await _rest(tester);
    expect(find.text('Reading'), findsNothing);
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('Tool unavailable'), findsWidgets);
    expect(find.byKey(const ValueKey('mission-retry')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a retry must be offered for this mission and permitted by the phone', (tester) async {
    final desktop = _Desktop();
    desktop.json['messages'] = [
      {'id':'a2','role':'assistant','delivery_status':'failed','content':''},
    ];
    McpOffer retry(String ref, {bool off = false}) => McpOffer(id: 'retry', label: 'Retry turn', tool: 'specrails_missions',
      args: {'action': 'network_wait', 'ref': ref, 'options': {'op': 'resume'}}, off: off);
    desktop.allowNetwork = true;
    desktop.offers = [retry('mission:other'), retry('mission:m', off: true)];
    final tools = _Tools((_, _) => _ok());
    final (transport, _) = await _open(tester, desktop, tools: tools);
    expect(find.text('unknown'), findsOneWidget);
    expect(find.text('Retry turn'), findsNothing);
    desktop.offers = [retry('mission:m')];
    transport.emit(_news('agent_done'));
    await _rest(tester);
    await tester.tap(find.text('Retry turn'));
    await _rest(tester);
    expect(tools.calls.where((o) => o['action'] == 'network_wait').single, containsPair('ref', 'mission:m'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a valid retry without the mobile capability is hidden', (tester) async {
    final desktop = _Desktop();
    desktop.json['messages'] = [{'id':'a2','role':'assistant','delivery_status':'failed','content':'Failure'}];
    desktop.offers = const [McpOffer(id:'retry', label:'Retry turn', tool:'specrails_missions', args:{'ref':'mission:m','action':'network_wait'})];
    await _open(tester, desktop);
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('Retry turn'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a withdrawn retry cannot be replayed after a refusal', (tester) async {
    final desktop = _Desktop()..allowNetwork = true;
    desktop.json['messages'] = [{'id':'a2','role':'assistant','delivery_status':'failed','content':'Failure'}];
    desktop.offers = const [McpOffer(id:'retry', label:'Retry turn', tool:'specrails_missions', args:{'ref':'mission:m','action':'network_wait'})];
    final tools = _Tools((_, args) {
      desktop.offers = [];
      return {'v':2,'ok':false,'summary':'Expired','error':{'code':'conflict'}};
    });
    await _open(tester, desktop, tools:tools);
    await tester.tap(find.text('Retry turn'));
    await _rest(tester);
    expect(find.text('Retry turn'), findsNothing);
    expect(find.byKey(const ValueKey('mission-retry')), findsNothing);
    expect(tools.calls.where((o) => o['action']=='network_wait'), hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a slow read cannot rewind a newer tool event', (tester) async {
    final desktop = _Desktop();
    desktop.json['live'] = {'isStreaming':true, 'tool':'Bash'};
    final (transport, _) = await _open(tester, desktop);
    desktop.slow = const Duration(milliseconds:900);
    transport.emit(_news('agent_system_row'));
    await _rest(tester, 500);
    transport.emit(_news('agent_tool', {'tool':'Grep'}));
    await _rest(tester, 1000);
    expect(find.text('Searching'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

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
          {'id': 't', 'role': 'system', 'content': '', 'card': {'kind': 'usage-limit', 'provider': 'claude'}},
          // A card of before (a delivery) is no longer drawn.
          {'id': 'd', 'role': 'system', 'content': '', 'card': {'kind': 'pr_decision', 'decision': 'on_review', 'ticketIds': [12]}},
        ],
      };
      transport.emit(_news('agent_system_row'));
      await _rest(tester);
      expect(find.text('Claude usage limit reached'), findsOneWidget);
      expect(find.text('Implementation'), findsNothing);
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

  Map<String, dynamic> card(String kind, {bool pending = true, List<String> decisions = const [], String? decided, Map<String, dynamic> data = const {}}) =>
      {'id': 'a1:$kind:0', 'kind': kind, 'messageId': 'a1', 'pending': pending, 'decisions': decisions, 'decided': ?decided, 'data': data};
  const plan = {'project': {'name': 'Shop'}, 'repositories': [{'name': 'web'}]};

  testWidgets('an approval resolved elsewhere has no stale retry after failure', (tester) async {
    final desktop = _Desktop();
    desktop.json['cards'] = [card('workspace-plan', decisions: ['approve'], data: plan)];
    final tools = _Tools((_, args) {
      desktop.json['cards'] = [];
      return {'v':2,'ok':false,'summary':'Expired','error':{'code':'conflict'}};
    });
    await _open(tester, desktop, tools:tools);
    await tester.tap(find.text('Approve the plan'));
    await _rest(tester);
    expect(find.text('Approve the plan'), findsNothing);
    expect(find.byKey(const ValueKey('mission-retry')), findsNothing);
    expect(find.byKey(const ValueKey('dock-summary')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('what is decided says that it is being done, and what was lost with the link is told only when it still waits', (tester) async {
    const lost = {'v': 2, 'ok': false, 'summary': 'Desktop is unreachable. Retry when connected.', 'error': {'code': 'offline'}};
    for (final wasTaken in [true, false]) {
      final desktop = _Desktop();
      desktop.json = {...desktop.json, 'cards': [card('workspace-plan', decisions: ['approve', 'dismiss'], data: plan)]};
      final tools = _Tools((_, args) {
        if (wasTaken) desktop.json = {...desktop.json, 'cards': [card('workspace-plan', pending: false, decided: 'accepted', data: plan)]};
        return lost;
      });
      await _open(tester, desktop, tools: tools);
      tools.held = Completer();
      Finder move(String label) => find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton));
      expect(tester.widget(move('Approve the plan')), isA<FilledButton>());
      await tester.tap(find.text('Approve the plan'));
      await _rest(tester);
      expect(find.descendant(of: move('Approve the plan'), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      expect(find.descendant(of: move('Dismiss'), matching: find.byType(CircularProgressIndicator)), findsNothing);
      expect(tester.widget<TextButton>(move('Dismiss')).onPressed, isNull);
      tools.held!.complete();
      await _rest(tester);
      expect(find.byType(SnackBar), wasTaken ? findsNothing : findsOneWidget);
      expect(find.text('Approve the plan'), wasTaken ? findsNothing : findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('why a decision was refused is said whole, for as long as it takes to read', (tester) async {
    final why = 'This plan cannot be set up as chosen: ${'web is blocked, and nobody knows whether it is public. ' * 5}Untick it.';
    final desktop = _Desktop();
    desktop.json = {...desktop.json, 'cards': [card('workspace-plan', decisions: ['approve', 'dismiss'], data: plan)]};
    final tools = _Tools((_, _) => {'v': 2, 'ok': false, 'summary': 'specrails_missions(card_decide): ${why.substring(0, 199)}…', 'error': {'code': 'conflict', 'message': why}});
    await _open(tester, desktop, tools: tools);
    await tester.tap(find.text('Approve the plan'));
    await _rest(tester);
    expect(find.text(why), findsOneWidget);
    expect(tester.widget<SnackBar>(find.byType(SnackBar)).duration.inSeconds, greaterThan(why.length ~/ 40));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a workspace plan is decided on its card, and what became of it shows there', (tester) async {
    final desktop = _Desktop();
    desktop.json = {...desktop.json, 'cards': [card('workspace-plan', decisions: ['approve', 'dismiss'], data: plan)]};
    final tools = _Tools((tool, args) {
      if (tool == 'specrails_missions' && args['action'] == 'card_decide') {
        desktop.json = {...desktop.json, 'cards': [card('workspace-plan', pending: false, decided: 'accepted', data: plan)]};
      }
      return _ok({'items': []});
    });
    await _open(tester, desktop, tools: tools);
    expect(find.text('Workspace plan'), findsOneWidget);
    await tester.tap(find.text('Approve the plan'));
    await _rest(tester);
    final decided = tools.calls.where((c) => c['action'] == 'card_decide').single;
    expect((decided['cardId'], decided['decision']), ('a1:workspace-plan:0', 'approve'));
    expect(find.text('Approve the plan'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('what the agent leaves for an hour is accepted on its card in the conversation, and stays said there', (tester) async {
    final desktop = _Desktop(), at = DateTime(2027, 1, 1, 23, 30);
    desktop.json = {
      ...desktop.json,
      'messages': [{'id': 'a1', 'role': 'assistant', 'content': 'Tonight, then.\n\n```schedule-plan\n{"specs":["#54"],"at":"23:30"}\n```'}],
      'cards': [card('schedule-plan', decisions: ['approve', 'dismiss'], data: {'specs': ['#54']})],
    };
    final tools = _Tools((tool, args) {
      if (args['action'] != 'card_decide') return _ok({'items': []});
      if (args['confirm'] != null) {
        desktop.json = {...desktop.json, 'cards': [card('schedule-plan', pending: false, decided: 'accepted', data: {'result': {'startsAt': at.toUtc().toIso8601String()}})]};
        return _ok();
      }
      return {
        'v': 2, 'ok': false, 'summary': '', //
        'error': {
          'code': 'confirmation_required', 'confirmToken': 't', 'resend': {'tool': tool, 'args': args}, //
          'preview': {'effect': 'It starts tonight.', 'card': {'count': 1, 'rows': [{'ref': 'spec:shop/54', 'title': 'Filter orders', 'line': '4 criteria'}], 'where': 'Tonight, 23:30'}},
        },
      };
    });
    await _open(tester, desktop, tools: tools);
    expect(find.text('#54 Filter orders'), findsOneWidget);
    expect(find.textContaining('"specs"'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('schedule-plan-accept')));
    await _rest(tester);
    expect(tools.calls.where((c) => c['action'] == 'card_decide').last, allOf(containsPair('cardId', 'a1:schedule-plan:0'), containsPair('confirm', 't')));
    expect(find.textContaining('Scheduled for'), findsOneWidget);
    expect(find.byKey(const ValueKey('schedule-plan-accept')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on an older Desktop, which tells its cards apart from the conversation, a plan is decided the same way', (tester) async {
    final desktop = _Desktop();
    desktop.json = {...desktop.json}..remove('cards')..remove('snapshotId');
    var cards = [card('workspace-plan', decisions: ['approve', 'dismiss'], data: plan)..remove('pending')];
    final tools = _Tools((tool, args) {
      if (tool == 'specrails_missions' && args['action'] == 'card_decide') cards = [];
      if (tool == 'specrails_missions' && args['action'] == 'get') {
        return _ok({'pendingCards': [for (final c in cards) {...c}..remove('data')], 'cards': cards});
      }
      return _ok({'items': []});
    });
    await _open(tester, desktop, tools: tools);
    expect(tools.calls.firstWhere((c) => c['action'] == 'get')['fields'], ['cards']);
    await tester.tap(find.text('Dismiss'));
    await _rest(tester);
    expect(tools.calls.where((c) => c['action'] == 'card_decide').single, containsPair('decision', 'dismiss'));
    expect(find.text('Approve the plan'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  group('a card asks before it acts', () {
    Map<String, dynamic> held(String token, String effect, {String code = 'confirmation_required'}) =>
        {'v': 2, 'ok': false, 'summary': 'Confirm', 'error': {'code': code, 'confirmToken': token, 'preview': {'effect': effect, 'reversible': true}, 'resend': {'tool': 'specrails_missions', 'args': {'action': 'card_decide', 'cardId': 'a1:workspace-plan:0', 'decision': 'approve'}}}};
    _Desktop draft() {
      final desktop = _Desktop();
      desktop.json = {...desktop.json, 'cards': [{'id': 'a1:workspace-plan:0', 'kind': 'workspace-plan', 'messageId': 'a1', 'pending': true, 'decisions': ['approve'], 'data': plan}]};
      return desktop;
    }

    testWidgets('what changed on Desktop meanwhile is asked again, not thrown as an error', (tester) async {
      final tools = _Tools((_, args) => switch (args['confirm']) {
        null => held('one', 'Clones web into the shop.'),
        'one' => held('two', 'Clones web and api into the shop.', code: 'stale'),
        _ => _ok(),
      });
      await _open(tester, draft(), tools: tools);
      await tester.tap(find.text('Approve the plan'));
      await _rest(tester, 600);
      await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
      await _rest(tester, 600);
      expect(find.text('Clones web and api into the shop.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
      await _rest(tester);
      expect(tools.calls.last, containsPair('confirm', 'two'));
      expect(find.byKey(const ValueKey('mcp-confirm-sheet')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a refusal is said in Desktop\'s words for a person, where the card is', (tester) async {
      final tools = _Tools((_, _) => {'v': 2, 'ok': false, 'summary': 'specrails_missions(card_decide): The folder web already exists.', 'error': {'code': 'conflict', 'message': 'The folder web already exists.'}});
      await _open(tester, draft(), tools: tools);
      await tester.tap(find.text('Approve the plan'));
      await _rest(tester, 600);
      expect(find.textContaining('The folder web already exists.'), findsOneWidget);
      expect(find.textContaining('specrails_missions('), findsNothing);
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
    testWidgets('with the phone on its side its line and the pills share one, and the conversation has the other', (tester) async {
      final desktop = _Desktop();
      desktop.json = {
        ...desktop.json,
        'live': {'isStreaming': true, 'tool': 'Bash'},
        'plan': {'title': 'Ship it', 'steps': [{'content': 'Read the code', 'status': 'completed'}, {'content': 'Write the fix', 'status': 'in_progress'}]},
      };
      await _open(tester, desktop);
      Rect line() => tester.getRect(find.byKey(const ValueKey('dock-summary')));
      Rect pills() => tester.getRect(find.byKey(const ValueKey('mission-status')));
      expect(pills().top, greaterThanOrEqualTo(line().bottom));
      tester.view.physicalSize = const Size(844, 390);
      await _rest(tester, 500);
      expect(pills().left, greaterThanOrEqualTo(line().right));
      expect(pills().center.dy, closeTo(line().center.dy, 4));
      expect(find.text('1/2').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('nothing of a mission is under the notch of a phone on its side', (tester) async {
      void turn(double notch) {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.padding = tester.view.viewPadding = FakeViewPadding(left: notch, right: notch, bottom: 21);
      }

      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      final desktop = _Desktop();
      desktop.json = {
        ...desktop.json,
        'conversation': {'id': 'm', 'title': 'Checkout', 'provider': 'claude', 'elsewhere': {'name': 'Laptop'}},
        'messages': [{'id': 'a1', 'role': 'assistant', 'content': 'It is done.'}],
        'live': {'isStreaming': true, 'tool': 'Bash'},
        'plan': {'title': 'Ship it', 'steps': [{'content': 'Read the code', 'status': 'completed'}]},
      };
      final (transport, _) = await _open(tester, desktop);
      turn(59);
      await _rest(tester, 500);
      final strip = find.textContaining('Laptop').first;
      for (final part in [strip, find.text('It is done.'), find.byKey(const ValueKey('dock-summary')), find.byKey(const ValueKey('mission-status')), find.byKey(const ValueKey('mission-held'))]) {
        final place = tester.getRect(part);
        expect(place.left, greaterThanOrEqualTo(59), reason: '$part');
        expect(place.right, lessThanOrEqualTo(844 - 59), reason: '$part');
      }
      // The colour of what is said under the title goes from edge to edge.
      expect(tester.getRect(find.ancestor(of: strip, matching: find.byType(Material)).first), isA<Rect>().having((r) => (r.left, r.right), 'edges', (0, 844)));
      desktop.json = {...desktop.json, 'conversation': {'id': 'm', 'title': 'Checkout', 'provider': 'claude'}};
      transport.emit(_news('updated'));
      await _rest(tester, 1500);
      final box = tester.getRect(find.byType(TextField));
      expect(box.left, greaterThanOrEqualTo(59));
      expect(box.right, lessThanOrEqualTo(844 - 59));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('on the narrowest phone a pill ends inside its row', (tester) async {
      final desktop = _Desktop();
      desktop.json = {
        ...desktop.json,
        'plan': {'title': 'Ship it', 'steps': [for (var i = 0; i < 12; i++) {'content': 'Step $i', 'status': 'blocked'}]},
      };
      await _open(tester, desktop);
      tester.view.physicalSize = const Size(320, 568);
      await _rest(tester, 500);
      expect(tester.getRect(find.byKey(const ValueKey('pill-plan'))).right, lessThanOrEqualTo(320 - 14));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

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
      String say(String? tool, {String? kind, String? agent}) {
        final a = agentActivity(tool, kind: kind, agent: agent);
        return a.values.entries.fold(a.key, (s, e) => s.replaceAll('{${e.key}}', '${e.value}'));
      }

      expect(say(null), 'Thinking…');
      expect([for (final t in ['Bash', 'Read', 'Grep', 'Edit', 'WebSearch', 'TodoWrite']) say(t)], ['Terminal', 'Reading', 'Searching', 'Editing', 'Web', 'Working']);
      expect([for (final t in ['mcp__specrails__specrails_specs', 'mcp__specrails__specrails_overview', 'mcp__linear__list_issues']) say(t)], ['Specs', 'Reading', 'MCP · list_issues']);
      // Codex's own names.
      expect([for (final t in ['commandExecution', 'fileChange', 'webSearch', 'specrails.specrails_specs']) say(t)], ['Terminal', 'Editing', 'Web', 'Specs']);
      expect(say('Task', agent: 'Check the API'), 'Agent · Check the API');
      // What Desktop says that a call does comes before what its name says.
      expect(say('commandExecution', kind: 'search'), 'Searching');
      expect([for (final t in ['specs', 'runs', 'overview', 'inbox']) say('mcp__specrails__specrails_$t', kind: 'app')], ['Specs', 'Rails', 'Reading', 'Specrails']);
      expect([say('mcp__notes__search', kind: 'tool'), say('mcp__', kind: 'tool'), say('SomethingNew', kind: 'tool')], ['MCP · search', 'MCP tool', 'Working']);
    });

    test('elapsed times read short', () {
      expect([12, 185, 3840].map((s) => shortDuration(Duration(seconds: s))), ['12s', '3m 5s', '1h 4m']);
      // To the nearest second, as Desktop does.
      expect([-40, 1499, 1500, 59600, 3599500].map((ms) => shortDuration(Duration(milliseconds: ms))), ['0s', '1s', '2s', '1m 0s', '1h 0m']);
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
