import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/intent_card.dart';
import 'package:specrails_companion/data/intent_change.dart';
import 'package:specrails_companion/data/intent_providers.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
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
  NotWritten() => 'not written',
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

  /// [reads]: what this phone has kept of what it read. The app is another one each time it is opened.
  static Future<_Phone> open(WidgetTester tester, IntentDesk desk, {RpcReadCache? reads}) async {
    await tester.pumpWidget(_app(desk, reads));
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
    phone.opens();
    return phone;
  }

  static Widget _app(IntentDesk desk, RpcReadCache? reads, {Key? key}) => ProviderScope(key: key ?? UniqueKey(), overrides: [cardsComputerProvider.overrideWithValue('${desk.hashCode}'), mcpClientProvider.overrideWithValue(desk), specRepositoryProvider.overrideWithValue(SpecRepository(desk)), rpcCacheProvider.overrideWithValue(reads)], child: const SizedBox());

  /// Another computer takes the place of this one.
  Future<void> pairsWith(IntentDesk other) async {
    await tester.pumpWidget(_app(other, null, key: tester.widget(find.byType(ProviderScope)).key));
    await settle();
  }

  /// They open the card: they have what it says in front.
  void opens() {
    for (final id in desk.records.keys) {
      app.read(seenPartsProvider((pid: 'p1', id: id)).notifier).begin(standing(id).record);
    }
    if (desk.plan.isNotEmpty) app.read(seenOrderProvider(to).notifier).begin(order);
  }

  /// They read what it says by now.
  void looks() {
    for (final id in desk.records.keys) {
      app.read(hadInFrontProvider(toIntent((pid: 'p1', id: id))).notifier).now(cardSays(standing(id).record));
    }
    if (desk.plan.isNotEmpty) app.read(hadInFrontProvider(to).notifier).now(orderSays(order));
  }

  /// Its card is read again, as it is when Desktop says that it moved.
  Future<void> hears() {
    refreshSpecsWith(app.invalidate, 'p1');
    return settle();
  }

  static String _came(AgreeOutcome outcome) => switch (outcome) {
    Agreed(:final then, :final mission, :final notStarted) => ['agreed: $then', if (mission != null) 'in $mission', if (notStarted != null) 'not started: ${notStarted.reason}'].join(', '),
    NeedsThem(:final stands) => 'needs them: ${_said(stands)}',
    Refused(:final answer) => 'refused: ${refusalOf(answer)}',
  };

  IntentAgreement get agreement => app.read(intentAgreementProvider(to).notifier);
  String? get stands => switch (app.read(intentAgreementProvider(to))) { null => null, final stands => _said(stands) };
  IntentActs acts([int? id]) => app.read(intentActsProvider((pid: 'p1', id: id ?? desk.records.keys.first)).notifier);
  IntentActsState get changing => app.read(intentActsProvider((pid: 'p1', id: desk.records.keys.first)));
  List<IntentChange> get unwritten => changing.unwrittenIn(record);
  SpecStanding standing([int? id]) => app.read(specStandingProvider((pid: 'p1', id: id ?? desk.records.keys.first))).value!;
  SpecRecord get record => standing().record;
  IntentView? get view => desk.plan.isEmpty ? standing().summary.intent : app.read(specChainsProvider('p1')).value!.single.intent;

  List<int> get order => [for (final step in app.read(specChainsProvider('p1')).value!.single.members) step.id];

  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
  }

  Future<void> press(String then, {bool decided = false}) {
    agreement.press(then, decided: decided, away: (outcome) => toldAway.add(_came(outcome)));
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

/// Nobody has read it as it is now.
const _unread = {'reading': {'state': 'done', 'round': 1, 'after': {}}};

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
      expect([phone.told, phone.toldAway], [isEmpty, ['agreed: alone, in mission-1']]);
    });

    testWidgets('that Desktop cannot be asked for does nothing', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      phone.desk.offline = true;
      await phone.press('live');
      expect([phone.told, phone.states, phone.stands], [['refused: offline'], ['intent'], null]);
    });

    testWidgets('whose answer does not arrive is not given twice by pressing again', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..lost = 1);
      await phone.press('live');
      expect([phone.told, phone.states], [['agreed: live, in mission-1'], ['building']]);
      // The one that was held and arrives again once it was taken back is not another one.
      final read = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await read.press('alone');
      final first = read.desk.calls.lastWhere((call) => (call['options'] as Map)['op'] == 'agree');
      await read.press('alone');
      await read.desk.call(SpecRepository.tool, first);
      expect([read.desk.kept, read.states], [isEmpty, ['intent']]);
      await read.press('alone');
      expect(read.desk.kept, {7: 'alone'});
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
      expect([phone.yeses, phone.told, phone.stands], [['agree alone'], ['agreed: alone, in mission-1'], null]);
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
      // Desktop says it with the Intent from now on.
      expect([phone.told, phone.stands, phone.standing(7).lapsed?.why, phone.states], [['needs them: marks'], null, 'marks', ['intent']]);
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

    testWidgets('can be taken back also when nobody had read it before', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _unread)])..busy = Completer());
      await phone.press('live');
      expect(phone.stands, 'waits here: live');
      await phone.press('live');
      phone.desk.busy!.complete();
      await phone.settle();
      phone.desk.reads(7);
      await phone.later();
      expect([phone.stands, phone.states, phone.desk.kept], [null, ['intent'], isEmpty]);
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

    testWidgets('that they took back somewhere else waits no longer, and there is nothing to tell', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      phone.desk.kept.clear();
      // It may be just going on.
      await phone.later();
      expect(phone.stands, 'waits in Desktop: live');
      await phone.later();
      phone.desk.reads(7);
      await phone.later();
      expect([phone.told, phone.stands, phone.yeses, phone.states], [isEmpty, null, ['agree live'], ['intent']]);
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

    testWidgets('is what a press takes, and not what came to the card since', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      phone.desk.record['outcome'] = 'Whoever booked a table can delete it.';
      await phone.hears();
      await phone.press('live');
      expect([phone.yeses, phone.told, phone.states], [isEmpty, ['needs them: it changed'], ['intent']]);
      phone.looks();
      await phone.press('live');
      expect([phone.told.last, phone.states], ['agreed: live, in mission-1', ['building']]);
    });

    testWidgets('is known when the app is opened again, until this phone forgets that computer', (tester) async {
      final reads = KeptReads();
      await _Phone.open(tester, IntentDesk([intentJson()]), reads: reads);
      final now = intentJson(over: {'outcome': 'Whoever booked a table can delete it.'}), again = await _Phone.open(tester, IntentDesk([now]), reads: reads);
      await again.press('live');
      expect([again.told, again.states], [['needs them: it changed'], ['intent']]);
      await reads.clear();
      final other = await _Phone.open(tester, IntentDesk([now]), reads: reads);
      await other.press('live');
      expect(other.told, ['agreed: live, in mission-1']);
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
      expect([phone.yeses, phone.stands, phone.desk.acts.last['seen']], [['agree live', 'undo', 'agree live'], 'waits in Desktop: live', phone.view!.version]);
      phone.desk.reads(7);
      await phone.later();
      expect([phone.told, phone.desk.record['openQuestions'][0]['answer']], [['agreed: live, in mission-1'], 'Everybody who was invited']);
    });

    testWidgets('and are writing over goes only once they have finished', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)])..kept[7] = 'alone'), written = Completer<IntentChange?>();
      final saved = phone.acts().write((onWriting) {
        onWriting(Writing.something);
        return written.future;
      }, (change) => change);
      await phone.settle();
      // What Desktop had would go on without it.
      expect([phone.desk.acts, phone.stands], [[{'op': 'undo', 'waiting': true}], 'waits here: alone']);
      phone.desk.reads(7);
      await phone.later();
      expect(phone.states, ['intent']);
      written.complete(const AddCriterion('The kitchen sees it.'));
      await saved;
      await phone.settle();
      expect([phone.told, phone.states, [for (final criterion in phone.desk.record['criteria']) criterion['text']]], [['agreed: alone, in mission-1'], ['building'], contains('The kitchen sees it.')]);
    });

    testWidgets('goes on as it was when they write nothing in the end', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)])), written = Completer<IntentChange?>();
      await phone.press('save');
      final saved = phone.acts().write((onWriting) {
        onWriting(Writing.something);
        return written.future;
      }, (change) => change);
      await phone.settle();
      expect(phone.desk.kept, isEmpty);
      written.complete();
      await saved;
      await phone.settle();
      expect([phone.stands, phone.desk.kept], ['waits in Desktop: save', {7: 'save'}]);
    });

    testWidgets('and says something else by now does not take what they wrote before it', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      phone.desk.record['outcome'] = 'Whoever booked can cancel until two hours before.';
      await phone.acts().change(const WriteField('outcome', 'Whoever booked a table can cancel it.'));
      final seen = phone.app.read(seenPartsProvider((pid: 'p1', id: 7))), outcome = (key: outcomePart, text: phone.record.outcome);
      expect([phone.record.outcome, freshOf(seen, outcome), beforeOf(seen, outcome)], ['Whoever booked a table can cancel it.', Fresh.changed, 'Whoever booked can cancel until two hours before.']);
      await phone.press('live');
      expect([phone.told, phone.yeses], [['needs them: it changed'], isEmpty]);
    });
  });

  group('a change of theirs that is not written', () {
    final notNow = IntentDesk.refusal('auto-checking');

    testWidgets('ends what they pressed counting on it, and their words stay', (tester) async {
      for (final fails in [(IntentDesk desk) => desk.answers['item'] = [notNow], (IntentDesk desk) => desk.offline = true]) {
        final phone = await _Phone.open(tester, IntentDesk([intentJson()])..busy = Completer()), asked = phone.record.openQuestions.single;
        fails(phone.desk);
        final change = phone.acts().change(SettleQuestion(0, asked, answer: 'Nobody is told'));
        await phone.press('live');
        phone.desk.busy!.complete();
        await change;
        await phone.settle();
        expect([phone.told, phone.stands, phone.states, phone.changing.changes], [['needs them: not written'], 'not written', ['intent'], isEmpty]);
        expect([for (final change in phone.unwritten) change.words], [(about: 'Who else is told?', text: 'Nobody is told')]);
        phone.desk.offline = false;
        await phone.later();
        expect([phone.states, phone.yeses], [['intent'], isEmpty]);
        await phone.acts().writeAgain(phone.unwritten.single);
        expect([phone.desk.record['openQuestions'][0]['answer'], phone.unwritten, phone.stands], ['Nobody is told', isEmpty, null]);
      }
    });

    testWidgets('ends it in Desktop too, as soon as that can be told', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: _reading)]));
      await phone.press('live');
      phone.desk.offline = true;
      await phone.acts().change(ChangeCriterion(phone.record.criteria.last, remove: true));
      expect([phone.told, phone.desk.kept], [['needs them: not written'], {7: 'live'}]);
      phone.desk.offline = false;
      await phone.later();
      expect([phone.desk.kept, phone.told, phone.stands], [isEmpty, hasLength(1), 'not written']);
    });

    testWidgets('of a step ends what they pressed on its plan', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(id: 4), intentJson(id: 5)], plan: [4, 5])..answers['item'] = [notNow]..busy = Completer());
      final change = phone.acts(5).change(ChangeCriterion(phone.standing(5).record.criteria.last, remove: true));
      await phone.press('alone');
      phone.desk.busy!.complete();
      await change;
      await phone.settle();
      expect([phone.told, phone.states, phone.yeses], [['needs them: not written'], ['intent', 'intent'], isEmpty]);
    });

    testWidgets('was written when only its answer did not arrive: it is not written twice, and what they pressed goes on', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..busy = Completer()..lost = 1);
      final change = phone.acts().change(const AddCriterion('The kitchen sees it.'));
      await phone.press('live');
      phone.desk.busy!.complete();
      expect((await change)!.ok, isTrue);
      await phone.settle();
      expect([phone.unwritten, phone.told, (phone.desk.record['criteria'] as List).where((c) => c['text'] == 'The kitchen sees it.')], [isEmpty, ['agreed: live, in mission-1'], hasLength(1)]);
    });

    testWidgets('was written, and that is only known when they try again: it is not written twice either', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..lost = 1);
      phone.desk.silent.add(7);
      await phone.acts().change(const AddCriterion('The kitchen sees it.'));
      expect(phone.unwritten, hasLength(1));
      phone.desk.silent.clear();
      expect((await phone.acts().writeAgain(phone.unwritten.single))!.ok, isTrue);
      expect([phone.unwritten, (phone.desk.record['criteria'] as List).where((c) => c['text'] == 'The kitchen sees it.')], [isEmpty, hasLength(1)]);
    });
  });

  testWidgets('what they wrote is there when the app opens again, whatever it was, until it is written', (tester) async {
    final reads = KeptReads(), desk = IntentDesk([intentJson()]);
    var phone = await _Phone.open(tester, desk, reads: reads);
    final record = phone.record, all = [
      const WriteField('outcome', 'A booking can be cancelled until two hours before.'),
      const WriteField('constraints', ['By email only', 'In both languages']),
      SettleQuestion(0, record.openQuestions.single, answer: 'Nobody is told'),
      TurnDecision(record.decisions.first, instead: 'It is moved to another day'),
      ChangeCriterion(record.criteria.first, text: 'Each one is cancelled on its own page.', shown: 'Open My bookings', judgement: true),
      const AddCriterion('The kitchen sees it.', judgement: true),
    ];
    desk.offline = true;
    for (final change in all) {
      await phone.acts().change(change);
    }
    desk.offline = false;
    phone = await _Phone.open(tester, desk, reads: reads);
    expect([for (final change in phone.unwritten) change.words], [for (final change in all) change.words]);
    for (final change in phone.unwritten) {
      await phone.acts().writeAgain(change);
    }
    expect([for (final change in all) change.isIn(phone.record)], everyElement(isTrue));
    phone = await _Phone.open(tester, desk, reads: reads);
    expect(phone.changing.written, isEmpty);
  });

  testWidgets('what they wrote and Desktop has is not given back to them once it says something else', (tester) async {
    final reads = KeptReads(), desk = IntentDesk([intentJson()])..busy = Completer();
    var phone = await _Phone.open(tester, desk, reads: reads);
    unawaited(phone.acts().change(const AddCriterion('The kitchen sees it.')));
    await phone.settle();
    // The app is closed before its answer comes.
    phone = await _Phone.open(tester, desk, reads: reads);
    expect(phone.unwritten, hasLength(1));
    desk.busy!.complete();
    await phone.settle();
    await phone.hears();
    (desk.record['criteria'] as List).last['text'] = 'The kitchen is told.';
    await phone.hears();
    expect([phone.record.activeCriteria.last.text, phone.unwritten], ['The kitchen is told.', isEmpty]);
  });

  group('while Desktop does not answer', () {
    testWidgets('a press waits, and can be taken back however long it takes', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      phone.desk.answers['state'] = [for (var i = 0; i < 2000; i++) IntentDesk.refusal('internal')];
      await phone.hears();
      await phone.press('live');
      for (var i = 0; i < 4; i++) {
        await phone.later();
      }
      expect(phone.stands, 'waits here: live');
      await phone.press('live');
      for (var i = 0; i < 400; i++) {
        await phone.later();
      }
      expect([phone.stands, phone.told, phone.states], [null, isEmpty, ['intent']]);
    });

    testWidgets('a press on a plan is not one to what is only remembered of a step', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(id: 4), intentJson(id: 5)], plan: [4, 5]));
      phone.desk..silent.add(5)..records[5]!['outcome'] = 'Whoever booked can delete everything about it.';
      await phone.hears();
      await phone.press('alone');
      await phone.later();
      expect([phone.stands, phone.states], ['waits here: alone', ['intent', 'intent']]);
      phone.desk.silent.clear();
      await phone.later();
      expect([phone.told, phone.states], [['needs them: it changed'], ['intent', 'intent']]);
    });
  });

  for (final isTaken in [false, true]) {
    testWidgets('what they pressed, wrote and had in front is of one computer: back in it is what they wrote, ${isTaken ? 'that was taken' : 'that was not taken'}', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..busy = Completer()), other = IntentDesk([intentJson(over: {'outcome': 'It is cancelled by phone.'})]);
      if (!isTaken) phone.desk.answers['item'] = [IntentDesk.refusal('invalid')];
      unawaited(phone.acts().change(const AddCriterion('The kitchen sees it.')));
      await phone.press('live');
      await phone.pairsWith(other);
      phone.desk.busy!.complete();
      await phone.later();
      expect([other.acts, phone.stands, phone.changing.busy, phone.unwritten], [isEmpty, null, false, isEmpty]);
      expect(phone.app.read(hadInFrontProvider(phone.to)), isNull);
      await phone.pairsWith(phone.desk);
      expect([[for (final change in phone.unwritten) change.words!.text], phone.yeses], [[if (!isTaken) 'The kitchen sees it.'], isEmpty]);
      expect([for (final criterion in phone.record.activeCriteria) if (criterion.text == 'The kitchen sees it.') criterion], hasLength(isTaken ? 1 : 0));
    });
  }

  group('what has to be decided before it starts', () {
    final noRail = IntentDesk.refusal('to-decide', {'needs': {'place': {'running': 1, 'most': 1}}});

    testWidgets('comes back to them, and goes on once they decide it', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..answers['agree'] = [noRail]);
      await phone.press('alone');
      expect([phone.told, phone.states], [['needs them: to decide, no rail is free'], ['intent']]);
      await phone.press('alone', decided: true);
      expect([phone.yeses, phone.told.last, phone.states], [['agree alone', 'agree alone decided'], 'agreed: alone, in mission-1', ['building']]);
    });

    testWidgets('is not a yes to what somebody else wrote meanwhile, and is one with what they did', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])..answers['agree'] = [noRail]);
      await phone.press('alone');
      phone.desk.record['title'] = 'Move a booking';
      await phone.press('alone', decided: true);
      expect([phone.told.last, phone.states], ['needs them: it changed', ['intent']]);
      phone.looks();
      final change = phone.acts().change(const WriteField('outcome', 'A booking can be moved.'));
      await phone.press('alone', decided: true);
      await change;
      await phone.settle();
      expect([phone.told.last, phone.desk.record['outcome']], ['agreed: alone, in mission-1', 'A booking can be moved.']);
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
      expect([phone.stands, phone.yeses], ['waits in Desktop: save', ['agree_chain save', 'undo_chain', 'agree_chain save']]);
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

    testWidgets('finds the option they pressed by what it says, and answers nothing when it has gone', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: {'openQuestions': [whoAnswers()]})]));
      final asked = phone.record.openQuestions.single;
      phone.desk.record['openQuestions'][0]['options'] = [{'text': 'The manager'}, {'text': 'The owner'}, {'text': 'The kitchen'}];
      expect((await phone.acts().change(SettleQuestion(0, asked, option: 0)))!.ok, isTrue);
      expect(phone.desk.record['openQuestions'][0]['answer'], 'The kitchen');
      expect([await phone.acts().change(SettleQuestion(0, phone.record.openQuestions.single)), phone.desk.record['openQuestions'][0]['answer']], [isNotNull, null]);
      phone.desk.record['openQuestions'][0]['options'] = [{'text': 'The owner'}, {'text': 'Nobody'}];
      expect([await phone.acts().change(SettleQuestion(0, asked, option: 1)), phone.desk.record['openQuestions'][0]['answer'], phone.changing.stale], [null, null, true]);
    });

    testWidgets('keeps their words when what they were about has gone', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      final gone = phone.record.criteria.first;
      phone.desk.record['criteria'][0]['retiredBy'] = 'agent';
      expect(await phone.acts().change(ChangeCriterion(gone, text: 'A button in each one.')), isNull);
      final left = phone.unwritten.single;
      expect([phone.changing.stale, left.words, left.hasPlaceIn(phone.record)], [true, (about: 'My bookings has a button to cancel each one.', text: 'A button in each one.'), false]);
      await phone.acts().askAgent(unwritten: left);
      expect(phone.desk.acts.last, {'op': 'ask_agent', 'text': 'My bookings has a button to cancel each one.\nA button in each one.'});
      expect(phone.unwritten, isEmpty);
    });

    testWidgets('that Desktop refuses for another reason comes back to whoever did it, with what they wrote', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()])), criterion = phone.record.criteria.first;
      for (final (change, words) in [
        (const AddCriterion('The kitchen sees it.'), 'The kitchen sees it.'),
        (const WriteField('constraints', ['No new dependency.', 'Nothing by phone.']), 'No new dependency.\nNothing by phone.'),
        (ChangeCriterion(criterion, shown: 'The table is green.'), 'The table is green.'),
        (TurnDecision(phone.record.decisions.single, instead: 'In the time of Madrid.'), 'In the time of Madrid.'),
        (ChangeCriterion(criterion, remove: true), null),
      ]) {
        phone.desk.answers[change is WriteField ? 'edit' : 'item'] = [IntentDesk.refusal('auto-checking')];
        final answer = await phone.acts().change(change);
        expect([refusalOf(answer!), phone.changing.changes, phone.unwritten.lastOrNull?.words?.text], ['auto-checking', isEmpty, words]);
        phone.unwritten.forEach(phone.acts().drop);
      }
    });

    testWidgets('does not wait while it is read again', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson(over: {'reading': {'state': 'failed', 'round': 1}})]));
      final read = phone.acts().check();
      await tester.pump(const Duration(seconds: 1));
      await phone.settle();
      expect([phone.view!.stage, phone.changing.busy], ['checking', false]);
      await phone.acts().change(SettleQuestion(0, phone.record.openQuestions.single, option: 1));
      expect(phone.desk.record['openQuestions'][0]['answer'], 'Nobody');
      phone.desk.reads(7);
      expect((await read).ok, isTrue);
      expect(phone.view!.stage, 'ready');
    });

    testWidgets('is no news to them, and what came with it is', (tester) async {
      final phone = await _Phone.open(tester, IntentDesk([intentJson()]));
      final seen = phone.app.read(seenPartsProvider((pid: 'p1', id: 7)).notifier);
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
