import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/features/specs/spec_words.dart' show railFactsText, railLastText, reasonWords, specTone, stopDetail;
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/outcome_notifications.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/data/spec_notifications.dart';
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/data/spec_repository.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'package:specrails_companion/features/board/specs_columns_board.dart';
import 'package:specrails_companion/features/board/specs_zone.dart';
import 'package:specrails_companion/features/missions/mission_event_cards.dart' show cardTime;
import 'package:specrails_companion/features/missions/status_pills.dart';
import 'package:specrails_companion/features/project/project_live.dart';
import 'package:specrails_companion/features/specs/spec_chain.dart';
import 'package:specrails_companion/features/specs/spec_pill.dart';
import 'package:specrails_companion/features/specs/spec_rails_list.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/specs/spec_state_pill.dart';
import 'connection_manager_test.dart' show FakeTransport;
import 'spec_test_support.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

SpecSummary _summary(Map<String, dynamic> record) => SpecSummary.fromJson(summaryJson(record));
SpecStanding _standing(Map<String, dynamic> record, {Map<String, dynamic> over = const {}}) => SpecStanding.fromJson(standingJson(record, over: over));

/// What the pill of a mission's Spec says, in English.
Future<String> _pill(WidgetTester tester, SpecSummary summary, {SpecStanding? standing, bool working = false, Key? key}) async {
  await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: Scaffold(body: SpecPill(key: key ?? UniqueKey(), summary: summary, standing: standing, working: working))));
  return tester.widget<Text>(find.descendant(of: find.byType(SpecPill), matching: find.byType(Text))).data!;
}

/// A link to Desktop a test speaks through.
class _Transport implements PeerTransport {
  final _msg = StreamController<Map<String, dynamic>>.broadcast();
  final _state = StreamController<PeerState>.broadcast();
  @override
  Stream<Map<String, dynamic>> get messages => _msg.stream;
  @override
  Stream<PeerState> get state => _state.stream;
  @override
  bool get isOpen => true;
  @override
  DateTime? get lastHeard => null;
  @override
  void send(Map<String, dynamic> msg) {}
  @override
  Future<void> dispose() async {}
  void emit(Map<String, dynamic> m) => _msg.add(m);
}

Ticket _ticket(int id, String title, String status) => Ticket(id: id, title: title, description: '', status: status, labels: const []);

