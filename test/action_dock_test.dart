import 'dart:async';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/demo_repository.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/data/spec_repository.dart';
import 'package:specrails_companion/features/board/spec_status_control.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/widgets/action_dock.dart';
import 'picker_test_support.dart';
import 'spec_test_support.dart';

class _Uploads extends FakeSpecMcp {
  _Uploads() : super((_, _) => {'attachmentId': 'A'});
  String? destination;
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) {
    destination = tool;
    return super.call(tool, args, timeout: timeout);
  }
}

class _Tickets extends DemoRepository {
  String name = 'Cart', state = 'todo';
  bool isCut = false;
  Completer<void>? busy;
  @override
  Future<List<Ticket>> tickets(String pid) async => [Ticket(id: 7, title: name, status: state, description: '', labels: [])];
  @override
  Future<bool> patchTicket(String pid, int tid, {String? title, String? status, String? priority}) async {
    expect((pid, tid), ('p', 7));
    await busy?.future;
    if (isCut) return false;
    name = title ?? name;
    state = status ?? state;
    return true;
  }
}

final dock = find.byType(ActionDock);
Finder inside(Finder finder) => find.descendant(of: dock, matching: finder);
Finder key(String name) => find.byKey(ValueKey(name));

Future<void> _open(WidgetTester tester, {FakeSpecMcp? mcp, _Uploads? uploads, _Tickets? tickets, Set<String> actions = const {}}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 760);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        specRepositoryProvider.overrideWithValue(mcp == null ? null : SpecRepository(mcp)),
        mobileCapabilitiesProvider.overrideWith((ref) async => MobileCapabilities(mcp: {'specrails_specs': actions})),
        if (uploads != null) mcpClientProvider.overrideWithValue(uploads),
        if (tickets != null) repoProvider.overrideWithValue(tickets),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const SpecScreen(projectId: 'p', specId: 7),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> state(String phase, {Map<String, dynamic> fields = const {}, Map<String, dynamic> extra = const {}}) => standingJson(
  recordJson(state: phase, over: {'mode': 'alone', 'problem': 'A long description. ' * 150, ...fields}),
  over: extra,
);

/// Delivered, with something left empty that only the person can give.
Map<String, dynamic> _withSomethingEmpty() => state('delivered', fields: {'decisions': [{'id': 'D3', 'text': 'The phone of the shop is left empty.', 'reason': '', 'by': 'agent', 'beforePublishing': true}]}, extra: {'standing': 'delivered'});

Future<void> fold(WidgetTester tester, String phase) async {
  final surface = inside(find.byType(AnimatedContainer)).first;
  void expectGap() {
    expect(tester.getBottomLeft(dock).dy - tester.getBottomLeft(surface).dy, 6);
    expect(tester.getSize(key('dock-summary')).height, greaterThanOrEqualTo(48));
  }

  expectGap();
  final before = tester.getSize(dock).height;
  await tester.drag(key('spec-screen'), const Offset(0, -400));
  await tester.pumpAndSettle();
  expectGap();
  expect(tester.getSize(dock).height, lessThan(before));
  final expected = switch (phase) {
    'building' => '#7 · Working alone · It gave the agent its first turn.',
    'stopped' => '#7 · The Spec stopped · SDK',
    _ => '#7 · Ready to deliver: it waits for your go-ahead',
  };
  expect(inside(find.text(expected)), findsOneWidget);
  await tester.tap(key('dock-summary'));
  await tester.pumpAndSettle();
  expect(tester.getSize(dock).height, before);
}

