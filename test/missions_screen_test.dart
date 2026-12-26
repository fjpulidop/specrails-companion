import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'connection_manager_test.dart' show FakeTransport;
import 'support/quota_client.dart';
import 'support/test_clock.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';
import 'package:specrails_companion/features/missions/mission_actions.dart' show missionsGone;
import 'package:specrails_companion/widgets/adaptive.dart';
import 'package:specrails_companion/features/missions/mission_protocol.dart';

class _Repository extends MissionRepository {
  _Repository() : super(RpcChannel((_) {}));
  MobileCapabilities caps = const MobileCapabilities(
    version: 2,
    missions: true,
    control: true,
    repositories: true,
    processes: true,
  );
  final sends = <({String text, String id, String? mode})>[];
  final delayed = <String, Completer<MissionSnapshot>>{};
  bool longTranscript = false;
  final gone = <String>{};
  bool failSend = false, failEdit = false, failProcesses = false;
  List<MissionProcess> processList = const [];
  int processCalls = 0;
  String? steered, removed;
  String? createdProvider, createdModel;
  @override
  Future<Map<String, dynamic>> models(String provider, {String? model}) async => {
    'models': [
      {'value': '$provider-custom', 'label': 'Current model'},
    ],
  };
  @override
  Future<String> create(
    String pid, {
    required String provider,
    String? model,
    String? effort,
  }) async {
    createdProvider = provider;
    createdModel = model;
    return 'a';
  }

  int snapshotCalls = 0;
  bool denied = false;
  @override
  Future<MobileCapabilities> capabilities() async => caps;
  @override
  Future<List<Mission>> missions(String pid) async => const [
    Mission(id: 'a', title: 'Mission A', running: true),
    Mission(id: 'b', title: 'Mission B'),
  ];
  @override
  Future<List<ProjectRepositoryInfo>> repositories(String pid) async => const [
    ProjectRepositoryInfo(id: 'web', name: 'Storefront'),
    ProjectRepositoryInfo(id: 'api', name: 'Checkout API'),
  ];
  @override
  Future<MissionSnapshot> snapshot(String pid, String cid, {MissionSnapshot? known}) async {
    snapshotCalls++;
    // A branch of mission a: two copied turns, then its own.
    if (cid == 'fork') {
      return const MissionSnapshot(
        mission: Mission(id: 'fork', title: 'Markets, part 2'),
        forkedFrom: MissionOrigin(mission: 'a', title: 'Christmas markets', after: 'c2'),
        messages: [
          MissionMessage(id: 'c1', role: 'user', content: 'Which markets are open?'),
          MissionMessage(id: 'c2', role: 'assistant', content: 'Plaza de la Reina until 21:00.'),
          MissionMessage(id: 'n1', role: 'user', content: 'And with a toddler?'),
        ],
      );
    }
    if (denied) {
      throw MissionRequestException(
        403,
        'Missions require all-projects access',
      );
    }
    if (gone.contains(cid)) throw MissionRequestException(404, 'Unknown conversation');
    if (delayed[cid] case final pending?) return pending.future;
    return value(cid);
  }

  String activeProvider = 'claude';
  String streamingText = '';
  List<McpOffer> offers = const [];
  MissionSnapshot value(String cid) => MissionSnapshot(
    mission: Mission(id: cid, title: 'Mission ${cid.toUpperCase()}', provider: activeProvider),
    running: true,
    offers: offers,
    streamingText: streamingText,
    messages: [
      if (longTranscript)
        ...List.generate(
          20,
          (i) => MissionMessage(
            id: 'history-$i',
            role: 'assistant',
            content: 'History message $i',
          ),
        ),
      MissionMessage(
        id: 'm-$cid',
        role: 'assistant',
        content: 'Answer for $cid',
      ),
    ],
    pending: const [PendingMissionMessage(id: 'q', text: 'Queued revision')],
  );
  @override
  Future<List<MissionProcess>> processes(String pid, String cid) async {
    processCalls++;
    if (failProcesses) throw Exception('Logs unavailable');
    return processList;
  }

  @override
  Future<void> send(
    String pid,
    String cid,
    String text,
    String queueId, {
    String? mode,
    List<String> attachmentIds = const [],
    String? questionId,
  }) async {
    sends.add((text: text, id: queueId, mode: mode));
    if (failSend) throw Exception('Response timed out');
  }

