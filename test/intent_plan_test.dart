import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/intent_change.dart' show Amend;
import 'package:specrails_companion/data/intent_providers.dart' show intentActsProvider;
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/features/specs/spec_chain.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'intent_test_support.dart';

Finder _by(String key) => find.byKey(ValueKey(key));
Finder _says(String text) => find.textContaining(text);
String? _note(WidgetTester tester) => tester.any(_by('intent-note')) ? tester.widget<Text>(_by('intent-note')).data : null;

/// A plan of two steps: one that asks nothing, and a second one that asks who is told. [first] and [last] take the place of what they say.
IntentDesk _plan([Json last = const {}, Json first = const {}]) => IntentDesk([
  intentJson(id: 4, over: {'title': 'Points for every purchase', 'outcome': 'Every purchase gives points.', 'openQuestions': [], 'decisions': [], ...first}),
  intentJson(id: 5, over: {'title': 'Spend them', 'outcome': 'Points pay for a purchase.', ...last}),
], plan: [4, 5]);

List<Object?> _states(IntentDesk desk) => [for (final record in desk.records.values) record['state']];
const _later = '1 question about a later step · it goes with the recommended answer';

Future<IntentDesk> _open(WidgetTester tester, IntentDesk desk, {Set<String>? may, String language = 'en', double letters = 1, Size size = const Size(390, 2600)}) async {
  await openOn(tester, desk, const ChainScreen(projectId: 'p1', chainId: 'K1'), language: language, letters: letters, size: size, overrides: [if (may != null) canSpecProvider.overrideWith((ref, op) => may.contains(op))]);
  return desk;
}

const _reading = {'reading': {'state': 'reading', 'round': 1}};

