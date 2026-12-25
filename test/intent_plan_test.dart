import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/features/specs/spec_chain.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'intent_test_support.dart';

Finder _by(String key) => find.byKey(ValueKey(key));
Finder _says(String text) => find.textContaining(text);
String? _note(WidgetTester tester) => tester.any(_by('intent-note')) ? tester.widget<Text>(_by('intent-note')).data : null;

/// A plan of two steps: one that asks who is told, and a second one with [last] in place of what it says.
IntentDesk _plan([Json last = const {}]) => IntentDesk([
  intentJson(id: 4, over: {'title': 'Points for every purchase', 'outcome': 'Every purchase gives points.', 'openQuestions': [], 'decisions': []}),
  intentJson(id: 5, over: {'title': 'Spend them', 'outcome': 'Points pay for a purchase.', ...last}),
], plan: [4, 5]);

Future<IntentDesk> _open(WidgetTester tester, IntentDesk desk, {Set<String>? may, String language = 'en', double letters = 1, Size size = const Size(390, 2600)}) async {
  await openOn(tester, desk, const ChainScreen(projectId: 'p1', chainId: 'K1'), language: language, letters: letters, size: size, overrides: [if (may != null) canSpecProvider.overrideWith((ref, op) => may.contains(op))]);
  return desk;
}

const _reading = {'reading': {'state': 'reading', 'round': 1}};

