import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/intent_card.dart';
import 'package:specrails_companion/data/intent_change.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'intent_test_support.dart';
import 'spec_test_support.dart';

SpecRecord _intent([Json over = const {}]) => SpecRecord.fromJson(intentJson(over: over));
SpecRecord _asking(Json question) => _intent({'openQuestions': [question]});
List<String> _criteria(SpecRecord record) => [for (final c in asAgreed(record).criteria) c.criterion.text];

void main() {
  group('what Desktop says of an Intent', () {
    test('is read whole', () {
      final standing = SpecStanding.fromJson(standingJson(intentJson(over: {
        'seeing': 'A button in My bookings.',
        'completes': 'The kitchen screen is done.',
        'careful': ['It writes to people who have not booked.'],
        'sketch': {'hash': 'ab12', 'note': 'The question before cancelling.'},
        'small': {'on': true, 'by': 'agent'},
        'autoCheck': {'state': 'running', 'pass': 2, 'maxPasses': 3},
        'found': {'places': [{'path': 'web/bookings.tsx', 'symbol': 'Bookings', 'why': 'The list'}], 'today': 'It can only be read.', 'reuse': ['ConfirmDialog'], 'commands': ['npm test'], 'discarded': ['Two hours for everybody.']},
        'marks': [{...markJson('M1'), 'state': 'resolved', 'settled': {'text': 'Yes, it says so.', 'where': 'web/bookings.tsx', 'by': 'agent'}}],
      }), over: {
        'summary': {...summaryJson(intentJson()), 'intent': {'stage': 'ready', 'asks': 1, 'small': true, 'looked': false, 'version': 'v1', 'words': 'w1'}},
        'undoable': true,
        'kept': {'then': 'alone'},
      }));
      final view = standing.summary.intent!, record = standing.record, question = record.openQuestions.single, decision = record.decisions.single;
      expect((view.stage, view.asks, view.small, view.looked, view.version, view.words), ('ready', 1, true, false, 'v1', 'w1'));
      expect((standing.undoable, standing.kept?.then), (true, 'alone'));
      expect((question.changes, question.options.length, question.options.first.recommended, question.options.first.criteria.single.text), ('With a table of eight, the kitchen may have bought for it.', 3, true, 'The restaurant gets an email.'));
      expect((decision.defining, decision.otherwise!.text, decision.turned), (true, 'In the time of whoever booked', null));
      expect([record.criteria.first.shown, record.seeing, record.completes, ...record.careful], ['npm test -- bookings', 'A button in My bookings.', 'The kitchen screen is done.', 'It writes to people who have not booked.']);
      expect((record.sketch!.hash, record.sketch!.note, record.small, record.reading!.state), ('ab12', 'The question before cancelling.', (on: true, byPerson: false), 'done'));
      expect((record.autoCheck!.running, record.autoCheck!.pass, record.autoCheck!.maxPasses), (true, 2, 3));
      final found = record.found!;
      expect([found.places.single, found.today, found.reuse, found.commands, found.discarded], [(path: 'web/bookings.tsx', symbol: 'Bookings', why: 'The list'), 'It can only be read.', ['ConfirmDialog'], ['npm test'], ['Two hours for everybody.']]);
      expect((record.marks.single.open, record.marks.single.settled, record.marks.single.where, record.marks.single.settledBy), (false, 'Yes, it says so.', 'web/bookings.tsx', 'agent'));
    });

    test('and one from a Desktop that does not know of the card says nothing of it', () {
      final standing = SpecStanding.fromJson(standingJson(recordJson(state: 'intent', over: {'openQuestions': [{'question': 'Comma or semicolon?'}]}))), record = standing.record;
      expect((standing.summary.intent, standing.kept, standing.undoable), (null, null, false));
      expect((record.found, record.sketch, record.reading, record.autoCheck, record.agreed, record.small), (null, null, null, null, null, null));
      expect(record.openQuestions.single.options, isEmpty);
      expect(saysMoreThanBefore(record), isFalse);
      expect(saysMoreThanBefore(_intent()), isTrue);
    });

    test('a yes that Desktop holds, one that does not wait and a Desktop that does not hold them are three things', () {
      HeldYes? kept(Json over) => SpecStanding.fromJson(standingJson(intentJson(), over: over)).kept;
      expect(kept({'kept': {'then': 'live'}}), (then: 'live', asks: false, why: null, again: null));
      expect(kept({'kept': {'then': 'live', 'asks': true, 'why': 'quota', 'again': '2030-01-01T10:05:00Z'}}), (then: 'live', asks: true, why: 'quota', again: DateTime.utc(2030, 1, 1, 10, 5).toLocal()));
      expect(kept({'kept': null}), (then: null, asks: false, why: null, again: null));
      expect(kept({}), isNull);
    });

    test('of a finished one, when it was agreed to, what came of it and the words it was said with', () {
      final record = SpecRecord.fromJson(intentJson(over: {
        'state': 'saved',
        'agreed': {'at': '2030-01-01T10:00:00Z', 'then': 'live', 'said': {'text': 'Go ahead.'}},
        'notStarted': {'reason': 'The rail is busy.'},
      }));
      expect((record.agreed!.at, record.agreed!.then, record.agreed!.said, record.notStarted?.reason), ('2030-01-01T10:00:00Z', 'live', 'Go ahead.', 'The rail is busy.'));
    });
  });

  group('a question', () {
    test('goes with its recommended answer until they touch it', () {
      final question = _intent().openQuestions.single;
      expect((chosenOption(question), standingAnswer(question), isSettledByThem(question)), (0, 'The restaurant, by email', false));
      expect(unansweredQuestions(_intent()), isEmpty);
    });

    test('holds everything back when nobody recommends an answer, until there is one', () {
      expect(unansweredQuestions(_asking(whoAnswers())).single.position, 0);
      expect(unansweredQuestions(_asking({...whoAnswers(), 'answer': 'The kitchen', 'settledBy': 'person'})), isEmpty);
      expect(unansweredQuestions(_asking({...whoAnswers(), 'delegated': true, 'settledBy': 'person'})), isEmpty);
    });

    test('says who settled it: they did, the recommendation did, or it was left to whoever builds it', () {
      SpecQuestion settled(Json with_) => _asking({...whoIsTold(), ...with_}).openQuestions.single;
      final answered = settled({'answer': 'Nobody', 'settledBy': 'person'}), left = settled({'delegated': true, 'settledBy': 'person'});
      final taken = settled({'answer': 'The restaurant, by email', 'settledBy': 'recommended'}), builder = settled({'delegated': true});
      expect([for (final q in [answered, left, taken, builder]) (isSettledByThem(q), isLeftToBuilder(q))], [(true, false), (true, false), (false, false), (false, true)]);
      expect([for (final q in [answered, left, taken, builder]) (chosenOption(q), standingAnswer(q))], [(1, 'Nobody'), (-1, null), (0, 'The restaurant, by email'), (-1, null)]);
    });

    test('stays where the card first showed it, whatever is answered meanwhile', () {
      final places = QuestionPlaces();
      final leftToBuilder = {...whoAnswers(), 'delegated': true};
      List<List<int>> of(List<Json> questions) {
        final (:theirs, :aside) = places.of(_intent({'openQuestions': questions}));
        return [[for (final p in theirs) p.position], [for (final p in aside) p.position]];
      }

      expect(of([whoIsTold(), leftToBuilder]), [[0], [1]]);
      expect(of([{...whoIsTold(), 'answer': 'The restaurant, by email', 'settledBy': 'recommended'}, {...whoAnswers(), 'answer': 'The kitchen', 'settledBy': 'person'}]), [[0], [1]]);
      // One that everything waits for by now is theirs, wherever it was.
      expect(of([whoIsTold(), whoAnswers()]), [[0, 1], []]);
    });
  });

  group('the criteria as agreeing leaves them', () {
    test('count in what the recommended answer writes, and say which question it is from', () {
      final last = asAgreed(_intent()).criteria.last;
      expect((last.criterion.text, last.recommended), ('The restaurant gets an email.', 'Who else is told?'));
      expect(_criteria(_asking({...whoIsTold(), 'answer': 'Nobody', 'settledBy': 'person'})), ['My bookings has a button to cancel each one.', 'A cancelled table can be booked again.']);
    });

    test('reword the one it is about, in its place', () {
      final record = _asking({
        'question': 'How soon?',
        'options': [{'text': 'At once', 'recommended': true, 'criteria': [{'id': 'C1', 'text': 'It is free at once.', 'shown': 'npm test -- free'}]}],
      }), first = asAgreed(record).criteria.first;
      expect(_criteria(record), ['It is free at once.', 'A cancelled table can be booked again.']);
      expect((first.criterion.id, first.criterion.before, first.criterion.shown, first.recommended), ('C1', 'My bookings has a button to cancel each one.', 'npm test -- free', 'How soon?'));
    });

    test('never twice the same, nor about one that was taken out', () {
      final question = {
        'question': 'How soon?',
        'options': [{'text': 'At once', 'recommended': true, 'criteria': [{'text': 'A cancelled table can be booked again.'}, {'id': 'C9', 'text': 'Of one that is gone.'}]}],
      };
      expect(_criteria(_asking(question)), hasLength(2));
    });
  });

  test('to be careful with: what Desktop says of the whole, and of what stands chosen', () {
    expect(carefulOf(_intent()), isEmpty);
    expect(carefulOf(_intent({'careful': ['The law says ten days.'], 'openQuestions': [{...whoIsTold(), 'answer': 'Everybody who was invited', 'settledBy': 'person'}]})), ['The law says ten days.', 'They never gave their address to the restaurant.']);
    final turned = {...intentJson()['decisions'][0] as Json, 'text': 'In the time of whoever booked', 'turned': {'text': 'The two hours count in the time of the restaurant.'}};
    expect(carefulOf(_intent({'decisions': [turned]})), ['Somebody travelling could cancel too late.']);
    expect(carefulOf(_intent({'decisions': [{...turned, 'text': 'In the time of Madrid'}]})), isEmpty);
  });

  test('what its agent did alone after they agreed is told from what they said yes to', () {
    Json change(String id, String kind, {String by = 'agent', String? decided}) => {'id': id, 'change': kind, 'criterionId': 'C1', 'state': 'applied', 'by': by, 'at': '2030-01-01T10:00:00Z', 'decidedAt': decided ?? '2030-01-01T10:00:00Z'};
    String? since(List<Json> changes) => sinceAgreed(_intent({'state': 'building', 'amendments': changes}), 'C1');
    expect(since([change('A1', 'added')]), 'added');
    expect(since([change('A1', 'added'), change('A2', 'changed')]), 'added');
    expect(since([change('A1', 'changed')]), 'changed');
    expect(since([change('A1', 'changed', decided: '2030-01-01T10:09:00Z')]), isNull, reason: 'they said yes to it');
    expect(since([change('A1', 'changed', by: 'person')]), isNull);
    expect(since([]), isNull);
  });

  Map<String, SeenPart> read(SpecRecord record) => {for (final part in cardParts(record)) part.key: (text: part.text, before: null)};
  List<(String, Fresh)> news(SpecRecord before, SpecRecord after) => [
    for (final part in cardParts(after))
      if (freshOf(read(before), part) case final fresh when fresh != Fresh.no) (part.text, fresh),
  ];

  group('what is new on the card', () {
    test('is what was added or reworded since they read it, with what it said', () {
      final after = _intent({'outcome': 'Whoever booked can cancel it up to two hours before.', 'criteria': [...intentJson()['criteria'] as List, criterionJson('C3', 'The kitchen sees it at once.', accepted: false, by: 'agent')]});
      expect(news(_intent(), after), [('Whoever booked can cancel it up to two hours before.', Fresh.changed), ('The kitchen sees it at once.', Fresh.added)]);
      expect(beforeOf(read(_intent()), (key: outcomePart, text: after.outcome)), 'Whoever booked a table can cancel it themselves.');
    });

    test('is nothing the first time, nor when a recommended answer they had read is chosen', () {
      expect(freshOf(const {}, cardParts(_intent()).first), Fresh.no);
      final chosen = _intent({
        'openQuestions': [{...whoIsTold(), 'answer': 'The restaurant, by email', 'settledBy': 'person', 'wrote': [{'id': 'C3', 'text': 'The restaurant gets an email.'}]}],
        'criteria': [...intentJson()['criteria'] as List, criterionJson('C3', 'The restaurant gets an email.', accepted: false, by: 'agent')],
      });
      expect(news(_intent(), chosen), isEmpty);
    });

    test('is said where it is read: an answer with its question, and how a criterion is shown with its words', () {
      final before = _intent({'openQuestions': [whoIsTold(), whoAnswers()]});
      final after = _intent({
        'openQuestions': [whoIsTold(), {...whoAnswers(), 'answer': 'The manager', 'settledBy': 'person'}],
        'criteria': [{...criterionJson('C1', 'My bookings has a button to cancel each one.', accepted: false, by: 'agent'), 'shown': 'npm run e2e'}, criterionJson('C2', 'A cancelled table can be booked again.', accepted: false, by: 'agent')],
      });
      final seen = read(before), answered = questionParts(after.openQuestions.last), first = criterionParts(asAgreed(after).criteria.first);
      expect([freshTogether(seen, answered), freshTogether(seen, first)], [Fresh.changed, Fresh.changed]);
      expect({for (final part in cardParts(after)) if (freshOf(seen, part) != Fresh.no) saidAt(part.key)}, {answered.first.key, first.first.key});
    });
  });

  group('an answer that changes more than its criteria', () {
    // It is also seen on the cards of the kitchen: the button of C1 is not needed, and the outcome says so.
    Json howSeen({Json over = const {}}) => {
      'question': 'Where is it cancelled?',
      'options': [
        {'text': 'In the email', 'recommended': true, 'drop': ['C1', 'D1', 'D2'], 'outcome': 'Whoever booked a table cancels it from the email.', 'seeing': 'A link in the email.', 'criteria': [{'text': 'The email has a link to cancel.'}]},
        {'text': 'In My bookings'},
      ],
      ...over,
    };
    const asked = {'id': 'D2', 'text': 'It is said in two languages.', 'reason': '', 'by': 'person', 'defining': true};
    Json card({Json over = const {}}) => {'seeing': 'A button in My bookings.', 'openQuestions': [howSeen(over: over)], 'decisions': [...intentJson()['decisions'] as List, asked]};

    test('takes out what is not needed with it, and says otherwise what it comes to and how it will be seen', () {
      final record = _intent(card()), agreed = asAgreed(record);
      expect(_criteria(record), ['A cancelled table can be booked again.', 'The email has a link to cancel.']);
      expect((agreed.outcome, agreed.seeing), ('Whoever booked a table cancels it from the email.', 'A link in the email.'));
      // What they asked for themselves stays.
      expect([for (final d in agreed.decisions) d.id], ['D2']);
      expect(takenOut(record, record.openQuestions.single), ['My bookings has a button to cancel each one.', 'The two hours count in the time of the restaurant.']);
      expect(cardSays(record)[outcomePart], 'Whoever booked a table cancels it from the email.');
      final other = _intent(card(over: {'answer': 'In My bookings', 'settledBy': 'person'}));
      expect([_criteria(other).length, asAgreed(other).outcome, takenOut(other, other.openQuestions.single)], [2, 'Whoever booked a table can cancel it themselves.', isEmpty]);
    });

    test('is read once it is written: the same words, and what went with it', () {
      final before = _intent(card()), desk = IntentDesk([intentJson(over: card())]);
      desk.settle(0, option: 0);
      final after = SpecRecord.fromJson(desk.record), took = after.openQuestions.single.took;
      expect([after.outcome, after.seeing, takenOut(after, after.openQuestions.single)], [asAgreed(before).outcome, asAgreed(before).seeing, takenOut(before, before.openQuestions.single)]);
      expect([took.outcome, [for (final c in took.criteria) c.id], [for (final d in took.decisions) d.id]], [(was: 'Whoever booked a table can cancel it themselves.', now: 'Whoever booked a table cancels it from the email.'), ['C1'], ['D1']]);
      final seen = cardSays(before), change = SettleQuestion(0, before.openQuestions.single, option: 0);
      expect(news(before, after), isEmpty, reason: 'they had read all of it');
      expect(saysTheSame(withTheirs(seen, change, before, after), cardSays(after)), isTrue);
    });

    test('is theirs with all that it changes, and with nothing that somebody else wrote meanwhile', () {
      final before = _intent(card()), change = SettleQuestion(0, before.openQuestions.single, option: 1), desk = IntentDesk([intentJson(over: card())])..settle(0, option: 1);
      bool stands(Json now) => saysTheSame(withTheirs(cardSays(before), change, before, SpecRecord.fromJson(now)), cardSays(SpecRecord.fromJson(now)));
      expect(stands(desk.record), isTrue);
      expect(stands({...desk.record, 'outcome': 'Nobody cancels anything.'}), isFalse);
      expect(stands({...desk.record, 'seeing': 'A page of its own.'}), isFalse);
    });
  });

  group('what they had in front', () {
    bool same(SpecRecord one, SpecRecord other) => saysTheSame(cardSays(one), cardSays(other));

    test('is every word and every choice of the card, and nothing that comes and goes while it is read', () {
      expect(same(_intent(), _intent({'marks': [markJson('M1')], 'reading': {'state': 'reading'}})), isTrue);
      expect(same(_intent(), _intent({'openQuestions': [whoIsTold(), {...whoAnswers(), 'delegated': true}]})), isTrue, reason: 'left to whoever builds it');
      for (final (what, over) in [
        ('its title', {'title': 'Cancel'}),
        ('why', {'problem': 'Nobody picks up the phone at night.'}),
        ('what it leaves out', {'outOfScope': ['Refunds.']}),
        ('what has to be respected', {'constraints': ['The emails stay as they are.']}),
        ('how it will be seen', {'seeing': 'A button in My bookings.'}),
        ('what it completes', {'completes': 'The kitchen screen is done.'}),
        ('where it is built', {'repositoryIds': ['web']}),
        ('its drawing', {'sketch': {'hash': 'other'}}),
        ('what to be careful with', {'careful': ['The law says ten days.']}),
        ('an answer', {'openQuestions': [{...whoIsTold(), 'answer': 'Nobody', 'settledBy': 'person'}]}),
        ('which answer is recommended', {'openQuestions': [{...whoIsTold(), 'options': [{'text': 'The restaurant, by email'}, {'text': 'Nobody', 'recommended': true}, whoIsTold()['options'][2]]}]}),
        ('what was decided', {'decisions': [{'id': 'D1', 'text': 'The two hours count in UTC.', 'reason': '', 'by': 'agent', 'defining': true}]}),
        ('how a criterion is shown', {'criteria': [{...criterionJson('C1', 'My bookings has a button to cancel each one.'), 'shown': 'npm run e2e'}, criterionJson('C2', 'A cancelled table can be booked again.')]}),
      ]) {
        expect(same(_intent(), _intent(over)), isFalse, reason: what);
        expect(news(_intent(), _intent(over)), isNotEmpty, reason: 'what stops their yes is marked: $what');
      }
    });

    test('is not what comes after it: a yes takes none of those lines, and one that is a step of a plan by now is no news', () {
      final had = _intent({'later': ['Refunds, once there are payments.', 'A waiting list.']});
      for (final (later, isNews) in [(['A waiting list.'], false), (<String>[], false), (['A waiting list.', 'A report for the manager.'], true)]) {
        final now = _intent({'later': later});
        expect([same(had, now), news(had, now).isNotEmpty], [true, isNews], reason: '$later');
      }
      expect(saysTheSame(planSays([had]), planSays([_intent()])), isTrue);
    });

    test('of a plan, its order and that of each of its steps', () {
      final one = SpecRecord.fromJson(intentJson(id: 4)), two = SpecRecord.fromJson(intentJson(id: 5));
      expect(saysTheSame(planSays([one, two]), planSays([two, one])), isFalse);
      expect(saysTheSame(planSays([one, two]), planSays([one, SpecRecord.fromJson(intentJson(id: 5, over: {'title': 'Another'}))])), isFalse);
      expect(saysTheSame(planSays([one, two]), planSays([one])), isFalse);
      expect(inFrontOf([one, SpecRecord.fromJson(intentJson(id: 5, over: {'marks': [markJson('M1')]}))], plan: true, read: true).marks, {'5:M1'});
      expect(inFrontOf([SpecRecord.fromJson(intentJson(over: {'marks': [markJson('M1')]}))], plan: false, read: false).marks, isEmpty, reason: 'marks are not shown while it is read');
    });

    test('goes with what they answer and the criteria that writes, not with what somebody else wrote meanwhile', () {
      final before = _intent();
      Json answered(List<Json> criteria) => intentJson(over: {
        'openQuestions': [{...whoIsTold(), 'answer': 'Everybody who was invited', 'settledBy': 'person', 'wrote': [{'id': 'C3', 'text': 'Everybody who was invited gets an email.'}]}],
        'criteria': criteria,
      });
      final own = criterionJson('C3', 'Everybody who was invited gets an email.', accepted: false, by: 'agent'), rest = [for (final c in intentJson()['criteria'] as List) c as Json];
      final change = SettleQuestion(0, before.openQuestions.single, option: 2);
      bool stands(List<Json> criteria) {
        final after = SpecRecord.fromJson(answered(criteria));
        return saysTheSame(withTheirs(cardSays(before), change, before, after), cardSays(after));
      }

      expect(stands([...rest, own]), isTrue);
      expect(stands([...rest, {...own, 'text': 'Whoever was invited hears of it.'}]), isFalse, reason: 'the one it wrote says something else by now');
      expect(stands([{...rest.first, 'text': 'Reworded by the agent.'}, rest.last, own]), isFalse, reason: 'another one was reworded meanwhile');
    });
  });

  test('an answer finds its question again where it moved to, and nothing that is gone', () {
    final question = _asking(whoAnswers()).openQuestions.single, change = SettleQuestion(0, question, answer: 'Both of them');
    final moved = change.movedTo(_intent({'openQuestions': [whoIsTold(), whoAnswers()]})) as SettleQuestion?;
    expect((moved!.position, moved.answer), (1, 'Both of them'));
    expect(change.movedTo(_intent()), isNull);
    expect(change.movedTo(_asking(whoAnswers())), isNull, reason: 'it is where it was: asking again would be refused again');
    expect(change.words, (about: 'Who answers for a table of eight?', text: 'Both of them'));
  });

  group('a refusal', () {
    McpEnvelope refused(Json error) => McpEnvelope.fromJson({'v': 2, 'ok': false, 'error': error});

    test('keeps the name Desktop gives it, also when it only comes in the message', () {
      expect(refusalOf(refused({'code': 'conflict', 'backendCode': 'changed-since'})), 'changed-since');
      expect(refusalOf(refused({'code': 'conflict', 'message': 'specrails_specs(record): to-decide: No rail is free.'})), 'to-decide');
      expect(refusalOf(refused({'code': 'conflict', 'message': 'not-sufficient: Something is left.'})), 'not-sufficient');
      expect(refusalOf(refused({'code': 'conflict', 'message': 'It could not be done: try again.'})), 'conflict');
      expect(refusalOf(McpEnvelope.failure('offline', '')), 'offline');
    });

    test('says what has to be decided before it starts', () {
      final needs = AgreeNeeds.of(refused({'code': 'conflict', 'needs': {'commands': ['npm test'], 'limit': {'usd': 20}, 'repositories': [], 'place': {'running': 2, 'most': 2}}}));
      expect((needs.commands, needs.limit, needs.repositories, needs.place), (true, true, false, (running: 2, most: 2)));
      final named = AgreeNeeds.of(refused({'code': 'conflict', 'needs': ['repositories']}));
      expect((named.commands, named.repositories, named.place), (false, true, null));
      final unknown = AgreeNeeds.of(refused({'code': 'conflict'}));
      expect((unknown.commands, unknown.limit, unknown.repositories, unknown.place), (false, false, false, null));
    });
  });
}
