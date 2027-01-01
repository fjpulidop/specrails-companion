import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/features/missions/status_pills.dart' show LiveDot, MissionPill;
import 'package:specrails_companion/features/specs/mission_specs.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart' show SpecScreen;
import 'spec_test_support.dart';

// What a mission is about, in the row above its message box: its Spec, the plan it holds, or both.

typedef Json = Map<String, dynamic>;
Finder _by(String key) => find.byKey(ValueKey(key));

/// The missions that were gone to.
final _missions = <String>[];

/// Whether the row leads to each Spec.
final _opens = <int, bool>{};

/// The pills of the mission `conv-1`, whose Spec is [own], which is defining the Intents [beside] it too, and whose plan is [chain].
/// [project]: every other Spec of the project.
Future<void> _row(WidgetTester tester, {Json? own, List<Json> beside = const [], List<Json> project = const [], Json? chain, Json over = const {}}) async {
  _missions.clear();
  final mcp = FakeSpecMcp((op, args) => switch (op) {
    'chains' => {'chains': [?chain]},
    'summaries' when (args['options'] as Map)['conversation'] == null => {'records': [for (final one in [?own, ...beside, ...project]) summaryJson(one)]},
    'state' => own == null ? {} : standingJson(own, over: over),
    'summaries' => {'records': [if (own != null) {...summaryJson(own), ...?over['summary'] as Json?}, for (final other in beside) summaryJson(other)]},
    _ => {},
  });
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(specApp(
    mcp,
    Consumer(builder: (context, ref, _) {
      for (var id = 5; id < 14; id++) {
        _opens[id] = missionRowOpens(ref, projectId: 'p1', missionId: 'conv-1', specId: id);
      }
      return Wrap(children: missionSpecPills(context, ref, projectId: 'p1', missionId: 'conv-1', working: false, onOpenMission: _missions.add));
    }),
  ));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// What each pill says, in their order.
List<String> _says(WidgetTester tester) => [for (final pill in find.byType(MissionPill).evaluate()) tester.widget<Text>(find.descendant(of: find.byWidget(pill.widget), matching: find.byType(Text))).data!];

/// Which pills there are, in their order.
List<String> _pills(WidgetTester tester) => [for (final wrap in tester.widgetList<Wrap>(find.byType(Wrap)).take(1)) for (final pill in wrap.children) (pill.key! as ValueKey<String>).value];

Json _own(String state, {int id = 9, String mission = 'conv-1', Json over = const {}}) => recordJson(id: id, state: state, over: {'conversationId': mission, ...over});
Json _plan(List<(int, String)> steps, {String state = 'running', String standing = 'working'}) => {
  'id': 'K1', 'name': 'Reports', 'state': state, 'standing': standing, 'total': steps.length, 'done': steps.where((step) => step.$2 == 'closed' || step.$2 == 'delivered').length, 'conversationId': 'conv-1', //
  'members': [for (final (id, now) in steps) {'id': id, 'title': 'Step $id', 'state': now}],
};

void main() {
  testWidgets('a plan is one pill for all its Specs, the mission’s own among them', (tester) async {
    await _row(tester, own: _own('building', id: 7), chain: _plan([(7, 'building'), (8, 'saved')]));
    expect(_says(tester), ['Working · 0/2 finished · Reports']);
  });

  testWidgets('finished, it says how it ended until the mission goes on with something else, and then while something of it is not merged', (tester) async {
    final delivered = _plan([(7, 'closed'), (8, 'delivered')], standing: 'done'), closed = _plan([(7, 'closed'), (8, 'closed')], state: 'done', standing: 'done');
    await _row(tester, own: _own('delivered', id: 8), chain: delivered);
    expect([_says(tester).single, tester.any(_by('pill-plan'))], [endsWith('not merged yet · Reports'), true]);
    await _row(tester, chain: closed);
    expect([_says(tester).length, tester.any(_by('pill-plan'))], [1, true]);
    await _row(tester, own: _own('intent'), chain: delivered);
    expect([tester.any(_by('pill-plan')), tester.any(_by('pill-spec'))], [true, true]);
    await _row(tester, own: _own('intent'), chain: closed);
    expect([tester.any(_by('pill-plan')), tester.any(_by('pill-spec'))], [false, true]);
  });

  testWidgets('what the mission defines beside its plan is in front of it, unless the plan waits for them; what it had built before is not that', (tester) async {
    final works = _plan([(7, 'building'), (8, 'saved')]);
    await _row(tester, own: _own('intent'), chain: works);
    expect(_pills(tester), ['pill-spec', 'pill-plan']);
    await _row(tester, own: _own('building'), chain: works);
    expect(_pills(tester), ['pill-spec', 'pill-plan']);
    await _row(tester, own: _own('delivered', id: 5), chain: works);
    expect([_pills(tester), _opens[5]], [['pill-plan'], true]);
    final stopped = _plan([(7, 'stopped'), (8, 'saved')], standing: 'stopped');
    await _row(tester, own: _own('intent'), chain: stopped);
    expect(_pills(tester), ['pill-plan', 'pill-spec']);
  });

  testWidgets('each Intent that it is defining has a pill of its own, which says which one it is when there are several', (tester) async {
    await _row(tester, own: _own('intent'), beside: [_own('intent', id: 11), _own('intent', id: 12)]);
    expect(_pills(tester), ['pill-spec', 'pill-spec-11', 'pill-spec-12']);
    expect(_says(tester), [startsWith('Intent #9 · '), startsWith('Intent #11 · '), startsWith('Intent #12 · ')]);
    expect([for (final id in [9, 11, 12, 13]) _opens[id]], [true, true, true, false]);
    // What waits for them may be of either.
    await _row(tester, own: _own('saved'), beside: [_own('intent', id: 11)]);
    expect(_says(tester), ['Spec #9 · Saved', startsWith('Intent #11 · ')]);
    await _row(tester, own: _own('intent'));
    expect(_says(tester), [isNot(contains('#'))]);
    // The steps of its plan are in the plan.
    await _row(tester, own: _own('intent'), beside: [_own('intent', id: 8), _own('intent', id: 11)], chain: _plan([(7, 'building'), (8, 'intent')]));
    expect(_pills(tester), ['pill-spec', 'pill-spec-11', 'pill-plan']);
    await tester.tap(_by('pill-spec-11'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<SpecScreen>(find.byType(SpecScreen)).specId, 11);
  });

  testWidgets('what it built stays there while it goes on with something else, until it is merged', (tester) async {
    final others = [_own('delivered', id: 5), _own('closed', id: 6), _own('saved', id: 7), _own('delivered', id: 8, mission: 'conv-2')];
    await _row(tester, own: _own('intent'), project: others);
    expect(_pills(tester), ['pill-spec', 'pill-spec-5']);
    expect(_says(tester), [startsWith('Intent #9 · '), 'Spec #5 · Delivered · 0/2 shown']);
    expect([for (final id in [5, 6, 7, 8]) _opens[id]], [true, false, false, false]);
    // Also the ones it built before, while it builds the last one.
    await _row(tester, own: _own('building'), project: [_own('stopped', id: 5), ...others.skip(1)]);
    expect(_says(tester), [startsWith('Spec #9 · '), startsWith('Spec #5 · The Spec stopped')]);
    await tester.tap(_by('pill-spec-5'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<SpecScreen>(find.byType(SpecScreen)).specId, 5);
  });

  testWidgets('an Intent that another mission took up asks for nothing here: it says so, and leads there', (tester) async {
    await _row(tester, own: _own('intent', mission: 'conv-2'));
    expect(_says(tester), ['Goes on in another mission']);
    await tester.tap(_by('pill-spec'));
    await tester.pumpAndSettle();
    expect(find.text('This Intent goes on in another mission: read it, change it and agree to it there.'), findsOneWidget);
    await tester.tap(_by('spec-went-on-open'));
    await tester.pumpAndSettle();
    expect(_missions, ['conv-2']);
  });

  testWidgets('a plan that another mission took up goes on there with all its steps, also once they are built', (tester) async {
    const plan = {'plan': {'id': 'K1', 'name': 'Reports', 'conversationId': 'conv-2'}};
    for (final own in [_own('intent', mission: 'conv-2'), _own('building', mission: 'conv-3', over: {'mode': 'alone'}), _own('closed', mission: 'conv-3')]) {
      await _row(tester, own: own, over: {'summary': plan});
      expect(_says(tester), ['Goes on in another mission'], reason: '${own['state']}');
      await tester.tap(_by('pill-spec'));
      await tester.pumpAndSettle();
      expect([tester.any(find.text('Reports')), tester.any(find.text('This plan goes on in another mission, with all its steps.'))], [true, true]);
      await tester.tap(_by('spec-went-on-open'));
      await tester.pumpAndSettle();
      expect(_missions, ['conv-2']);
    }
    // It holds a plan of its own by now.
    await _row(tester, own: _own('building', id: 7), chain: _plan([(7, 'building'), (8, 'saved')]), over: {'summary': plan});
    expect(_says(tester), ['Working · 0/2 finished · Reports']);
  });

  testWidgets('a Spec that another mission builds says how it is, and nothing of it waits for them here', (tester) async {
    final stopped = _own('stopped', mission: 'conv-2', over: {'mode': 'alone', 'stop': {'rule': 'budget', 'reason': ''}});
    await _row(tester, own: stopped);
    expect([_says(tester).single, find.byIcon(Icons.pending_actions_outlined).evaluate().length], [startsWith('Spec · Stopped'), 0]);
    await _row(tester, own: {...stopped, 'conversationId': 'conv-1'});
    expect([_says(tester).single, find.byIcon(Icons.pending_actions_outlined).evaluate().length], [startsWith('The Spec stopped'), 1]);
  });

  testWidgets('saved and being started, wherever that was asked for, it says so; and that it could not be', (tester) async {
    await _row(tester, own: _own('saved'), over: {'summary': {...summaryJson(_own('saved')), 'starting': 'alone'}});
    expect([_says(tester), find.byType(LiveDot).evaluate().length], [['Starting'], 1]);
    await _row(tester, own: _own('saved', over: {'notStarted': {'reason': 'The checkout could not be made.'}}));
    expect([_says(tester), find.byIcon(Icons.pending_actions_outlined).evaluate().length], [['It could not start'], 1]);
  });

  test('the replies of a message go once it has been answered another way', () {
    final asked = DateTime.utc(2030, 1, 1, 10);
    SpecStanding standing(String state, {Json over = const {}, Json with_ = const {}}) => SpecStanding.fromJson(standingJson(_own(state, over: over), over: with_));
    const before = '2030-01-01T09:00:00Z', after = '2030-01-01T10:05:00Z';
    expect([
      isAnsweredSince(null, asked),
      isAnsweredSince(standing('intent'), asked),
      isAnsweredSince(standing('building', over: {'agreed': {'at': before, 'then': 'live'}}), asked),
      isAnsweredSince(standing('building', over: {'agreed': {'at': after, 'then': 'live'}}), asked),
      isAnsweredSince(standing('delivered', over: {'delivery': {'deliveredAt': after}}), asked),
      isAnsweredSince(standing('building', with_: {'delivering': true}), asked),
      isAnsweredSince(standing('saved', with_: {'summary': {...summaryJson(_own('saved')), 'starting': 'live'}}), asked),
    ], [false, false, false, true, true, true, true]);
  });
}
