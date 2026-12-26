import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/specs/spec_chain.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'intent_test_support.dart';
import 'spec_test_support.dart';

// A yes takes what they had in front and had already said, and nothing they typed is lost.

Finder _by(String key) => find.byKey(ValueKey(key));
Finder _says(String text) => find.textContaining(text);
String? _note(WidgetTester tester) => tester.any(_by('intent-note')) ? tester.widget<Text>(_by('intent-note')).data : null;

/// The Intent on its own screen, opened from its mission as its pill opens it. [reads]: what the phone has kept.
Future<IntentDesk> _open(WidgetTester tester, IntentDesk desk, {Size size = const Size(390, 2600), double letters = 1, RpcReadCache? reads}) async {
  await openOn(
    tester,
    desk,
    Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => openSpecScreen(context, projectId: 'p1', specId: 7, onOpenMission: (_) {}), child: const Text('Its pill')))),
    size: size,
    letters: letters,
    overrides: [if (reads != null) rpcCacheProvider.overrideWithValue(reads)],
  );
  await tester.tap(find.text('Its pill'));
  await goBy(tester);
  return desk;
}

const _phone = Size(390, 844);

/// A finger that taps twice where [key] is.
Future<void> _tapTwice(WidgetTester tester, String key, {int apart = 200}) async {
  final at = tester.getCenter(_by(key));
  await tester.tapAt(at);
  for (var gone = 0; gone < apart; gone += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.tapAt(at);
  await goBy(tester);
}

/// Presses what [key] names, further down than what is in sight.
Future<void> _pressBelow(WidgetTester tester, String key) async {
  await tester.ensureVisible(_by(key));
  await tester.pump();
  await pressOn(tester, key);
}

/// Writes [text] in the sheet that is open, and ends it.
Future<void> _write(WidgetTester tester, String text, {String field = 'spec-text-field', String done = 'spec-text-done'}) async {
  await tester.enterText(_by(field), text);
  await tester.pump();
  await pressOn(tester, done);
}

/// Takes them to change what the card says, where it says it.
Future<void> _edit(WidgetTester tester, String text) async {
  await tester.tap(_says(text).first);
  await goBy(tester);
}

Json _questionOf(IntentDesk desk) => (desk.record['openQuestions'] as List).first as Json;
List<Object?> _criteriaOf(IntentDesk desk) => [for (final criterion in desk.record['criteria'] as List) if ((criterion as Json)['retiredBy'] == null) criterion['text']];

const _reading = {'reading': {'state': 'reading', 'round': 1}};
const _nobodyRead = {'reading': {'state': 'done', 'round': 1, 'after': <String, Object?>{}}};

void main() {
  group('what they typed', () {
    for (final (what, opens, field, done, text) in [
      ('an answer', ['intent-other-0'], 'spec-text-field', 'spec-text-done', 'Nobody until the kitchen says so'),
      ('a criterion', ['intent-add-criterion'], 'spec-criterion-text', 'spec-criterion-done', 'It says how soon the table is free.'),
      ('what they want instead', ['intent-decision-D1', 'intent-instead-D1'], 'spec-text-field', 'spec-text-done', 'In the time of the phone'),
    ]) {
      testWidgets('stays when it could not be written, and is written from there: $what', (tester) async {
        final desk = await _open(tester, IntentDesk([intentJson()]));
        for (final key in opens) {
          await pressOn(tester, key);
        }
        desk.offline = true;
        await _write(tester, text, field: field, done: done);
        expect(_says(text), findsOneWidget);
        expect(_note(tester), 'Something you wrote is not saved');
        // Nothing goes without it until they say what to do.
        desk.offline = false;
        await pressOn(tester, 'intent-agree-live');
        expect(desk.record['state'], 'intent');
        await pressOn(tester, 'intent-unwritten-again');
        expect(jsonEncode(desk.record), contains(text));
        expect(tester.any(_by('intent-unwritten-again')), false);
        await pressOn(tester, 'intent-agree-live');
        expect(desk.record['state'], 'building');
      });

      testWidgets('stays when something else closes its sheet: $what', (tester) async {
        final desk = await _open(tester, IntentDesk([intentJson()]));
        for (final key in opens) {
          await pressOn(tester, key);
        }
        await tester.enterText(_by(field), text);
        await tester.pump();
        // As when they open a notice, which goes over everything.
        Navigator.of(tester.element(_by(field))).popUntil((route) => route.isFirst);
        await goBy(tester);
        expect(desk.acts, isEmpty);
        await tester.tap(find.text('Its pill'));
        await goBy(tester);
        expect(_note(tester), 'Something you wrote is not saved');
        await pressOn(tester, 'intent-agree-live');
        expect(desk.record['state'], 'intent');
        await pressOn(tester, 'intent-unwritten-again');
        expect(jsonEncode(desk.record), contains(text));
      });

      testWidgets('stays when the phone closes the app as they write it: $what', (tester) async {
        final reads = KeptReads(), desk = await _open(tester, IntentDesk([intentJson()]), reads: reads);
        for (final key in opens) {
          await pressOn(tester, key);
        }
        await tester.enterText(_by(field), text);
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        await _open(tester, desk, reads: reads);
        expect(_note(tester), 'Something you wrote is not saved');
        await pressOn(tester, 'intent-unwritten-again');
        expect(jsonEncode(desk.record), contains(text));
      });

      testWidgets('is gone on with from where they left it, and is on the phone once: $what', (tester) async {
        final reads = KeptReads(), desk = await _open(tester, IntentDesk([intentJson()]), reads: reads);
        for (final key in opens) {
          await pressOn(tester, key);
        }
        await tester.enterText(_by(field), text);
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        await _open(tester, desk, reads: reads);
        await pressOn(tester, 'intent-unwritten-go-on');
        expect(tester.widget<TextField>(_by(field)).controller!.text, text);
        // Leaving it leaves it as it was.
        await tester.tap(find.text('Cancel'));
        await goBy(tester);
        expect([_says(text).evaluate().length, desk.acts], [1, isEmpty]);
        // Closed again as they write, there is one: the longer.
        await pressOn(tester, 'intent-unwritten-go-on');
        await tester.enterText(_by(field), '$text, and then we see.');
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        await _open(tester, desk, reads: reads);
        expect([_says(text).evaluate().length, find.text('$text, and then we see.').evaluate().length], [1, 1]);
        await pressOn(tester, 'intent-unwritten-go-on');
        await _write(tester, '$text. That is all.', field: field, done: done);
        expect([desk.acts.length, jsonEncode(desk.record).contains('$text. That is all.'), tester.any(_by('intent-unwritten-go-on')), _note(tester)], [1, true, false, null]);
      });
    }

    testWidgets('stays also when Desktop did not take it, until they throw it away', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      desk.answers['edit'] = [IntentDesk.refusal('auto-checking')];
      await _edit(tester, 'Whoever booked a table can cancel');
      await _write(tester, 'Whoever booked can cancel until two hours before.');
      expect(_says('until two hours before'), findsOneWidget);
      await pressOn(tester, 'intent-unwritten-drop');
      expect([tester.any(_says('until two hours before')), _note(tester)], [false, null]);
    });

    testWidgets('is not thrown away by a touch outside its sheet, or a drag', (tester) async {
      await _open(tester, IntentDesk([intentJson()]), size: _phone);
      await _pressBelow(tester, 'intent-other-0');
      await tester.enterText(_by('spec-text-field'), 'Nobody until the kitchen says so');
      await tester.pump();
      await tester.tapAt(const Offset(195, 60));
      await goBy(tester);
      await tester.drag(_by('spec-text-field'), const Offset(0, 500));
      await goBy(tester);
      expect(tester.widget<TextField>(_by('spec-text-field')).controller!.text, 'Nobody until the kitchen says so');
      // Leaving it is said.
      await tester.tap(find.text('Cancel'));
      await goBy(tester);
      expect(tester.any(_by('spec-text-field')), false);
    });

    testWidgets('goes on with a screen reader: nothing over the field becomes another thing, which would take the keyboard away', (tester) async {
      final semantics = tester.ensureSemantics();
      await _open(tester, IntentDesk([intentJson()]));
      await pressOn(tester, 'intent-other-0');
      List<Object> over() => [for (var node = tester.getSemantics(find.byType(EditableText)).parent; node != null; node = node.parent) (node.id, node.getSemanticsData().actions)];
      final before = over();
      await tester.enterText(_by('spec-text-field'), 'N');
      await tester.pump();
      expect(over(), before);
      semantics.dispose();
    });

    testWidgets('fits in what Desktop takes, and what is too much is said and not cut', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await _edit(tester, 'Cancel a booking');
      await tester.enterText(_by('spec-text-field'), 'a' * 201);
      await tester.pump();
      expect(find.text('201 / 200'), findsOneWidget);
      await pressOn(tester, 'spec-text-done');
      expect(desk.acts, isEmpty);
      await _write(tester, 'a' * 200);
      expect(desk.record['title'], 'a' * 200);
    });

    testWidgets('is saved from over the keyboard, with large letters too', (tester) async {
      await _open(tester, IntentDesk([intentJson()]), size: _phone, letters: 2);
      await _pressBelow(tester, 'intent-add-criterion');
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await goBy(tester);
      expect(tester.getRect(_by('spec-criterion-done')).bottom, lessThanOrEqualTo(844 - 336));
      expect(_by('spec-criterion-done').hitTestable(), findsOneWidget);
    });
  });

  group('what they write about a criterion that is saved', () {
    Future<IntentDesk> open(WidgetTester tester, {RpcReadCache? reads}) => _open(tester, IntentDesk([intentJson(over: {'state': 'saved', 'openQuestions': []})]), reads: reads);
    Future<void> say(WidgetTester tester, {String? text = 'It says how soon the table is free.'}) async {
      if (text != null) await tester.enterText(_by('spec-criterion-text'), text);
      await _write(tester, 'The kitchen asked for it.', field: 'spec-criterion-reason', done: 'spec-criterion-done');
    }

    List<Object?> written(IntentDesk desk) => [for (final amendment in desk.record['amendments'] as List) (amendment['criterionId'], amendment['after'], amendment['reason'])];
    List<Object?> acts(IntentDesk desk) => [for (final act in desk.acts) act['op']];

    for (final (what, opens, on, text) in [
      ('one more', ['spec-add-criterion'], 'C3', 'It says how soon the table is free.'),
      ('other words', ['spec-criterion-C2', 'spec-criterion-change'], 'C2', 'A cancelled table is free at once.'),
      ('why it goes', ['spec-criterion-C2', 'spec-criterion-retire'], 'C2', null),
    ]) {
      testWidgets('stays when it could not be written, and nothing is built without it: $what', (tester) async {
        final reads = KeptReads(), desk = await open(tester, reads: reads);
        for (final key in opens) {
          await pressOn(tester, key);
        }
        desk.offline = true;
        await say(tester, text: text);
        expect([_says('The kitchen asked for it.'), if (text != null) _says(text)], everyElement(findsOneWidget));
        // Also when the phone has closed the app by then.
        await tester.pumpWidget(const SizedBox());
        desk.offline = false;
        await _open(tester, desk, reads: reads);
        await pressOn(tester, 'spec-build-live');
        expect(acts(desk), ['amend']);
        await pressOn(tester, 'intent-unwritten-again');
        expect([written(desk), tester.any(_by('intent-unwritten-again'))], [[(on, text, 'The kitchen asked for it.')], false]);
        await pressOn(tester, 'spec-build-live');
        expect(acts(desk).last, 'start');
      });
    }

    testWidgets('is with the rest while it is on its way, and nothing is built without it', (tester) async {
      final desk = await open(tester), answer = desk.busy = Completer();
      await pressOn(tester, 'spec-add-criterion');
      await say(tester);
      expect([_says('It says how soon the table is free.'), find.text('Saving…')], everyElement(findsOneWidget));
      await pressOn(tester, 'spec-build-live');
      expect(acts(desk), ['amend']);
      answer.complete();
      await goBy(tester);
      expect(find.text('Saving…'), findsNothing);
      await pressOn(tester, 'spec-build-live');
      expect(acts(desk).last, 'start');
    });

    testWidgets('was written when only its answer did not arrive', (tester) async {
      final desk = await open(tester)..lost = 1;
      await pressOn(tester, 'spec-add-criterion');
      await say(tester);
      expect(written(desk), hasLength(1));
      expect([_by('spec-criterion-done'), _by('intent-unwritten-again'), find.byType(SnackBar)], everyElement(findsNothing));
    });

    testWidgets('is written also when it goes back to what it once said', (tester) async {
      final desk = await open(tester);
      for (final text in ['A cancelled table is free at once.', 'A cancelled table is free the next day.', 'A cancelled table is free at once.']) {
        await pressOn(tester, 'spec-criterion-C2');
        await pressOn(tester, 'spec-criterion-change');
        await say(tester, text: text);
      }
      expect([written(desk).length, (desk.record['criteria'] as List).last['text']], [3, 'A cancelled table is free at once.']);
    });

    testWidgets('and does not say why yet when the phone closes the app is ended from there, and nothing is built without it', (tester) async {
      final reads = KeptReads(), desk = await open(tester, reads: reads);
      await pressOn(tester, 'spec-add-criterion');
      await tester.enterText(_by('spec-criterion-text'), 'It says how soon the table is free.');
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await _open(tester, desk, reads: reads);
      // It cannot go as it is.
      expect([_says('It says how soon the table is free.').evaluate().length, tester.any(_by('intent-unwritten-again'))], [1, false]);
      await pressOn(tester, 'spec-build-live');
      expect(acts(desk), isEmpty);
      await pressOn(tester, 'intent-unwritten-go-on');
      expect(tester.widget<TextField>(_by('spec-criterion-text')).controller!.text, 'It says how soon the table is free.');
      await say(tester, text: null);
      expect([written(desk), tester.any(_by('intent-unwritten-go-on'))], [[('C3', 'It says how soon the table is free.', 'The kitchen asked for it.')], false]);
      await pressOn(tester, 'spec-build-live');
      expect(acts(desk).last, 'start');
    });
  });

  group('a yes', () {
    for (final (how, code) in [('got no answer', 'timeout'), ('was refused', 'invalid')]) {
      testWidgets('waits for their answer, and does not go without it when it $how', (tester) async {
        final desk = await _open(tester, IntentDesk([intentJson()]));
        desk.busy = Completer();
        await pressOn(tester, 'intent-option-0-1');
        await pressOn(tester, 'intent-agree-live');
        expect(_note(tester), 'It goes on as soon as your computer answers. Tap again if you think better of it');
        desk.answers['item'] = [IntentDesk.refusal(code)];
        desk.busy!.complete();
        desk.busy = null;
        await goBy(tester, 3);
        expect(desk.record['state'], 'intent');
        expect(_note(tester), 'Your last change was not saved. Look at it before you go on');
        // With what it says now in front, the next one goes.
        await pressOn(tester, 'intent-agree-live');
        expect(desk.record['state'], 'building');
      });
    }

    testWidgets('does not go with a criterion they had just taken out', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await pressOn(tester, 'intent-criterion-C2');
      desk.busy = Completer();
      await pressOn(tester, 'intent-remove-C2');
      await pressOn(tester, 'intent-agree-live');
      desk.answers['item'] = [IntentDesk.refusal('invalid')];
      desk.busy!.complete();
      desk.busy = null;
      await goBy(tester, 3);
      expect(desk.record['state'], 'intent');
    });

    testWidgets('waits while they write, and goes with what they wrote', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: _reading)]));
      await pressOn(tester, 'intent-agree-alone');
      expect(desk.kept, {7: 'alone'});
      await pressOn(tester, 'intent-add-criterion');
      await tester.enterText(_by('spec-criterion-text'), 'It says how soon the table is free.');
      await goBy(tester);
      // Desktop does not go on with it meanwhile.
      desk.reads(7);
      await goBy(tester, 10);
      expect([desk.record['state'], _note(tester)], ['intent', 'It waits for you to finish writing. Tap again if you think better of it']);
      await pressOn(tester, 'spec-criterion-done');
      await goBy(tester, 3);
      expect([desk.record['state'], _criteriaOf(desk).contains('It says how soon the table is free.')], ['building', true]);
    });

    testWidgets('goes right after the answer that held it', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'openQuestions': [whoAnswers()]})]));
      expect(_note(tester), 'It waits for your answer to one question');
      desk.busy = Completer();
      await pressOn(tester, 'intent-option-0-1');
      expect(_note(tester), isNull);
      await pressOn(tester, 'intent-agree-live');
      desk.busy!.complete();
      desk.busy = null;
      await goBy(tester, 3);
      expect([desk.record['state'], _questionOf(desk)['answer']], ['building', 'The manager']);
    });

    testWidgets('with limits of its own goes after what they had just corrected', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      desk.busy = Completer();
      await _edit(tester, 'Whoever booked a table can cancel');
      await _write(tester, 'Whoever booked can cancel until two hours before.');
      await pressOn(tester, 'intent-limits');
      desk.busy!.complete();
      desk.busy = null;
      await goBy(tester, 3);
      await pressOn(tester, 'spec-launch-confirm');
      await goBy(tester, 3);
      expect([desk.record['state'], desk.record['outcome']], ['building', 'Whoever booked can cancel until two hours before.']);
    });

    testWidgets('to one that nobody had read is taken back while it is read', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: _nobodyRead)]));
      desk.busy = Completer();
      await pressOn(tester, 'intent-agree-live');
      expect(find.text('As soon as it is read'), findsOneWidget);
      await pressOn(tester, 'intent-agree-live');
      desk.busy!.complete();
      desk.busy = null;
      await goBy(tester, 3);
      desk.reads(7);
      await goBy(tester, 10);
      expect([desk.record['state'], desk.kept], ['intent', isEmpty]);
    });

    testWidgets('waits for their computer to answer, and can be taken back', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      desk.silent.add(7);
      await tester.pump(const Duration(seconds: 1));
      await pressOn(tester, 'intent-option-0-1');
      await pressOn(tester, 'intent-agree-live');
      expect(_note(tester), 'It goes on as soon as your computer answers. Tap again if you think better of it');
      await pressOn(tester, 'intent-agree-live');
      desk.silent.clear();
      await goBy(tester, 10);
      expect(desk.record['state'], 'intent');
    });

    testWidgets('to a plan does not take a step that changed while nobody answered about it', (tester) async {
      final desk = IntentDesk([intentJson(), intentJson(id: 8, over: {'title': 'Move a booking', 'openQuestions': []})], plan: [7, 8]);
      await openOn(tester, desk, const ChainScreen(projectId: 'p1', chainId: 'K1'));
      desk.records[8]!['outcome'] = 'Whoever booked can delete everything about it.';
      desk.silent.add(8);
      await pressOn(tester, 'intent-agree-alone');
      await goBy(tester, 5);
      expect([for (final record in desk.records.values) record['state']], ['intent', 'intent']);
      desk.silent.clear();
      await goBy(tester, 10);
      expect([for (final record in desk.records.values) record['state']], ['intent', 'intent']);
      expect(_note(tester), 'It has just changed. Read it again before you go on');
    });
  });

  testWidgets('what they say while it is read again is written at once', (tester) async {
    final desk = await _open(tester, IntentDesk([intentJson(over: {'reading': {'state': 'failed', 'round': 1}})]));
    await pressOn(tester, 'intent-check');
    await pressOn(tester, 'intent-option-0-1');
    await goBy(tester, 3);
    expect(_questionOf(desk)['answer'], 'Nobody');
    desk.reads(7);
    await goBy(tester);
  });

  group('what somebody else wrote meanwhile, where they write too,', () {
    testWidgets('gives way to theirs, and is said under it', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await _edit(tester, 'Whoever booked a table can cancel');
      desk.record['outcome'] = 'Whoever booked a table can cancel it until two hours before.';
      await _write(tester, 'Whoever booked can cancel it by themselves.');
      await goBy(tester);
      expect(desk.record['outcome'], 'Whoever booked can cancel it by themselves.');
      expect(find.text('It used to say: Whoever booked a table can cancel it until two hours before.'), findsOneWidget);
      expect(_says('Whoever booked can cancel it by themselves.  Changed'), findsOneWidget);
    });

    testWidgets('also of a criterion', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await pressOn(tester, 'intent-criterion-C2');
      await pressOn(tester, 'intent-change-C2');
      ((desk.record['criteria'] as List)[1] as Json)['text'] = 'A cancelled table can be booked again within a minute.';
      await _write(tester, 'A cancelled table is free again.', field: 'spec-criterion-text', done: 'spec-criterion-done');
      await goBy(tester);
      expect(_criteriaOf(desk), contains('A cancelled table is free again.'));
      expect(find.text('It used to say: A cancelled table can be booked again within a minute.'), findsOneWidget);
    });
  });

  group('what has come to the card since they read it', () {
    const more = 'Cancelling deletes all that the restaurant knew of whoever booked.', news = 'One thing is new or has changed where you cannot see it';
    void writes(IntentDesk desk) => (desk.record['criteria'] as List).add(criterionJson('C9', more, accepted: false, by: 'agent'));

    for (final since in [50, 300]) {
      testWidgets('is not in a yes $since ms later', (tester) async {
        final desk = await _open(tester, IntentDesk([intentJson()]), size: _phone);
        desk.record..['outcome'] = 'Whoever booked a table can delete it.'..['careful'] = ['There is no way back.'];
        await hears(tester);
        await tester.pump(Duration(milliseconds: since));
        await pressOn(tester, 'intent-agree-live');
        expect([desk.record['state'], _note(tester)], ['intent', 'It has just changed. Read it again before you go on']);
        await pressOn(tester, 'intent-agree-live');
        expect(desk.record['state'], 'building');
      });
    }

    testWidgets('where they are not looking is said over the buttons, and their yes takes them there', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]), size: _phone);
      writes(desk);
      await hears(tester);
      await goBy(tester, 10);
      expect([_says(more).hitTestable(), find.text(news)], [findsNothing, findsOneWidget]);
      await pressOn(tester, 'intent-agree-live');
      expect([desk.record['state'], _note(tester), _says(more).hitTestable()], ['intent', 'It has just changed. Read it again before you go on', findsOneWidget]);
      await pressOn(tester, 'intent-agree-live');
      expect([desk.record['state'], _criteriaOf(desk)], ['building', contains(more)]);
    });

    testWidgets('has been read once it has been in sight for a second', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]), size: _phone);
      writes(desk);
      await hears(tester);
      await goBy(tester);
      await tester.tap(_by('intent-news'));
      await goBy(tester, 2);
      expect([_says(more).hitTestable(), find.text(news)], [findsOneWidget, findsNothing]);
      await pressOn(tester, 'intent-agree-live');
      expect(desk.record['state'], 'building');
    });

    testWidgets('has been read once they open it', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      desk.record['outcome'] = 'Whoever booked a table can delete it.';
      await hears(tester);
      await _edit(tester, 'Whoever booked a table can delete it.');
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 400));
      await pressOn(tester, 'intent-agree-live');
      expect(desk.record['state'], 'building');
    });

    testWidgets('is still new when the app is opened another day', (tester) async {
      final reads = KeptReads(), desk = await _open(tester, IntentDesk([intentJson()]), reads: reads);
      await tester.pumpWidget(const SizedBox());
      desk.record['outcome'] = 'Whoever booked a table can delete it.';
      await _open(tester, desk, reads: reads);
      expect(_says('Whoever booked a table can delete it.  Changed'), findsOneWidget);
    });
  });

  group('what they have to be careful with', () {
    const dangers = [
      'Whoever cancels gets their money back at once, and the bank charges the restaurant for each one.',
      'The bookings of before March have no email: cancelling one of those tells nobody, and the table stays empty.',
      'It deletes the names and the telephones of everybody who came with them, and there is no way back.',
    ];
    Finder onGesture(String text) => find.descendant(of: _by('intent-gesture'), matching: _says(text));

    testWidgets('is whole over the buttons when half of the screen is left for the card', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'careful': ['There is no way back.']})]), size: _phone);
      expect(onGesture('There is no way back.').hitTestable(), findsOneWidget);
      await pressOn(tester, 'intent-agree-live');
      expect(desk.record['state'], 'building');
    });

    testWidgets('and does not fit there ends the card, and a yes waits until the last of it has been in sight', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'careful': dangers})]), size: _phone);
      expect([onGesture(dangers.last), tester.getSize(_by('intent-gesture')).height], [findsNothing, lessThan(_phone.height / 2)]);
      expect(find.text('3 things to be careful with, right above'), findsOneWidget);
      await pressOn(tester, 'intent-agree-live');
      expect(desk.record['state'], 'intent');
      for (var i = 0; i < 6; i++) {
        await tester.tap(_by('intent-careful-above'));
        await goBy(tester, 2);
      }
      expect(_says(dangers.last).hitTestable(), findsOneWidget);
      await pressOn(tester, 'intent-agree-live');
      expect(desk.record['state'], 'building');
    });

    testWidgets('leaves in sight why their yes came back', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: {'careful': dangers.sublist(0, 2)})]), size: _phone);
      desk.record['title'] = 'Move a booking';
      await pressOn(tester, 'intent-agree-live');
      expect(find.text('It has just changed. Read it again before you go on').hitTestable(), findsOneWidget);
    });
  });

  group('with large letters on a small screen', () {
    testWidgets('only the button it proposes stays over the card, and the others go with it', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]), size: const Size(320, 568), letters: 2);
      expect([tester.getSize(_by('intent-gesture')).height, _by('intent-agree-live').hitTestable()], [lessThan(568 / 2), findsOneWidget]);
      await _pressBelow(tester, 'intent-agree-save');
      expect(desk.record['state'], 'saved');
    });

    testWidgets('the one that waits stays there too', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson(over: _reading)]), size: const Size(320, 568), letters: 2);
      await _pressBelow(tester, 'intent-agree-alone');
      final waiting = find.descendant(of: _by('intent-gesture'), matching: _by('intent-agree-alone'));
      expect(waiting.hitTestable(), findsOneWidget);
      await tester.tap(waiting);
      await goBy(tester);
      expect(desk.kept, isEmpty);
    });
  });

  testWidgets('why their yes was refused does not cover the buttons', (tester) async {
    final desk = await _open(tester, IntentDesk([intentJson()]), size: _phone);
    desk.answers['agree'] = [IntentDesk.refusal('internal')];
    await pressOn(tester, 'intent-agree-live');
    expect(tester.getRect(find.byType(SnackBar)).overlaps(tester.getRect(_by('intent-gesture'))), false);
  });

  group('a finger that taps twice', () {
    for (final (what, key, settled) in [('answers', 'intent-option-0-1', {'answer': 'Nobody'}), ('leaves it to the agent', 'intent-delegate-0', {'delegated': true})]) {
      testWidgets('$what once', (tester) async {
        final desk = await _open(tester, IntentDesk([intentJson()]));
        await _tapTwice(tester, key);
        expect([_questionOf(desk)['answer'], _questionOf(desk)['delegated']], [settled['answer'], settled['delegated']]);
        // Later, it is another tap.
        await pressOn(tester, key);
        expect([_questionOf(desk)['answer'], _questionOf(desk)['delegated']], [null, null]);
      });
    }

    testWidgets('turns a decision over once', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]));
      await pressOn(tester, 'intent-decision-D1');
      await _tapTwice(tester, 'intent-turn-D1');
      expect(((desk.record['decisions'] as List).single as Json)['text'], 'In the time of whoever booked');
    });

    for (final key in ['intent-use-M1', 'intent-fine-M1']) {
      testWidgets('settles what they tapped, and not what comes to its place ($key)', (tester) async {
        final desk = await _open(tester, IntentDesk([intentJson(over: {
          'openQuestions': [],
          'marks': [markJson('M1', suggestion: 'It can be booked again at once.'), markJson('M2', criterion: 'C1', suggestion: 'It has a link instead.')],
        })]));
        await tester.tap(find.text('Auto Check: 2 things it would still change'));
        await goBy(tester);
        await _tapTwice(tester, key);
        expect([for (final mark in desk.record['marks'] as List) (mark as Json)['state']], [isNot('open'), 'open']);
      });
    }

    testWidgets('saves what they wrote, and does not press what was under it', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]), size: _phone);
      await _edit(tester, 'Whoever booked a table can cancel');
      await tester.enterText(_by('spec-text-field'), 'Whoever booked can cancel until two hours before.');
      await tester.pump();
      await _tapTwice(tester, 'spec-text-done');
      await goBy(tester, 2);
      expect([desk.record['outcome'], desk.record['state']], ['Whoever booked can cancel until two hours before.', 'intent']);
    });

    testWidgets('opens the limits, and does not send it with what came under it', (tester) async {
      final desk = await _open(tester, IntentDesk([intentJson()]), size: _phone);
      await _tapTwice(tester, 'intent-limits', apart: 400);
      expect([tester.any(_by('spec-launch-sheet')), desk.record['state']], [true, 'intent']);
    });
  });
}