void main() {
  testWidgets('the pill of a mission says in a few words where its Spec stands', (tester) async {
    final intent = recordJson(state: 'intent', over: {'criteria': [criterionJson('C1', 'A.', accepted: false, by: 'agent')]});
    expect(await _pill(tester, _summary(recordJson(state: 'intent', over: {'criteria': []}))), 'Defining the Intent');
    expect(await _pill(tester, _summary(intent), standing: _standing(intent)), 'Intent with 1 criterion · 1 thing left before saving');
    final ready = recordJson(state: 'intent');
    expect(await _pill(tester, _summary(ready), standing: _standing(ready)), 'Intent with 2 criteria · Ready to save');
    expect(await _pill(tester, _summary(recordJson())), 'Spec · Saved');
    final alone = recordJson(state: 'building', over: {'mode': 'alone', 'proofs': [{'criterionId': 'C1', 'kind': 'test'}]});
    // Until it is read how its rail stands, no more than that it is on one: it may be waiting.
    expect(await _pill(tester, _summary(alone)), 'Working alone · 1/2 shown');
    expect(await _pill(tester, _summary(alone), standing: _standing(alone, over: {'standing': 'paused-quota', 'usage': {'workedMs': 1080000, 'spentUsd': 1, 'turns': 2, 'turnLive': false}})), 'Paused: usage limit · 1/2 shown · 18 min');
    final live = recordJson(state: 'building', over: {'mode': 'live'});
    expect(await _pill(tester, _summary(live), standing: _standing(live, over: {'gaps': [{'kind': 'review'}]})), 'Building it with you · 0/2 shown');
    // What waits for the person comes first.
    expect(await _pill(tester, _summary(live), standing: _standing(live)), 'Ready to deliver: it waits for your go-ahead · 0/2 shown');
    final stopped = recordJson(state: 'stopped', over: {'mode': 'alone', 'stop': {'rule': 'budget', 'reason': 'r', 'at': ''}});
    expect(await _pill(tester, _summary(stopped)), 'The Spec stopped · 0/2 shown');
    final asked = {...live, 'amendments': [{'id': 'A1', 'change': 'added', 'criterionId': 'C3', 'after': 'x', 'reason': 'r', 'by': 'agent', 'state': 'pending'}]};
    expect(await _pill(tester, _summary(asked)), 'The agent asks to amend a criterion · 0/2 shown');
    final delivered = recordJson(state: 'delivered', over: {'mode': 'alone'});
    expect(await _pill(tester, _summary(delivered), standing: _standing(delivered, over: {'standing': 'watching-ci'})), 'Watching the checks · 0/2 shown');
    expect(await _pill(tester, _summary(delivered)), 'Delivered · 0/2 shown');
    // It breathes only while the agent is at it.
    await _pill(tester, _summary(alone), working: true);
    expect(find.byType(LiveDot), findsOneWidget);
    await _pill(tester, _summary(alone));
    expect(find.byType(LiveDot), findsNothing);
    await _pill(tester, _summary(stopped), working: true);
    expect(find.byType(LiveDot), findsNothing);
  });

  testWidgets('the pill of a Spec says the step its agent is on, until the proofs are there and no step is left', (tester) async {
    final proof = {'criterionId': 'C1', 'kind': 'test'};
    Future<String> at(int? step, {String state = 'building', bool isShown = false, Map<String, dynamic> over = const {}, String? elsewhere}) async {
      final record = recordJson(state: state, over: {'mode': 'live', if (isShown) 'proofs': [proof]});
      final usage = {'workedMs': 1440000, 'spentUsd': null, 'turns': 0, 'turnLive': true, if (step != null) 'step': {'number': step, 'of': 5, 'text': 'Try the three of them'}};
      return _pill(tester, _summary(record), standing: SpecStanding.fromJson(standingJson(record, over: {'gaps': [{'kind': 'review'}], 'usage': usage, ...over}), elsewhere: elsewhere));
    }

    expect(await at(1), 'Building it with you · step 1 of 5 · 24 min');
    expect(await at(4), 'Building it with you · step 4 of 5 · 24 min');
    expect(await at(4, isShown: true), 'Building it with you · step 4 of 5 · 24 min');
    expect(await at(5), 'Building it with you · step 5 of 5 · 24 min');
    expect(await at(5, isShown: true), 'Building it with you · 1/2 shown · 24 min');
    // Without a plan, or once it is over, what was shown is all there is to say.
    expect(await at(null), 'Building it with you · 0/2 shown · 24 min');
    expect(await at(4, state: 'delivered'), 'Delivered · 0/2 shown');
  });

  testWidgets('the time that an agent works goes on by itself from what was read, and stands still when it rests', (tester) async {
    final alone = recordJson(state: 'building', over: {'mode': 'alone'});
    Future<String> after(Duration time, {int ms = 1000, bool isWorking = true, Map<String, dynamic> over = const {}}) async {
      final usage = {'workedMs': ms, 'spentUsd': 0.02, 'turns': 0, 'turnLive': isWorking, if (isWorking) 'workingSince': '2026-03-03T10:00:00.000Z'};
      await _pill(tester, _summary(alone), standing: SpecStanding.fromJson(standingJson(alone, over: {'standing': 'working', 'usage': usage}), elsewhere: over['elsewhere'] as String?), key: const ValueKey('one'));
      await tester.pump(time);
      await tester.pump(const Duration(milliseconds: 10));
      return tester.widget<Text>(find.descendant(of: find.byType(SpecPill), matching: find.byType(Text))).data!;
    }

    expect(await after(const Duration(seconds: 8)), 'Working alone · 0/2 shown · 9 s');
    expect(await after(const Duration(minutes: 2), ms: 50000), 'Working alone · 0/2 shown · 2 min');
    // Read again, it goes on from there; and a second less is not told by going back.
    expect(await after(const Duration(seconds: 8)), 'Working alone · 0/2 shown · 9 s');
    expect(await after(Duration.zero, ms: 8000), 'Working alone · 0/2 shown · 9 s');
    expect(await after(const Duration(seconds: 3), ms: 20000), 'Working alone · 0/2 shown · 23 s');
    expect(await after(const Duration(seconds: 8), isWorking: false), 'Working alone · 0/2 shown · 1 s');
    // Of another computer nobody sees it from here.
    expect(await after(const Duration(seconds: 8), over: {'elsewhere': 'Office has it, another computer: here it can only be read.'}), 'Working alone · 0/2 shown · 1 s');
  });

  testWidgets('a rail says the step of its plan that it is on, unless it waits for something or another computer has it', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (found) { context = found; return const SizedBox(); }))); //
    final row = {'id': 7, 'standing': 'working', 'step': {'number': 2, 'of': 4, 'text': 'Test the discount'}, 'last': {'at': '2026-03-03T10:00:00.000Z', 'code': 'waiting-network'}};
    String said([Map<String, dynamic> over = const {}]) => railLastText(context, RailRow.fromJson({...row, ...over}));
    final last = matches(RegExp(r'^Waiting for the connection to come back\. · \d+ d ago$'));
    expect(said(), 'Step 2 of 4: Test the discount');
    expect(said({'step': {'number': 2, 'of': 4}}), last);
    expect(said({'standing': 'paused-network'}), last);
    expect(said({'hold': {'kind': 'elsewhere', 'reason': 'Office has it, another computer: here it can only be read.'}}), last);
    expect(said({'standing': 'stopped', 'stop': {'rule': 'person', 'reason': 'The person stopped the build.'}}), 'You stopped it.');
  });

  testWidgets('the pill of a Spec and that of a plan have the whole row for their words, and end inside it', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final live = recordJson(state: 'building', over: {'mode': 'live'});
    final chain = SpecChain.fromJson({
      'id': 'K1', 'name': 'Import and export the customers', 'state': 'running', 'standing': 'working', 'total': 1, 'done': 0,
      'members': [{'id': 11, 'title': 'Export', 'state': 'building', 'criteria': {'total': 3, 'proven': 0}}],
    });
    for (final width in [320.0, 390.0]) {
      tester.view.physicalSize = Size(width, 844);
      for (final pill in [SpecPill(summary: _summary(live), standing: _standing(live)), PlanPill(chain: chain, onTap: () {})]) {
        await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: Scaffold(body: MissionStatusPills(key: UniqueKey(), lead: [pill]))));
        expect(tester.getRect(find.byType(MissionPill)).right, width - 14, reason: '$pill');
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('the chip of a Spec names its rail and the rule that stopped it', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: Builder(builder: (c) {
      context = c;
      return const SizedBox.shrink();
    })));
    String label(String state, {String? mode, SpecStop? stop, String? standing}) => SpecStatePill.label(context, state, mode: mode, stop: stop, standing: standing);
    expect([for (final s in specStates) label(s)], ['Intent', 'Saved', 'Being built', 'Stopped', 'Delivered', 'Closed', 'Discarded']);
    expect(label('building', mode: 'alone'), 'On a rail');
    expect(label('building', mode: 'alone', standing: 'queued'), 'Waiting for a place');
    expect(label('stopped', stop: const SpecStop(rule: 'noProgress')), 'Stopped: No progress');
    expect(label('delivered', standing: 'watching-ci'), 'Watching the checks');
  });

  testWidgets('what Specrails writes by itself as the reason is said in the words of the person, and what somebody wrote as it is', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (found) { context = found; return const SizedBox(); }))); //
    expect(stopDetail(context, const SpecStop(rule: 'person', reason: 'The person stopped the build.')), 'You stopped it.');
    expect(reasonWords(context, 'Taken over from Office. Its work so far is in the branch spec/7.'), 'Taken over from Office. Its work so far is in spec/7.');
    expect(reasonWords(context, 'Taken over from Office. What it had not delivered stays on that computer.'), 'Taken over from Office. What it had not delivered stays on that computer.');
    expect(reasonWords(context, 'Office was building it when this project went on only on this computer. Launch it to build it here.'), 'Office was building it when its project left the cloud. Start it to go on.');
    expect(reasonWords(context, 'It was not being built here when this project went on only on this computer. Start it to build it here.'), 'It was not being built when its project left the cloud. Start it to go on.');
    expect(stopDetail(context, const SpecStop(rule: 'person', reason: 'It needs a key that only I have.')), 'It needs a key that only I have.');
  });

  testWidgets('what several computers did in a Spec is told whole, and against no limit: that one counts what a single one does', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (found) { context = found; return const SizedBox(); }))); //
    final row = {'id': 7, 'workedMs': 0, 'spentUsd': null, 'limit': {'minutes': 90, 'spendUsd': 12}, 'criteria': {'total': 2, 'proven': 1}};
    String said(Object? total) => railFactsText(context, RailRow.fromJson({...row, 'total': ?total}));
    expect(said({'workedMs': 660000, 'spentUsd': 1.75, 'turns': 5}), '1/2 shown · 11 min · \$1.75');
    // What its provider does not say is left out.
    expect(said({'workedMs': 660000, 'spentUsd': null, 'turns': 5}), '1/2 shown · 11 min');
    expect(said(null), '1/2 shown · 0 s of 1 h 30 min');
    // Once it is delivered, no limit counts any more.
    expect(railFactsText(context, RailRow.fromJson({...row, 'standing': 'delivered', 'workedMs': 660000, 'spentUsd': .5})), '1/2 shown · 11 min · \$0.50');
  });

  testWidgets('the rails list: one row per Spec built alone, with what it worked and why it stopped', (tester) async {
    final opened = <int>[];
    var rails = <Map<String, dynamic>>[
      {'id': 7, 'title': 'Export customers', 'standing': 'working', 'conversationId': 'conv-1', 'workedMs': 1080000, 'spentUsd': 1.12, 'limit': {'minutes': 240, 'spendUsd': null}, 'criteria': {'total': 4, 'proven': 2}, 'last': {'at': '2026-12-19T10:00:00Z', 'code': 'continued'}},
      {'id': 8, 'title': 'Faster search', 'standing': 'stopped', 'stop': {'rule': 'budget', 'reason': 'Out.', 'at': ''}, 'workedMs': 3600000, 'spentUsd': null, 'limit': {'minutes': 60, 'spendUsd': 5}, 'criteria': {'total': 2, 'proven': 1}},
      {'id': 9, 'title': 'Cart badge', 'standing': 'queued', 'workedMs': 0, 'spentUsd': 0, 'limit': {'minutes': null, 'spendUsd': null}, 'criteria': {'total': 1, 'proven': 0}},
    ];
    final mcp = FakeSpecMcp((op, _) => {'rails': rails, 'capacity': 2});
    await tester.pumpWidget(specApp(mcp, SpecRailsList(projectId: 'p1', onOpen: (rail) => opened.add(rail.id))));
    await _settle(tester);
    expect(find.text('3 rails · 1 working of 2 places'), findsOneWidget);
    expect(find.text('#7 · Export customers'), findsOneWidget);
    expect(find.text('2/4 shown · 18 min of 4 h · \$1.12'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^A turn ended without a delivery: it told the agent to go on\. · .+ ago$|just now$')), findsOneWidget);
    expect(find.text('Working alone'), findsOneWidget);
    expect(find.text('Stopped: Limit'), findsOneWidget);
    expect(find.text('1/2 shown · 1 h of 1 h'), findsOneWidget);
    expect(find.text('The time or the spend set for this Spec is used up. Its work is where it was.'), findsOneWidget);
    expect(find.text('Waiting for a place'), findsOneWidget);
    expect(find.text('Not started yet'), findsOneWidget);
    expect(find.byType(LiveDot), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-rail-8')));
    expect(opened, [8]);
    // While a rail moves, the list reads again by itself.
    final before = mcp.calls.length;
    await tester.pump(const Duration(seconds: 16));
    await _settle(tester);
    expect(mcp.calls.length, greaterThan(before));
    // No rail: it says what will show here.
    rails = [];
    await tester.pumpWidget(specApp(mcp, SpecRailsList(key: UniqueKey(), projectId: 'p2', onOpen: (_) {})));
    await _settle(tester);
    expect(find.text('No rails yet'), findsOneWidget);
    await tester.pumpWidget(specApp(FakeSpecMcp((_, _) => {'error': {'code': 'unauthorized', 'message': 'off'}}), SpecRailsList(key: UniqueKey(), projectId: 'p3', onOpen: (_) {})));
    await _settle(tester);
    expect(find.text('Could not load.'), findsOneWidget);
  });

  testWidgets('what is over is behind its own tab, folded, and an older Desktop shows only the active ones', (tester) async {
    Map<String, dynamic> member(int id, String title, [String state = 'closed']) => {'id': id, 'ref': 'spec:p1/$id', 'title': title, 'state': state};
    final chains = [
      {'id': 'K1', 'name': 'Over', 'state': 'done', 'standing': 'done', 'total': 1, 'done': 1, 'members': [member(3, 'Cart')]},
      {'id': 'K2', 'name': 'To be merged', 'state': 'done', 'standing': 'done', 'total': 1, 'done': 1, 'members': [member(5, 'Totals', 'delivered')]},
    ];
    final archived = [
      {'kind': 'chain', 'id': 'K1', 'name': 'Over', 'outcome': 'completed', 'at': '2026-12-01T10:00:00.000Z', 'done': 1, 'total': 1, 'prUrl': 'https://example.com/pull/1', 'merged': true, 'members': [member(3, 'Cart')]},
      {'kind': 'chain', 'id': 'K3', 'name': 'Given up', 'outcome': 'cancelled', 'at': '2026-11-30T10:00:00.000Z', 'done': 0, 'total': 1, 'members': [member(4, 'Search', 'discarded')]},
      {'kind': 'spec', 'id': '9', 'name': 'Built alone', 'outcome': 'completed', 'at': '2026-11-29T10:00:00.000Z', 'done': 1, 'total': 1, 'members': [member(9, 'Built alone')]},
    ];
    Map<String, dynamic> answer(String? op) => switch (op) {'rails' => {'rails': [], 'capacity': 2}, 'chains' => {'chains': chains}, 'archived_rails' => {'archived': archived}, _ => {'error': {'code': 'not_found', 'message': ''}}};
    Widget list(FakeSpecMcp mcp, String project) => specApp(mcp, SingleChildScrollView(child: SpecRailsList(key: UniqueKey(), projectId: project, onOpen: (_) {})));
    await tester.pumpWidget(list(FakeSpecMcp((op, _) => answer(op)), 'p1'));
    await _settle(tester);
    expect(find.text('Active 1'), findsOneWidget);
    expect(find.text('To be merged'), findsOneWidget);
    expect(find.text('Over'), findsNothing);
    await tester.tap(find.text('Archived 3'));
    await _settle(tester);
    expect(find.text('To be merged'), findsNothing);
    expect(find.text('Completed'), findsNWidgets(2));
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.textContaining('Pull request merged'), findsOneWidget);
    expect(find.textContaining('You cancelled it'), findsOneWidget);
    expect(find.text('#9 · Built alone'), findsOneWidget);
    expect(find.text('#3 · Cart'), findsNothing);
    await tester.tap(find.text('Over'));
    await _settle(tester);
    expect(find.text('#3 · Cart'), findsOneWidget);
    // From before it kept them: no tabs, and the active ones as always.
    await tester.pumpWidget(list(FakeSpecMcp((op, _) => op == 'archived_rails' ? {'error': {'code': 'invalid_input', 'message': 'Unknown op'}} : answer(op)), 'p2'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('rails-tabs')), findsNothing);
    expect(find.text('To be merged'), findsOneWidget);
  });

  testWidgets('a rail that waits says for what in the colour of what is held, when it is tried again, and which limit is used up', (tester) async {
    final next = DateTime.now().add(const Duration(minutes: 5));
    Map<String, dynamic> rail(int id, String standing, Map<String, dynamic> over) => {'id': id, 'title': 'Spec $id', 'standing': standing, 'workedMs': 600000, 'spentUsd': 2, 'limit': {'minutes': 240}, 'criteria': {'total': 4, 'proven': 1}, ...over};
    final mcp = FakeSpecMcp((op, _) => {
          'rails': [
            rail(1, 'paused-provider', {'wait': {'since': '2026-12-19T10:00:00Z', 'next': next.toUtc().toIso8601String(), 'said': 'API Error: 529 Overloaded'}, 'last': {'code': 'waiting-provider', 'detail': 'API Error: 529 Overloaded'}}),
            rail(2, 'paused-signin', {'wait': {'since': '2026-12-19T10:00:00Z', 'said': 'API Error: 401'}, 'last': {'code': 'waiting-signin', 'detail': 'API Error: 401'}}),
            rail(3, 'paused-limit', {'last': {'code': 'waiting-limit', 'detail': 'The daily limit of the project (20 USD) is used up.'}}),
            rail(4, 'stopped', {'stop': {'rule': 'specrailsFailure', 'reason': 'r', 'said': 'API Error: 400 prompt is too long'}}),
          ],
          'capacity': 2,
        });
    late BuildContext context;
    await tester.pumpWidget(specApp(mcp, Builder(builder: (found) {
      context = found;
      return SpecRailsList(projectId: 'p1', onOpen: (_) {});
    })));
    await _settle(tester);
    List<String> row(int id) => [for (final text in tester.widgetList<Text>(find.descendant(of: find.byKey(ValueKey('spec-rail-$id')), matching: find.byType(Text)))) text.data!];
    const facts = '1/4 shown · 10 min of 4 h · \$2.00';
    expect(row(1), ['#1 · Spec 1', 'Paused: service down', facts, "Waiting for the provider's service to work again.", 'Next try at ${cardTime(context, next)}']);
    // What was said is in the Spec: the list is to know which one to open.
    expect(row(2), ['#2 · Spec 2', 'Paused: sign-in needed', facts, 'Waiting for you to sign in.']);
    expect(row(3), ['#3 · Spec 3', 'Paused: spending limit', facts, 'Waiting for a spending limit to reset or be raised. The daily limit of the project (20 USD) is used up.']);
    expect(row(4), ['#4 · Spec 4', 'Stopped: Failure of Specrails', facts, 'Specrails itself kept failing. The agent does not work around that.', 'Its last turn failed: API Error: 400 prompt is too long']);
    for (final standing in ['paused-quota', 'paused-network', 'paused-provider', 'paused-signin', 'paused-engine', 'paused-limit']) {
      expect(specTone(context, 'building', standing: standing), context.colors.warning, reason: standing);
    }
    // Nothing of a rail that waits is at work.
    expect(find.byType(LiveDot), findsNothing);
    expect(find.text('4 rails · 0 working of 2 places'), findsOneWidget);
  });

  testWidgets('how a Spec stands goes under its name where both do not fit, and neither is cut', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<({bool isUnder, bool isCut})> at(double width, String name) async {
      tester.view.physicalSize = Size(width, 400);
      await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: Scaffold(body: NameAndState(name: Text(name, key: const ValueKey('name')), state: const SpecStatePill(state: 'stopped', stop: SpecStop(rule: 'personOnly'))))));
      final pill = find.byType(StateChip), words = tester.renderObject<RenderParagraph>(find.descendant(of: pill, matching: find.byType(RichText)));
      return (isUnder: tester.getTopLeft(pill).dy >= tester.getBottomLeft(find.byKey(const ValueKey('name'))).dy, isCut: words.didExceedMaxLines);
    }

    expect(await at(900, '#7 · Export customers'), (isUnder: false, isCut: false));
    expect(await at(320, '#7 · Export the customers of every shop as a spreadsheet'), (isUnder: true, isCut: false));
  });

  testWidgets('on the board, a Spec whose building is on its way says so, and one that is pressed lights up inside its corners', (tester) async {
    final saved = [recordJson(id: 1, state: 'saved'), recordJson(id: 2, state: 'saved')];
    final mcp = FakeSpecMcp((op, _) => op == 'summaries' ? {'records': [summaryJson(saved[0]), {...summaryJson(saved[1]), 'starting': 'alone'}]} : {});
    await tester.pumpWidget(ProviderScope(
      overrides: [specRepositoryProvider.overrideWithValue(SpecRepository(mcp)), ticketsProvider.overrideWith((ref, pid) async => [_ticket(1, 'Cart badge', 'todo'), _ticket(2, 'Faster search', 'todo')])],
      child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: SpecsZone(projectId: 'p1'))),
    ));
    await _settle(tester);
    String says(int id) => tester.widget<Text>(find.descendant(of: find.descendant(of: find.widgetWithText(SpecTicketTile, '#$id · ${id == 1 ? 'Cart badge' : 'Faster search'}'), matching: find.byType(SpecStatePill)), matching: find.byType(Text))).data!;
    expect([says(1), says(2)], ['Saved', 'Starting']);
    expect(tester.widgetList<Card>(find.byType(Card)).map((card) => card.clipBehavior), everyElement(Clip.antiAlias));
  });

  testWidgets('the board shows each card by where its Spec stands, and opens the Spec', (tester) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final building = recordJson(id: 3, state: 'building', over: {'mode': 'alone', 'proofs': [{'criterionId': 'C1', 'kind': 'test'}]});
    final stopped = recordJson(id: 4, state: 'stopped', over: {'mode': 'alone', 'stop': {'rule': 'budget', 'reason': 'r', 'at': ''}});
    final closed = recordJson(id: 5, state: 'closed');
    var rails = <String, dynamic>{};
    final mcp = FakeSpecMcp((op, args) => switch (op) {
      'summaries' => {'records': [summaryJson(building), summaryJson(stopped), summaryJson(closed)]},
      'rails' => rails,
      _ => standingJson(recordJson(id: 1, state: 'intent', over: {'title': 'Legacy card'})),
    });
    final tickets = [_ticket(1, 'Legacy card', 'todo'), _ticket(2, 'Old done card', 'done'), _ticket(3, 'Export customers', 'in_progress'), _ticket(4, 'Faster search', 'in_progress'), _ticket(5, 'Cart badge', 'done')];
    final overrides = [ticketsProvider.overrideWith((ref, pid) async => tickets)];
    await tester.pumpWidget(ProviderScope(
      overrides: [specRepositoryProvider.overrideWithValue(SpecRepository(mcp)), ...overrides],
      child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: SpecsZone(projectId: 'p1'))),
    ));
    await _settle(tester);
    // What is still worked on, most advanced first; a card with no record reads as an Intent.
    expect(tester.widgetList<SpecTicketTile>(find.byType(SpecTicketTile)).map((t) => t.ticket.id), [4, 3, 1]);
    expect(find.text('Stopped: Limit'), findsOneWidget);
    expect(find.text('On a rail'), findsOneWidget);
    expect(find.text('1/2 shown'), findsOneWidget);
    expect(find.text('Intent'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Closed'), findsOneWidget);
    // Nothing is moved by hand: no status control, no drag.
    expect(find.byType(LongPressDraggable<int>), findsNothing);
    await tester.tap(find.text('#1 · Legacy card'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(find.byType(SpecScreen), findsOneWidget);
    expect(find.text('Intent #1'), findsOneWidget);
    // A card from before Specs had criteria keeps its original text at hand.
    expect(find.byKey(const ValueKey('spec-original-text')), findsOneWidget);
    Navigator.of(tester.element(find.byType(SpecScreen))).pop();
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    await tester.tap(find.text('Closed'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(tester.widgetList<SpecTicketTile>(find.byType(SpecTicketTile)).map((t) => t.ticket.id), [5, 2]);

    // The card of one built alone says how its rail stands, once that is read.
    rails = {'rails': [{'id': 3, 'standing': 'paused-signin'}], 'capacity': 2};
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [specRepositoryProvider.overrideWithValue(SpecRepository(mcp)), ...overrides],
      child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: SpecsZone(projectId: 'p1'))),
    ));
    await _settle(tester);
    expect(find.text('Paused: sign-in needed'), findsOneWidget);
    expect(find.text('On a rail'), findsNothing);

    // The wide board has one column per state; a stopped Spec waits among those being built.
    tester.view.physicalSize = const Size(1900, 900);
    await tester.pumpWidget(ProviderScope(
      overrides: [specRepositoryProvider.overrideWithValue(SpecRepository(mcp)), ...overrides],
      child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: SpecsColumnsBoard(key: ValueKey('wide'), projectId: 'p1'))),
    ));
    await _settle(tester);
    for (final state in ['intent', 'saved', 'building', 'delivered', 'closed', 'discarded']) {
      expect(find.byKey(ValueKey('column-$state')), findsOneWidget);
    }
    expect(find.descendant(of: find.byKey(const ValueKey('column-building')), matching: find.byType(SpecTicketTile)), findsNWidgets(2));
    expect(find.descendant(of: find.byKey(const ValueKey('column-closed')), matching: find.byType(SpecTicketTile)), findsNWidgets(2));
    expect(find.byType(DragTarget<Ticket>), findsNothing);
  });

  test('what a change of a Spec is worth telling the person', () {
    String tr(String key) => key.split('|').first;
    SpecSummary of(String state, {String? mode = 'alone', int pending = 0, String? rule, String title = 'Export customers'}) =>
        SpecSummary.fromJson({'id': 7, 'state': state, 'mode': ?mode, 'title': title, 'amendments': {'pending': pending}, 'stop': rule == null ? null : {'rule': rule, 'reason': 'r'}});
    // The first time a Spec is seen says nothing about what just happened to it.
    expect(specNews(null, of('delivered'), 'Shop', tr), isNull);
    expect(specNews(of('building'), of('delivered'), 'Shop', tr), (title: '✅ Delivered', body: 'Shop · Export customers'));
    // With the person present they are the one who said "deliver".
    expect(specNews(of('building', mode: 'live'), of('delivered', mode: 'live'), 'Shop', tr), isNull);
    expect(specNews(of('building'), of('stopped', rule: 'budget'), '', tr), (title: '⚠️ Stopped by: Limit', body: 'Export customers'));
    expect(specNews(of('building'), of('stopped', rule: 'person', title: ''), 'Shop', tr)!.body, 'Shop · #7');
    expect(specNews(of('stopped', rule: 'budget'), of('stopped', rule: 'budget'), 'Shop', tr), isNull);
    expect(specNews(of('building'), of('building', pending: 1), 'Shop', tr)!.title, 'The agent asks to amend a criterion');
    expect(specNews(of('building', pending: 1), of('building', pending: 1), 'Shop', tr), isNull);
    // It names the rule as the Spec does when it is opened.
    for (final rule in ['machine', 'keepTheBar', 'personOnly', 'noProgress', 'specrailsFailure', 'prClosed', 'missionElsewhere', 'missionArchived', 'person']) {
      expect(specNews(of('building'), of('stopped', rule: rule), 'Shop', tr)!.title, '⚠️ Stopped by: ${ruleNames[rule]!}');
    }
  });

  test('the phone tells a rail that delivered or stopped in any project, once it knows how the Spec stood', () async {
    final manager = ConnectionManager(), transport = _Transport();
    manager.adopt(transport);
    final building = recordJson(state: 'building', over: {'mode': 'alone'});
    final told = <({String title, String body, String? projectId})>[];
    final container = ProviderContainer(overrides: [
      connectionManagerProvider.overrideWithValue(manager),
      projectsProvider.overrideWith((ref) async => [Project(id: 'p1', slug: 'shop', name: 'Shop', providers: const ['claude'])]),
      specRepositoryProvider.overrideWithValue(SpecRepository(FakeSpecMcp((_, _) => {'records': [summaryJson(building)]}))),
      outcomeSinkProvider.overrideWithValue(({required title, required body, projectId}) => told.add((title: title, body: body, projectId: projectId))),
    ]);
    addTearDown(container.dispose);
    addTearDown(manager.dispose);
    await container.read(projectsProvider.future);
    container.read(specNewsAnnouncerProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    void hear(Map<String, dynamic> record, {String project = 'p1'}) => transport.emit({'type': 'spec_record_updated', 'projectId': project, 'ticketId': record['id'], 'summary': summaryJson(record)});
    hear(recordJson(state: 'delivered', over: {'mode': 'alone'}));
    hear(recordJson(state: 'delivered', over: {'mode': 'alone'}));
    // A Spec never seen before: its first change says nothing yet, the next one does.
    hear(recordJson(id: 9, state: 'building', over: {'mode': 'alone', 'title': 'Search'}), project: 'p9');
    hear(recordJson(id: 9, state: 'stopped', over: {'mode': 'alone', 'title': 'Search', 'stop': {'rule': 'noProgress', 'reason': 'r', 'at': ''}}), project: 'p9');
    transport.emit({'type': 'ticket_updated', 'projectId': 'p1'});
    await Future<void>.delayed(Duration.zero);
    expect(told, [(title: '✅ Delivered', body: 'Shop · Export customers', projectId: 'p1'), (title: '⚠️ Stopped by: No progress', body: 'Search', projectId: 'p9')]);
  });

  testWidgets('a Spec is read again over a link that takes the place of another, and says when its computer is out of reach', (tester) async {
    final manager = ConnectionManager()..adopt(FakeTransport());
    addTearDown(manager.dispose);
    var title = 'Export customers';
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'chains' => {'chains': []},
      'summaries' => {'records': [summaryJson(recordJson(over: {'title': title}))]},
      _ => standingJson(recordJson(over: {'title': title})),
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [connectionManagerProvider.overrideWithValue(manager), desktopSessionProvider.overrideWithValue(manager), specRepositoryProvider.overrideWithValue(SpecRepository(mcp))],
      child: MaterialApp(theme: buildAppTheme(), home: Builder(builder: (context) => TextButton(onPressed: () => openSpecScreen(context, projectId: 'p1', specId: 7), child: const Text('Open')))),
    ));
    await tester.tap(find.text('Open'));
    await _settle(tester);
    expect(find.text('Export customers'), findsOneWidget);
    title = 'Export the customers of a shop';
    // The phone wakes: the link it had does not answer, and it is replaced without going offline.
    final other = FakeTransport();
    manager.adopt(other);
    await _settle(tester);
    expect(find.text(title), findsOneWidget);
    const away = 'Disconnected · showing the last received state.';
    other.emitState(PeerState.closed);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(away), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text(away), findsOneWidget);
    manager.adopt(FakeTransport());
    await _settle(tester);
    expect(find.text(away), findsNothing);
  });

  testWidgets('a project kept live reads its Specs again when Desktop says one changed', (tester) async {
    final manager = ConnectionManager(), transport = _Transport();
    manager.adopt(transport);
    addTearDown(manager.dispose);
    final mcp = FakeSpecMcp((op, _) => op == 'rails' ? {'rails': [], 'capacity': 2} : {'records': []});
    await tester.pumpWidget(ProviderScope(
      overrides: [connectionManagerProvider.overrideWithValue(manager), specRepositoryProvider.overrideWithValue(SpecRepository(mcp))],
      child: MaterialApp(theme: buildAppTheme(), home: Scaffold(body: ProjectLive(projectId: 'p1', child: SpecRailsList(projectId: 'p1', onOpen: (_) {})))),
    ));
    await _settle(tester);
    final before = mcp.calls.length;
    transport.emit({'type': 'spec_record_updated', 'projectId': 'p2', 'ticketId': 1, 'summary': {'id': 1, 'state': 'saved'}});
    await _settle(tester);
    expect(mcp.calls.length, before);
    transport.emit({'type': 'spec_record_updated', 'projectId': 'p1', 'ticketId': 1, 'summary': {'id': 1, 'state': 'saved'}});
    await _settle(tester);
    expect(mcp.calls.length, greaterThan(before));
  });

  for (final (name, open) in [
    ('Spec', (BuildContext home) => openSpecScreen(home, projectId: 'p1', specId: 7)),
    ('chain', (BuildContext home) => openChainScreen(home, projectId: 'p1', chainId: 'K1')),
  ]) {
    testWidgets('a $name opened with no project behind it changes as it does on the computer, also while the phone was out of reach', (tester) async {
      final manager = ConnectionManager(), transport = FakeTransport(open: true);
      manager.adopt(transport);
      addTearDown(manager.dispose);
      var title = 'Export customers';
      Map<String, dynamic> spec() => recordJson(over: {'title': title});
      final mcp = FakeSpecMcp((op, _) => switch (op) {
        'state' => standingJson(spec()),
        'chains' => {'chains': [{'id': 'K1', 'standing': 'ready', 'members': [{'id': 7, 'title': title, 'state': 'saved'}]}]},
        _ => {'records': [summaryJson(spec())]},
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [connectionManagerProvider.overrideWithValue(manager), specRepositoryProvider.overrideWithValue(SpecRepository(mcp))],
        child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: SizedBox(key: ValueKey('home')))),
      ));
      open(tester.element(find.byKey(const ValueKey('home')))).ignore();
      await _settle(tester);
      expect(find.textContaining(title), findsOneWidget);
      title = 'Export the customers of a shop';
      transport.emit({'type': 'spec_record_updated', 'projectId': 'p1', 'ticketId': 7, 'summary': summaryJson(spec())});
      await _settle(tester);
      expect(find.textContaining(title), findsOneWidget);
      transport.emitState(PeerState.closed);
      await _settle(tester);
      title = 'Export the customers of every shop';
      transport.emitState(PeerState.connected);
      await _settle(tester);
      expect(find.textContaining(title), findsOneWidget);
    });
  }
}
