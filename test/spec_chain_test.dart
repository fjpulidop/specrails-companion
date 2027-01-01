import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/data/spec_repository.dart';
import 'package:specrails_companion/features/missions/mission_event_cards.dart' show cardTime;
import 'package:specrails_companion/features/missions/status_pills.dart' show LiveDot;
import 'package:specrails_companion/features/specs/spec_chain.dart';
import 'package:specrails_companion/features/specs/spec_rails_list.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/specs/spec_ui.dart';
import 'spec_test_support.dart';

Map<String, dynamic> memberJson(int id, String state, {String? title, String? mode, int? waitsFor, Map<String, dynamic>? stop, int proven = 0, bool finished = false, String? standing}) => {
  'id': id,
  'title': title ?? 'Spec $id',
  'state': state,
  'mode': ?mode,
  'criteria': {'total': 3, 'proven': proven},
  'stop': ?stop,
  'finished': finished,
  'waitsFor': ?waitsFor,
  'standing': ?standing,
};

Map<String, dynamic> chainJson({String id = 'K1', String name = 'Milestone 1', String state = 'draft', String standing = 'ready', int done = 0, int? current, String? conversationId, String? heldReason, List<Map<String, dynamic>>? members}) {
  final list = members ?? [memberJson(11, 'saved', title: 'Export customers'), memberJson(12, 'saved', title: 'Import customers'), memberJson(13, 'saved', title: 'Merge duplicates')];
  return {'id': id, 'name': name, 'state': state, 'standing': standing, 'total': list.length, 'done': done, 'current': ?current, 'conversationId': ?conversationId, 'heldReason': ?heldReason, 'members': list};
}

/// A Desktop that takes its time to say the rules of the project.
class _LateRules extends FakeSpecMcp {
  final come = Completer<void>();
  _LateRules(super.answer);

