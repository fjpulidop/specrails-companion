import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/cloud/cloud_order_providers.dart' show MissionComputer, missionComputerProvider;
import 'package:specrails_companion/data/cloud/cloud_orders.dart' show OrderPlace;
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/schedule_providers.dart';
import 'package:specrails_companion/features/schedule/schedule_form.dart';
import 'package:specrails_companion/features/schedule/schedule_screen.dart';
import 'schedule_test_support.dart';

Finder _key(String key) => find.byKey(ValueKey(key));
ScheduleScreen _screen([void Function(String, String, String)? open]) => ScheduleScreen(onOpenMission: open ?? (_, _, _) {});

/// Reads answer with [page] and the form; the first try of what changes something is asked about, and its yes is done.
ScheduleTools _tools({Map<String, dynamic>? page, Map<String, dynamic>? form}) => ScheduleTools((tool, args) {
  final options = args['options'] as Map? ?? const {};
  if (args['action'] != 'schedule') return null;
  if (options['op'] == null) return ok(options['view'] == 'mobile_new' ? form ?? choices() : page ?? night());
  return args['confirm'] == null ? held(args) : ok();
});

/// The computer where their last mission began.
class _LastMission extends MissionComputer {
  final String id;
  _LastMission(this.id);
  @override
  String? build() => id;
}