  @override
  Future<void> edit(String pid, String cid, String id, String text) async {
    if (failEdit) throw Exception('Already entered the provider');
  }

  @override
  Future<void> steer(String pid, String cid, String id) async {
    steered = id;
  }

  /// Desktop holds a stop for the person's yes (it cannot be undone).
  String? stopAsked;
  McpConfirmation? confirmed;
  @override
  Future<McpConfirmation?> stopProcess(String pid, String cid, MissionProcess process) async {
    stopAsked = process.id;
    return McpConfirmation(effect: 'Stops ${process.command} (pid ${process.pid}).', irreversible: true, token: 't1', tool: 'specrails_system', resendArgs: const {});
  }

  @override
  Future<void> confirm(McpConfirmation confirmation) async => confirmed = confirmation;

  @override
  Future<void> remove(String pid, String cid, String id) async {
    removed = id;
  }
}

/// Desktop branching a mission: a new one, b2.
class _Branching extends McpClient {
  _Branching() : super(RpcChannel((_) {}), language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add(args);
    return McpEnvelope.fromJson({'ok': true, 'summary': 'Branched.', 'data': {'ref': 'mission:b2', 'from': 'mission:b', 'mode': 'fork'}});
  }
}

Widget app(MissionRepository repository, {String pid = 'p'}) => ProviderScope(
  overrides: [missionRepositoryProvider.overrideWithValue(repository)],
  child: MaterialApp(
    theme: buildAppTheme(),
    home: Scaffold(
      body: MissionsScreen(projectId: pid, projectName: 'Checkout'),
    ),
  ),
);
Future<void> size(WidgetTester tester, Size value) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = value;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Where one is in the open conversation.
ScrollPosition _position(WidgetTester tester) => tester.state<ScrollableState>(find.descendant(of: find.byKey(const ValueKey('mission-conversation')), matching: find.byType(Scrollable)).first).position;

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Lets everything that ends come to its end. Not pumpAndSettle: while the
/// agent works its halo and its live dot never stand still.
Future<void> rest(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('attach and send sit inside the message pill', (tester) async {
    await size(tester, const Size(390, 844));
    final repository = _Repository()
      ..caps = const MobileCapabilities(version: 2, missions: true, control: true, repositories: true, processes: true, mcp: {
        'specrails_missions': {'attach'},
      });
    await tester.pumpWidget(app(repository));
    await settle(tester);
    await tester.tap(find.text('Mission A'));
    await settle(tester);
    final pill = find.byKey(const ValueKey('mission-composer-pill'));
    expect(find.descendant(of: pill, matching: find.byKey(const ValueKey('mission-attach'))), findsOneWidget);
    expect(find.descendant(of: pill, matching: find.byKey(const ValueKey('mission-composer'))), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('mission-composer')), 'Hi');
    await tester.pump();
    expect(find.descendant(of: pill, matching: find.byKey(const ValueKey('mission-send'))), findsOneWidget);

    await rest(tester);
    // Attach and send share one centre line at the pill's foot, and the pill
    // leaves the same room left of attach as right of send.
    final box = tester.getRect(pill);
    final attach = tester.getRect(find.byKey(const ValueKey('mission-attach')));
    final send = tester.getRect(find.byKey(const ValueKey('mission-send')));
    expect(send.size, attach.size);
    expect(send.center.dy, moreOrLessEquals(attach.center.dy, epsilon: 0.5));
    expect(box.bottom - attach.bottom, moreOrLessEquals(attach.left - box.left, epsilon: 0.5));
    expect(box.right - send.right, moreOrLessEquals(attach.left - box.left, epsilon: 0.5));
  });

  testWidgets(
    'sending follows the latest message without pulling readers down later',
    (tester) async {
      await size(tester, const Size(390, 844));
      final repository = _Repository()..longTranscript = true;
      await tester.pumpWidget(app(repository));
      await settle(tester);
      await tester.tap(find.text('Mission A'));
      await settle(tester);
      final list = find.byKey(const ValueKey('mission-conversation'));
      await rest(tester);
      expect(_position(tester).extentAfter, lessThan(2));
      await tester.enterText(find.byType(TextField).first, 'Next step');
      await tester.pump();
      await tester.tap(find.byTooltip('Queue message'));
      await rest(tester);
      expect(_position(tester).extentAfter, lessThan(2));
      expect(find.byKey(const ValueKey('jump-to-latest')), findsOneWidget);
      await tester.drag(list, const Offset(0, 600));
      await rest(tester);
      final offset = _position(tester).pixels;
      expect(_position(tester).extentAfter, greaterThan(80));
      // Far from the latest message, the jump-down button is live.
      expect(tester.widget<IgnorePointer>(find.ancestor(of: find.byKey(const ValueKey('jump-to-latest')), matching: find.byType(IgnorePointer)).first).ignoring, isFalse);
      await tester.enterText(find.byType(TextField).first, 'Draft');
      await settle(tester);
      expect(_position(tester).pixels, closeTo(offset, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('new mission selects a model from the Desktop catalog', (
    tester,
  ) async {
    await size(tester, const Size(390, 844));
    final repository = _Repository();
    await tester.pumpWidget(app(repository));
    await settle(tester);
    await tester.tap(find.text('New mission'));
    await rest(tester);
    await tester.tap(find.text('Provider default'));
    await rest(tester);
    await tester.tap(find.text('Current model').last);
    await rest(tester);
    await tester.tap(find.text('Create'));
    await rest(tester);
    expect(repository.createdProvider, 'claude');
    expect(repository.createdModel, 'claude-custom');
    // No permission level to pick: live or alone is the person's, on the Spec.
    expect(find.textContaining('Autonomous'), findsNothing);
    expect(find.text('Answer for a'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"+" on the board of the project opens its New mission sheet, once', (tester) async {
    await size(tester, const Size(390, 844));
    final repository = _Repository();
    await tester.pumpWidget(app(repository));
    await settle(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(MissionsScreen)));
    container.read(newMissionRequestProvider.notifier).request('other-project');
    await rest(tester);
    expect(find.text('Create'), findsNothing, reason: 'another project\'s request is not this list\'s');
    container.read(newMissionRequestProvider.notifier).request('p');
    await rest(tester);
    expect(find.text('Create'), findsOneWidget);
    expect(container.read(newMissionRequestProvider), isNull, reason: 'taken: it does not open again');
    await tester.tap(find.text('Create'));
    await rest(tester);
    expect(repository.createdProvider, 'claude');
  });

  testWidgets(
    'phone shows repository context and queues retries with one stable input identity',
    (tester) async {
      await size(tester, const Size(390, 844));
      final repository = _Repository()..failSend = true;
      await tester.pumpWidget(app(repository));
      await settle(tester);
      expect(find.text('2 repositories · one shared backlog'), findsOneWidget);
      await tester.tap(find.text('Mission A'));
      await settle(tester);
      // Phones open the chat as its own screen; the repositories live in the
      // mission's details (tap the title), not above the conversation.
      expect(find.text('Storefront'), findsNothing);
      await tester.tap(find.descendant(of: find.byType(AppNavBar), matching: find.text('Mission A')));
      await settle(tester);
      expect(find.text('Storefront'), findsOneWidget);
      expect(find.text('Checkout API'), findsWidgets);
      await tester.tapAt(const Offset(195, 60));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Storefront'), findsNothing, reason: 'the details sheet closed');
      await tester.enterText(
        find.byKey(const ValueKey('mission-composer')),
        'Implement #17',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Queue message'));
      await settle(tester);
      // The failure is told in plain words in the chat, with a way to try again.
      expect(find.text('Desktop took too long to answer. Try again.'), findsOneWidget);
      expect(find.byKey(const ValueKey('mission-retry')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('mission-composer')))
            .controller!
            .text,
        'Implement #17',
      );
      repository.failSend = false;
      await tester.tap(find.byKey(const ValueKey('mission-retry')));
      await settle(tester);
      expect(repository.sends, hasLength(2));
      expect(repository.sends[0].id, repository.sends[1].id);
      expect(repository.sends.last.mode, isNull, reason: 'until they choose, Desktop decides how it arrives');
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('mission-composer')))
            .controller!
            .text,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('what is written while the agent works arrives as Desktop would take it, until they choose', (tester) async {
    await size(tester, const Size(390, 844));
    final repository = _Repository()..offers = const [McpOffer(id: 'send', label: 'Message', tool: 'specrails_missions', args: {'action': 'send', 'ref': 'mission:a', 'options': {'deliveryMode': 'steer'}})];
    await tester.pumpWidget(app(repository));
    await settle(tester);
    await tester.tap(find.text('Mission A'));
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('mission-composer')), 'Use the blue one');
    await tester.pump();
    expect(tester.widget<SegmentedButton<String>>(find.byKey(const ValueKey('follow-up-mode'))).selected, {'steer'});
    await tester.tap(find.byTooltip('Send message'));
    await settle(tester);
    expect(repository.sends.last.mode, isNull);
    await tester.enterText(find.byKey(const ValueKey('mission-composer')), 'And then the tests');
    await tester.pump();
    await tester.tap(find.text('After this turn'));
    await tester.pump();
    await tester.tap(find.byTooltip('Queue message'));
    await settle(tester);
    expect(repository.sends.last.mode, 'queue');
  });
  testWidgets(
    'tablet ignores a late snapshot after switching missions and retains conversation if logs fail',
    (tester) async {
      await size(tester, const Size(1280, 900));
      final repository = _Repository()..failProcesses = true;
      final slow = Completer<MissionSnapshot>();
      repository.delayed['a'] = slow;
      await tester.pumpWidget(app(repository));
      await settle(tester);
      await tester.tap(find.text('Mission A'));
      await settle(tester);
      await tester.tap(find.text('Mission B'));
      await settle(tester);
      expect(find.text('Answer for b'), findsOneWidget);
      slow.complete(repository.value('a'));
      await settle(tester);
      expect(find.text('Answer for a'), findsNothing);
      expect(find.text('Answer for b'), findsOneWidget);
      expect(
        find.textContaining('Process history could not refresh'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('a double tap on a queued message steers it in now', (tester) async {
    await size(tester, const Size(1280, 900));
    final repository = _Repository();
    await tester.pumpWidget(app(repository));
    await settle(tester);
    await tester.tap(find.text('Mission A'));
    await settle(tester);
    final bubble = find.descendant(of: find.byKey(const ValueKey('queued-q')), matching: find.byType(Text)).first;
    await tester.tap(bubble);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(bubble);
    await settle(tester);
    expect(repository.steered, 'q');
    expect(find.text('Steer now'), findsNothing); // no action sheet: it went straight in
  });
  testWidgets(
    'queue edit conflict preserves the revision as a draft, then steer/remove use queue ID',
    (tester) async {
      await size(tester, const Size(1280, 900));
      final repository = _Repository()..failEdit = true;
      await tester.pumpWidget(app(repository));
      await settle(tester);
      await tester.tap(find.text('Mission A'));
      await settle(tester);
      // A queued message is the person's own bubble; a tap offers its actions.
      final queued = find.byKey(const ValueKey('queued-q'));
      await tester.tap(find.descendant(of: queued, matching: find.byType(Text)).first);
      // A single tap waits out the double-tap window (a double tap steers).
      await tester.pump(const Duration(milliseconds: 350));
      await rest(tester);
      await tester.tap(find.text('Edit'));
      await settle(tester);
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Preserve this revision',
      );
      await tester.tap(find.text('Save'));
      await rest(tester);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('mission-composer')))
            .controller!
            .text,
        'Preserve this revision',
      );
      expect(
        find.textContaining('Already entered the provider'),
        findsOneWidget,
      );
      await tester.tap(find.descendant(of: queued, matching: find.byType(Text)).first);
      // A single tap waits out the double-tap window (a double tap steers).
      await tester.pump(const Duration(milliseconds: 350));
      await rest(tester);
      await tester.tap(find.text('Steer now'));
      await settle(tester);
      expect(repository.steered, 'q');
      await tester.tap(find.descendant(of: queued, matching: find.byType(Text)).first);
      // A single tap waits out the double-tap window (a double tap steers).
      await tester.pump(const Duration(milliseconds: 350));
      await rest(tester);
      await tester.tap(find.text('Remove queued message'));
      await settle(tester);
      expect(repository.removed, 'q');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'restricted grants explain unavailable missions and render no transcript or composer',
    (tester) async {
      final repository = _Repository()
        ..caps = const MobileCapabilities(
          reason:
              'Missions require an all-projects device grant. Specs and Rails remain available.',
        );
      await tester.pumpWidget(app(repository));
      await settle(tester);
      expect(find.textContaining('all-projects'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(repository.snapshotCalls, 0);
    },
  );
  testWidgets(
    'reconnect obtains an authoritative snapshot and a revoked grant erases visible mission data',
    (tester) async {
      await size(tester, const Size(1280, 900));
      final repository = _Repository(),
          manager = ConnectionManager(),
          transport = FakeTransport();
      manager.adopt(transport);
      addTearDown(manager.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            missionRepositoryProvider.overrideWithValue(repository),
            connectionManagerProvider.overrideWithValue(manager),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(
              body: MissionsScreen(projectId: 'p', projectName: 'Checkout'),
            ),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Mission A'));
      await settle(tester);
      final before = repository.snapshotCalls;
      transport.emitState(PeerState.closed);
      await settle(tester);
      // A drop that is soon over is not worth a word; one that lasts is.
      expect(find.textContaining('Disconnected'), findsNothing);
      await tester.pump(linkShownAfter);
      await settle(tester);
      expect(find.textContaining('Disconnected'), findsOneWidget);
      transport.emitState(PeerState.connected);
      await settle(tester);
      expect(repository.snapshotCalls, greaterThan(before));
      expect(find.text('Answer for a'), findsOneWidget);
      repository.denied = true;
      transport.emit({
        'type': 'mission.updated',
        'projectId': 'p',
        'conversationId': 'a',
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester);
      expect(find.text('Answer for a'), findsNothing);
      expect(find.byKey(const ValueKey('mission-composer')), findsNothing);
      expect(find.textContaining('all-projects access'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'a running app that announces its LAN address offers Open app, refreshed by process events',
    (tester) async {
      await size(tester, const Size(1280, 900));
      final repository = _Repository(),
          manager = ConnectionManager(),
          transport = FakeTransport();
      manager.adopt(transport);
      addTearDown(manager.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            missionRepositoryProvider.overrideWithValue(repository),
            connectionManagerProvider.overrideWithValue(manager),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(
              body: MissionsScreen(projectId: 'p', projectName: 'Checkout'),
            ),
          ),
        ),
      );
      await settle(tester);
      repository.processList = const [
        MissionProcess(
          id: 'vite',
          pid: 7,
          command: 'npm run dev -- --host',
          status: 'running',
        ),
      ];
      await tester.tap(find.text('Mission A'));
      await settle(tester);
      // The running app is a slim live bar and a system line, not a card in the chat.
      expect(find.byKey(const ValueKey('mission-activity')), findsOneWidget);
      expect(find.byKey(const ValueKey('process-line-vite')), findsOneWidget);
      expect(find.byTooltip('Open app'), findsNothing);

      // Another mission's process event does not refresh this one.
      final calls = repository.processCalls;
      transport.emit({
        'type': 'background_process.updated',
        'projectId': 'p',
        'process': {'chatId': 'b', 'processId': 'other'},
      });
      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester);
      expect(repository.processCalls, calls);

      repository.processList = const [
        MissionProcess(
          id: 'vite',
          pid: 7,
          command: 'npm run dev -- --host',
          status: 'running',
          networkUrls: ['http://192.168.1.20:5173/'],
        ),
      ];
      transport.emit({
        'type': 'background_process.updated',
        'projectId': 'p',
        'process': {'chatId': 'a', 'processId': 'vite'},
      });
      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester);
      expect(repository.processCalls, greaterThan(calls));
      expect(find.textContaining('192.168.1.20:5173'), findsOneWidget, reason: 'the bar names the address');
      await tester.tap(find.byKey(const ValueKey('mission-activity')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('npm run dev -- --host'), findsOneWidget);
      expect(find.byTooltip('Open app'), findsOneWidget);
      expect(find.text('192.168.1.20:5173'), findsOneWidget);
      // Its own tap target, not merged into the tile that opens the logs.
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.byTooltip('Open app'),
        ),
        findsNothing,
      );
      expect(find.byTooltip('Stop this process'), findsOneWidget);
      // Stopping asks first, in Desktop's own words, and only the yes stops it.
      await tester.tap(find.byTooltip('Stop this process'));
      await settle(tester);
      expect(repository.stopAsked, 'vite');
      expect(find.byKey(const ValueKey('mcp-confirm-sheet')), findsOneWidget);
      expect(find.textContaining('Stops npm run dev -- --host'), findsOneWidget);
      expect(repository.confirmed, isNull);
      await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
      await settle(tester);
      expect(repository.confirmed?.token, 't1');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'the reply streams in from agent_stream deltas without re-reading the snapshot, never doubled',
    (tester) async {
      await size(tester, const Size(1280, 900));
      useTestClock(tester);
      final repository = _Repository(),
          manager = ConnectionManager(),
          transport = FakeTransport();
      manager.adopt(transport);
      addTearDown(manager.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            missionRepositoryProvider.overrideWithValue(repository),
            connectionManagerProvider.overrideWithValue(manager),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(
              body: MissionsScreen(projectId: 'p', projectName: 'Checkout'),
            ),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Mission A'));
      await settle(tester);
      final calls = repository.snapshotCalls;
      Map<String, dynamic> delta(String text, {String cid = 'a'}) => {
        'type': 'mission.updated',
        'projectId': 'p',
        'conversationId': cid,
        'event': 'agent_stream',
        'delta': text,
      };
      transport.emit(delta('Checking the '));
      transport.emit(delta('cart totals'));
      transport.emit(delta('IGNORED', cid: 'b'));
      await rest(tester);
      expect(find.textContaining('Checking the cart totals'), findsOneWidget);
      expect(find.textContaining('IGNORED'), findsNothing);
      expect(repository.snapshotCalls, calls, reason: 'deltas never trigger a full re-read');

      // A snapshot that already holds the streamed text replaces it, once.
      repository.streamingText = 'Checking the cart totals';
      transport.emit({'type': 'mission.updated', 'projectId': 'p', 'conversationId': 'a', 'event': 'agent_tool', 'tool': 'Read'});
      // The line of the turn says the tool as soon as the word before could be read; the conversation is read a little later.
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text('Reading'), findsOneWidget);
      expect(repository.snapshotCalls, calls);
      await tester.pump(const Duration(milliseconds: 2600));
      await settle(tester);
      expect(repository.snapshotCalls, greaterThan(calls));
      expect(find.textContaining('cart totals cart totals'), findsNothing);
      expect(find.textContaining('Checking the cart totals'), findsOneWidget);
      // The slow resync timer is still armed; let it fire before teardown.
      await tester.pump(const Duration(seconds: 9));
      await settle(tester);
      expect(tester.takeException(), isNull);
    },
  );
  test('live text after a snapshot keeps only what the snapshot lacks', () {
    expect(liveTextAfterSnapshot('Hello wor', 'world'), 'ld');
    expect(liveTextAfterSnapshot('Hello world', 'world'), '');
    expect(liveTextAfterSnapshot('Hello', ' there'), ' there');
    expect(liveTextAfterSnapshot('', 'abc'), 'abc');
    expect(liveTextAfterSnapshot('abc', ''), '');
  });
  testWidgets('a split pane shows only its mission and closes itself', (tester) async {
    await size(tester, const Size(700, 900));
    final repository = _Repository();
    var closed = false;
    await tester.pumpWidget(ProviderScope(
      overrides: [missionRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: MissionsScreen(projectId: 'p', projectName: 'Checkout', initialMissionId: 'b', detailOnly: true, onClose: () => closed = true),
        ),
      ),
    ));
    await settle(tester);
    expect(find.text('Answer for b'), findsOneWidget);
    expect(find.text('Mission A'), findsNothing, reason: 'no mission list in a split pane');
    await tester.tap(find.byKey(const ValueKey('close-split')));
    expect(closed, isTrue);
  });
  testWidgets('a mission opened again shows at once: no placeholder title, no reborn pill', (tester) async {
    await size(tester, const Size(700, 900));
    final repository = _Repository();
    Widget open() => ProviderScope(
      overrides: [missionRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: MissionsScreen(projectId: 'p', projectName: 'Checkout', initialMissionId: 'b', detailOnly: true, asPage: true)),
      ),
    );
    await tester.pumpWidget(open());
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Answer for b'), findsOneWidget);
    // Leave, then come back while Desktop is slow to answer.
    await tester.pumpWidget(const SizedBox());
    final slow = Completer<MissionSnapshot>();
    repository.delayed['b'] = slow;
    await tester.pumpWidget(open());
    expect(find.text('Answer for b'), findsOneWidget, reason: 'the last snapshot shows on the first frame');
    expect(find.text('Mission'), findsNothing, reason: 'no placeholder title before the real one');
    // Another Desktop (repository) starts clean.
    final other = _Repository()..delayed['b'] = Completer<MissionSnapshot>();
    await tester.pumpWidget(ProviderScope(
      key: const ValueKey('other'),
      overrides: [missionRepositoryProvider.overrideWithValue(other)],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: MissionsScreen(projectId: 'p', projectName: 'Checkout', initialMissionId: 'b', detailOnly: true, asPage: true)),
      ),
    ));
    expect(find.text('Answer for b'), findsNothing);
  });
  testWidgets('AI quotas put the active provider first and preserve the reading position', (tester) async {
    await size(tester, const Size(390, 844));
    final repository = _Repository()
      ..longTranscript = true
      ..activeProvider = 'codex'
      ..caps = quotaCapabilities;
    final client = QuotaClient(usage: [
      for (final (provider, percent) in [('claude', 79), ('codex', 12)])
        {
          'provider': provider,
          'windows': [
            {'id': '5h', 'label': '5-hour window', 'usedPct': percent},
          ],
        },
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        missionRepositoryProvider.overrideWithValue(repository),
        mcpClientProvider.overrideWithValue(client),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const MissionsScreen(projectId: 'p', projectName: 'Checkout', initialMissionId: 'b', detailOnly: true, asPage: true),
      ),
    ));
    await rest(tester);
    final list = find.byKey(const ValueKey('mission-conversation'));
    await tester.drag(list, const Offset(0, 300));
    await rest(tester);
    final position = _position(tester), offset = position.pixels;
    expect(position.extentBefore, greaterThan(0));
    expect(position.extentAfter, greaterThan(80));

    final indicator = find.byKey(const ValueKey('ai-quotas'));
    expect(find.descendant(of: indicator, matching: find.text('12%')), findsOneWidget);
    await tester.tap(indicator);
    await rest(tester);
    final sheet = find.byType(BottomSheet);
    Finder inSheet(String text) => find.descendant(of: sheet, matching: find.text(text));
    expect(inSheet('AI quotas'), findsOneWidget);
    expect(tester.getTopLeft(inSheet('Codex')).dy, lessThan(tester.getTopLeft(inSheet('Claude')).dy));
    expect(inSheet('12%'), findsOneWidget);
    expect(inSheet('79%'), findsOneWidget);

    await tester.tapAt(const Offset(195, 32));
    await rest(tester);
    expect(sheet, findsNothing);
    expect(_position(tester), same(position));
    expect(position.pixels, closeTo(offset, 1));
  });
  testWidgets('a mission opened again lands where it was left, on the first frame', (tester) async {
    await size(tester, const Size(400, 800));
    final repository = _Repository()..longTranscript = true;
    Widget open() => ProviderScope(
      overrides: [missionRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: MissionsScreen(projectId: 'p', projectName: 'Checkout', initialMissionId: 'b', detailOnly: true, asPage: true)),
      ),
    );
    // Where a line that was being read is, in the first frame and after it.
    double line() => tester.getTopLeft(find.text('History message 14')).dy;
    await tester.pumpWidget(open());
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    // Read back a little: the place is the person's, not the end.
    await tester.drag(find.byKey(const ValueKey('mission-conversation')), const Offset(0, 300));
    await rest(tester);
    final left = line();
    expect(left, inInclusiveRange(0, 800));
    expect(_position(tester).extentAfter, greaterThan(80));
    await tester.pumpWidget(const SizedBox());
    repository.delayed['b'] = Completer<MissionSnapshot>();
    await tester.pumpWidget(open());
    expect(line(), closeTo(left, 1), reason: 'the first frame is the frame that was left');
    await tester.pump(const Duration(milliseconds: 300));
    expect(line(), closeTo(left, 1), reason: 'no jump to the end, no slide');
  });
  testWidgets('a mission gone on Desktop leaves instead of standing as an unknown conversation', (tester) async {
    await size(tester, const Size(700, 900));
    final repository = _Repository()..gone.add('b');
    final left = <String>[];
    final sub = missionsGone.stream.listen(left.add);
    addTearDown(sub.cancel);
    var closed = false;
    await tester.pumpWidget(ProviderScope(
      overrides: [missionRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: MissionsScreen(projectId: 'p', projectName: 'Checkout', initialMissionId: 'b', detailOnly: true, onClose: () => closed = true)),
      ),
    ));
    await settle(tester);
    expect(left, ['b'], reason: 'the navigation lets it go');
    expect(closed, isTrue);
    expect(find.text('Unknown conversation'), findsNothing);
  });
  testWidgets('an agent turn branches into a new mission, which opens', (tester) async {
    await size(tester, const Size(700, 900));
    final repository = _Repository()
      ..caps = const MobileCapabilities(version: 2, missions: true, control: true, mcp: {'specrails_missions': {'branch'}});
    final client = _Branching();
    final opened = <String>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [missionRepositoryProvider.overrideWithValue(repository), mcpClientProvider.overrideWithValue(client)],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: MissionsScreen(projectId: 'p', projectName: 'Checkout', initialMissionId: 'b', detailOnly: true, onOpenMission: opened.add)),
      ),
    ));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('branch-m-b')));
    await settle(tester);
    expect(client.calls.single, allOf(containsPair('action', 'branch'), containsPair('ref', 'mission:b')));
    expect(client.calls.single['options'], {'mode': 'fork', 'throughMessageId': 'm-b'});
    expect(opened, ['b2'], reason: 'the branch opens as its own mission');
  });

  testWidgets('a branch says where it came from after the copied history; the title opens the original', (tester) async {
    await size(tester, const Size(700, 900));
    final repository = _Repository();
    final opened = <String>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [missionRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: MissionsScreen(projectId: 'p', projectName: 'Checkout', initialMissionId: 'fork', detailOnly: true, onOpenMission: opened.add)),
      ),
    ));
    await settle(tester);
    expect(find.text('Created from'), findsOneWidget);
    expect(find.text('Christmas markets'), findsOneWidget);
    // Between the last copied turn and the branch's own first one.
    final line = tester.getTopLeft(find.byKey(const ValueKey('fork-origin'))).dy;
    expect(line, greaterThan(tester.getTopLeft(find.text('Plaza de la Reina until 21:00.')).dy));
    expect(line, lessThan(tester.getTopLeft(find.text('And with a toddler?')).dy));
    await tester.tap(find.byKey(const ValueKey('fork-origin-open')));
    await settle(tester);
    expect(opened, ['a']);
  });

  testWidgets('demo renders real phone mission view without enabling control', (
    tester,
  ) async {
    await size(tester, const Size(390, 844));
    await tester.pumpWidget(app(DemoMissionRepository()));
    await settle(tester);
    await tester.tap(find.text('Checkout across web and API'));
    await settle(tester);
    expect(find.textContaining('Demo · observation only'), findsWidgets);
    final composer = tester.widget<TextField>(
      find.byKey(const ValueKey('mission-composer')),
    );
    expect(composer.enabled, isFalse);
    expect(find.text('read'), findsNothing);
    final list = find.byKey(const ValueKey('mission-conversation'));
    // The halo of an agent at work goes on: pump time, never settle.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.drag(list, const Offset(0, 2000));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byTooltip('Message read'), findsOneWidget);
    // What Desktop wrote into the mission on its own: the app's tests, as a card.
    await tester.scrollUntilVisible(
      find.text('App tests: all 42 pass'),
      180,
      scrollable: find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first,
    );
    expect(find.text('App tests: all 42 pass'), findsOneWidget);
    expect(find.text('Ready for review'), findsNothing, reason: 'no delivery card: deliveries are the Spec\'s');
    expect(tester.takeException(), isNull);
  });
  test('Desktop timestamps read as local time', () {
    final utc = parseDesktopTime('2026-12-06 22:43:22');
    expect(utc, isNotNull);
    expect(utc!.toUtc(), DateTime.utc(2026, 12, 6, 22, 43, 22));
    expect(parseDesktopTime('2026-12-06T22:43:22.000Z')!.toUtc(), DateTime.utc(2026, 12, 6, 22, 43, 22));
    expect(parseDesktopTime(null), isNull);
    expect(parseDesktopTime('not a date'), isNull);
  });
}