void main() {
  testWidgets('while it is looked at the halo runs round it, over its edge, and at rest there is none', (tester) async {
    final controller = DockController(), halo = find.byKey(const ValueKey('running-halo'));
    addTearDown(controller.dispose);
    for (final (embedded, still) in [(false, false), (true, false), (false, true)]) {
      Future<void> show({required bool looking}) => tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: ActionDock(controller: controller, tone: Colors.green, summary: 'Delivered', embedded: embedded, looking: looking, child: const Text('More')))),
            ),
          ),
        ),
      );
      final box = find.descendant(of: find.byType(ActionDock), matching: find.byType(AnimatedContainer));
      await show(looking: false);
      await tester.pumpAndSettle();
      final size = tester.getRect(box);
      expect(halo, findsNothing);
      await show(looking: true);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getRect(box), size, reason: 'nothing makes room for it');
      expect(tester.getRect(halo), size.inflate(1));
      expect(tester.hasRunningAnimations, !still);
      await show(looking: false);
      await tester.pumpAndSettle();
      expect(halo, findsNothing);
    }
  });

  testWidgets('what was left empty is asked on the page, and at the foot it says how the Spec stands', (tester) async {
    await _open(tester, mcp: FakeSpecMcp((op, _) => op == 'state' ? _withSomethingEmpty() : {}), actions: {'attach'});
    expect(key('spec-task-fill-in-D3'), findsOneWidget);
    expect(inside(key('spec-task-fill-in-D3')), findsNothing);
    expect(inside(find.text('#7 · Delivered')), findsOneWidget);
  });

  for (final (mode, target, navigate) in [('alone', 'current', false), ('alone', 'other', true), ('live', 'current', true)]) {
    testWidgets('C3 stopped dock resumes $mode in $target', (tester) async {
      final opened = <String>[];
      final stopped = state('stopped', fields: {
        'conversationId': target,
        'stop': {'rule': 'budget', 'reason': 'Out of time.'},
      });
      final mcp = FakeSpecMcp((op, _) => op == 'state' ? stopped : {});
      await tester.pumpWidget(ProviderScope(
        overrides: [specRepositoryProvider.overrideWithValue(SpecRepository(mcp))],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(),
          initialRoute: '/detail',
          routes: {'/detail': (_) => SpecScreen(projectId: 'p', specId: 7, missionId: 'current', onOpenMission: opened.add)},
        ),
      ));
      await tester.pumpAndSettle();
      Future<void> press(String id) async {
        await tester.ensureVisible(key(id));
        await tester.pumpAndSettle();
        await tester.tap(key(id));
        await tester.pumpAndSettle();
      }

      if (mode == 'alone') {
        await press('spec-stopped-relaunch');
        await press('spec-launch-confirm');
      } else {
        await press('spec-stopped-resume');
      }
      expect(mcp.changes.last, {'op': 'start', 'mode': mode, 'conversation': target, 'ref': '7'});
      expect(opened, [if (navigate) target]);
      expect(find.byType(SpecScreen), navigate ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('C1 C6 edit over keyboard, attach through picker and change status', (tester) async {
    final tickets = _Tickets();
    final uploads = _Uploads();
    picksNotes();
    await _open(tester, uploads: uploads, tickets: tickets, actions: {'update', 'attach'});
    await tester.tap(key('dock-edit'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 380);
    await tester.pumpAndSettle();
    await tester.enterText(key('spec-text-field'), 'Checkout');
    await tester.pump();
    expect(tester.getBottomLeft(key('spec-text-done')).dy, lessThan(380));
    await tester.tap(key('spec-text-done'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tickets.name, 'Checkout');
    await tester.tap(key('dock-attach'));
    await tester.pumpAndSettle();
    expect(key('attach-file'), findsOneWidget);
    await tester.tap(key('attach-file'));
    await tester.pumpAndSettle();
    expect(uploads.destination, 'specrails_specs');
    expect(uploads.calls.single, {
      'action': 'attach',
      'project': 'p',
      'ref': '7',
      'options': {'file': 'notes.txt', 'base64': 'QUJD', 'mimeType': 'text/plain'},
    });
    // The note that it was attached goes away from over the dock.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SpecStatusControl));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(tickets.state, 'done');
  });

  testWidgets('with nothing asked, the dock of a Spec says what can be done and not its title again; of one that is over there is none', (tester) async {
    for (final (phase, has) in [('delivered', true), ('closed', false), ('discarded', false)]) {
      await tester.pumpWidget(const SizedBox());
      await _open(tester, mcp: FakeSpecMcp((op, _) => op == 'state' ? state(phase) : {}), actions: {'attach'});
      expect(dock.evaluate().length, has ? 1 : 0, reason: phase);
      expect(key('dock-attach').evaluate().length, has ? 1 : 0, reason: phase);
      if (!has) continue;
      expect(inside(find.text('Attach a photo or file')), findsOneWidget);
      expect(inside(find.text(recordJson()['title'] as String)), findsNothing);
    }
  });

  testWidgets('folded it is a pill with its words in the middle, over the bar of the phone; pressed, it opens under them', (tester) async {
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    await _open(tester, mcp: FakeSpecMcp((op, _) => op == 'state' ? state('delivered') : {}), actions: {'attach'});
    final piece = inside(find.byType(AnimatedContainer)).first, words = inside(find.text('#7 · Delivered')), more = key('dock-attach');
    Rect box() => tester.getRect(piece);
    Rect said() => tester.getRect(find.ancestor(of: words, matching: find.byType(Row)).first);
    double radius() => (tester.widget<AnimatedContainer>(piece).decoration! as BoxDecoration).borderRadius!.resolve(TextDirection.ltr).topLeft.x;

    final open = box(), over = said().center.dy - open.top;
    expect(open.bottom, 760 - 22);
    expect(tester.getRect(more).top, greaterThanOrEqualTo(said().bottom));
    expect(open.bottom - tester.getRect(more).bottom, greaterThanOrEqualTo(8));
    expect(said().left, closeTo(open.left + 16, 1));

    await tester.tap(key('dock-summary'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(box().height, allOf(lessThan(open.height), greaterThan(ActionDock.pillHeight)), reason: 'on its way');
    await tester.pumpAndSettle();
    expect((box().height, box().bottom, radius()), (ActionDock.pillHeight, open.bottom, ActionDock.pillHeight / 2));
    expect(said().center.dx, closeTo(box().center.dx, 1));
    expect(said().center.dy, closeTo(box().center.dy, .5));
    expect(said().center.dy - box().top, closeTo(over, .5), reason: 'as much over the words as when it is open');
    expect(more.hitTestable(), findsNothing);

    await tester.tap(key('dock-summary'));
    await tester.pumpAndSettle();
    expect(box(), open);
    expect(more.hitTestable(), findsOneWidget);
  });

  testWidgets('the title of a Spec that could not be written stays in front of them, to send it again', (tester) async {
    final tickets = _Tickets()..isCut = true;
    await _open(tester, tickets: tickets, actions: {'update'});
    await tester.tap(key('dock-edit'));
    await tester.pumpAndSettle();
    await tester.enterText(key('spec-text-field'), 'Checkout');
    await tester.pump();
    await tester.tap(key('spec-text-done'));
    await tester.pumpAndSettle();
    expect(find.text('Update failed'), findsOneWidget);
    expect(tester.widget<TextField>(key('spec-text-field')).controller!.text, 'Checkout');
    tickets.isCut = false;
    await tester.tap(key('spec-text-done'));
    await tester.pumpAndSettle();
    expect((tickets.name, tester.any(key('spec-text-done'))), ('Checkout', false));
  });

  testWidgets('a title that they did not wait for is there once it is written', (tester) async {
    final tickets = _Tickets()..busy = Completer();
    await _open(tester, tickets: tickets, actions: {'update'});
    await tester.tap(key('dock-edit'));
    await tester.pumpAndSettle();
    await tester.enterText(key('spec-text-field'), 'Checkout');
    await tester.pump();
    await tester.tap(key('spec-text-done'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    tickets.busy!.complete();
    await tester.pumpAndSettle();
    await tester.tap(key('dock-edit'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(key('spec-text-field')).controller!.text, 'Checkout');
  });

  testWidgets('what was agreed to keeps the title it was agreed with', (tester) async {
    await _open(tester, mcp: FakeSpecMcp((op, _) => op == 'state' ? state('saved') : {}), tickets: _Tickets(), actions: {'update', 'attach'});
    expect((tester.any(key('dock-edit')), tester.any(key('dock-attach'))), (false, true));
  });

  testWidgets('C1 an Intent uses the record editor without ticket update permission', (tester) async {
    final mcp = FakeSpecMcp((op, _) => op == 'state' ? state('intent') : {});
    await _open(tester, mcp: mcp);
    await tester.tap(key('dock-edit'));
    await tester.pumpAndSettle();
    await tester.enterText(key('spec-text-field'), 'New title');
    await tester.pump();
    await tester.tap(key('spec-text-done'));
    await tester.pumpAndSettle();
    expect(mcp.changes.single, {
      'op': 'edit',
      'ref': '7',
      'patch': {'title': 'New title'},
    });
    expect(find.byType(SpecStatusControl), findsNothing);
  });

  testWidgets('the title of an Intent that could not be written is kept, to send it again', (tester) async {
    var cut = true;
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'state' => state('intent'),
      'edit' when cut => {'error': {'code': 'offline', 'message': 'There is no link.'}},
      _ => {},
    });
    await _open(tester, mcp: mcp);
    await tester.tap(key('dock-edit'));
    await tester.pumpAndSettle();
    await tester.enterText(key('spec-text-field'), 'New title');
    await tester.pump();
    await tester.tap(key('spec-text-done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('New title'), findsOneWidget);
    cut = false;
    await tester.ensureVisible(key('intent-unwritten-again'));
    await tester.pumpAndSettle();
    await tester.tap(key('intent-unwritten-again'));
    await tester.pumpAndSettle();
    expect(mcp.changes.last['patch'], {'title': 'New title'});
    expect(key('intent-unwritten-again'), findsNothing);
  });

  testWidgets('C1 C5 no writes without the capability or through redacted text', (tester) async {
    await _open(tester, tickets: _Tickets());
    expect(dock, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, tickets: _Tickets()..name = '[path]', actions: {'update'});
    expect(key('dock-edit'), findsNothing);
    expect(key('dock-attach'), findsNothing);
  });

  testWidgets('C2 C3 a live refresh replaces activity, distinguishes missing usage and stops', (tester) async {
    var now = state(
      'building',
      extra: {
        'standing': 'working',
        'usage': {'turns': 1},
        'supervisor': {
          'log': [
            {'code': 'started'},
          ],
        },
      },
    );
    await _open(tester, mcp: FakeSpecMcp((op, _) => op == 'state' ? now : {}));
    expect(inside(find.textContaining('first turn')), findsOneWidget);
    expect(inside(find.textContaining('0 s')), findsNothing);
    expect(inside(find.textContaining(r'$')), findsNothing);
    Future<void> tick() async {
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
    }

    now = state(
      'building',
      extra: {
        'standing': 'working',
        'usage': {'workedMs': 5000, 'workingSince': '2026-03-03T10:00:00.000Z', 'step': {'number': 1, 'of': 3, 'text': 'Write the test'}},
        'supervisor': {
          'log': [
            {'code': 'started'},
          ],
        },
      },
    );
    await tick();
    expect(inside(find.textContaining('Step 1 of 3: Write the test')), findsWidgets);
    expect(inside(find.textContaining('first turn')), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(inside(find.text('9 s')), findsOneWidget);
    now = state(
      'building',
      extra: {
        'standing': 'paused-network',
        'usage': {'workedMs': 61000, 'spentUsd': 1.23},
        'supervisor': {
          'log': [
            {'code': 'waiting-network'},
          ],
        },
      },
    );
    expect(inside(find.byIcon(Icons.bolt)), findsOneWidget);
    await tick();
    expect(inside(find.textContaining('Paused: no connection')), findsOneWidget);
    expect(inside(find.textContaining('connection to come back')), findsOneWidget);
    // Paused, it does not carry the mark of what is at work.
    expect(inside(find.byIcon(Icons.bolt)), findsNothing);
    expect(inside(find.byIcon(Icons.pause_circle_outline)), findsOneWidget);
    expect(inside(find.textContaining(r'1 min · $1.23')), findsOneWidget);
    now = state(
      'stopped',
      fields: {
        'stop': {'rule': 'machine', 'reason': 'Missing SDK'},
      },
    );
    await tick();
    expect(inside(find.text('Missing SDK')), findsOneWidget);
    expect(inside(find.textContaining('1 min')), findsNothing);
    expect(inside(find.text('Retry')), findsNothing);
  });

  testWidgets('C3 a stop without a reason says that it stopped, and no more', (tester) async {
    await _open(tester, mcp: FakeSpecMcp((op, _) => op == 'state' ? state('stopped') : {}));
    expect(inside(find.textContaining(RegExp(r'· The Spec stopped$'))), findsOneWidget);
    expect(key('mission-retry'), findsNothing);
  });

  testWidgets('C4 amendment takes precedence and disappears when answered', (tester) async {
    var waiting = true;
    final mcp = FakeSpecMcp((op, args) {
      if (op == 'answer') waiting = false;
      return op == 'state'
          ? state(
              'building',
              fields: {
                'amendments': [
                  if (waiting) {'id': 'A1', 'change': 'added', 'after': 'Export', 'state': 'pending', 'reason': 'Needed'},
                ],
              },
              extra: {'standing': 'working'},
            )
          : {};
    });
    await _open(tester, mcp: mcp);
    final accept = inside(key('spec-amendment-accept-A1'));
    await tester.ensureVisible(accept);
    await tester.pumpAndSettle();
    await tester.tap(accept);
    await tester.pumpAndSettle();
    expect(mcp.changes.single, containsPair('accept', true));
    expect(accept, findsNothing);
    expect(inside(find.textContaining('Working alone')), findsOneWidget);
  });

  testWidgets('what goes on takes the place of the words, and with nothing under them it is a line and not a button', (tester) async {
    final semantics = tester.ensureSemantics(), controller = DockController();
    addTearDown(controller.dispose);
    Future<void> show({required bool withMore}) => tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          bottomNavigationBar: ActionDock(
            controller: controller,
            tone: Colors.blue,
            summary: 'Working',
            live: const Text('Reading…'),
            embedded: true,
            child: withMore ? const Text('Queued: 2') : null,
          ),
        ),
      ),
    );
    final line = find.byKey(const ValueKey('dock-summary'));
    await show(withMore: false);
    expect(find.text('Reading…'), findsOneWidget);
    expect(find.text('Working'), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_up), findsNothing);
    expect(tester.getSize(line).height, ActionDock.lineHeight);
    expect(tester.getSemantics(line).flagsCollection.isButton, isFalse);
    await show(withMore: true);
    await tester.pumpAndSettle();
    expect(find.text('Queued: 2').hitTestable(), findsOneWidget);
    expect(tester.getSize(line).height, greaterThanOrEqualTo(48));
    expect(tester.getSemantics(line).flagsCollection.isButton, isTrue);
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(find.text('Queued: 2').hitTestable(), findsNothing);
    expect(find.text('Reading…').hitTestable(), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('on its side a row of buttons is seen whole, and the edge of the next one', (tester) async {
    final controller = DockController();
    addTearDown(controller.dispose);
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    const answers = ['The price of the shop', 'The price of the customer', 'The lowest of both, and say which one it was'];
    for (final size in const [Size(844, 390), Size(667, 375)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          // What the bar and the tabs cover.
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 57, bottom: 75)), child: child!),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ActionDock(
                controller: controller,
                tone: Colors.amber,
                summary: 'Decision',
                embedded: true,
                child: Wrap(spacing: 8, children: [for (final answer in answers) OutlinedButton(onPressed: () {}, child: Text(answer))]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Rect button(String answer) => tester.getRect(find.widgetWithText(OutlinedButton, answer));
      final end = tester.getRect(find.byKey(const ValueKey('dock-summary'))).top;
      final first = button(answers.first);
      final next = answers.map(button).firstWhere((one) => one.top > first.top);
      expect(first.bottom, lessThanOrEqualTo(end), reason: '$size');
      expect(next.top, lessThan(end - 4), reason: '$size');
    }
  });

  // What the bar and the tabs of the page cover, with the notch and the home bar of an app, or in a browser with its own.
  for (final (size, padding, whole) in const [
    (Size(390, 844), EdgeInsets.only(top: 104, bottom: 98), 3),
    (Size(390, 664), EdgeInsets.only(top: 57, bottom: 64), 3),
    (Size(360, 670), EdgeInsets.only(top: 57, bottom: 64), 3),
    (Size(320, 568), EdgeInsets.only(top: 57, bottom: 64), 1),
    (Size(844, 390), EdgeInsets.only(top: 57, bottom: 75), 1),
  ]) {
    testWidgets('${size.width.toInt()} × ${size.height.toInt()}: $whole of the answers are whole, and half of the next one says that there are more', (tester) async {
      final controller = DockController();
      addTearDown(controller.dispose);
      addTearDown(tester.view.reset);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      Future<void> show(int answers, {bool led = false}) => tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(padding: padding), child: child!),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ActionDock(
                controller: controller,
                tone: Colors.amber,
                summary: 'Decision',
                embedded: true,
                lead: led ? const Text('It goes to Studio.') : null,
                child: Column(children: [for (var i = 1; i <= answers; i++) OutlinedButton(onPressed: () {}, child: Text('$i. One of the ways'))]),
              ),
            ),
          ),
        ),
      );
      final scroll = find.descendant(of: find.byType(ActionDock), matching: find.byType(SingleChildScrollView));
      ScrollPosition position() => tester.state<ScrollableState>(find.descendant(of: scroll, matching: find.byType(Scrollable))).position;
      Finder content() => find.ancestor(of: scroll, matching: find.byType(CustomPaint)).first;
      double end() => tester.getRect(find.byKey(const ValueKey('dock-summary'))).top;
      Rect answer(int at) => tester.getRect(find.widgetWithText(OutlinedButton, '$at. One of the ways'));

      for (final led in [false, true]) {
        await show(whole, led: led);
        await tester.pumpAndSettle();
        expect(position().maxScrollExtent, 0);
        expect(answer(whole).bottom, lessThanOrEqualTo(end()));
        expect(content(), isNot(paints..rect()));

        await show(6, led: led);
        await tester.pumpAndSettle();
        final next = [for (var i = 1; i <= 6; i++) answer(i)].firstWhere((one) => one.bottom > end());
        expect(next.center.dy, moreOrLessEquals(end(), epsilon: 1), reason: 'half of it');
        if (led) expect(tester.getRect(find.text('It goes to Studio.')).bottom, lessThan(answer(1).top));
      }
      final box = tester.getSize(content());
      expect(box.height, lessThan(size.height * .22), reason: 'the conversation goes on being seen');
      final below = Rect.fromLTRB(0, box.height - 22, box.width, box.height), above = Rect.fromLTRB(0, 0, box.width, 22);
      expect(content(), paints..rect(rect: below));
      expect(content(), isNot(paints..rect(rect: above)));
      position().jumpTo(position().maxScrollExtent);
      await tester.pump();
      expect(content(), paints..rect(rect: above));
      expect(content(), isNot(paints..rect(rect: below)));
      expect(find.text('It goes to Studio.').hitTestable(), findsOneWidget, reason: 'it does not go with them');
    });
  }

  for (final phase in ['building', 'stopped', 'decision']) {
    testWidgets('C6 $phase folds, expands, and leaves room for the end', (tester) async {
      final now = state(
        phase == 'decision' ? 'building' : phase,
        extra: {
          if (phase == 'building') 'standing': 'working',
          if (phase == 'building')
            'supervisor': {
              'log': [
                {'code': 'started'},
              ],
            },
        },
        fields: {
          if (phase == 'decision') 'mode': 'live',
          if (phase == 'stopped') 'stop': {'rule': 'machine', 'reason': 'SDK'},
        },
      );
      await _open(tester, mcp: FakeSpecMcp((op, _) => op == 'state' ? now : {}), actions: {'attach'});
      await fold(tester, phase);
      await tester.drag(key('spec-screen'), const Offset(0, -5000));
      await tester.pumpAndSettle();
      final scroll = tester.state<ScrollableState>(find.descendant(of: key('spec-screen'), matching: find.byType(Scrollable)).first);
      expect(scroll.position.extentAfter, 0);
      expect(tester.getBottomLeft(key('spec-screen')).dy, lessThanOrEqualTo(tester.getTopLeft(dock).dy));
    });
  }
}
