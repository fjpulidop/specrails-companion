import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/intent_providers.dart';
import 'package:specrails_companion/data/mission_models.dart' show MobileCapabilities;
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/features/missions/status_pills.dart' show LiveDot, MissionPill;
import 'package:specrails_companion/features/shell/companion_shell.dart';
import 'package:specrails_companion/features/specs/intent_gesture.dart';
import 'package:specrails_companion/features/specs/spec_chain.dart';
import 'package:specrails_companion/features/specs/spec_pill.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/specs/spec_ui.dart' show ChoiceRow;
import 'package:specrails_companion/features/today/spend_limits_screen.dart';
import 'intent_test_support.dart';
import 'spec_test_support.dart';

Finder _by(String key) => find.byKey(ValueKey(key));
Finder _says(String text) => find.textContaining(text);
Finder _inGesture(Finder what) => find.descendant(of: _by('intent-gesture'), matching: what);

/// What the gesture offers, in the order it is read, and what it says over it.
List<String> _offers(WidgetTester tester) => [
  for (final button in _inGesture(find.byWidgetPredicate((widget) => widget is FilledButton || widget is OutlinedButton)).evaluate()) tester.widget<Text>(find.descendant(of: find.byWidget(button.widget), matching: find.byType(Text))).data!,
];
String? _note(WidgetTester tester) => tester.any(_by('intent-note')) ? tester.widget<Text>(_by('intent-note')).data : null;

/// The missions that were gone to.
final _missions = <String>[];

/// The Intent on its own screen, opened from its mission as its pill opens it. [may]: all that can be done from here.
Future<IntentDesk> _open(WidgetTester tester, IntentDesk desk, {String language = 'en', double letters = 1, Size size = const Size(390, 2600), Set<String>? may, String? missionId}) async {
  _missions.clear();
  await openOn(
    tester,
    desk,
    Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => openSpecScreen(context, projectId: 'p1', specId: 7, missionId: missionId, onOpenMission: _missions.add), child: const Text('Its pill')))),
    language: language,
    letters: letters,
    size: size,
    overrides: [if (may != null) canSpecProvider.overrideWith((ref, op) => may.contains(op))],
  );
  await tester.tap(find.text('Its pill'));
  await goBy(tester);
  return desk;
}

/// Writes [text] in the sheet that is open, and ends it.
Future<void> _write(WidgetTester tester, String text, {String field = 'spec-text-field', String done = 'spec-text-done'}) async {
  await tester.enterText(_by(field), text);
  await tester.pump();
  await pressOn(tester, done);
}

const _reading = {'reading': {'state': 'reading', 'round': 1}};
const _inTwoRepositories = {'repositories': [{'id': 'r-web', 'name': 'web'}, {'id': 'r-api', 'name': 'api'}]};

/// One that nobody has written anything of yet.
Json get _blank => intentJson(over: {'outcome': '', 'problem': '', 'criteria': [], 'openQuestions': [], 'decisions': [], 'reading': null});

