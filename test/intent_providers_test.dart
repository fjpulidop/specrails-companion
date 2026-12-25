import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/intent_card.dart';
import 'package:specrails_companion/data/intent_change.dart';
import 'package:specrails_companion/data/intent_providers.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/data/spec_repository.dart';
import 'intent_test_support.dart';

String _said(Agreement? stands) => switch (stands) {
  null => 'an answer',
  KeptPress(:final then, :final held) => '${held == null ? 'waits here' : 'waits in Desktop'}: $then',
  SendingPress(:final then) => 'sending: $then',
  TakenBack() => 'taken back',
  ChangedMeanwhile(:final less) => less ? 'something is gone' : 'it changed',
  LeftMarks() => 'marks',
  ToDecide(:final needs) => 'to decide${needs.place == null ? '' : ', no rail is free'}',
};

/// A phone with a card open, over a Desktop.
class _Phone {
  final WidgetTester tester;
  final IntentDesk desk;
  final ProviderContainer app;
  final AgreeTo to;

  /// What came of the presses, told to the card or, when they cannot see it, wherever they are.
  final told = <String>[], toldAway = <String>[];
  bool seesTheCard = true;
  _Phone._(this.tester, this.desk, this.app, this.to);

  static Future<_Phone> open(WidgetTester tester, IntentDesk desk) async {
    await tester.pumpWidget(ProviderScope(overrides: [specRepositoryProvider.overrideWithValue(SpecRepository(desk))], child: const SizedBox()));
    final app = ProviderScope.containerOf(tester.element(find.byType(SizedBox)));
    app.listen(specChainsProvider('p1'), (_, _) {});
    for (final id in desk.records.keys) {
      app.listen(specStandingProvider((pid: 'p1', id: id)), (_, _) {});
    }
    final phone = _Phone._(tester, desk, app, desk.plan.isEmpty ? toIntent((pid: 'p1', id: desk.records.keys.single)) : toPlan('p1', 'K1'));
    phone.agreement.attach((outcome) {
      if (phone.seesTheCard) phone.told.add(_came(outcome));
      return phone.seesTheCard;
    });
    await phone.settle();
    return phone;
  }

  static String _came(AgreeOutcome outcome) => switch (outcome) {
    Agreed(:final then, :final mission, :final notStarted) => ['agreed: $then', if (mission != null) 'in $mission', if (notStarted != null) 'not started: $notStarted'].join(', '),
    NeedsThem(:final stands) => 'needs them: ${_said(stands)}',
    Refused(:final answer) => 'refused: ${refusalOf(answer)}',
  };

  IntentAgreement get agreement => app.read(intentAgreementProvider(to).notifier);
  String? get stands => switch (app.read(intentAgreementProvider(to))) { null => null, final stands => _said(stands) };
  IntentActs acts([int? id]) => app.read(intentActsProvider((pid: 'p1', id: id ?? desk.records.keys.first)).notifier);
  IntentActsState get changing => app.read(intentActsProvider((pid: 'p1', id: desk.records.keys.first)));
  SpecStanding standing([int? id]) => app.read(specStandingProvider((pid: 'p1', id: id ?? desk.records.keys.first))).value!;
  SpecRecord get record => standing().record;
  IntentView? get view => desk.plan.isEmpty ? standing().summary.intent : app.read(specChainsProvider('p1')).value!.single.intent;

  /// What the card says now.
  InFront get front => inFrontOf([for (final id in desk.records.keys) standing(id).record], plan: desk.plan.isNotEmpty, read: view?.stage != 'checking');

  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
  }

  Future<void> press(String then) {
    agreement.press(then, front, away: (outcome) => toldAway.add(_came(outcome)));
    return settle();
  }

  /// Some time goes by, and the phone looks again.
  Future<void> later() async {
    await tester.pump(keptPressEvery);
    await settle();
  }

  /// The yeses that reached Desktop and the ones taken back, in order.
  List<String> get yeses => [for (final act in desk.acts) if (const {'agree', 'agree_chain', 'undo', 'undo_chain'}.contains(act['op'])) [act['op'], ?act['then'], if (act['decided'] == true) 'decided'].join(' ')];
  List<String> get states => [for (final record in desk.records.values) '${record['state']}'];
}