  @override
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) async {
    if ((args['options'] as Map?)?['op'] == null) await come.future;
    return super.read(tool, args);
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('reads a chain as Desktop shows it, and knows what waits for the person', () {
    final chain = SpecChain.fromJson(chainJson(
      state: 'running',
      standing: 'stopped',
      done: 1,
      current: 12,
      conversationId: 'conv-plan',
      members: [memberJson(11, 'closed', finished: true), memberJson(12, 'stopped', stop: {'rule': 'budget', 'reason': 'r'}), memberJson(13, 'saved', waitsFor: 12)],
    ));
    expect((chain.id, chain.name, chain.state, chain.standing, chain.total, chain.done, chain.current), ('K1', 'Milestone 1', 'running', 'stopped', 3, 1, 12));
    expect((chain.launched, chain.over, chain.needsPerson, chain.unsaved), (true, false, true, 0));
    expect(chain.members.map((m) => (m.id, m.state, m.finished, m.waitsFor)), [(11, 'closed', true, null), (12, 'stopped', false, null), (13, 'saved', false, 12)]);
    expect(chain.members[1].stop!.rule, 'budget');
    expect((chain.placeOf(12), chain.placeOf(99)), (2, null));
    // Held by the person: they know. Held by Desktop, with its reason: it waits for them.
    expect(SpecChain.fromJson(chainJson(state: 'held', standing: 'held')).needsPerson, isFalse);
    expect(SpecChain.fromJson(chainJson(state: 'held', standing: 'held', heldReason: 'No checkout.')).needsPerson, isTrue);
    expect(SpecChain.fromJson(chainJson(standing: 'plan', members: [memberJson(1, 'intent'), memberJson(2, 'saved')])).unsaved, 1);
    // What Desktop leaves out reads as a plan with nothing in it.
    final bare = SpecChain.fromJson({'id': 'K2'});
    expect((bare.state, bare.standing, bare.launched), ('draft', 'plan', false));
    expect(bare.members, isEmpty);
  });

  test('finds the chain of a Spec and the plan of a mission', () {
    final chains = [
      SpecChain.fromJson(chainJson(id: 'K1', state: 'done', standing: 'done', conversationId: 'conv-1')),
      SpecChain.fromJson(chainJson(id: 'K2', name: 'Milestone 2', conversationId: 'conv-1', members: [memberJson(21, 'intent')])),
      SpecChain.fromJson(chainJson(id: 'K3', conversationId: 'conv-2', state: 'done', standing: 'done', members: [memberJson(31, 'closed')])),
    ];
    expect(chainOfSpec(chains, 12)!.id, 'K1');
    expect(chainOfSpec(chains, 21)!.id, 'K2');
    expect(chainOfSpec(chains, 99), isNull);
    // The plan being put together or built, not the one that finished; the last one when all did.
    expect(planOfMission(chains, 'conv-1')!.id, 'K2');
    expect(planOfMission(chains, 'conv-2')!.id, 'K3');
    expect(planOfMission(chains, 'conv-9'), isNull);
  });

  test('reads the chains and the project\'s rules, launches and holds, each as the action every client uses', () async {
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'chains' => {'chains': [chainJson()]},
      null => {'rules': rulesJson},
      _ => {},
    });
    final repo = SpecRepository(mcp);
    expect((await repo.chains('p1')).single.name, 'Milestone 1');
    expect((await repo.projectRules('p1')).minutes, 240);
    await repo.launchChain('p1', 'K1', rules: {'budget': {'minutes': 20, 'spendUsd': 3}});
    await repo.launchChain('p1', 'K1');
    await repo.holdChain('p1', 'K1');
    expect(mcp.changes, [
      {'op': 'launch_chain', 'chain': 'K1', 'rules': {'budget': {'minutes': 20, 'spendUsd': 3}}},
      {'op': 'launch_chain', 'chain': 'K1'},
      {'op': 'hold_chain', 'chain': 'K1'},
    ]);
    // Reading the chains is a read: it may be asked again; launching is not.
    expect(isMcpRead({'action': 'record', 'options': {'op': 'chains'}}), isTrue);
    expect(isMcpRead({'action': 'record', 'options': {'op': 'launch_chain'}}), isFalse);
    // A Desktop from before chains has none; any other refusal is an error.
    final old = SpecRepository(FakeSpecMcp((_, _) => {'error': {'code': 'invalid_input', 'message': 'options.op is one of …'}}));
    expect(await old.chains('p1'), isEmpty);
    await expectLater(SpecRepository(FakeSpecMcp((_, _) => {'error': {'code': 'offline', 'message': 'x'}})).chains('p1'), throwsException);
  });

  testWidgets('a chain whose pull request was closed offers to launch it again or give it up, asking first', (tester) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chain = SpecChain.fromJson(chainJson(state: 'held', standing: 'stopped', current: 12, heldReason: 'prClosed', members: [memberJson(12, 'stopped'), memberJson(13, 'stopped')]));
    expect(chain.prClosed, isTrue);
    final mcp = FakeSpecMcp((_, _) => {});
    await tester.pumpWidget(specApp(mcp, SpecChainCard(projectId: 'p1', chain: chain)));
    expect(find.text('Stopped · Pull request closed'), findsOneWidget);
    expect(find.textContaining('Its pull request was closed without being merged.'), findsOneWidget);
    expect(find.text('Launch the chain again'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chain-discard-K1')));
    await tester.pumpAndSettle();
    expect(mcp.changes, isEmpty);
    await tester.tap(find.byKey(const ValueKey('spec-confirm')));
    await tester.pumpAndSettle();
    expect(mcp.changes, [{'op': 'discard_chain', 'chain': 'K1'}]);
  });

  testWidgets('what is said beside the button of a chain has room for its words, also on a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(320, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(specApp(FakeSpecMcp((_, _) => {}), SpecChainCard(projectId: 'p1', chain: SpecChain.fromJson(chainJson(state: 'held', standing: 'held')))));
    expect(find.text('Launch again'), findsOneWidget);
    final said = tester.renderObject<RenderParagraph>(find.descendant(of: find.text('Its order and its name are changed on Desktop.'), matching: find.byType(RichText)));
    expect(said.size.width, greaterThanOrEqualTo(said.getMinIntrinsicWidth(double.infinity)));
  });

  testWidgets('a chain says its name, where it stands, how far it is and each Spec in order', (tester) async {
    final chain = SpecChain.fromJson(chainJson(
      state: 'running',
      standing: 'working',
      done: 1,
      current: 12,
      members: [memberJson(11, 'closed', title: 'Export customers', finished: true, proven: 3), memberJson(12, 'building', title: 'Import customers', mode: 'alone', proven: 1), memberJson(13, 'saved', title: 'Merge duplicates', waitsFor: 12)],
    ));
    await tester.pumpWidget(specApp(FakeSpecMcp((_, _) => {}), SpecChainCard(projectId: 'p1', chain: chain)));
    expect(find.text('Milestone 1'), findsOneWidget);
    expect(find.text('Working'), findsOneWidget);
    expect(find.text('1/3 finished'), findsOneWidget);
    expect(find.text('#12 · Import customers'), findsOneWidget);
    expect(find.text('1/3 shown'), findsOneWidget);
    expect(find.text('Waits for #12'), findsOneWidget);
    expect(find.text('On a rail'), findsOneWidget);
    expect(find.byKey(const ValueKey('chain-hold-K1')), findsOneWidget);
    expect(find.byKey(const ValueKey('chain-launch-K1')), findsNothing);
    expect(find.text('Its order and its name are changed on Desktop.'), findsOneWidget);
    // A Spec opens on a tap.
    await tester.tap(find.byKey(const ValueKey('chain-member-13')));
    await _settle(tester);
    expect(find.byType(SpecScreen), findsOneWidget);
  });

  testWidgets('a delivered Spec of a chain says how its rail stands: still watching its checks is not done', (tester) async {
    final chain = SpecChain.fromJson(chainJson(
      state: 'running',
      standing: 'checks',
      current: 15,
      members: [memberJson(15, 'delivered', mode: 'alone', proven: 3, standing: 'watching-ci'), memberJson(17, 'saved', waitsFor: 15)],
    ));
    await tester.pumpWidget(specApp(FakeSpecMcp((_, _) => {}), SpecChainCard(projectId: 'p1', chain: chain)));
    expect(find.text('Watching the checks'), findsOneWidget);
    expect(find.text('Delivered'), findsNothing);
    expect(find.text('Waits for #15'), findsOneWidget);
  });

  testWidgets('a chain says what the Spec it is at waits for, and is not at work meanwhile', (tester) async {
    Map<String, dynamic> paused(String standing, {String chain = 'working', String state = 'building'}) => chainJson(
      state: 'running',
      standing: chain,
      done: 1,
      current: 12,
      members: [memberJson(11, 'delivered', finished: true, mode: 'alone', standing: 'delivered'), memberJson(12, state, mode: 'alone', standing: standing), memberJson(13, 'saved', waitsFor: 12)],
    );
    late BuildContext context;
    Future<void> show(Map<String, dynamic> json) => tester.pumpWidget(specApp(FakeSpecMcp((_, _) => {}), Builder(builder: (found) {
      context = found;
      final chain = SpecChain.fromJson(json);
      return Column(children: [SpecChainCard(key: UniqueKey(), projectId: 'p1', chain: chain), PlanPill(chain: chain, onTap: () {})]);
    })));

    await show(paused('paused-signin'));
    // The head of the chain and the row of its Spec.
    expect(find.text('Paused: sign-in needed'), findsNWidgets(2));
    expect(find.text('Paused: sign-in needed · 1/3 finished · Milestone 1'), findsOneWidget);
    expect(find.text('Working'), findsNothing);
    expect(find.byType(LiveDot), findsNothing);
    expect(chainTone(context, SpecChain.fromJson(paused('paused-signin'))), context.colors.warning);
    // A pull request whose checks have to be put right waits for its agent in the same way.
    await show(paused('paused-quota', chain: 'checks', state: 'delivered'));
    expect(find.text('Paused: usage limit'), findsNWidgets(2));
    // Back at work, or held by the person whatever its Spec waits for: as before.
    await show(paused('working'));
    expect(find.text('Working'), findsOneWidget);
    expect(find.byType(LiveDot), findsNWidgets(2));
    await show({...paused('paused-quota'), 'state': 'held', 'standing': 'held'});
    expect(find.text('Paused: usage limit'), findsOneWidget);
    expect(find.text('Nothing new starts until it is launched again. A Spec already at work goes on.'), findsOneWidget);
  });

  testWidgets('a chain names what waits for the person, and a plan what is left before it can be launched', (tester) async {
    Future<void> show(Map<String, dynamic> json) async {
      await tester.pumpWidget(specApp(FakeSpecMcp((_, _) => {}), SpecChainCard(key: UniqueKey(), projectId: 'p1', chain: SpecChain.fromJson(json))));
      await tester.pump();
    }

    await show(chainJson(state: 'running', standing: 'stopped', current: 12, members: [memberJson(11, 'closed', finished: true), memberJson(12, 'stopped', stop: {'rule': 'budget', 'reason': 'r'}), memberJson(13, 'saved', waitsFor: 12)]));
    expect(find.text('A Spec stopped'), findsOneWidget);
    expect(find.text('#12 stopped. The Specs behind it wait until it goes on.'), findsOneWidget);
    expect(find.text('Stopped: Limit'), findsOneWidget);
    await show(chainJson(state: 'held', standing: 'held', heldReason: 'Spec #11 could not be started: no checkout.'));
    expect(find.text('Specrails held it: Spec #11 could not be started: no checkout.'), findsOneWidget);
    await show({...chainJson(state: 'held', standing: 'held', heldReason: 'Spec #11 could not be started: as it came.'), 'heldStart': {'spec': 11, 'reason': 'As it came.', 'code': 'repository_has_no_commits'}});
    expect(find.text('Specrails held it: #11 could not start. This project’s repository has no commits yet. Make the first one, and build it again.'), findsOneWidget);
    expect(find.byKey(const ValueKey('chain-launch-again-K1')), findsOneWidget);
    // Held by the person: what holding does. A discarded Spec is quiet: no figure, and not the stop it once had.
    await show(chainJson(state: 'held', standing: 'held', current: 12, members: [memberJson(11, 'discarded', stop: {'rule': 'budget', 'reason': 'r'}), memberJson(12, 'building', mode: 'alone', proven: 1)]));
    expect(find.text('Nothing new starts until it is launched again. A Spec already at work goes on.'), findsOneWidget);
    expect(find.text('0/3 shown'), findsNothing);
    expect(find.text('1/3 shown'), findsOneWidget);
    expect(find.textContaining('Limit'), findsNothing);
    // A plan: how many Specs it holds, and Launch waits until every one is saved.
    await show(chainJson(standing: 'plan', members: [memberJson(11, 'saved'), memberJson(12, 'intent')]));
    expect(find.text('2 Specs'), findsOneWidget);
    expect(find.text('1 Intent is not saved yet.'), findsOneWidget);
    expect(tester.widget<SpecButton>(find.byKey(const ValueKey('chain-launch-K1'))).onPressed, isNull);
    await show(chainJson(state: 'done', standing: 'done', done: 3, members: [memberJson(11, 'delivered', finished: true), memberJson(12, 'delivered', finished: true), memberJson(13, 'delivered', finished: true)]));
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Its order and its name are changed on Desktop.'), findsNothing);
    // Every Spec finished and Desktop has not closed the chain yet: there is nothing left to hold.
    await show(chainJson(state: 'running', standing: 'done', done: 3, members: [memberJson(11, 'delivered', finished: true), memberJson(12, 'delivered', finished: true), memberJson(13, 'delivered', finished: true)]));
    expect(find.byKey(const ValueKey('chain-hold-K1')), findsNothing);
  });

  testWidgets('a chain is launched with one limit for every Spec, held and launched again', (tester) async {
    // Planned by a mission on Codex: that agent builds its Specs unless the person picks another.
    var now = {...chainJson(), 'builtBy': {'provider': 'codex', 'model': 'gpt-5', 'effort': 'high'}};
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'chains' => {'chains': [now]},
      null => {'rules': rulesJson},
      _ => {'chain': now},
    });
    await tester.pumpWidget(specApp(mcp, SpecChainCard(projectId: 'p1', chain: SpecChain.fromJson(now))));
    expect(find.text('Build the plan…'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chain-launch-K1')));
    await _settle(tester);
    expect(find.text('Build the plan'), findsNWidgets(2));
    expect(find.text('Who builds its Specs'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('chain-launch-engine-label'))).data, 'Codex · gpt-5 · High');
    // It opens on the project's own limit: launching as it is sets nothing of its own on any Spec.
    expect(tester.widget<TextField>(find.byKey(const ValueKey('spec-rule-minutes'))).controller!.text, '240');
    await tester.enterText(find.byKey(const ValueKey('spec-rule-minutes')), 'x');
    await tester.pump();
    expect(tester.widget<SpecButton>(find.byKey(const ValueKey('chain-launch-confirm'))).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('spec-rule-minutes')), '20');
    await tester.ensureVisible(find.byKey(const ValueKey('spec-rule-spend-none')));
    await tester.tap(find.byKey(const ValueKey('spec-rule-spend-none')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('spec-rule-spend')), '3');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('chain-launch-confirm')));
    await tester.tap(find.byKey(const ValueKey('chain-launch-confirm')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('chain-launch-sheet')), findsNothing);
    expect(mcp.changes.last, {'op': 'launch_chain', 'chain': 'K1', 'rules': {'budget': {'minutes': 20.0, 'spendUsd': 3.0}}, 'engine': {'provider': 'codex', 'model': 'gpt-5', 'effort': 'high'}});

    now = chainJson(state: 'running', standing: 'working', current: 11);
    await tester.pumpWidget(specApp(mcp, SpecChainCard(key: UniqueKey(), projectId: 'p1', chain: SpecChain.fromJson(now))));
    await tester.tap(find.byKey(const ValueKey('chain-hold-K1')));
    await _settle(tester);
    expect(mcp.changes.last, {'op': 'hold_chain', 'chain': 'K1'});
    now = chainJson(state: 'held', standing: 'held');
    await tester.pumpWidget(specApp(mcp, SpecChainCard(key: UniqueKey(), projectId: 'p1', chain: SpecChain.fromJson(now))));
    await tester.tap(find.byKey(const ValueKey('chain-launch-again-K1')));
    await _settle(tester);
    expect(mcp.changes.last, {'op': 'launch_chain', 'chain': 'K1'});
  });

  testWidgets('launching with the project\'s own limit sets none, and a refusal is told in the sheet', (tester) async {
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'chains' => {'chains': [chainJson()]},
      null => {'rules': rulesJson},
      'launch_chain' => {'error': {'code': 'conflict', 'message': 'Every Spec of a chain is saved before it is launched.'}},
      _ => {},
    });
    await tester.pumpWidget(specApp(mcp, SpecChainCard(projectId: 'p1', chain: SpecChain.fromJson(chainJson()))));
    await tester.tap(find.byKey(const ValueKey('chain-launch-K1')));
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('chain-launch-confirm')));
    await tester.tap(find.byKey(const ValueKey('chain-launch-confirm')));
    await _settle(tester);
    expect(mcp.changes.last, {'op': 'launch_chain', 'chain': 'K1', 'rules': {'budget': null}});
    expect(find.byKey(const ValueKey('chain-launch-failure')), findsOneWidget);
    expect(find.byKey(const ValueKey('chain-launch-sheet')), findsOneWidget);
  });

  testWidgets('a limit written before the project\'s own arrives is the one it is launched with', (tester) async {
    final mcp = _LateRules((op, _) => op == null ? {'rules': rulesJson} : {'chain': chainJson()});
    await tester.pumpWidget(specApp(mcp, SpecChainCard(projectId: 'p1', chain: SpecChain.fromJson(chainJson()))));
    await tester.tap(find.byKey(const ValueKey('chain-launch-K1')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('spec-rule-minutes')), '20');
    mcp.come.complete();
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('chain-launch-confirm')));
    await tester.tap(find.byKey(const ValueKey('chain-launch-confirm')));
    await _settle(tester);
    expect(mcp.changes.last['rules'], {'budget': {'minutes': 20.0, 'spendUsd': null}});
  });

  testWidgets('the pill of a mission that holds a plan says what is left, then how far its chain is', (tester) async {
    Future<String> words(Map<String, dynamic> json) async {
      late String text;
      await tester.pumpWidget(specApp(FakeSpecMcp((_, _) => {}), Builder(builder: (context) {
        text = PlanPill.words(context, SpecChain.fromJson(json));
        return PlanPill(chain: SpecChain.fromJson(json), onTap: () {});
      })));
      return text;
    }

    expect(await words(chainJson(standing: 'plan', members: [memberJson(1, 'saved'), memberJson(2, 'intent'), memberJson(3, 'intent')])), 'Plan of 3 Specs · 2 not saved yet');
    expect(await words(chainJson(members: [memberJson(1, 'saved')])), 'Plan of 1 Spec · Saved');
    final read = {'intent': {'stage': 'checking'}};
    expect(await words({...chainJson(members: [memberJson(1, 'intent')]), ...read}), 'Plan of 1 Spec · Auto Check is reading it with fresh eyes');
    expect(await words({...chainJson(members: [memberJson(1, 'intent')]), ...read, 'kept': {'then': 'alone'}}), 'Leave it to build alone · As soon as it is read');
    expect(await words(chainJson(state: 'running', standing: 'working', done: 1)), 'Working · 1/3 finished · Milestone 1');
    expect(await words(chainJson(state: 'running', standing: 'stopped', done: 1, current: 12)), 'A Spec stopped · 1/3 finished · Milestone 1');
  });

  testWidgets('the rails list opens with the chains of the project, and a Spec says its place in its chain', (tester) async {
    final chains = [
      chainJson(state: 'running', standing: 'working', current: 11, members: [memberJson(11, 'building', mode: 'alone'), memberJson(12, 'saved', waitsFor: 11)]),
      chainJson(id: 'K2', name: 'Merged long ago', state: 'done', standing: 'done', members: [memberJson(1, 'closed', finished: true)]),
    ];
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'chains' => {'chains': chains},
      'rails' => {'rails': [], 'capacity': 2},
      _ => {},
    });
    await tester.pumpWidget(specApp(mcp, Column(children: [SpecRailsList(projectId: 'p1', onOpen: (_) {}), const ChainChip(projectId: 'p1', specId: 12), const ChainChip(projectId: 'p1', specId: 99)])));
    await _settle(tester);
    // No rail yet, and the chain is still there to be seen: the empty state gives way to it.
    expect(find.byKey(const ValueKey('spec-chains')), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-rails-empty')), findsNothing);
    expect(find.byKey(const ValueKey('spec-chain-K1')), findsOneWidget);
    // One whose Specs are all closed is over: it is not listed any more.
    expect(find.byKey(const ValueKey('spec-chain-K2')), findsNothing);
    expect(find.byKey(const ValueKey('spec-chain-chip-12')), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-chain-chip-99')), findsNothing);
  });

  testWidgets('a Spec of a chain on a rail is said once: in its chain\'s row, with what its rail has done', (tester) async {
    Map<String, dynamic> rail(int id, String standing, {String? title}) => {
      'id': id,
      'title': title ?? 'Spec $id',
      'standing': standing,
      'workedMs': 125000,
      'spentUsd': 1.25,
      'limit': <String, dynamic>{},
      'criteria': {'total': 3, 'proven': 3},
      'last': {'code': 'woken-ci', 'at': '2026-12-19T10:00:00.000Z'},
    };
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'chains' => {'chains': [chainJson(state: 'running', standing: 'checks', current: 15, members: [memberJson(15, 'delivered', mode: 'alone', proven: 3, standing: 'watching-ci'), memberJson(17, 'saved', waitsFor: 15)])]},
      'rails' => {'rails': [rail(15, 'watching-ci'), rail(21, 'working', title: 'Built alone')], 'capacity': 2},
      _ => {},
    });
    await tester.pumpWidget(specApp(mcp, SingleChildScrollView(child: SpecRailsList(projectId: 'p1', onOpen: (_) {}))));
    await _settle(tester);
    // Its row in the chain says what the rail row said...
    expect(find.byKey(const ValueKey('chain-member-facts-15')), findsOneWidget);
    expect((tester.widget<Text>(find.byKey(const ValueKey('chain-member-facts-15')))).data, contains('3/3 shown'));
    expect(find.byKey(const ValueKey('chain-member-last-15')), findsOneWidget);
    // ...and the rails below it are the Specs built alone; the count is still of every rail.
    expect(find.byKey(const ValueKey('spec-rail-15')), findsNothing);
    expect(find.byKey(const ValueKey('spec-rail-21')), findsOneWidget);
    expect(find.text('2 rails · 1 working of 2 places'), findsOneWidget);
    // The one that waits has no rail yet: it says what it waits for.
    expect(find.byKey(const ValueKey('chain-member-last-17')), findsNothing);
    expect(find.text('Waits for #15'), findsOneWidget);
  });

  testWidgets('a Spec of a chain says when it is tried again, and what its engine said if its turns failed', (tester) async {
    final next = DateTime.now().add(const Duration(minutes: 5));
    var member = memberJson(15, 'building', mode: 'alone', standing: 'paused-network');
    var rail = <String, dynamic>{'id': 15, 'standing': 'paused-network', 'wait': {'next': next.toUtc().toIso8601String()}, 'last': {'code': 'waiting-network'}};
    Future<BuildContext> show() async {
      late BuildContext context;
      final mcp = FakeSpecMcp((op, _) => op == 'chains' ? {'chains': [chainJson(state: 'running', standing: 'working', current: 15, members: [member])]} : {'rails': [rail]});
      await tester.pumpWidget(specApp(mcp, Builder(key: UniqueKey(), builder: (found) {
        context = found;
        return SpecRailsList(projectId: 'p1', onOpen: (_) {});
      })));
      await _settle(tester);
      return context;
    }

    String under() => tester.widget<Text>(find.byKey(const ValueKey('chain-member-under-15'))).data!;
    final context = await show();
    expect(under(), 'Next try at ${cardTime(context, next)}');
    final stop = {'rule': 'specrailsFailure', 'reason': 'r', 'said': 'API Error: 400 prompt is too long'};
    member = memberJson(15, 'stopped', mode: 'alone', stop: stop);
    rail = {'id': 15, 'standing': 'stopped', 'stop': stop};
    await show();
    expect(under(), 'Its last turn failed: API Error: 400 prompt is too long');
    // Nothing to add, nothing under it.
    member = memberJson(15, 'building', mode: 'alone', standing: 'working');
    rail = {'id': 15, 'standing': 'working', 'last': {'code': 'started'}};
    await show();
    expect(find.byKey(const ValueKey('chain-member-under-15')), findsNothing);
  });

  testWidgets('a chain opened as its own screen follows Desktop, and says so when the chain is gone', (tester) async {
    var chains = [chainJson(state: 'running', standing: 'working', current: 11)];
    final mcp = FakeSpecMcp((op, _) => op == 'chains' ? {'chains': chains} : {});
    await tester.pumpWidget(specApp(mcp, const SizedBox(height: 600, child: ChainScreen(projectId: 'p1', chainId: 'K1'))));
    await _settle(tester);
    expect(find.text('Milestone 1'), findsWidgets);
    expect(find.byKey(const ValueKey('spec-chain-K1')), findsOneWidget);
    chains = [];
    await tester.pumpWidget(specApp(mcp, const SizedBox(height: 600, child: ChainScreen(key: ValueKey('again'), projectId: 'p2', chainId: 'K1'))));
    await _settle(tester);
    expect(find.text('This chain is no longer there.'), findsOneWidget);
  });
}