void main() {
  testWidgets('while it is read, what there is to press has the halo round it, and it goes when that is known', (tester) async {
    final desk = await _open(tester, IntentDesk([intentJson(over: {'reading': {'state': 'reading', 'round': 1}})]));
    final halo = find.descendant(of: _by('intent-gesture'), matching: _by('running-halo'));
    expect([halo, _by('intent-agree-live')], everyElement(findsOneWidget));
    desk.records[7]!['reading'] = {'state': 'done', 'round': 1};
    await hears(tester);
    await goBy(tester, 2);
    expect(halo, findsNothing);
    expect(_by('intent-agree-live'), findsOneWidget);
    desk.records[7]!['autoCheck'] = {'state': 'running', 'pass': 1, 'maxPasses': 2};
    await hears(tester);
    await goBy(tester);
    expect(halo, findsOneWidget, reason: 'Auto Check may change it too');
  });

  group('the card says', () {
    testWidgets('how it stands, what will be true, what is theirs to decide and what was decided for them, in that order', (tester) async {
      await _open(tester, IntentDesk([intentJson(over: {'seeing': 'My bookings, with a button in each one.', 'outOfScope': ['Refunds.']})]));
      final places = [
        for (final text in [
          'Ready',
          'Whoever booked a table can cancel it themselves.',
          'YOURS TO DECIDE',
          'Who else is told?',
          'With a table of eight, the kitchen may have bought for it.',
          'The restaurant, by email',
          // What comes of its answer is read with it.
          'The restaurant gets an email.',
          'WHEN IT IS DONE',
          'My bookings has a button to cancel each one.',
          'WHAT I WILL DO IF YOU SAY NOTHING',
          'The two hours count in the time of the restaurant.',
          'How you will see it: My bookings, with a button in each one.',
          'Problem',
          'What I leave out',
          'Auto Check: nothing to change',
          'With one recommended answer',
          'Build it now',
        ])
          tester.getTopLeft(_says(text).first).dy,
      ];
      expect(places, [...places]..sort());
      expect(_offers(tester), ['Build it now', 'Leave it to build alone', 'Just save it']);
      // What nobody has to read before agreeing is one line until they open it.
      expect(_says('Whoever wants to cancel has to call.'), findsNothing);
      await tester.tap(find.text('Problem'));
      await goBy(tester);
      expect(_says('Whoever wants to cancel has to call.'), findsOneWidget);
    });

    testWidgets('its title beside its menu, whether or not it can be changed from here', (tester) async {
      for (final may in [null, const {'discard'}]) {
        await tester.pumpWidget(const SizedBox());
        await _open(tester, IntentDesk([intentJson()]), may: may);
        expect(tester.getCenter(_says('Cancel a booking').last).dy, closeTo(tester.getCenter(_by('spec-panel-more')).dy, 4), reason: '$may');
      }
    });

    testWidgets('only that its agent is looking, while there is nothing else to say', (tester) async {
      await _open(tester, _Looking([_blank]));
      expect(_says('Looking at the project'), findsOneWidget);
      expect([tester.any(_by('intent-gesture')), tester.any(_by('intent-criteria'))], [false, false]);
    });

    testWidgets('a small change in a few lines, with the rest in one', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'small': {'on': true, 'by': 'agent'}, 'openQuestions': [], 'sketch': {'hash': 'h', 'at': '', 'note': 'My bookings, with the button.'}})]));
      expect([tester.any(_says('Small change')), tester.any(_says('WHEN IT IS DONE')), tester.any(_says('The two hours count'))], [true, false, false]);
      // How it will look is never folded.
      expect(_says('My bookings, with the button.'), findsOneWidget);
      await tester.tap(find.text('Details · 1 decision of mine'));
      await goBy(tester);
      expect(_says('The two hours count'), findsOneWidget);
      await pressOn(tester, 'intent-small');
      expect(desk.acts, [{'op': 'item', 'small': false}]);
      expect(_says('WHEN IT IS DONE'), findsOneWidget);
    });

    testWidgets('where the work is and how it is today, when they want to know', (tester) async {
      await _open(tester, IntentDesk([intentJson(over: {
        'found': {
          'today': 'A booking is only cancelled by phone.',
          'places': [{'path': 'src/bookings/list.ts', 'symbol': 'BookingList', 'why': 'It draws each booking.'}],
          'reuse': ['The confirmation of a payment.'],
          'commands': ['npm test'],
          'discarded': ['A link in the email: it can be forwarded.'],
        },
      })]));
      expect(_says('src/bookings/list.ts'), findsNothing);
      await tester.tap(find.text('What I found'));
      await goBy(tester);
      for (final text in ['A booking is only cancelled by phone.', 'src/bookings/list.ts · BookingList', 'It draws each booking.', 'The confirmation of a payment.', 'npm test', 'A link in the email: it can be forwarded.']) {
        expect(find.text(text), findsOneWidget);
      }
    });

    testWidgets('that there is a sketch, and where it can be seen when this phone cannot draw it', (tester) async {
      await _open(tester, IntentDesk([intentJson(over: {'sketch': {'hash': 'h', 'at': '', 'note': 'My bookings, with the button.'}})]));
      expect(find.descendant(of: _by('intent-sketch'), matching: find.text('My bookings, with the button.')), findsOneWidget);
      expect(find.text('There is a sketch. Open it on the computer'), findsOneWidget);
    });

    testWidgets('what is missing, and takes them to write it', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'outcome': '', 'openQuestions': []})]));
      await pressOn(tester, 'intent-agree-live');
      await _write(tester, 'Whoever booked can cancel.');
      expect(desk.acts, [{'op': 'edit', 'patch': {'outcome': 'Whoever booked can cancel.'}}]);
      expect(_says('Whoever booked can cancel.'), findsOneWidget);
    });
  });

  group('a question', () {
    testWidgets('is answered with one of its answers, which writes its criteria, and left as it was with the same one', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await pressOn(tester, 'intent-option-0-2');
      expect(_says('Everybody who was invited gets an email.'), findsOneWidget);
      expect(_says('The restaurant gets an email.'), findsNothing);
      // What it may collide with is said with it, and again over the gesture.
      expect(_inGesture(_says('Careful: They never gave their address to the restaurant.')), findsOneWidget);
      expect(_note(tester), isNull);
      await pressOn(tester, 'intent-option-0-2');
      expect(_says('The restaurant gets an email.'), findsOneWidget);
      expect(desk.acts, [
        {'op': 'item', 'question': 0, 'asked': 'Who else is told?', 'option': 2, 'chosen': 'Everybody who was invited'},
        {'op': 'item', 'question': 0, 'asked': 'Who else is told?', 'open': true},
      ]);
    });

    testWidgets('says under it what its answer writes and what it takes out, and the card says the rest of it as it leaves it', (tester) async {
      await _open(tester, IntentDesk([intentJson(over: {
        'seeing': 'A button in My bookings.',
        'sketch': {'hash': 'h', 'at': '', 'note': 'My bookings, drawn.'},
        'openQuestions': [
          {
            'question': 'Where is it cancelled?',
            'options': [
              {'text': 'In the email', 'recommended': true, 'drop': ['C1'], 'outcome': 'Whoever booked a table cancels it from the email.', 'seeing': 'A link in the email.', 'criteria': [{'text': 'The email has a link to cancel.'}]},
              {'text': 'In My bookings'},
            ],
          },
        ],
      })]));
      double at(String text) => tester.getTopLeft(_says(text)).dy;
      Iterable<bool> there(List<String> texts) => texts.map((text) => tester.any(_says(text)));
      final order = [for (final text in ['Whoever booked a table cancels it from the email.', 'My bookings, drawn.', 'Where is it cancelled?', 'In My bookings', 'The email has a link to cancel.', 'This takes out: My bookings has a button to cancel each one.', 'WHEN IT IS DONE', 'A cancelled table can be booked again.']) at(text)];
      expect(order, [...order]..sort());
      expect(there(['A link in the email.', 'A button in My bookings.', 'Whoever booked a table can cancel it themselves.']), [true, false, false]);
      await pressOn(tester, 'intent-option-0-1');
      expect(there(['This takes out', 'The email has a link to cancel.', 'How you will see it: A link', 'A button in My bookings.', 'Whoever booked a table can cancel it themselves.']), [false, false, false, true, true]);
      // What it says now they have not read, and what it said before is under it.
      expect(there(['It used to say: A link in the email.', 'It used to say: Whoever booked a table cancels it from the email.']), [true, true]);
      expect(at('My bookings has a button to cancel each one.'), greaterThan(at('WHEN IT IS DONE')));
    });

    testWidgets('is answered in their own words, or left to the agent', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await pressOn(tester, 'intent-other-0');
      await _write(tester, 'Only the kitchen');
      expect(find.descendant(of: _by('intent-question-0'), matching: find.text('Only the kitchen')), findsOneWidget);
      await tester.tap(find.text('Take my answer back'));
      await goBy(tester);
      await pressOn(tester, 'intent-delegate-0');
      expect(desk.acts, [
        {'op': 'item', 'question': 0, 'asked': 'Who else is told?', 'answer': 'Only the kitchen'},
        {'op': 'item', 'question': 0, 'asked': 'Who else is told?', 'open': true},
        {'op': 'item', 'question': 0, 'asked': 'Who else is told?', 'delegated': true},
      ]);
    });

    testWidgets('shows the one they pressed as chosen until it is written, wherever its agent puts it meanwhile', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()])), writes = desk.busy = Completer();
      await pressOn(tester, 'intent-option-0-1');
      final options = desk.record['openQuestions'][0]['options'] as List;
      options.insert(0, options.removeAt(1));
      await hears(tester);
      expect([for (final row in tester.widgetList<ChoiceRow>(find.byType(ChoiceRow))) if (row.chosen) row.text], ['Nobody']);
      writes.complete();
      await goBy(tester);
      expect(desk.record['openQuestions'][0]['answer'], 'Nobody');
    });

    testWidgets('that nobody recommends an answer to holds the gesture, which takes them there', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'openQuestions': [whoAnswers()]})]), size: const Size(390, 500));
      await tester.drag(_by('spec-screen'), const Offset(0, -900));
      await goBy(tester);
      expect(_note(tester), 'It waits for your answer to one question');
      await pressOn(tester, 'intent-agree-live');
      expect(tester.getRect(find.text('Answer this first')).top, lessThan(300));
      expect(desk.acts, isEmpty);
      await tester.tap(find.text('The manager'));
      await goBy(tester);
      expect(_note(tester), isNull);
      await pressOn(tester, 'intent-agree-save');
      expect(desk.record['state'], 'saved');
    });

    testWidgets('that they had enough to decide without is with what will be done, and can still be answered', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'openQuestions': [{...whoAnswers(), 'delegated': true}]})]));
      expect([tester.any(_says('YOURS TO DECIDE')), tester.any(_says('I will decide it as I build'))], [false, true]);
      await tester.tap(_says('Who answers for a table of eight?'));
      await goBy(tester);
      await tester.tap(find.text('The kitchen'));
      await goBy(tester);
      // It stays where they answered it.
      expect(_says('Who answers for a table of eight? The kitchen'), findsOneWidget);
      expect(desk.acts, [{'op': 'item', 'question': 0, 'asked': 'Who answers for a table of eight?', 'option': 0, 'chosen': 'The kitchen'}]);
    });
  });

  group('what was decided for them', () {
    testWidgets('is turned over where it is said, and back', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await tester.tap(_says('The two hours count'));
      await goBy(tester);
      expect(_says('Why: As the emails count them.'), findsOneWidget);
      await pressOn(tester, 'intent-turn-D1');
      expect([tester.any(_says('As you asked')), tester.any(_says('It was: The two hours count in the time of the restaurant.'))], [true, true]);
      expect(_inGesture(_says('Careful: Somebody travelling could cancel too late.')), findsOneWidget);
      await pressOn(tester, 'intent-back-D1');
      await pressOn(tester, 'intent-instead-D1');
      await _write(tester, 'In the time of Madrid.');
      expect(desk.acts, [
        {'op': 'item', 'decision': 'D1', 'turn': true},
        {'op': 'item', 'decision': 'D1', 'back': true},
        {'op': 'item', 'decision': 'D1', 'instead': 'In the time of Madrid.'},
      ]);
      expect(_says('In the time of Madrid.'), findsOneWidget);
    });
  });

  group('its criteria', () {
    testWidgets('are changed, added and taken out where they are read, with how each is shown', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'openQuestions': []})]));
      await tester.tap(_says('My bookings has a button'));
      await goBy(tester);
      expect(_says('How it is shown: npm test -- bookings'), findsOneWidget);
      await pressOn(tester, 'intent-change-C1');
      await _write(tester, 'npm run e2e -- cancel', field: 'spec-criterion-shown', done: 'spec-criterion-done');
      await tester.tap(_says('A cancelled table'));
      await goBy(tester);
      await pressOn(tester, 'intent-remove-C2');
      await pressOn(tester, 'intent-add-criterion');
      await _write(tester, 'The kitchen sees it at once.', field: 'spec-criterion-text', done: 'spec-criterion-done');
      expect(desk.acts, [
        {'op': 'item', 'criterion': 'C1', 'shown': 'npm run e2e -- cancel'},
        {'op': 'item', 'criterion': 'C2', 'remove': true},
        {'op': 'item', 'text': 'The kitchen sees it at once.', 'kind': 'checkable'},
      ]);
      expect([tester.any(_says('How it is shown: npm run e2e -- cancel')), tester.any(_says('A cancelled table')), tester.any(_says('The kitchen sees it at once.'))], [true, false, true]);
    });

    testWidgets('that name a place of the computer are not written back without it', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'criteria': [criterionJson('C1', 'It is read from [path].', accepted: false, by: 'agent')]})]));
      await tester.tap(_says('It is read from [path].'));
      await goBy(tester);
      await pressOn(tester, 'intent-change-C1');
      expect([tester.any(_says('This text names places of your computer')), tester.any(_by('spec-criterion-text')), desk.acts], [true, false, isEmpty]);
    });
  });

  group('what comes after it', () {
    IntentDesk leaves(Json rest) => IntentDesk([intentJson(over: {'later': ['Refunds, once there are payments.', 'A waiting list.']})])..rest[7] = rest;
    const writing = 'Being written, as the next steps of the plan. What is here can be agreed to meanwhile.';

    testWidgets('is defined too with one press, and meanwhile they can agree to this one', (tester) async {
      final desk = await _open(tester, leaves({'state': 'offered'}));
      expect([for (final text in ['WHAT COMES AFTER IT', 'Refunds, once there are payments.', 'A waiting list.', 'Define this too']) tester.any(find.text(text))], everyElement(isTrue));
      await pressOn(tester, 'intent-define-later');
      expect(desk.acts, [{'op': 'define_later'}]);
      expect([tester.any(find.text(writing)), tester.any(_by('intent-define-later'))], [true, false]);
      // One of its lines is a step already.
      desk.record['later'] = ['A waiting list.'];
      await pressOn(tester, 'intent-agree-save');
      expect(desk.record['state'], 'saved');
      expect(_by('spec-rest'), findsOneWidget);
    });

    for (final (why, says) in [
      ('network', 'It could not be written. There is no connection to the provider.'),
      ('stopped', 'It was not written: its agent was stopped.'),
      ('unfinished', 'Not all of it is written. What its agent says is in the conversation.'),
    ]) {
      testWidgets('that was not written says why, and is asked for again: $says', (tester) async {
        final desk = await _open(tester, leaves({'state': 'failed', 'why': why}));
        expect(find.text(says), findsOneWidget);
        await pressOn(tester, 'intent-define-later');
        expect([desk.acts, tester.any(find.text(says)), tester.any(find.text(writing))], [[{'op': 'define_later'}], false, true]);
      });
    }

    testWidgets('is only read where nobody can be asked for it', (tester) async {
      await _open(tester, IntentDesk([intentJson(over: {'later': ['A waiting list.']})]));
      expect([tester.any(find.text('A waiting list.')), tester.any(_by('intent-define-later')), tester.any(_by('intent-rest'))], [true, false, false]);
    });
  });

  group('one yes', () {
    testWidgets('to build it now takes them to where it is being built', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await pressOn(tester, 'intent-agree-live');
      expect([desk.record['state'], _missions, tester.any(_by('spec-screen'))], ['building', ['mission-1'], false]);
    });

    testWidgets('to only save it leaves them with what they agreed to, and its way back', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await pressOn(tester, 'intent-agree-save');
      expect([desk.record['state'], _missions, tester.any(find.text('Spec #7'))], ['saved', isEmpty, true]);
      expect(_says('Who else is told? The restaurant, by email'), findsOneWidget);
      await pressOn(tester, 'spec-undo');
      expect([desk.acts.last, tester.any(find.text('Intent #7')), _offers(tester).first], [{'op': 'undo'}, true, 'Build it now']);
    });

    testWidgets('given while it is read says that it goes on by itself, and can be taken back', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {..._reading, 'marks': [markJson('M1')]})]));
      expect([tester.any(_says('Auto Check is reading it with fresh eyes')), tester.any(_says('it would still change'))], [true, false]);
      await pressOn(tester, 'intent-agree-alone');
      expect([_offers(tester), _note(tester)], [['Build it now', 'As soon as it is read', 'Just save it'], 'Tap again if you think better of it']);
      await pressOn(tester, 'intent-agree-live');
      // What waits is not something to press.
      expect([desk.kept, find.descendant(of: _by('intent-gesture'), matching: find.byType(FilledButton))], [{7: 'live'}, findsNothing]);
      await pressOn(tester, 'intent-agree-alone');
      await pressOn(tester, 'intent-agree-alone');
      expect([desk.kept, _offers(tester), _note(tester), tester.any(_inGesture(find.text('With one recommended answer')))], [isEmpty, ['Build it now', 'Leave it to build alone', 'Just save it'], null, true]);
    });

    testWidgets('taken back takes them to the mission where the Intent goes on, unless they are in it', (tester) async {
      for (final (from, goes) in [('mission-9', ['mission-1']), ('mission-1', <String>[])]) {
        _missions.clear();
        await openOn(tester, IntentDesk([intentJson()])..goesOnIn = 'mission-1', SpecScreen(projectId: 'p1', specId: 7, missionId: from, onOpenMission: _missions.add));
        await pressOn(tester, 'intent-agree-save');
        await pressOn(tester, 'spec-undo');
        expect(_missions, goes);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('is told to whoever does not see what it becomes', (tester) async {
      for (final (then, says) in [('live', 'Building it with you'), ('alone', 'On a rail'), ('save', 'Saved')]) {
        await _open(tester, IntentDesk([intentJson()]));
        await pressOn(tester, 'intent-agree-$then');
        expect([for (final told in tester.takeAnnouncements()) told.message], [says]);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('pressed twice by a quick finger is one', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: _reading)]));
      await tester.tap(_by('intent-agree-live'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(_by('intent-agree-live'));
      await goBy(tester);
      expect(desk.kept, {7: 'live'});
    });

    testWidgets('that waits in Desktop, given on another screen, is seen here', (tester) async {
      await _open(tester, IntentDesk([intentJson(over: _reading)])..kept[7] = 'save');
      expect([_offers(tester).last, _note(tester)], ['As soon as it is read', 'Tap again if you think better of it']);
    });

    testWidgets('that waits for an assistant which cannot read it now stays, and says when that is tried again', (tester) async {
      final desk = IntentDesk([intentJson(over: {'reading': {'state': 'failed', 'round': 1, 'why': 'quota'}})])
        ..kept[7] = 'live'
        ..holding[7] = {'why': 'quota', 'again': '2030-01-01T10:05:00Z'};
      await _open(tester, desk);
      expect(_says('Nothing you did caused it. The provider’s usage limit is used up. Your yes stays. Next try at'), findsOneWidget);
      expect([_offers(tester).first, desk.kept], ['As soon as it is read', {7: 'live'}]);
      // What the provider said is not said as it came.
      expect(_says('quota'), findsNothing);
    });

    group('that waited in Desktop and did not go ahead', () {
      Future<IntentDesk> lapsed(WidgetTester tester, String why, {Json over = const {}, Json more = const {}, Json? had}) async {
        final desk = IntentDesk([intentJson(over: over)])..kept[7] = 'alone'..lapse(7, why, more);
        if (had != null) desk.had[7] = intentJson(over: had);
        return _open(tester, desk, size: const Size(390, 844));
      }

      for (final (why, over, more, says) in [
        ('marks', {'marks': [markJson('M1')]}, const <String, Object?>{}, '“Leave it to build alone” did not go ahead: Auto Check would still change one thing. Tap again to go on with it as it is'),
        ('changed', const <String, Object?>{}, const <String, Object?>{}, '“Leave it to build alone” did not go ahead: it has changed since. Read it again before you go on'),
        ('asks', {'openQuestions': [whoAnswers()]}, const <String, Object?>{}, '“Leave it to build alone” did not go ahead: it has a question for you. Answer it and tap again'),
        ('unread', {'reading': {'state': 'failed', 'round': 1}}, const <String, Object?>{}, '“Leave it to build alone” did not go ahead: it could not be read. Tap again to have it read once more'),
        ('refused', const <String, Object?>{}, {'reason': 'to-decide: As the agent is told.', 'code': 'to-decide'}, '“Leave it to build alone” did not go ahead: there is something to decide before it can start. Tap again and you will see it'),
        ('refused', const <String, Object?>{}, {'reason': 'being-built: As the agent is told.', 'code': 'being-built'}, '“Leave it to build alone” did not go ahead: this mission is building another Spec. Deliver that one first, or leave this one to build alone'),
        ('refused', const <String, Object?>{}, {'reason': 'The checkout could not be made.'}, '“Leave it to build alone” did not go ahead: The checkout could not be made.'),
        ('a-new-one', const <String, Object?>{}, const <String, Object?>{}, '“Leave it to build alone” did not go ahead'),
      ]) {
        testWidgets('says so and why, wherever it was given: $says', (tester) async {
          await lapsed(tester, why, over: over, more: more);
          expect(_note(tester), says);
        });
      }

      testWidgets('shows what the reader left, or the question, where it is', (tester) async {
        await lapsed(tester, 'marks', over: {'marks': [markJson('M1')], 'problem': 'Whoever wants to cancel has to call. ' * 40});
        expect(_says('It does not say how soon.').hitTestable(), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await lapsed(tester, 'asks', over: {'openQuestions': [whoAnswers()], 'outcome': 'Whoever booked a table can cancel it themselves. ' * 12});
        await tester.tap(_by('intent-note'));
        await goBy(tester);
        expect(find.text('The kitchen').hitTestable(), findsOneWidget);
      });

      testWidgets('marks what is not as they had it then, also on a phone that had never opened it', (tester) async {
        final desk = await lapsed(tester, 'changed', over: {'outcome': 'Whoever booked can cancel until the day before.'}, had: const {});
        expect([_says('Whoever booked can cancel until the day before.'), _says('Whoever booked a table can cancel it themselves.')], everyElement(findsOneWidget));
        // Given again it is a yes to what it says now, and what was told is told no more.
        await pressOn(tester, 'intent-agree-alone');
        expect([desk.record['mode'], desk.lapsed], ['alone', isEmpty]);
      });

      testWidgets('is told no more once they change something of it', (tester) async {
        await lapsed(tester, 'unread', over: {'reading': {'state': 'done', 'round': 1}});
        expect(_note(tester), contains('did not go ahead'));
        await tester.ensureVisible(_by('intent-option-0-1'));
        await pressOn(tester, 'intent-option-0-1');
        expect(_note(tester), isNot(contains('did not go ahead')));
      });
    });

    testWidgets('that goes on while they look at something else is told there, with the way back', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: _reading)]));
      await pressOn(tester, 'intent-agree-alone');
      Navigator.of(tester.element(_by('spec-screen'))).pop();
      await goBy(tester);
      desk.reads(7);
      await goBy(tester, 6);
      expect(find.text('Cancel a booking\nOn a rail'), findsOneWidget);
      expect(find.widgetWithText(SnackBarAction, 'Open'), findsOneWidget);
    });

    testWidgets('told from away leads back to what it is about', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view..physicalSize = const Size(390, 844)..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [demoModeProvider.overrideWith(_Demo.new), desktopProvider.overrideWith(_Paired.new)],
        child: MaterialApp(theme: buildAppTheme(), home: const CompanionShell()),
      ));
      await goBy(tester);
      final shell = tester.element(find.byType(CompanionShell)), app = ProviderScope.containerOf(shell);
      Future<void> tells(AgreeTo to, AgreeOutcome outcome, String says) async {
        tellFromAway(ScaffoldMessenger.of(shell), app, to, outcome, title: 'Cancel a booking');
        await goBy(tester);
        expect(find.text('Cancel a booking\n$says'), findsOneWidget);
        await tester.tap(find.widgetWithText(SnackBarAction, 'Open'));
        await goBy(tester, 2);
      }

      const to = (pid: 'demo-project', id: 14, chain: null);
      await tells(to, const NeedsThem(ChangedMeanwhile('title')), 'An Intent changed while it was being read');
      expect(tester.widget<SpecScreen>(find.byType(SpecScreen)).specId, 14);
      await tells((pid: 'demo-project', id: null, chain: 'K1'), const Agreed('alone'), 'On a rail');
      expect([tester.widget<ChainScreen>(find.byType(ChainScreen)).chainId, tester.any(find.byType(SpecScreen))], ['K1', false]);
      await tells(to, const Agreed('live', mission: 'demo-review'), 'Building it with you');
      expect([tester.any(find.byType(ChainScreen)), tester.any(_by('mission-composer'))], [false, true]);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 31));
    });

    testWidgets('to leave it alone takes who came from its mission to the one that builds it, and nobody else', (tester) async {
      for (final from in ['m1', null]) {
        final desk = IntentDesk([intentJson(over: {'openQuestions': []})]);
        await _open(tester, desk, missionId: from);
        desk.answers['agree'] = [{...desk.standing(7), 'started': {'mode': 'alone', 'conversationId': 'builder'}}];
        await pressOn(tester, 'intent-agree-alone');
        await goBy(tester);
        expect(_missions, from == null ? isEmpty : ['builder']);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('that Desktop refuses says why, where they are', (tester) async {
      await _open(tester, IntentDesk([intentJson()])..answers['agree'] = [IntentDesk.refusal('no-repository')]);
      await pressOn(tester, 'intent-agree-live');
      expect(find.text('This project has no Git repository to build in.'), findsOneWidget);
      expect(_offers(tester).first, 'Build it now');
    });

    testWidgets('to build it now is not there while its mission builds another one, and the rest is', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'openQuestions': []}), intentJson(id: 9, over: {'state': 'building', 'mode': 'live'})]));
      expect(_note(tester), 'This mission is building #9: deliver it first, or let this one build alone');
      await pressOn(tester, 'intent-agree-live');
      expect(desk.acts, isEmpty);
      await pressOn(tester, 'intent-agree-alone');
      expect(desk.record['mode'], 'alone');
    });

    testWidgets('is asked for again when it says something else by now, and what changed is marked', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      desk.record['outcome'] = 'Whoever booked can cancel it up to two hours before.';
      await pressOn(tester, 'intent-agree-live');
      expect([_note(tester), desk.record['state']], ['It has just changed. Read it again before you go on', 'intent']);
      expect(_says('Whoever booked can cancel it up to two hours before.  Changed'), findsOneWidget);
      expect(find.text('It used to say: Whoever booked a table can cancel it themselves.'), findsOneWidget);
      await pressOn(tester, 'intent-agree-live');
      expect(desk.record['state'], 'building');
    });

    testWidgets('that comes back takes them to what changed, also to what is folded, which says what it said', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'outOfScope': ['Refunds.']})]), size: const Size(390, 640));
      desk.record['outOfScope'] = ['Refunds.', 'Group bookings.'];
      await pressOn(tester, 'intent-agree-live');
      final fold = tester.getRect(find.text('What I leave out  Changed'));
      expect([fold.top > 56, fold.bottom < tester.getRect(_by('intent-gesture')).top], [true, true]);
      await tester.tap(find.text('What I leave out  Changed'));
      await goBy(tester);
      expect([tester.any(find.text('What I leave out')), tester.any(find.text('It used to say: Refunds.'))], [true, true]);
    });

    testWidgets('that comes back says what each thing said, under it', (tester) async {
      final desk = await _open(
        tester,
        IntentDesk([intentJson(over: {'seeing': 'Cancel one on your phone.', 'completes': 'The kitchen screen is done.', 'repositoryIds': ['r-web']})])..project = _inTwoRepositories,
      );
      desk.record..['title'] = 'Cancel from the phone'..['seeing'] = 'Cancel two of them.'..['completes'] = 'The till is done.'..['repositoryIds'] = ['r-web', 'r-api'];
      final options = desk.record['openQuestions'][0]['options'] as List;
      (options[0] as Json).remove('recommended');
      options[1]['recommended'] = true;
      await pressOn(tester, 'intent-agree-live');
      for (final (now, before) in [
        ('Cancel from the phone  Changed', 'It used to be called: Cancel a booking'),
        ('Who else is told?  Changed', 'It used to say: The restaurant, by email'),
        ('Its last criteria are written later: The till is done.  Changed', 'It used to say: The kitchen screen is done.'),
        ('How you will see it: Cancel two of them.  Changed', 'It used to say: Cancel one on your phone.'),
        ('REPOSITORIES  Changed', 'It used to say: web'),
      ]) {
        expect(tester.getTopLeft(find.text(before)).dy, greaterThan(tester.getTopLeft(_says(now)).dy), reason: now);
      }
    });

    testWidgets('that comes back for how a criterion is shown, or who judges it, says so on it, and what it said once it is open', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      Future<void> opened(String text) async {
        await pressOn(tester, 'intent-agree-live');
        await tester.tap(find.text('$text  Changed'));
        await goBy(tester);
      }

      desk.record['criteria'][0]..['shown'] = 'npm run e2e'..['kind'] = 'judgement';
      await opened('My bookings has a button to cancel each one.');
      for (final said in ['My bookings has a button to cancel each one.', 'How it is shown: npm run e2e', 'It used to say: npm test -- bookings', 'For you to judge', 'It used to say: Can be checked']) {
        expect(find.text(said), findsOneWidget, reason: said);
      }
      (desk.record['criteria'][0] as Json).remove('shown');
      desk.record['criteria'][1]['shown'] = 'npm test -- free';
      await opened('A cancelled table can be booked again.');
      expect(find.text('How it is shown: npm test -- free  New'), findsOneWidget);
      expect(find.text('It used to say: How it is shown: npm run e2e'), findsOneWidget);
    });

    testWidgets('that comes back for something a small change keeps in one line opens it, and closed it says so', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'small': {'on': true, 'by': 'agent'}, 'openQuestions': []})]));
      desk.record['decisions'][0]['text'] = 'The two hours count in UTC.';
      await pressOn(tester, 'intent-agree-live');
      expect([tester.any(find.text('The two hours count in UTC.  Changed')), tester.any(find.text('Details · 1 decision of mine'))], [true, true]);
      await tester.tap(find.text('Details · 1 decision of mine'));
      await goBy(tester);
      expect(find.text('Details · 1 decision of mine  Changed'), findsOneWidget);
    });

    testWidgets('that comes back marks a new danger, and says when something was only taken out', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      desk.record['careful'] = ['The law says ten days.'];
      await pressOn(tester, 'intent-agree-live');
      expect(_inGesture(find.text('Careful: The law says ten days.  New')), findsOneWidget);
      (desk.record['criteria'] as List).removeLast();
      await pressOn(tester, 'intent-agree-live');
      expect([_note(tester), desk.record['state']], ['Something was taken out of it. Read it again before you go on', 'intent']);
      await pressOn(tester, 'intent-agree-live');
      expect(desk.record['state'], 'building');
    });

    testWidgets('that comes back because something was taken out, which nothing on it can say, takes them to its beginning', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]), size: const Size(390, 640));
      double outcome() => tester.getRect(_says('Whoever booked a table can cancel it themselves.')).top;
      await tester.drag(_by('spec-screen'), const Offset(0, -900));
      await tester.pump();
      expect(outcome(), isNegative);
      (desk.record['criteria'] as List).removeLast();
      await pressOn(tester, 'intent-agree-live');
      expect(_note(tester), 'Something was taken out of it. Read it again before you go on');
      expect(outcome(), inInclusiveRange(56, 320));
    });

    testWidgets('has its limits at hand', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await pressOn(tester, 'intent-limits');
      await pressOn(tester, 'spec-launch-confirm');
      expect([desk.acts.last['op'], desk.acts.last['then'], desk.acts.last['decided'], desk.record['mode']], ['agree', 'alone', true, 'alone']);
    });
  });

  group('whoever has never built anything', () {
    testWidgets('is told how building it with them and leaving it alone differ, until they do it once', (tester) async {
      SharedPreferences.setMockInitialValues({});
      const ways = ['Build it now  With you: the agent asks you whatever comes up, and delivers when you say so.', 'Leave it to build alone  On a rail: the agent decides whatever comes up, writes down why, and delivers on its own.'];
      final desk = await _open(tester, IntentDesk([intentJson()]));
      expect([for (final way in tester.widgetList<Text>(find.descendant(of: _by('intent-ways'), matching: find.byType(Text)))) way.data ?? way.textSpan!.toPlainText()], ways);
      await pressOn(tester, 'intent-agree-alone');
      desk.records[7] = intentJson();
      await tester.pumpWidget(const SizedBox());
      await _open(tester, desk);
      expect(_by('intent-ways'), findsNothing);
    });

    testWidgets('on another phone neither, when something of the project was built', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _open(tester, IntentDesk([intentJson(), intentJson(id: 8, over: {'state': 'closed', 'mode': 'live'})]));
      expect(_by('intent-ways'), findsNothing);
    });
  });

  group('where nobody has committed anything', () {
    const bare = {'id': 'r-web', 'name': 'web', 'hasFiles': false};
    Future<IntentDesk> open(WidgetTester tester, IntentDesk desk, {bool may = true}) async {
      _missions.clear();
      await openOn(tester, desk, SpecScreen(projectId: 'p1', specId: 7, onOpenMission: _missions.add), overrides: [
        mobileCapabilitiesProvider.overrideWith((ref) => MobileCapabilities(mcp: {'specrails_integrations': {if (may) 'git_initial_commit'}, 'specrails_specs': const {'record'}})),
      ]);
      return desk;
    }

    testWidgets('it can only be saved, and the first commit is made from there', (tester) async {
      final desk = await open(tester, IntentDesk([intentJson()])..noCommits = [bare]);
      expect(_note(tester), 'There is no commit yet in web, and a build starts from one.');
      for (final then in ['live', 'alone']) {
        await pressOn(tester, 'intent-agree-$then');
      }
      expect(desk.acts, isEmpty);
      await pressOn(tester, 'intent-fix');
      expect([for (final call in desk.calls) if (call['action'] == 'git_initial_commit') call['repository']], ['r-web']);
      desk.noCommits = const [];
      await hears(tester);
      await goBy(tester);
      expect([_note(tester), tester.any(_by('intent-fix'))], [null, false]);
      await pressOn(tester, 'intent-agree-live');
      expect(desk.record['state'], 'building');
    });

    testWidgets('its files are named before an empty one is made, and where it cannot be made from here there is no button', (tester) async {
      await open(tester, IntentDesk([intentJson()])..noCommits = [{...bare, 'hasFiles': true}], may: false);
      expect([_note(tester), tester.any(_by('intent-fix'))], [startsWith('There is no commit yet in web, and a build starts from one. An empty one leaves out the files in its folder'), false]);
    });
  });

  group('before it can start', () {
    IntentDesk needing(Json needs) => IntentDesk([intentJson()])..answers['agree'] = [IntentDesk.refusal('to-decide', {'needs': needs})];

    testWidgets('no rail is free: they are told, and it waits its turn if they say so', (tester) async {
      final desk = await _open(tester, needing({'place': {'running': 2, 'most': 2}}));
      await pressOn(tester, 'intent-agree-alone');
      expect(find.text('Every rail is busy (2 of 2). It will start when one is free'), findsOneWidget);
      expect(desk.record['state'], 'intent');
      await pressOn(tester, 'spec-launch-confirm');
      expect([desk.record['state'], desk.acts.last['decided']], ['building', true]);
    });

    testWidgets('a limit is used up: they are taken to change it', (tester) async {
      await _open(tester, needing({'limit': {'kind': 'day'}}));
      await pressOn(tester, 'intent-agree-alone');
      expect(_says('A spending limit is used up.'), findsOneWidget);
      await tester.tap(find.widgetWithText(SnackBarAction, 'Change the limit'));
      await goBy(tester);
      expect(find.byType(SpendLimitsScreen), findsOneWidget);
    });

    testWidgets('it would run commands from another computer: they are accepted there', (tester) async {
      final desk = await _open(tester, needing({'commands': [{'command': 'npm run e2e'}]}));
      await pressOn(tester, 'intent-agree-live');
      expect(_says('accept them on the computer'), findsOneWidget);
      expect(desk.record['state'], 'intent');
    });

    testWidgets('it does not say which repositories it changes: they are told', (tester) async {
      final desk = await _open(tester, needing({'repositories': true}));
      await pressOn(tester, 'intent-agree-alone');
      expect([tester.any(find.text('It does not say which repositories its work changes.')), desk.record['state']], [true, 'intent']);
    });
  });

  group('Auto Check', () {
    testWidgets('says what it would still change, and each thing is settled there', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {
        'openQuestions': [],
        'marks': [markJson('M1', suggestion: 'It can be booked again at once.'), markJson('M2', text: 'Nothing says who is told.'), markJson('M3', text: 'Nor how.')],
      })]));
      await tester.tap(find.text('Auto Check: 3 things it would still change'));
      await goBy(tester);
      expect([tester.any(_says('About: A cancelled table can be booked again.')), tester.any(_says('It suggests: It can be booked again at once.'))], [true, true]);
      await pressOn(tester, 'intent-use-M1');
      await pressOn(tester, 'intent-fine-M2');
      await pressOn(tester, 'intent-sort-M3');
      expect(desk.acts, [
        {'op': 'item', 'criterion': 'C2', 'text': 'It can be booked again at once.', 'answers': ['M1']},
        {'op': 'dismiss', 'mark': 'M2'},
        {'op': 'ask_agent', 'mark': 'M3'},
      ]);
      expect([tester.any(find.text('Auto Check: one thing it would still change')), tester.any(find.text('Sent to the agent'))], [true, true]);
    });

    testWidgets('leaving something marked is told on the gesture, and pressing again goes on with it as it is', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: _reading)]));
      await pressOn(tester, 'intent-agree-save');
      desk.reads(7, marks: [markJson('M1')]);
      await goBy(tester, 6);
      expect(_note(tester), '“Just save it” did not go ahead: Auto Check would still change one thing. Tap again to go on with it as it is');
      expect(_says('It does not say how soon.'), findsOneWidget);
      await pressOn(tester, 'intent-agree-save');
      expect(desk.record['state'], 'saved');
    });

    testWidgets('takes care of the rest when they ask it to, and stops when they say so', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'reading': null, 'readerSeen': null})]));
      expect(_says('Auto Check has not read it yet'), findsOneWidget);
      // It also saves it, so it is asked for where that is said.
      await pressOn(tester, 'spec-panel-more');
      await pressOn(tester, 'intent-move-auto-check');
      expect([tester.any(_says('Auto Check · pass 1 of 2')), _note(tester)], [true, 'Auto Check is on it, and saves it when it ends']);
      await pressOn(tester, 'intent-stop-auto-check');
      expect([for (final act in desk.acts) act['op']], ['auto_check', 'stop_auto_check']);
      expect(_offers(tester).first, 'Build it now');
    });

    testWidgets('that could not read it says why, and tries again', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'reading': {'state': 'failed', 'why': 'network', 'detail': 'ECONNREFUSED 10.0.0.1'}})]));
      // As the provider gave it, only whoever looks for a fault would read it.
      expect([tester.any(_says('Auto Check could not read it')), tester.any(_says('Nothing you did caused it. There is no connection to the provider.')), tester.any(_says('ECONNREFUSED'))], [true, true, false]);
      await pressOn(tester, 'intent-check');
      expect(desk.acts, [{'op': 'check'}]);
    });

    testWidgets('and whatever else Desktop does not take now says why', (tester) async {
      await _open(tester, IntentDesk([intentJson(over: {'reading': {'state': 'failed'}})])
        ..answers['check'] = [IntentDesk.refusal('auto-checking'), IntentDesk.refusal('being-built'), IntentDesk.refusal('being-built', {'message': 'This mission is building #9.'})]);
      for (final why in ['Auto Check is on it, and saves it when it ends', 'It is already being built.', 'This mission is building #9: deliver it first, or let this one build alone']) {
        await pressOn(tester, 'intent-check');
        expect(_says(why), findsOneWidget);
      }
    });
  });

  testWidgets('what has no place on the card yet is in its menu', (tester) async {
    final desk = await _open(tester, IntentDesk([intentJson(over: {'marks': [markJson('M1')]})]));
    Future<void> pick(String move) async {
      await pressOn(tester, 'spec-panel-more');
      await pressOn(tester, 'intent-move-$move');
    }

    await pick('out-of-scope');
    await _write(tester, 'Refunds.\n\n Gift cards. ');
    await tester.tap(find.text('What I leave out'));
    await goBy(tester);
    expect([tester.any(find.text('Refunds.')), tester.any(find.text('Gift cards.'))], [true, true]);
    // From now on it is changed where it is.
    await pressOn(tester, 'intent-edit-outOfScope');
    await _write(tester, 'Refunds.');
    await pick('small');
    // What it does is said there, so it is not asked again.
    await pick('auto-check');
    expect(desk.acts, [
      {'op': 'edit', 'patch': {'outOfScope': ['Refunds.', 'Gift cards.']}},
      {'op': 'edit', 'patch': {'outOfScope': ['Refunds.']}},
      {'op': 'item', 'small': true},
      {'op': 'auto_check'},
    ]);
  });

  testWidgets('words of theirs about something that has gone wait for them', (tester) async {
    final desk = await _open(tester, IntentDesk([intentJson(over: {'openQuestions': []})]));
    await tester.tap(_says('A cancelled table'));
    await goBy(tester);
    await pressOn(tester, 'intent-change-C2');
    desk.record['criteria'][1]['retiredBy'] = 'agent';
    await _write(tester, 'It is free at once.', field: 'spec-criterion-text', done: 'spec-criterion-done');
    expect([tester.any(find.text('It is free at once.')), _note(tester)], [true, 'What you were writing is above: what it was about has gone']);
    await tester.tap(find.text('Send it to the agent'));
    await goBy(tester);
    expect(desk.acts.last, {'op': 'ask_agent', 'text': 'A cancelled table can be booked again.\nIt is free at once.'});
    expect(find.text('It is free at once.'), findsNothing);
  });

  group('from where it cannot be changed', () {
    testWidgets('it is read whole, and nothing is offered that cannot be done', (tester) async {
      await _open(tester, IntentDesk([intentJson(over: {'marks': [markJson('M1', suggestion: 'At once.')], 'careful': ['The law says ten days.']})], saysKept: false), may: const {});
      expect([tester.any(_says('Ready')), tester.any(_says('The restaurant gets an email.')), tester.any(_says('Careful: The law says ten days.'))], [true, true, true]);
      expect([tester.any(_by('intent-gesture')), tester.any(find.text('Something else…')), tester.any(_by('intent-add-criterion')), tester.any(_by('intent-small'))], [false, false, false, false]);
      for (final line in ['My bookings has a button', 'The two hours count', 'Auto Check: one thing']) {
        await tester.tap(_says(line));
        await goBy(tester);
      }
      expect(find.byWidgetPredicate((widget) => widget is TextButton || widget is OutlinedButton || widget is FilledButton), findsNothing);
      // From its own screen, the mission that defines it can still be gone to.
      await pressOn(tester, 'spec-panel-more');
      expect(tester.widgetList<ListTile>(find.byType(ListTile)).map((tile) => tile.key), [const ValueKey('spec-more-open')]);
    });

    testWidgets('another computer works on it: the same', (tester) async {
      await _open(tester, IntentDesk([intentJson()])..elsewhere = 'It is being defined on another computer.');
      expect([tester.any(_says('Whoever booked a table')), tester.any(find.text('Something else…')), tester.any(_by('intent-gesture'))], [true, false, false]);
    });

    testWidgets('a Desktop that does not know of it edits it part by part, as always', (tester) async {
      final old = recordJson(state: 'intent', over: {'openQuestions': [{'question': 'Comma or semicolon?'}]});
      final desk = FakeSpecMcp((op, _) => switch (op) { 'summaries' => {'records': [summaryJson(old)]}, 'chains' => {'chains': []}, 'rails' => {'rails': [], 'capacity': 1}, _ => standingJson(old) });
      await openOn(tester, desk, const SpecScreen(projectId: 'p1', specId: 7));
      expect([tester.any(_by('spec-panel-intent')), tester.any(_by('intent-card')), tester.any(_by('intent-gesture'))], [true, false, false]);
    });
  });

  group('once it is agreed to', () {
    testWidgets('it says how each thing was settled, and by whom', (tester) async {
      await _open(tester, IntentDesk([intentJson(over: {
        'state': 'building',
        'seeing': 'A button in each booking.',
        'agreed': {'at': '2030-01-01T10:00:00Z', 'then': 'live', 'said': {'text': 'Go ahead with it.'}},
        'proofs': [{'criterionId': 'C1'}],
        'openQuestions': [
          {...whoIsTold(), 'answer': 'The restaurant, by email', 'settledBy': 'recommended'},
          {...whoAnswers(), 'answer': 'Both', 'settledBy': 'person', 'said': {'text': 'Both of them, I think.'}},
          {'question': 'Which colour?', 'delegated': true},
        ],
        'decisions': [{...intentJson()['decisions'][0] as Json, 'text': 'In the time of Madrid.', 'turned': {'text': 'In the time of the restaurant.'}}],
      })]));
      expect(_says('You said: “Go ahead with it.”'), findsOneWidget);
      expect(_says('How you will see it: A button in each booking.'), findsOneWidget);
      for (final (index, words) in [
        ['Who else is told? The restaurant, by email', 'The recommended answer'],
        ['Who answers for a table of eight? Both', 'You answered', 'You said: “Both of them, I think.”'],
        ['Which colour?', 'Left to the agent'],
      ].indexed) {
        expect([for (final text in tester.widgetList<Text>(find.descendant(of: _by('spec-answer-$index'), matching: find.byType(Text)))) text.data ?? text.textSpan!.toPlainText()], words);
      }
      expect([tester.any(_says('It was: In the time of the restaurant.')), tester.any(_says('As you asked'))], [true, true]);
      // Something of it has been built: it is not taken back any more.
      expect(_by('spec-undo'), findsNothing);
    });

    testWidgets('it says the words that had it built, and not the ones that only saved it', (tester) async {
      for (final (then, state, isSaid) in [('save', 'building', false), ('live', 'building', true), ('save', 'saved', true)]) {
        await tester.pumpWidget(const SizedBox());
        await _open(tester, IntentDesk([intentJson(over: {'state': state, 'openQuestions': [], 'agreed': {'at': '2030-01-01T10:00:00Z', 'then': then, 'said': {'text': 'Later, I am busy now.'}}})]));
        expect(tester.any(_says('You said:')), isSaid, reason: '$then, $state');
      }
    });

    testWidgets('it says which criteria the agent wrote alone since then', (tester) async {
      Json change(String id, String criterion, String kind) => {'id': id, 'change': kind, 'criterionId': criterion, 'state': 'applied', 'by': 'agent', 'at': '2030-01-01T11:00:00Z', 'decidedAt': '2030-01-01T11:00:00Z'};
      await _open(tester, IntentDesk([intentJson(over: {'state': 'building', 'mode': 'alone', 'openQuestions': [], 'amendments': [change('A1', 'C1', 'changed'), change('A2', 'C2', 'added')]})]));
      expect(find.descendant(of: _by('spec-criterion-C1'), matching: _says('The agent reworded it after you agreed')), findsOneWidget);
      expect(find.descendant(of: _by('spec-criterion-C2'), matching: _says('The agent added it after you agreed')), findsOneWidget);
    });

    testWidgets('only to save it, it is built from where their yes was', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'state': 'saved', 'openQuestions': []})]), size: const Size(390, 844));
      expect([_by('spec-build-live').hitTestable(), _by('spec-build-alone').hitTestable()], [findsOneWidget, findsOneWidget]);
      await pressOn(tester, 'spec-build-live');
      expect([desk.acts.last['op'], _missions], ['start', ['mission-1']]);
    });

    testWidgets('to build it, it is not asked for again while that is made ready', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()])), starts = desk.busy = Completer();
      await pressOn(tester, 'intent-agree-alone');
      // It is saved before it starts.
      desk.record..['state'] = 'saved'..['agreed'] = {'at': '2030-01-01T10:00:00Z', 'then': 'alone', 'from': 'phone'};
      await hears(tester);
      await goBy(tester);
      await pressOn(tester, 'spec-build-live');
      await pressOn(tester, 'spec-build-alone');
      expect([desk.acts.length, tester.any(find.byType(BottomSheet)), tester.any(_says('Saved. Build it'))], [1, false, false]);
      starts.complete();
      await goBy(tester);
    });

    for (final (why, says) in [
      ({'reason': 'The checkout could not be made.'}, 'The checkout could not be made.'),
      ({'reason': 'fatal: HEAD', 'code': 'repository_has_no_commits'}, 'This project’s repository has no commits yet. Make the first one, and build it again.'),
      ({'reason': 'A reason of a Spec is 1000 characters at most.', 'code': 'too-long'}, 'It is too long: 1000 characters at most'),
      ({'reason': 'no-repository', 'code': 'no-repository', 'details': ['7']}, '#7 does not say which repositories it is built in. Choose them on the Spec.'),
      ({'reason': 'Specrails Cloud cannot be reached.', 'code': 'cloud-offline'}, 'The computer has no connection with the cloud, and this project needs it to start. Try again when it is back.'),
      ({'reason': 'Spec #7 is being built on Tower.', 'code': 'built-elsewhere', 'details': ['Tower']}, 'It is being built on Tower. You can continue it on the computer.'),
      ({'reason': 'Spec #4 comes before it.', 'code': 'earlier-work-elsewhere', 'details': ['4']}, 'The work of Spec #4 is not on the computer yet. Merge its pull request and try again.'),
    ]) {
      testWidgets('and it could not start, it says why over what builds it: $says', (tester) async {
        await _open(tester, IntentDesk([intentJson(over: {'state': 'saved', 'openQuestions': [], 'notStarted': why})])..noCommits = [if (why['code'] == 'repository_has_no_commits') {'id': 'r-web', 'name': 'web', 'hasFiles': true}], size: const Size(390, 844));
        expect([_says('It is saved, but it could not start: $says').hitTestable(), _by('spec-build-live').hitTestable()], [findsOneWidget, findsOneWidget]);
      });
    }

    testWidgets('and taken back when something had been written, it says where that is kept', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await pressOn(tester, 'intent-agree-save');
      desk.answers['undo'] = [{...desk.standing(7), 'keptIn': ['spec/7-cancel']}];
      await pressOn(tester, 'spec-undo');
      expect(_says('It is kept in spec/7-cancel.'), findsOneWidget);
    });
  });

  testWidgets('amber is for what to be careful with, and green for what is done', (tester) async {
    for (final over in [const <String, Object?>{'openQuestions': []}, {'openQuestions': [whoAnswers()]}]) {
      await tester.pumpWidget(const SizedBox());
      final desk = await _open(tester, IntentDesk([intentJson(over: over)])), c = tester.element(_by('intent-card')).colors;
      final standing = SpecStanding.fromJson(desk.standing(7));
      List<Color?> shown() => [for (final icon in tester.widgetList<Icon>(find.byType(Icon))) icon.color];
      expect(shown().where({c.warning, c.success}.contains), isEmpty);
      await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: Scaffold(body: SpecPill(summary: standing.summary, standing: standing))));
      expect([shown().where({c.warning, c.success}.contains), tester.widget<MissionPill>(find.byType(MissionPill)).tint], [isEmpty, c.primary]);
    }
  });

  testWidgets('the pill of its mission says how it stands, and beats while somebody is at it', (tester) async {
    Future<(String, bool)> pill(IntentDesk desk) async {
      final standing = SpecStanding.fromJson(desk.standing(7));
      await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: Scaffold(body: SpecPill(key: UniqueKey(), summary: standing.summary, standing: standing))));
      return (tester.widget<Text>(find.descendant(of: find.byType(SpecPill), matching: find.byType(Text))).data!, tester.any(find.byType(LiveDot)));
    }

    expect(await pill(_Looking([_blank])), ('Looking at the project', true));
    expect(await pill(IntentDesk([_blank])), ('Defining the Intent', false));
    expect(await pill(IntentDesk([intentJson(over: _reading)])), ('Auto Check is reading it with fresh eyes', true));
    expect(await pill(IntentDesk([intentJson(over: _reading)])..kept[7] = 'live'), ('Build it now · As soon as it is read', true));
    expect(await pill(IntentDesk([intentJson(over: {'openQuestions': [whoAnswers()]})])), ('One question waits for you', false));
    expect(await pill(IntentDesk([intentJson()])), ('Intent · Ready', false));
  });

  group('for whoever reads it another way', () {
    testWidgets('hears each thing apart, which answer stands and why something is off', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester, IntentDesk([intentJson(over: {'openQuestions': [whoIsTold(), whoAnswers()], 'repositoryIds': ['r-web']})])..project = _inTwoRepositories);
      expect(tester.getSemantics(find.descendant(of: _by('intent-option-0-0'), matching: find.byType(InkWell))), matchesSemantics(
        label: 'The restaurant, by email  Recommended', isButton: false, hasCheckedState: true, isChecked: true, isInMutuallyExclusiveGroup: true, hasEnabledState: true, isEnabled: true, isFocusable: true, hasTapAction: true, hasFocusAction: true,
      ));
      expect(find.bySemanticsLabel('Whoever booked a table can cancel it themselves.\u00A0'), findsOneWidget);
      expect(find.bySemanticsLabel('REPOSITORIES'), findsOneWidget);
      expect(tester.getSemantics(_by('intent-agree-live')).hint, 'It waits for your answer to one question');
      handle.dispose();
    });

    for (final (language, letters, width) in [('en', 2.0, 320.0), ('de', 2.0, 390.0), ('ja', 1.6, 360.0)]) {
      testWidgets('fits a phone $width wide with letters $letters times larger, in $language', (tester) async {
        final desk = await _open(tester, IntentDesk([intentJson(over: {'openQuestions': [whoIsTold(), whoAnswers()], 'marks': [markJson('M1', suggestion: 'At once.')]})]), language: language, letters: letters, size: Size(width, 800));
        Future<void> on(Finder what) async {
          await tester.ensureVisible(what);
          await tester.pump();
          await tester.tap(what);
          await goBy(tester);
        }

        for (final line in ['My bookings has a button', 'A cancelled table', 'The two hours count']) {
          await on(_says(line));
        }
        await on(_by('intent-other-1'));
        await _write(tester, 'The one who is there');
        for (final sheet in ['intent-change-C1', 'intent-limits']) {
          await on(_by(sheet));
          await tester.binding.handlePopRoute();
          await goBy(tester);
        }
        await on(_by('intent-agree-save'));
        expect(desk.record['state'], 'saved');
      });
    }

    testWidgets('has the gesture in one row on a tablet, and the card no wider than it reads well', (tester) async {
      await _open(tester, IntentDesk([intentJson()]), size: const Size(1024, 1366));
      final rows = {for (final then in ['live', 'alone', 'save']) tester.getCenter(_by('intent-agree-$then')).dy};
      expect([rows, tester.getSize(_by('intent-card')).width], [hasLength(1), lessThan(800)]);
    });
  });
}

class _Demo extends DemoModeNotifier {
  @override
  bool build() => true;
}

class _Paired extends DesktopNotifier {
  @override
  DesktopConnection? build() => const DesktopConnection(token: 't', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd1');
}

/// A Desktop whose agent has just begun to look at the project.
class _Looking extends IntentDesk {
  _Looking(super.records);
  @override
  Json standing(int id) => {...super.standing(id), 'usage': {'turnLive': true}};
}