const _reading = {'reading': {'state': 'reading', 'round': 1}};

void main() {
  group('a press', () {
    testWidgets('on one that is ready agrees to what the card says, and tells where it is built', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])), seen = phone.view!.version;
      await phone.press('live');
      expect(phone.desk.acts, [{'op': 'agree', 'then': 'live', 'seen': seen}]);
      expect([phone.told, phone.states, phone.stands], [['agreed: live, in mission-1'], ['building'], null]);
    });

    testWidgets('is one, however many times they press while it is on its way', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..busy = Completer());
      await phone.press('save');
      expect(phone.stands, 'sending: save');
      await phone.press('save');
      await phone.press('live');
      phone.desk.busy!.complete();
      await phone.settle();
      expect([phone.yeses, phone.told], [['agree save'], ['agreed: save']]);
    });

    testWidgets('whose card is not in front is told wherever they are', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('alone');
      phone.seesTheCard = false;
      phone.desk.reads(7);
      await phone.later();
      expect([phone.told, phone.toldAway], [isEmpty, ['agreed: alone']]);
    });

    testWidgets('that Desktop cannot be asked for does nothing', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      phone.desk.offline = true;
      await phone.press('live');
      expect([phone.told, phone.states, phone.stands], [['refused: offline'], ['intent'], null]);
    });

    testWidgets('that Desktop did while the phone slept is told as done', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      phone.desk.record..['state'] = 'building'..['agreed'] = {'at': '2030-01-01T10:00:00Z', 'then': 'live'};
      await phone.press('live');
      expect(phone.told, ['agreed: live, in mission-1']);
    });
  });

  group('while it is being read, a press', () {
    testWidgets('waits in Desktop, which goes on with it by itself', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('alone');
      await phone.later();
      expect([phone.stands, phone.told, phone.states], ['waits in Desktop: alone', isEmpty, ['intent']]);
      phone.desk.reads(7);
      await phone.later();
      expect([phone.yeses, phone.told, phone.stands], [['agree alone'], ['agreed: alone'], null]);
    });

    testWidgets('waits on the phone with a Desktop that does not hold it, and goes out once it is read', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)], saysKept: false));
      await phone.press('live');
      await phone.later();
      expect([phone.stands, phone.yeses], ['waits here: live', isEmpty]);
      phone.desk.reads(7);
      await phone.later();
      expect([phone.yeses, phone.told], [['agree live'], ['agreed: live, in mission-1']]);
    });

    testWidgets('goes on waiting while Desktop cannot be reached', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      phone.desk.offline = true;
      await phone.press('live');
      await phone.later();
      expect([phone.stands, phone.told], ['waits here: live', isEmpty]);
      phone.desk.offline = false;
      await phone.later();
      expect(phone.stands, 'waits in Desktop: live');
    });

    testWidgets('stops at what the reader would still change; pressed again, it goes on without it', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      phone.desk.reads(7, marks: [markJson('M1')]);
      await phone.later();
      expect([phone.told, phone.stands, phone.states], [['needs them: marks'], 'marks', ['intent']]);
      await phone.later();
      expect(phone.told, hasLength(1), reason: 'it is said once');
      await phone.press('live');
      expect([phone.told.last, phone.states], ['agreed: live, in mission-1', ['building']]);
    });

    testWidgets('is not a yes to what somebody else writes meanwhile', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      phone.desk..record['outcome'] = 'It is cancelled by phone.'..kept.clear();
      await phone.later();
      // Its agent may still be at it: they are told once, when there is something to read.
      expect(phone.told, isEmpty);
      phone.desk.reads(7);
      await phone.later();
      expect([phone.told, phone.states, phone.yeses], [['needs them: it changed'], ['intent'], ['agree live']]);
    });

    testWidgets('stops when it could not be read', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('save');
      phone.desk.reads(7, fails: true);
      await phone.later();
      expect([phone.told, phone.stands, phone.states], [['needs them: an answer'], null, ['intent']]);
    });

    testWidgets('can be taken back with another', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      await phone.press('live');
      phone.desk.reads(7);
      await phone.later();
      expect([phone.yeses, phone.stands, phone.told, phone.states], [['agree live', 'undo'], null, isEmpty, ['intent']]);
    });

    testWidgets('gives way to a different one', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      await phone.press('save');
      expect([phone.desk.kept, phone.stands], [{7: 'save'}, 'waits in Desktop: save']);
      phone.desk.reads(7);
      await phone.later();
      expect([phone.told, phone.states], [['agreed: save'], ['saved']]);
    });

    testWidgets('that is taken back somewhere else is not given again', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      phone.desk.kept.clear();
      await phone.later();
      expect([phone.stands, phone.told], [null, isEmpty]);
      phone.desk.reads(7);
      await phone.later();
      expect([phone.yeses, phone.states], [['agree live'], ['intent']]);
    });

    testWidgets('given somewhere else is theirs here too: the same one takes it back', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)])..kept[7] = 'alone');
      await phone.press('alone');
      expect([phone.yeses, phone.desk.kept], [['undo'], isEmpty]);
    });

    testWidgets('waits for Auto Check when it is taking care of the rest', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: {'autoCheck': {'state': 'running', 'pass': 1, 'maxPasses': 2}})]));
      await phone.press('live');
      await phone.later();
      expect(phone.yeses, isEmpty);
      phone.desk.record['autoCheck'] = {'state': 'stopped', 'pass': 1, 'maxPasses': 2};
      await phone.later();
      expect([phone.yeses, phone.told], [['agree live'], ['agreed: live, in mission-1']]);
    });

    testWidgets('is told with where it is built, however long it takes to start', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      phone.desk..reads(7)..record['state'] = 'saved';
      await phone.later();
      expect(phone.told, isEmpty);
      phone.desk.record['state'] = 'building';
      await phone.later();
      expect(phone.told, ['agreed: live, in mission-1']);
    });

    testWidgets('that never starts is told as agreed to, and no more', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      phone.desk..reads(7)..record['state'] = 'saved';
      for (var minute = 0; minute < 2; minute++) {
        expect(phone.told, isEmpty);
        for (var looks = 0; looks < 13; looks++) {
          await phone.later();
        }
      }
      expect([phone.told, phone.stands], [['agreed: live'], null]);
    });

    testWidgets('that is saved and cannot start says why', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      phone.desk..reads(7)..record['state'] = 'saved'..record['notStarted'] = {'reason': 'The mission builds another one.'};
      await phone.later();
      expect(phone.told, ['agreed: live, not started: The mission builds another one.']);
    });
  });

  group('what they had in front', () {
    testWidgets('and says the same is agreed to, whatever moved around it', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: {'marks': [markJson('M1')]})]));
      // Its agent settles the mark just before the press.
      phone.desk.record['marks'][0]['state'] = 'resolved';
      await phone.press('live');
      expect([phone.yeses, phone.told], [['agree live', 'agree live'], ['agreed: live, in mission-1']]);
    });

    testWidgets('and says something else by now is not', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      phone.desk.record['title'] = 'Move a booking';
      await phone.press('live');
      expect([phone.yeses, phone.told, phone.stands, phone.states], [['agree live'], ['needs them: it changed'], 'it changed', ['intent']]);
    });

    testWidgets('and has something less is not either, and it is known that this is all', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      (phone.desk.record['criteria'] as List).removeLast();
      await phone.press('live');
      expect([phone.told, phone.states], [['needs them: something is gone'], ['intent']]);
    });

    testWidgets('goes with a change of theirs that is still on its way', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..busy = Completer());
      final change = phone.acts().change(SettleQuestion(0, phone.record.openQuestions.single, option: 1));
      await phone.settle();
      expect(phone.changing.changes, hasLength(1));
      await phone.press('live');
      expect(phone.yeses, isEmpty);
      phone.desk.busy!.complete();
      await change;
      await phone.settle();
      expect([phone.yeses, phone.told], [['agree live'], ['agreed: live, in mission-1']]);
      expect(phone.desk.record['openQuestions'][0]['answer'], 'Nobody');
    });

    testWidgets('and changed themselves while it waited in Desktop is agreed to as they left it', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      await phone.acts().change(SettleQuestion(0, phone.record.openQuestions.single, option: 2));
      await phone.settle();
      expect([phone.yeses, phone.stands, phone.desk.acts.last['seen']], [['agree live', 'agree live'], 'waits in Desktop: live', phone.view!.version]);
      phone.desk.reads(7);
      await phone.later();
      expect([phone.told, phone.desk.record['openQuestions'][0]['answer']], [['agreed: live, in mission-1'], 'Everybody who was invited']);
    });
  });

  group('what has to be decided before it starts', () {
    final noRail = IntentDesk.refusal('to-decide', {'needs': {'place': {'running': 1, 'most': 1}}});

    testWidgets('comes back to them, and goes on once they decide it', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..answers['agree'] = [noRail]), seen = phone.front;
      await phone.press('alone');
      expect([phone.told, phone.states], [['needs them: to decide, no rail is free'], ['intent']]);
      expect(await phone.agreement.decided('alone', seen), isA<Agreed>());
      expect([phone.yeses, phone.states], [['agree alone', 'agree alone decided'], ['building']]);
    });

    testWidgets('is not a yes to what it says by then', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..answers['agree'] = [noRail]), seen = phone.front;
      await phone.press('alone');
      await phone.acts().change(const WriteField('title', 'Move a booking'));
      expect(await phone.agreement.decided('alone', seen), isA<NeedsThem>());
      expect([phone.yeses, phone.states], [['agree alone'], ['intent']]);
    });
  });

  group('a press on a plan', () {
    IntentDesk plan([Json last = const {}]) => IntentDesk([intentJson(id: 4), intentJson(id: 5, over: {'title': 'Points in the account', ...last})], plan: [4, 5]);

    testWidgets('is one yes to all its steps', (tester) async {
      final phone = await _Phone.open(tester, plan()), seen = phone.view!.version;
      await phone.press('alone');
      expect(phone.desk.acts, [{'op': 'agree_chain', 'chain': 'K1', 'then': 'alone', 'seen': seen}]);
      expect([phone.told, phone.states], [['agreed: alone'], ['building', 'saved']]);
    });

    testWidgets('is never one to a step they have not read', (tester) async {
      final phone = await _Phone.open(tester, plan());
      phone.desk.records[5]!['outcome'] = 'Points are lost after a year.';
      // The plan has been read again and its step has not.
      phone.app.invalidate(specChainsProvider('p1'));
      await phone.settle();
      await phone.press('alone');
      expect([phone.told, phone.states, phone.yeses], [['needs them: it changed'], ['intent', 'intent'], isEmpty]);
    });

    testWidgets('is not one to another order', (tester) async {
      final phone = await _Phone.open(tester, plan());
      phone.desk.plan..clear()..addAll([5, 4]);
      await phone.press('alone');
      expect([phone.told, phone.states], [['needs them: it changed'], ['intent', 'intent']]);
    });

    testWidgets('waits until every step is read', (tester) async {
      final phone = await _Phone.open(tester, plan(_reading));
      await phone.press('alone');
      expect([phone.stands, phone.states], ['waits in Desktop: alone', ['intent', 'intent']]);
      phone.desk.reads(5);
      await phone.later();
      expect([phone.told, phone.yeses], [['agreed: alone'], ['agree_chain alone']]);
    });

    testWidgets('goes with what they change of a step meanwhile, and is taken back whole', (tester) async {
      final phone = await _Phone.open(tester, plan(_reading));
      await phone.press('save');
      await phone.acts(5).change(SettleQuestion(0, phone.standing(5).record.openQuestions.single, answer: 'My sister'));
      await phone.settle();
      expect([phone.stands, phone.yeses], ['waits in Desktop: save', ['agree_chain save', 'agree_chain save']]);
      await phone.press('save');
      expect([phone.yeses.last, phone.stands, phone.desk.kept], ['undo_chain', null, isEmpty]);
    });
  });

  group('what they change on a card', () {
    testWidgets('goes out one thing after another, in the order they did it', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..busy = Completer());
      final all = [
        phone.acts().change(SettleQuestion(0, phone.record.openQuestions.single, delegated: true)),
        phone.acts().change(TurnDecision(phone.record.decisions.single)),
        phone.acts().change(ChangeCriterion(phone.record.criteria.last, text: 'It can be booked again at once.', shown: 'npm test -- free')),
      ];
      await phone.settle();
      expect([phone.desk.acts.length, phone.changing.changes.length, phone.changing.busy], [1, 3, true]);
      phone.desk.busy!.complete();
      await Future.wait(all);
      expect(phone.desk.acts, [
        {'op': 'item', 'question': 0, 'asked': 'Who else is told?', 'delegated': true},
        {'op': 'item', 'decision': 'D1', 'turn': true},
        {'op': 'item', 'criterion': 'C2', 'text': 'It can be booked again at once.', 'shown': 'npm test -- free'},
      ]);
      expect([phone.changing.changes, phone.changing.busy], [isEmpty, false]);
    });

    testWidgets('finds its question where it is now', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: {'openQuestions': [whoAnswers()]})]));
      final asked = phone.record.openQuestions.single;
      phone.desk.record['openQuestions'] = [whoIsTold(), whoAnswers()];
      expect((await phone.acts().change(SettleQuestion(0, asked, option: 1)))!.ok, isTrue);
      expect([for (final q in phone.desk.record['openQuestions']) q['answer']], [null, 'The manager']);
      expect(phone.changing.stale, isFalse);
    });

    testWidgets('keeps their words when what they were about has gone', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      final gone = phone.record.criteria.first;
      phone.desk.record['criteria'][0]['retiredBy'] = 'agent';
      expect(await phone.acts().change(ChangeCriterion(gone, text: 'A button in each one.')), isNull);
      expect([phone.changing.stale, phone.changing.unplaced], [true, [(about: 'My bookings has a button to cancel each one.', text: 'A button in each one.')]]);
      await phone.acts().askAgent(words: phone.changing.unplaced.single);
      expect(phone.desk.acts.last, {'op': 'ask_agent', 'text': 'My bookings has a button to cancel each one.\nA button in each one.'});
      expect(phone.changing.unplaced, isEmpty);
    });

    testWidgets('that Desktop refuses for another reason comes back to whoever did it', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..answers['item'] = [IntentDesk.refusal('auto-checking')]);
      final answer = await phone.acts().change(const AddCriterion('The kitchen sees it.'));
      expect([refusalOf(answer!), phone.changing.changes, phone.changing.unplaced], ['auto-checking', isEmpty, isEmpty]);
    });

    testWidgets('is no news to them, and what came with it is', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      final seen = phone.app.read(seenPartsProvider((pid: 'p1', id: 7)).notifier)..begin(phone.record);
      List<(String, Fresh)> news() => [
        for (final part in cardParts(phone.record))
          if (freshOf(phone.app.read(seenPartsProvider((pid: 'p1', id: 7))), part) case final fresh when fresh != Fresh.no) (part.text, fresh),
      ];
      await phone.acts().change(TurnDecision(phone.record.decisions.single, instead: 'In the time of Madrid.'));
      expect(news(), isEmpty);
      await phone.acts().change(SettleQuestion(0, phone.record.openQuestions.single, option: 2));
      expect(news(), [('Everybody who was invited gets an email.', Fresh.added)]);
      seen.see(cardParts(phone.record));
      expect(news(), isEmpty);
    });

    testWidgets('a mark they leave to the agent is asked for once', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: {'marks': [markJson('M1')]})]));
      await phone.acts().askAgent(mark: 'M1');
      expect([phone.desk.acts, phone.changing.asked], [[{'op': 'ask_agent', 'mark': 'M1'}], {'M1'}]);
    });
  });
}