void main() {
  testWidgets('a plan says its steps in order, what the first one asks, and what later ones ask or had decided for them in one line each', (tester) async {
    await _open(tester, _plan(const {}, {'openQuestions': [{...whoIsTold(), 'question': 'Do gifts give points?'}]}));
    final places = [
      for (final text in [
        'Points for every purchase', 'Ready', 'Every purchase gives points.', 'Spend them', 'Points pay for a purchase.', //
        'YOURS TO DECIDE', 'Do gifts give points?', _later, '1 decision of mine', 'Its order and its name are changed on Desktop.',
        'It starts with step 1, here with you.', 'With 2 recommended answers', 'Build the plan',
      ])
        tester.getTopLeft(_says(text).first).dy,
    ];
    expect(places, [...places]..sort());
    expect([for (final then in ['live', 'save', 'alone']) tester.any(_by('intent-agree-$then')), tester.any(_by('intent-limits'))], [true, true, true, true]);
    expect([tester.any(_says('Who else is told?')), tester.any(_says('The two hours count')), tester.any(_says('criteria'))], [false, false, false]);
    await tester.tap(find.text(_later));
    await tester.tap(find.text('1 decision of mine'));
    await goBy(tester);
    // Each one says which step it is of.
    expect([tester.any(find.text('Who else is told?  Step 2')), tester.any(find.text('The two hours count in the time of the restaurant.  Step 2'))], [true, true]);
    // Each step opens its own card.
    await pressOn(tester, 'plan-step-5');
    expect(tester.widget<SpecScreen>(find.byType(SpecScreen)).specId, 5);
  });

  testWidgets('what comes after a step is under all of them, and its agent defines it too when they ask for it', (tester) async {
    final desk = await _open(tester, _plan({'later': ['Points for a friend.']}, {'openQuestions': [{...whoIsTold(), 'question': 'Do gifts give points?'}]})..rest[5] = {'state': 'offered'});
    final places = [for (final text in ['Points pay for a purchase.', 'WHAT COMES AFTER IT', 'Points for a friend.', 'Define this too', 'YOURS TO DECIDE']) tester.getTopLeft(find.text(text)).dy];
    expect(places, [...places]..sort());
    await pressOn(tester, 'intent-define-later');
    expect([desk.acts, desk.calls.where((call) => (call['options'] as Json)['op'] == 'define_later').single['ref']], [[{'op': 'define_later'}], '5']);
    expect(_says('Being written, as the next steps of the plan.'), findsOneWidget);
  });

  testWidgets('being built, it says that its next steps are being written', (tester) async {
    final desk = await _open(tester, _plan({'state': 'saved'}, {'state': 'building'})..rest[4] = {'state': 'writing'});
    expect(find.text('The next steps are being written.'), findsOneWidget);
    desk.rest.clear();
    await hears(tester);
    await goBy(tester);
    expect(find.text('The next steps are being written.'), findsNothing);
  });

  testWidgets('an answer given on the plan is given to its step', (tester) async {
    final desk = await _open(tester, _plan());
    await tester.tap(find.text(_later));
    await goBy(tester);
    await pressOn(tester, 'intent-option-0-1');
    expect(desk.records[5]!['openQuestions'][0]['answer'], 'Nobody');
  });

  testWidgets('what two steps ask in the same words is asked once', (tester) async {
    final desk = await _open(tester, _plan({'openQuestions': [{...whoIsTold(), 'question': 'who else  is told'}]}, {'openQuestions': [whoIsTold()]}));
    expect([find.textContaining(RegExp('who else', caseSensitive: false)).evaluate().length, tester.any(_says('about a later step')), tester.any(find.text('With one recommended answer'))], [1, false, true]);
    expect(desk.acts, isEmpty);
  });

  testWidgets('one yes builds it with them from its first step, and it is taken back whole', (tester) async {
    final desk = await _open(tester, _plan());
    await pressOn(tester, 'intent-agree-live');
    expect(_states(desk), ['building', 'saved']);
    expect([tester.any(_by('plan-card-K1')), tester.any(_by('intent-gesture'))], [false, false]);
    await pressOn(tester, 'chain-undo-K1');
    expect(desk.acts.last, {'op': 'undo_chain', 'chain': 'K1'});
    expect([_by('plan-card-K1').evaluate().length, _by('intent-gesture').evaluate().length], [1, 1]);
  });

  testWidgets('it is not asked for again while what it builds is made ready', (tester) async {
    final desk = await _open(tester, _plan()), starts = desk.busy = Completer();
    await pressOn(tester, 'intent-agree-live');
    // Its steps are saved before the first of them starts.
    for (final record in desk.records.values) {
      record..['state'] = 'saved'..['agreed'] = {'at': '2030-01-01T10:00:00Z', 'then': 'live', 'from': 'phone'};
    }
    await hears(tester);
    await goBy(tester);
    await pressOn(tester, 'chain-launch-K1');
    expect([tester.any(_by('chain-launch-sheet')), tester.any(find.text('Starting'))], [false, true]);
    starts.complete();
    await goBy(tester);
  });

  testWidgets('nor when they said it on the computer', (tester) async {
    final desk = await _open(tester, _plan({'state': 'saved'}, {'state': 'saved'})..starting['K1'] = 'alone');
    await pressOn(tester, 'chain-launch-K1');
    expect([desk.acts, tester.any(_by('chain-launch-sheet')), tester.any(find.text('Starting'))], [isEmpty, false, true]);
  });

  testWidgets('while a step is read the yes waits, and goes on by itself', (tester) async {
    final desk = await _open(tester, _plan(_reading));
    await pressOn(tester, 'intent-agree-live');
    expect([find.text('As soon as it is read').evaluate().length, _note(tester)], [1, 'Tap again if you think better of it']);
    desk.reads(5);
    await goBy(tester, 6);
    expect([desk.records[4]!['state'], tester.any(_by('plan-card-K1'))], ['building', false]);
  });

  testWidgets('what the first step asks holds all of it, until they answer', (tester) async {
    final desk = await _open(tester, _plan(const {}, {'openQuestions': [whoAnswers()]}));
    expect([_note(tester), tester.any(_says('One question waits for you')), tester.any(find.text('Answer this first'))], ['It waits for your answer to one question', true, true]);
    for (final then in ['live', 'alone', 'save']) {
      await pressOn(tester, 'intent-agree-$then');
    }
    expect(desk.acts, isEmpty);
    await pressOn(tester, 'intent-option-0-1');
    await pressOn(tester, 'intent-agree-live');
    expect(_states(desk), ['building', 'saved']);
  });

  testWidgets('what a later step asks waits for its turn when it is built with them, and holds what goes all at once', (tester) async {
    final desk = await _open(tester, _plan({'openQuestions': [whoAnswers()]}), size: const Size(390, 700));
    // Nothing keeps them from starting, and the line says that it can wait.
    expect([tester.any(find.text('1 question about a later step · it can wait')), _note(tester), tester.any(_says('Ready'))], [true, 'It starts with step 1, here with you. The others follow on their own.', true]);
    for (final then in ['alone', 'save']) {
      await pressOn(tester, 'intent-agree-$then');
      expect([desk.acts, _note(tester), _says('Who answers for a table of eight?').hitTestable().evaluate().length], [isEmpty, 'It waits for your answer to one question', 1], reason: then);
    }
    await pressOn(tester, 'intent-agree-live');
    expect([_states(desk), desk.kept], [['building', 'intent'], {5: 'save'}]);
  });

  group('a step whose plan is being built', () {
    Future<void> step(WidgetTester tester, IntentDesk desk) async {
      await tester.pumpWidget(const SizedBox());
      await openOn(tester, desk, const SpecScreen(projectId: 'p1', specId: 5));
    }

    testWidgets('has their yes since they gave it to the plan, and goes on as soon as they answer', (tester) async {
      final desk = await _open(tester, _plan({'openQuestions': [whoAnswers()]}));
      await pressOn(tester, 'intent-agree-live');
      await step(tester, desk);
      expect([_note(tester), find.text('As soon as you answer').evaluate().length], ['You have said yes already: answer this and it goes on. Tap again if you think better of it', 1]);
      await pressOn(tester, 'intent-option-0-0');
      // It comes back while the answer is on its way, and goes again with it.
      expect([_states(desk), [for (final act in desk.acts) act['op']]], [['building', 'saved'], ['agree_chain', 'undo', 'item', 'agree']]);
    });

    testWidgets('whose yes they take back is an Intent like any other, for its turn', (tester) async {
      final desk = await _open(tester, _plan({'openQuestions': [whoAnswers()]}));
      await pressOn(tester, 'intent-agree-live');
      await step(tester, desk);
      await pressOn(tester, 'intent-agree-save');
      expect([desk.kept, find.text('As soon as you answer').evaluate().length], [isEmpty, 0]);
      await pressOn(tester, 'intent-option-0-0');
      expect([_states(desk), _note(tester)], [['building', 'intent'], 'The chain “Points for every purchase” starts it when its turn comes.']);
      // It is not built before the ones it comes after.
      expect([for (final then in ['live', 'alone']) tester.any(_by('intent-agree-$then'))], [false, false]);
      await tester.tap(find.text('Build it in its turn'));
      await goBy(tester);
      expect([_states(desk), desk.acts.last['then']], [['building', 'saved'], 'save']);
    });
  });

  testWidgets('what a later step lacks is said with its number, and is where they are taken', (tester) async {
    final desk = await _open(tester, _plan({'outcome': ''}));
    expect(_note(tester), 'It starts with step 1, here with you. The others follow on their own.');
    await pressOn(tester, 'intent-agree-save');
    expect([desk.acts, tester.widget<SpecScreen>(find.byType(SpecScreen)).specId], [isEmpty, 5]);
    Navigator.of(tester.element(find.byType(SpecScreen))).pop();
    await goBy(tester);
    expect(_note(tester), 'Step 2: It does not say what will be true when it is done.');
    await pressOn(tester, 'intent-agree-live');
    expect(_states(desk), ['building', 'intent']);
  });

  testWidgets('left alone, what it takes for granted in a later step is put in front of them once', (tester) async {
    final desk = await _open(tester, _plan(), size: const Size(390, 700));
    await pressOn(tester, 'intent-agree-alone');
    expect([desk.acts, _note(tester), _says('Who else is told?').hitTestable().evaluate().length], [isEmpty, 'Left alone, it goes with that answer too. Tap again to go on', 1]);
    await pressOn(tester, 'intent-agree-alone');
    expect([_states(desk), desk.acts.last['then']], [['building', 'saved'], 'alone']);
  });

  testWidgets('saved, it is not launched before what they have written in one of its steps is in it', (tester) async {
    final desk = await _open(tester, _plan({'state': 'saved'}, {'state': 'saved'})), app = ProviderScope.containerOf(tester.element(_by('spec-chain-K1')), listen: false);
    Future<bool> launches() async {
      await tester.tap(_by('chain-launch-K1'), warnIfMissed: false);
      await goBy(tester);
      final opened = tester.any(_by('chain-launch-sheet'));
      if (opened) await tester.tap(find.text('Cancel'));
      await goBy(tester);
      return opened;
    }

    expect(await launches(), isTrue);
    final answer = desk.busy = Completer();
    desk.answers['amend'] = [IntentDesk.refusal('invalid')];
    app.read(intentActsProvider((pid: 'p1', id: 5)).notifier).change(const Amend('added', text: 'Points never run out.', reason: 'I forgot.', since: 0));
    await goBy(tester);
    expect([await launches(), tester.any(_by('chain-unwritten-K1'))], [false, false], reason: 'it is on its way');
    desk.busy = null;
    answer.complete();
    await goBy(tester);
    expect([await launches(), tester.any(_says('#5: Something you wrote is not saved'))], [false, true]);
    // It leads to where that is.
    await pressOn(tester, 'chain-unwritten-K1');
    await pressOn(tester, 'intent-unwritten-again');
    Navigator.of(tester.element(_by('spec-screen'))).pop();
    await goBy(tester);
    expect([await launches(), tester.any(_by('chain-unwritten-K1'))], [true, false]);
  });

  testWidgets('its limits are set by hand, and it is saved and launched with them', (tester) async {
    final desk = await _open(tester, _plan());
    await tester.tap(find.text(_later));
    await goBy(tester);
    await pressOn(tester, 'intent-limits');
    await tester.enterText(_by('spec-rule-minutes'), '90');
    await tester.pump();
    await pressOn(tester, 'chain-launch-confirm');
    expect([for (final act in desk.acts) (act['op'], act['then'], (act['rules'] as Map?)?['budget']?['minutes'])], [('agree_chain', 'save', null), ('launch_chain', null, 90)]);
    expect([tester.any(_by('chain-launch-sheet')), desk.records[4]!['mode']], [false, 'alone']);
  });

  testWidgets('and what comes before their yes is said on it, with nothing launched', (tester) async {
    final desk = await _open(tester, _plan());
    await tester.tap(find.text(_later));
    await goBy(tester);
    await pressOn(tester, 'intent-limits');
    desk.records[5]!['outcome'] = 'Points pay for all of it.';
    await pressOn(tester, 'chain-launch-confirm');
    expect([desk.acts, tester.any(_by('chain-launch-sheet')), _note(tester)], [isEmpty, false, 'It has just changed. Read it again before you go on']);
  });

  testWidgets('with every rail at work they are told, and it waits its turn if they say so', (tester) async {
    final desk = await _open(tester, _plan({'openQuestions': []})..answers['agree_chain'] = [IntentDesk.refusal('to-decide', {'needs': {'place': {'running': 1, 'most': 1}}})]);
    await pressOn(tester, 'intent-agree-alone');
    expect(find.text('Every rail is busy (1 of 1). It will start when one is free'), findsOneWidget);
    expect(desk.records[4]!['state'], 'intent');
    await pressOn(tester, 'chain-launch-confirm');
    expect([for (final act in desk.acts) (act['op'], act['then'])], [('agree_chain', 'alone'), ('agree_chain', 'save'), ('launch_chain', null)]);
  });

  testWidgets('Auto Check goes through all of it when they ask it to, says where it is, and stops when they say so', (tester) async {
    final desk = await _open(tester, _plan({'reading': null, 'readerSeen': null}));
    await pressOn(tester, 'plan-more');
    // It also saves them: they are told where they ask for it.
    expect(_says('saves each one. It leaves you the ones with something only you can answer, and it does not launch the plan.'), findsOneWidget);
    await pressOn(tester, 'plan-move-auto-check');
    expect([tester.any(find.text('Auto Check · Spec 1 of 2')), _note(tester), tester.any(_by('plan-more'))], [true, 'Auto Check is on it, and saves it when it ends', false]);
    await pressOn(tester, 'intent-agree-alone');
    await pressOn(tester, 'plan-stop-auto-check');
    expect(desk.acts, [{'op': 'auto_check_chain', 'chain': 'K1'}, {'op': 'stop_auto_check_chain', 'chain': 'K1'}]);
    expect(find.text('You stopped Auto Check. What it saved stays. 2 Intents are left for you: #4, #5.'), findsOneWidget);
  });

  testWidgets('when it ends, it says what it left', (tester) async {
    final desk = _plan();
    for (final (ended, says) in [
      ('done', 'Auto Check went through the whole plan. 2 Intents are left for you: #4, #5.'),
      ('failed', 'Auto Check stopped: Specrails could not read an Intent. Nothing you did caused it. 2 Intents are left for you: #4, #5.'),
    ]) {
      desk.planCheck = {'state': ended, 'total': 2, 'done': 2};
      await tester.pumpWidget(const SizedBox());
      await _open(tester, desk);
      expect(find.text(says), findsOneWidget);
    }
  });

  testWidgets('the Auto Check of one of its steps is stopped from the plan too', (tester) async {
    final desk = await _open(tester, _plan({'autoCheck': {'state': 'running', 'pass': 1, 'maxPasses': 2}}));
    // Of the plan, and which of its steps it is.
    expect(find.text('Auto Check · pass 1 of 2'), findsNWidgets(2));
    await pressOn(tester, 'plan-stop-auto-check');
    expect(desk.acts, [{'op': 'stop_auto_check'}]);
  });

  testWidgets('a step that could not be read says why, and is read again from the plan', (tester) async {
    final desk = await _open(tester, _plan({'reading': {'state': 'failed', 'why': 'quota'}}));
    expect([tester.any(_says('Auto Check could not read it')), tester.any(_says('Nothing you did caused it. The provider’s usage limit is used up.'))], [true, true]);
    await pressOn(tester, 'plan-check');
    expect(desk.acts, [{'op': 'check'}]);
  });

  group('the yes that comes back to them takes them to the step it is about', () {
    void isInSight(WidgetTester tester, String what) => expect(tester.getRect(_by('chain-screen')).contains(tester.getRect(_says(what)).center), isTrue, reason: what);

    testWidgets('with something the reader would still change; pressed again, it goes on with it as it is', (tester) async {
      final desk = await _open(tester, _plan(_reading), size: const Size(390, 640));
      await tester.drag(_by('chain-screen'), const Offset(0, -900));
      await pressOn(tester, 'intent-agree-live');
      expect(_says('it would still change'), findsNothing);
      desk.reads(5, marks: [markJson('M1')]);
      await goBy(tester, 6);
      expect(_note(tester), '“Build the plan” did not go ahead: Auto Check would still change one thing. Tap again to go on with it as it is');
      isInSight(tester, 'Auto Check: one thing it would still change');
      await pressOn(tester, 'intent-agree-live');
      expect(desk.records[4]!['state'], 'building');
    });

    testWidgets('with what it says now, when it is not what they had read', (tester) async {
      final desk = await _open(tester, _plan(), size: const Size(390, 640));
      await tester.drag(_by('chain-screen'), const Offset(0, -900));
      desk.records[5]!['outcome'] = 'Points pay for all of it.';
      await pressOn(tester, 'intent-agree-live');
      await goBy(tester);
      expect([_note(tester), desk.records[4]!['state']], ['It has just changed. Read it again before you go on', 'intent']);
      isInSight(tester, 'Points pay for all of it.  Changed');
      await pressOn(tester, 'intent-agree-live');
      expect(desk.records[4]!['state'], 'building');
    });

    testWidgets('also when what changed is inside it, where it is marked too', (tester) async {
      final desk = await _open(tester, _plan(), size: const Size(390, 640));
      desk.records[5]!['criteria'][1]['text'] = 'Points are never lost.';
      await pressOn(tester, 'intent-agree-live');
      isInSight(tester, 'Spend them  Changed');
      await pressOn(tester, 'plan-step-5');
      expect(find.text('Points are never lost.  Changed'), findsOneWidget);
    });

    testWidgets('when it came to the plan meanwhile, or goes before another now', (tester) async {
      final desk = await _open(tester, _plan());
      desk.records[6] = intentJson(id: 6, over: {'title': 'Points for a friend', 'openQuestions': []});
      desk.plan.add(6);
      await pressOn(tester, 'intent-agree-live');
      expect([_note(tester), tester.any(find.text('Points for a friend  New')), tester.any(find.text('Spend them'))], ['It has just changed. Read it again before you go on', true, true]);
      desk.plan..clear()..addAll([4, 6, 5]);
      await pressOn(tester, 'intent-agree-live');
      expect([tester.any(find.text('Points for a friend  Changed')), tester.any(find.text('Spend them  Changed')), tester.any(find.text('Points for every purchase'))], [true, true, true]);
      await pressOn(tester, 'intent-agree-live');
      expect(_states(desk), ['building', 'saved', 'saved']);
    });

    testWidgets('and to the first of them when something was taken out, which nothing there can say', (tester) async {
      final desk = await _open(tester, _plan(), size: const Size(390, 640));
      await tester.drag(_by('chain-screen'), const Offset(0, -900));
      (desk.records[5]!['criteria'] as List).removeLast();
      await pressOn(tester, 'intent-agree-live');
      expect([_note(tester), desk.records[4]!['state']], ['Something was taken out of it. Read it again before you go on', 'intent']);
      isInSight(tester, 'Every purchase gives points.');
    });

    testWidgets('and says so when they come back to it later', (tester) async {
      final desk = _plan(_reading);
      await openOn(tester, desk, Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => openChainScreen(context, projectId: 'p1', chainId: 'K1'), child: const Text('Its pill')))), size: const Size(390, 2600));
      await tester.tap(find.text('Its pill'));
      await goBy(tester);
      await pressOn(tester, 'intent-agree-live');
      Navigator.of(tester.element(find.byType(ChainScreen))).pop();
      await goBy(tester);
      // Its agent adds a step while it is read, and Desktop lets go of their yes.
      desk
        ..records[6] = intentJson(id: 6, over: {'title': 'Points for a friend', 'openQuestions': []})
        ..plan.add(6)
        ..lapse('K1', 'changed')
        ..reads(5);
      await goBy(tester, 6);
      expect(_says('“Build the plan” did not go ahead'), findsOneWidget);
      await tester.tap(find.text('Its pill'));
      await goBy(tester);
      expect([_note(tester), tester.any(find.text('Points for a friend  New'))], ['“Build the plan” did not go ahead: it has changed since. Read it again before you go on', true]);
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
    await pressOn(tester, 'intent-agree-live');
    expect(desk.records[4]!['state'], 'building');
  });

  testWidgets('what to be careful with in any of its steps has been in sight before a yes', (tester) async {
    final desk = await _open(tester, _plan({'careful': [for (final what in ['The bank', 'The shop', 'The law']) '$what says that a point given is not taken back, whatever happens to the purchase that gave it, and not even when whoever bought it asks for their money.']}), size: const Size(390, 844));
    await pressOn(tester, 'intent-agree-live');
    expect(desk.records[4]!['state'], 'intent');
    final seen = <String>{};
    for (var i = 0; i < 3; i++) {
      await pressOn(tester, 'intent-careful-above');
      await goBy(tester, 5);
      seen.addAll([for (final what in ['The bank', 'The shop', 'The law']) if (_says('Careful: $what says').hitTestable().evaluate().isNotEmpty) what]);
    }
    expect(seen, hasLength(3));
    await pressOn(tester, 'intent-agree-live');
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

  testWidgets('what the first step lacks is where the gesture takes them', (tester) async {
    await _open(tester, _plan(const {}, {'outcome': ''}));
    expect(_note(tester), 'Step 1: It does not say what will be true when it is done.');
    await pressOn(tester, 'intent-agree-live');
    expect(tester.widget<SpecScreen>(find.byType(SpecScreen)).specId, 4);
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