void main() {
  testWidgets('a plan says its steps in order, what is theirs to decide of any of them and what will be done, with one yes for all', (tester) async {
    await _open(tester, _plan({'completes': 'The kitchen screen is done.'}));
    final places = [
      for (final text in ['Points for every purchase', 'Every purchase gives points.', '2 criteria', 'Points pay for a purchase.', '3 criteria', 'Its last criteria are written later: The kitchen screen is done.', 'YOURS TO DECIDE', 'Who else is told?', 'WHAT I WILL DO IF YOU SAY NOTHING', 'The two hours count', 'Build the plan'])
        tester.getTopLeft(_says(text).first).dy,
    ];
    expect(places, [...places]..sort());
    // A whole plan is not built live: it is built alone, or saved.
    expect([tester.any(_by('intent-agree-live')), tester.any(_by('intent-limits'))], [false, false]);
    // Each step opens its own card.
    await pressOn(tester, 'plan-step-5');
    expect(tester.widget<SpecScreen>(find.byType(SpecScreen)).specId, 5);
  });

  testWidgets('an answer given on the plan is given to its step', (tester) async {
    final desk = await _open(tester, _plan());
    await pressOn(tester, 'intent-option-0-1');
    expect([desk.records[5]!['openQuestions'][0]['answer'], tester.any(_says('2 criteria'))], ['Nobody', true]);
  });

  testWidgets('one yes builds it, and it is taken back whole', (tester) async {
    final desk = await _open(tester, _plan());
    await pressOn(tester, 'intent-agree-alone');
    expect([for (final record in desk.records.values) record['state']], ['building', 'saved']);
    expect([tester.any(_by('plan-card-K1')), tester.any(_by('intent-gesture'))], [false, false]);
    await pressOn(tester, 'chain-undo-K1');
    expect(desk.acts.last, {'op': 'undo_chain', 'chain': 'K1'});
    expect([_by('plan-card-K1').evaluate().length, _by('intent-gesture').evaluate().length], [1, 1]);
  });

  testWidgets('it is not asked for again while what it builds is made ready', (tester) async {
    final desk = await _open(tester, _plan()), starts = desk.busy = Completer();
    await pressOn(tester, 'intent-agree-alone');
    // Its steps are saved before the first of them starts.
    for (final record in desk.records.values) {
      record..['state'] = 'saved'..['agreed'] = {'at': '2030-01-01T10:00:00Z', 'then': 'alone', 'from': 'phone'};
    }
    await hears(tester);
    await goBy(tester);
    await pressOn(tester, 'chain-launch-K1');
    expect(_by('chain-launch-sheet'), findsNothing);
    starts.complete();
    await goBy(tester);
  });

  testWidgets('while a step is read the yes waits, and goes on by itself', (tester) async {
    final desk = await _open(tester, _plan(_reading));
    await pressOn(tester, 'intent-agree-alone');
    expect([find.text('As soon as it is read').evaluate().length, _note(tester)], [1, 'Press again if you think better of it']);
    desk.reads(5);
    await goBy(tester, 6);
    expect([desk.records[4]!['state'], tester.any(_by('plan-card-K1'))], ['building', false]);
  });

  testWidgets('a question of any step that nobody recommends an answer to holds all of it', (tester) async {
    final desk = await _open(tester, _plan({'openQuestions': [whoAnswers()]}));
    expect([_note(tester), tester.any(find.text('Answer this first'))], ['It waits for your answer to one question', true]);
    await pressOn(tester, 'intent-agree-alone');
    expect(desk.acts, isEmpty);
  });

  testWidgets('with every rail at work they are told, and it waits its turn if they say so', (tester) async {
    final desk = await _open(tester, _plan()..answers['agree_chain'] = [IntentDesk.refusal('to-decide', {'needs': {'place': {'running': 1, 'most': 1}}})]);
    await pressOn(tester, 'intent-agree-alone');
    expect(find.text('Every rail is busy (1 of 1). It will start when one is free'), findsOneWidget);
    expect(desk.records[4]!['state'], 'intent');
    await tester.tap(find.widgetWithText(FilledButton, 'Build the plan').last);
    await goBy(tester);
    expect([desk.records[4]!['state'], desk.acts.last['decided']], ['building', true]);
  });

  testWidgets('Auto Check goes through all of it when they ask it to, says where it is, and stops when they say so', (tester) async {
    final desk = await _open(tester, _plan({'reading': null, 'readerSeen': null}));
    await pressOn(tester, 'plan-auto-check');
    // It also saves them: they are told before.
    expect(desk.acts, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Run Auto Check and save it').last);
    await goBy(tester);
    expect([tester.any(find.text('Auto Check · Spec 1 of 2')), _note(tester)], [true, 'Auto Check is on it, and saves it when it ends']);
    await pressOn(tester, 'intent-agree-alone');
    await pressOn(tester, 'plan-stop-auto-check');
    expect(desk.acts, [{'op': 'auto_check_chain', 'chain': 'K1'}, {'op': 'stop_auto_check_chain', 'chain': 'K1'}]);
    expect([tester.any(find.text('You stopped Auto Check. What it saved stays.')), _note(tester)], [true, 'With the recommended answer to one question']);
  });

  testWidgets('one that was read can still be left to Auto Check, from its menu', (tester) async {
    final desk = await _open(tester, _plan());
    await pressOn(tester, 'plan-more');
    await pressOn(tester, 'plan-move-auto-check');
    expect(desk.acts, [{'op': 'auto_check_chain', 'chain': 'K1'}]);
    expect(find.byKey(const ValueKey('plan-more')), findsNothing);
    for (final (ended, says) in [('done', 'Auto Check went through the whole plan.'), ('failed', 'Auto Check stopped: Specrails could not read an Intent. Nothing you did caused it.')]) {
      desk.planCheck = {'state': ended, 'total': 2, 'done': 2};
      await tester.pumpWidget(const SizedBox());
      await _open(tester, desk);
      expect(find.text(says), findsOneWidget);
    }
  });

  testWidgets('the Auto Check of one of its steps is stopped from the plan too', (tester) async {
    final desk = await _open(tester, _plan({'autoCheck': {'state': 'running', 'pass': 1, 'maxPasses': 2}}));
    expect(find.text('Auto Check · pass 1 of 2'), findsOneWidget);
    await pressOn(tester, 'plan-stop-auto-check');
    expect(desk.acts, [{'op': 'stop_auto_check'}]);
  });

  testWidgets('a step that could not be read says why, and is read again from the plan', (tester) async {
    final desk = await _open(tester, _plan({'reading': {'state': 'failed', 'detail': 'The reader did not answer.'}}));
    expect([tester.any(_says('Auto Check could not read it')), tester.any(find.text('The reader did not answer.'))], [true, true]);
    await pressOn(tester, 'plan-check');
    expect(desk.acts, [{'op': 'check'}]);
  });

  group('the yes that comes back to them takes them to the step it is about', () {
    void isInSight(WidgetTester tester, String what) => expect(tester.getRect(_by('chain-screen')).contains(tester.getRect(_says(what)).center), isTrue, reason: what);

    testWidgets('with something the reader would still change; pressed again, it goes on with it as it is', (tester) async {
      final desk = await _open(tester, _plan(_reading), size: const Size(390, 640));
      await tester.drag(_by('chain-screen'), const Offset(0, -900));
      await pressOn(tester, 'intent-agree-alone');
      desk.reads(5, marks: [markJson('M1')]);
      await goBy(tester, 6);
      expect(_note(tester), 'Auto Check would still change one thing. Press again to go on with it as it is');
      isInSight(tester, 'Auto Check: one thing it would still change');
      await pressOn(tester, 'intent-agree-alone');
      expect(desk.records[4]!['state'], 'building');
    });

    testWidgets('with what it says now, when it is not what they had read', (tester) async {
      final desk = await _open(tester, _plan(), size: const Size(390, 640));
      await tester.drag(_by('chain-screen'), const Offset(0, -900));
      desk.records[5]!['outcome'] = 'Points pay for all of it.';
      await pressOn(tester, 'intent-agree-alone');
      await goBy(tester);
      expect([_note(tester), desk.records[4]!['state']], ['It has just changed. Read it again before you go on', 'intent']);
      isInSight(tester, 'Points pay for all of it.  Changed');
      await pressOn(tester, 'intent-agree-alone');
      expect(desk.records[4]!['state'], 'building');
    });

    testWidgets('also when what changed is inside it, where it is marked too', (tester) async {
      final desk = await _open(tester, _plan(), size: const Size(390, 640));
      desk.records[5]!['criteria'][1]['text'] = 'Points are never lost.';
      await pressOn(tester, 'intent-agree-alone');
      isInSight(tester, 'Spend them  Changed');
      await pressOn(tester, 'plan-step-5');
      expect(find.text('Points are never lost.  Changed'), findsOneWidget);
    });

    testWidgets('when it came to the plan meanwhile, or goes before another now', (tester) async {
      final desk = await _open(tester, _plan());
      desk.records[6] = intentJson(id: 6, over: {'title': 'Points for a friend', 'openQuestions': []});
      desk.plan.add(6);
      await pressOn(tester, 'intent-agree-alone');
      expect([_note(tester), tester.any(find.text('Points for a friend  New')), tester.any(find.text('Spend them'))], ['It has just changed. Read it again before you go on', true, true]);
      desk.plan..clear()..addAll([4, 6, 5]);
      await pressOn(tester, 'intent-agree-alone');
      expect([tester.any(find.text('Points for a friend  Changed')), tester.any(find.text('Spend them  Changed')), tester.any(find.text('Points for every purchase'))], [true, true, true]);
      await pressOn(tester, 'intent-agree-alone');
      expect([for (final record in desk.records.values) record['state']], ['building', 'saved', 'saved']);
    });

    testWidgets('and to the first of them when something was taken out, which nothing there can say', (tester) async {
      final desk = await _open(tester, _plan(), size: const Size(390, 640));
      await tester.drag(_by('chain-screen'), const Offset(0, -900));
      (desk.records[5]!['criteria'] as List).removeLast();
      await pressOn(tester, 'intent-agree-alone');
      expect([_note(tester), desk.records[4]!['state']], ['Something was taken out of it. Read it again before you go on', 'intent']);
      isInSight(tester, 'Every purchase gives points.');
    });

    testWidgets('and says so when they come back to it later', (tester) async {
      final desk = _plan(_reading);
      await openOn(tester, desk, Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => openChainScreen(context, projectId: 'p1', chainId: 'K1'), child: const Text('Its pill')))), size: const Size(390, 2600));
      await tester.tap(find.text('Its pill'));
      await goBy(tester);
      await pressOn(tester, 'intent-agree-alone');
      Navigator.of(tester.element(find.byType(ChainScreen))).pop();
      await goBy(tester);
      // Its agent adds a step while it is read, and Desktop lets go of their yes.
      desk
        ..records[6] = intentJson(id: 6, over: {'title': 'Points for a friend', 'openQuestions': []})
        ..plan.add(6)
        ..kept.clear()
        ..reads(5);
      await goBy(tester, 6);
      expect(_says('An Intent changed while it was being read'), findsOneWidget);
      await tester.tap(find.text('Its pill'));
      await goBy(tester);
      expect([_note(tester), tester.any(find.text('Points for a friend  New'))], ['It has just changed. Read it again before you go on', true]);
    });
  });

  testWidgets('a step written again where they are not looking is said over the button, which takes them to it', (tester) async {
    final desk = await _open(tester, _plan(), size: const Size(390, 480));
    desk.records[5]!['outcome'] = 'Points pay for all of it.';
    await hears(tester);
    await goBy(tester, 5);
    expect([_says('Points pay for all of it.').hitTestable(), find.text('One thing is new or has changed where you cannot see it')], [findsNothing, findsOneWidget]);
    await pressOn(tester, 'intent-news');
    await goBy(tester);
    expect([_says('Points pay for all of it.').hitTestable(), _by('intent-news')], [findsOneWidget, findsNothing]);
    await pressOn(tester, 'intent-agree-alone');
    expect(desk.records[4]!['state'], 'building');
  });

  testWidgets('what to be careful with in any of its steps has been in sight before a yes', (tester) async {
    final desk = await _open(tester, _plan({'careful': [for (final what in ['The bank', 'The shop', 'The law']) '$what says that a point given is not taken back, whatever happens to the purchase that gave it, and not even when whoever bought it asks for their money.']}), size: const Size(390, 844));
    await pressOn(tester, 'intent-agree-alone');
    expect(desk.records[4]!['state'], 'intent');
    for (var i = 0; i < 6; i++) {
      await pressOn(tester, 'intent-careful-above');
      await goBy(tester);
    }
    expect(_says('Careful: The law says').hitTestable(), findsOneWidget);
    await pressOn(tester, 'intent-agree-alone');
    expect(desk.records[4]!['state'], 'building');
  });

  testWidgets('a plan that could not be read says so, and is read again', (tester) async {
    final desk = await _open(tester, _plan()..offline = true);
    await goBy(tester, 30);
    expect([find.text('It could not be read.'), find.text('This chain is no longer there.')], [findsOneWidget, findsNothing]);
    desk.offline = false;
    await tester.tap(find.text('Try again'));
    await goBy(tester);
    expect(_by('plan-card-K1'), findsOneWidget);
  });

  testWidgets('a step with something missing is where the gesture takes them', (tester) async {
    await _open(tester, _plan({'outcome': ''}));
    await pressOn(tester, 'intent-agree-alone');
    expect(tester.widget<SpecScreen>(find.byType(SpecScreen)).specId, 5);
  });

  testWidgets('from where it cannot be agreed to, it is the chain of always', (tester) async {
    await _open(tester, _plan(), may: const {});
    expect([tester.any(_by('plan-card-K1')), tester.any(_by('intent-gesture')), tester.any(_says('Spend them'))], [false, false, true]);
  });

  testWidgets('fits a narrow phone with letters twice as large', (tester) async {
    final desk = await _open(tester, _plan({'openQuestions': [whoIsTold(), whoAnswers()], 'marks': [markJson('M1')]}), language: 'fr', letters: 2, size: const Size(320, 900));
    expect(tester.any(_by('intent-gesture')), isTrue);
    expect(desk.acts, isEmpty);
  });
}