void main() {
  testWidgets('what starts tonight and how last night went, each with what it waits for', (tester) async {
    final tools = _tools();
    await pumpSchedule(tester, tools, _screen());
    expect(find.text('Scheduled'), findsOneWidget);
    expect(find.text('Tonight, 23:30'), findsOneWidget);
    expect(find.text('in 43 min'), findsOneWidget);
    // A chain goes whole, by its name.
    expect(find.text('Order notices'), findsOneWidget);
    expect(find.text('online-shop · 3 in a chain'), findsOneWidget);
    expect(find.text('#54 Filter orders by date'), findsOneWidget);
    expect(find.text('Sign in to Codex'), findsOneWidget);
    expect(find.text('Last night'), findsOneWidget);
    expect(find.text('2 delivered'), findsOneWidget);
    expect(find.text('Stopped: the same failure came back'), findsOneWidget);
    expect(find.text('PR 27'), findsOneWidget);
    expect(tools.calls.single, {'tool': 'specrails_specs', 'action': 'schedule', 'options': {'view': 'mobile'}});
  });

  testWidgets('what starts now is asked first, and what is left for tonight again is not', (tester) async {
    final tools = _tools();
    await pumpSchedule(tester, tools, _screen());
    await tester.tap(find.text('Order notices'));
    await tester.pumpAndSettle();
    expect(find.text('Open chain'), findsOneWidget);
    expect(find.text('Move to another time…'), findsOneWidget);
    await tester.tap(find.text('Launch now'));
    await tester.pumpAndSettle();
    expect(find.text('They start at that hour.'), findsOneWidget);
    expect(tools.changes, hasLength(1));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    tools.calls.clear();
    await tester.tap(_key('schedule-act-tonight_all'));
    await tester.pumpAndSettle();
    expect(find.text('They start at that hour.'), findsNothing);
    expect(tools.changes.map((one) => one['confirm']), [null, 't1']);
    expect(tools.changes.last, containsPair('options', {'op': 'move', 'at': 'tonight'}));
  });

  testWidgets('the menu of a list changes its hour and its limits, and keeps the hour when it is the same', (tester) async {
    final tools = _tools();
    await pumpSchedule(tester, tools, _screen());
    await tester.tap(_key('schedule-more-schedule:g1'));
    await tester.pumpAndSettle();
    // Reading it is opening it: it is not offered where it is open.
    expect(find.text('See it'), findsNothing);
    await tester.tap(find.text('Change time and limits…'));
    await tester.pumpAndSettle();
    await tester.tap(_key('schedule-share'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30%'));
    await tester.pumpAndSettle();
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    expect(tools.changes.last, {'tool': 'specrails_specs', 'action': 'schedule', 'ref': 'schedule:g1', 'options': {'op': 'set', 'until': '07:00', 'keepFree': 30, 'spendUsd': null}, 'confirm': 't1'});
    expect(find.byType(ScheduleFormScreen), findsNothing);
  });

  testWidgets('with nothing in it, it says how it begins', (tester) async {
    await pumpSchedule(tester, _tools(page: {'lists': [], 'empty': {'title': 'Nothing scheduled', 'body': 'Leave Specs ready and they start by themselves.'}}), _screen());
    expect(find.text('Nothing scheduled'), findsOneWidget);
    expect(_key('schedule-new'), findsOneWidget);
  });

  testWidgets('an earlier Desktop, and one that does not answer', (tester) async {
    await pumpSchedule(tester, _tools(), _screen(), serves: false);
    expect(find.text('Update Specrails on that computer to schedule from here.'), findsOneWidget);
    expect(_key('schedule-new'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    final tools = _tools()..answer = (_, _) => failed('unreachable', 'It did not answer.');
    await pumpSchedule(tester, tools, _screen());
    expect(find.text('Try again'), findsOneWidget);
    tools.answer = (_, _) => ok(night());
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Tonight, 23:30'), findsOneWidget);
  });

  testWidgets('a chain and a Spec are left for tonight with one tap, and nothing more is asked', (tester) async {
    final tools = _tools();
    await pumpSchedule(tester, tools, _screen());
    await tester.tap(_key('schedule-new'));
    await tester.pumpAndSettle();
    final send = find.descendant(of: _key('schedule-send'), matching: find.text('Schedule'));
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(tools.changes, isEmpty, reason: 'nothing is chosen yet');
    await tester.tap(_key('schedule-choice-chain:shop/K3'));
    await tester.tap(_key('schedule-choice-spec:shop/54'));
    await tester.pumpAndSettle();
    expect(find.text('You now have 71% of Claude left this week.'), findsOneWidget);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(tools.changes.last, {
      'tool': 'specrails_specs', 'action': 'schedule', 'refs': ['chain:shop/K3', 'spec:shop/54'], //
      'options': {'op': 'add', 'at': 'tonight', 'until': '07:00', 'keepFree': 20, 'spendUsd': null}, 'confirm': 't1',
    });
    expect(find.byType(ScheduleFormScreen), findsNothing);
  });

  testWidgets('another day and hour are of the clock of the computer, and a list brings its own limits', (tester) async {
    final tools = _tools(form: choices(withList: true));
    await pumpSchedule(tester, tools, const ScheduleFormScreen(ScheduleForm.add(refs: ['spec:shop/54'])));
    expect(find.text('30%'), findsOneWidget);
    await tester.tap(_key('schedule-start'));
    await tester.pumpAndSettle();
    expect(find.text('2 Specs'), findsOneWidget);
    await tester.tap(find.text('Another day or time…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomorrow'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    expect((tools.changes.last['options'] as Map)['at'], '2027-01-02T23:30');
  });

  testWidgets('a limit in dollars only where they ask for one, and it has to be an amount', (tester) async {
    final tools = _tools();
    await pumpSchedule(tester, tools, const ScheduleFormScreen(ScheduleForm.add(refs: ['spec:shop/54'])));
    expect(_key('schedule-spend'), findsNothing);
    await tester.tap(_key('schedule-add-spend'));
    await tester.pumpAndSettle();
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    expect(tools.changes, isEmpty);
    await tester.enterText(_key('schedule-spend'), '12,5');
    await tester.pumpAndSettle();
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    expect((tools.changes.last['options'] as Map)['spendUsd'], 12.5);
  });

  testWidgets('what changed while they chose is shown before it is done', (tester) async {
    final tools = ScheduleTools((_, args) {
      final options = args['options'] as Map;
      if (options['op'] == null) return ok(choices());
      return switch (args['confirm']) { null => held(args), 't1' => held(args, token: 't2', stale: true), _ => ok() };
    });
    await pumpSchedule(tester, tools, const ScheduleFormScreen(ScheduleForm.add(refs: ['spec:shop/54'])));
    await tester.tap(_key('schedule-send'));
    // The button under it is still working.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('This changed on Desktop. Review it again.'), findsOneWidget);
    expect(find.byType(ScheduleFormScreen), findsOneWidget);
  });

  testWidgets('from a Spec, it or its whole chain is chosen already; one that cannot have an hour yet says why', (tester) async {
    final tools = _tools();
    await pumpSchedule(tester, tools, const ScheduleFormScreen(ScheduleForm.add(about: (projectId: 'p1', specId: 52))));
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    expect(tools.changes.last['refs'], ['chain:shop/K3']);
    await tester.pumpWidget(const SizedBox());
    await pumpSchedule(tester, tools, const ScheduleFormScreen(ScheduleForm.add(about: (projectId: 'p1', specId: 60))));
    expect(find.textContaining('Its Intent is not saved yet'), findsOneWidget);
  });

  testWidgets('the ones that cannot have an hour yet say why, and nobody sends them', (tester) async {
    final tools = _tools();
    await pumpSchedule(tester, tools, const ScheduleFormScreen(ScheduleForm.add(refs: ['spec:shop/60'])));
    await tester.tap(_key('schedule-not-yet'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Its Intent is not saved yet'), findsOneWidget);
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    expect(tools.changes, isEmpty);
  });

  testWidgets('through the cloud it is asked of the computer that they choose, and the chosen Specs were of the other one', (tester) async {
    OrderPlace place(String id, String name) => OrderPlace(id: id, name: name, platform: 'darwin', lastSeen: DateTime.now(), accepts: true, project: true, compared: true, app: '4.4.0');
    final tools = _tools();
    await pumpSchedule(tester, tools, const ScheduleFormScreen(ScheduleForm.add(refs: ['spec:shop/54'])), also: [
      sourceProvider.overrideWithValue(DataSource.cloud),
      schedulePlacesProvider.overrideWith((ref) async => [place('mac', 'MacBook'), place('pc', 'Tower')]),
    ]);
    expect(tools.calls.single['on'], 'mac');
    await tester.tap(_key('schedule-place'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tower'));
    await tester.pumpAndSettle();
    expect(tools.calls.last, containsPair('on', 'pc'));
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    expect(tools.changes, isEmpty);
    await tester.tap(_key('schedule-choice-chain:shop/K3'));
    await tester.pumpAndSettle();
    await tester.tap(_key('schedule-send'));
    await tester.pumpAndSettle();
    expect(tools.changes.last, allOf(containsPair('on', 'pc'), containsPair('refs', ['chain:shop/K3']), containsPair('confirm', 't1')));
  });

  group('through the cloud, with a computer of an earlier Specrails', () {
    OrderPlace place(String id, String name, {Duration ago = Duration.zero}) => OrderPlace(id: id, name: name, platform: 'darwin', lastSeen: DateTime.now().subtract(ago), accepts: true, project: true, compared: true, app: '4.3.0');
    // What it says of a call that names no project: it does not know that what has an hour is of none.
    ScheduleTools tools(Set<String> older) {
      final those = _tools();
      final answer = those.answer;
      return those..answer = (tool, args) => older.contains(args['on']) ? failed('project_not_allowed', 'This call is not about that project.') : answer(tool, args);
    }
    List<Override> computers(List<OrderPlace> places) => [sourceProvider.overrideWithValue(DataSource.cloud), schedulePlacesProvider.overrideWith((ref) async => places), missionComputerProvider.overrideWith(() => _LastMission('pc'))];

    testWidgets('the next one is asked, its page is shown, and what is pressed goes to that one', (tester) async {
      final asked = tools({'pc'});
      await pumpSchedule(tester, asked, _screen(), also: computers([place('pc', 'Tower'), place('mac', 'MacBook')]));
      expect([for (final one in asked.calls) one['on']], ['pc', 'mac']);
      expect(find.text('Tonight, 23:30'), findsOneWidget);
      expect(find.text('MacBook'), findsOneWidget);
      await tester.tap(_key('schedule-act-tonight_all'));
      await tester.pumpAndSettle();
      expect(asked.changes.map((one) => one['on']), everyElement('mac'));
      // It is not asked again, and the form is of the same one.
      asked.calls.clear();
      await tester.tap(_key('schedule-new'));
      await tester.pumpAndSettle();
      expect([for (final one in asked.calls) one['on']], everyElement('mac'));
    });

    testWidgets('the one that they choose says that it is to be updated, and they can go back', (tester) async {
      final asked = tools({'pc'});
      await pumpSchedule(tester, asked, _screen(), also: computers([place('pc', 'Tower'), place('mac', 'MacBook')]));
      await tester.tap(_key('schedule-computer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tower'));
      await tester.pumpAndSettle();
      expect(find.text('Update Specrails on that computer to schedule from here.'), findsOneWidget);
      expect(find.textContaining('not about that project'), findsNothing);
      // Nothing of the other one is left on screen.
      expect(find.text('Tonight, 23:30'), findsNothing);
      expect(_key('schedule-new'), findsNothing);
      // Updated meanwhile: it is asked again.
      asked.answer = tools(const {}).answer;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(asked.calls.last['on'], 'pc');
      expect(find.text('Tonight, 23:30'), findsOneWidget);
    });

    testWidgets('with no other, it says to update it', (tester) async {
      await pumpSchedule(tester, tools({'pc'}), _screen(), also: computers([place('pc', 'Tower')]));
      expect(find.text('Update Specrails on that computer to schedule from here.'), findsOneWidget);
      expect(_key('schedule-computer'), findsNothing);
    });

    testWidgets('one that is not there is not the first to be asked', (tester) async {
      final asked = tools(const {});
      await pumpSchedule(tester, asked, _screen(), also: computers([place('pc', 'Tower', ago: const Duration(hours: 9)), place('mac', 'MacBook')]));
      expect(asked.calls.single['on'], 'mac');
    });

    testWidgets('it fits with a long name and large letters, and where it runs is the first thing of the form', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpSchedule(tester, tools({'pc'}), _screen(), size: const Size(320, 568), language: 'de', also: computers([place('pc', 'Tower'), place('mac', 'The old laptop that stays in the kitchen of the house')]));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(_key('schedule-computer')).height, greaterThanOrEqualTo(48));
      await tester.tap(_key('schedule-new'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getTopLeft(_key('schedule-place')).dy, lessThan(tester.getTopLeft(_key('schedule-choice-chain:shop/K3')).dy));
    });

    testWidgets('the form of an earlier one lets them choose another', (tester) async {
      final asked = tools({'pc', 'mac'});
      await pumpSchedule(tester, asked, const ScheduleFormScreen(ScheduleForm.add()), also: computers([place('pc', 'Tower'), place('mac', 'MacBook')]));
      expect(find.text('Update Specrails on that computer to schedule from here.'), findsOneWidget);
      asked.answer = tools({'pc'}).answer;
      await tester.tap(_key('schedule-place'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MacBook').last);
      await tester.pumpAndSettle();
      expect(_key('schedule-form'), findsOneWidget);
      // And back at the earlier one, nothing of the other can be sent.
      await tester.scrollUntilVisible(_key('schedule-place'), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(_key('schedule-place'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tower').last);
      await tester.pumpAndSettle();
      expect(find.text('Update Specrails on that computer to schedule from here.'), findsOneWidget);
      expect(_key('schedule-send'), findsNothing);
    });
  });

  for (final (language, size) in const [('es', Size(320, 568)), ('de', Size(320, 568)), ('ja', Size(390, 844)), ('es', Size(844, 390))]) {
    testWidgets('it fits in $language at ${size.width.toInt()}, with large letters too', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpSchedule(tester, _tools(), _screen(), size: size, language: language);
      expect(tester.takeException(), isNull);
      await tester.tap(_key('schedule-new'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_key('schedule-send').hitTestable(), findsOneWidget);
    });
  }
}
