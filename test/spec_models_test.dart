import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'spec_test_support.dart';

void main() {
  test('C5 only Desktop can flag new work and a delivery opens another review check', () {
    List<String> tasks({bool? changed = true, String? gap, String mode = 'live', int sent = 2}) {
      final record = recordJson(state: 'delivered', over: {
        'mode': mode,
        'delivery': {'deliveredAt': '2026-12-20T12:00:0${sent}Z'},
        'reviews': [
          {'kind': 'full'},
          {'kind': 'check'},
          {'kind': 'check', 'at': '2026-12-20T12:00:02Z'},
        ],
      });
      return SpecStanding.fromJson(standingJson(record, over: {
        'undelivered': ?changed,
        'gaps': [if (gap != null) {'kind': gap}],
      })).personTasks.map((task) => task.kind).toList();
    }

    expect(tasks(changed: null), isEmpty);
    expect(tasks(changed: false), isEmpty);
    expect(tasks(mode: 'alone'), isEmpty);
    expect(tasks(gap: 'proof'), isEmpty);
    expect(tasks(gap: 'amendment'), isEmpty);
    expect(tasks(), ['redeliver']);
    expect(tasks(gap: 'verification'), ['redeliver']);
    expect(tasks(gap: 'findings'), ['redeliver']);
    expect(tasks(gap: 'findings', sent: 1), ['findings']);
  });

  test('reads a Spec as Desktop holds it, with what it needs of each part', () {
    final record = SpecRecord.fromJson(recordJson(state: 'building', over: {
      'mode': 'alone',
      'conversationId': 'conv-1',
      'criteria': [criterionJson('C1', 'A button.'), criterionJson('C2', 'It looks tidy.', kind: 'judgement', accepted: false, by: 'agent'), criterionJson('C3', 'Old.', retiredBy: 'A1')],
      'openQuestions': [{'question': 'Comma?'}, {'question': 'Encoding?', 'delegated': true}, {'question': 'Columns?', 'answer': 'The visible ones.'}],
      'marks': [{'id': 'M1', 'about': 'criterion', 'criterionId': 'C2', 'text': 'Cannot be observed.', 'suggestion': 'Columns align.', 'state': 'open'}, {'id': 'M2', 'about': 'coverage', 'text': 'Empty list?', 'state': 'dismissed'}],
      'decisions': [{'id': 'D1', 'text': 'Semicolon.', 'reason': 'Excel.', 'by': 'agent', 'outsideSpec': true}],
      'amendments': [{'id': 'A1', 'change': 'retired', 'criterionId': 'C3', 'before': 'Old.', 'reason': 'Gone.', 'by': 'person', 'state': 'applied'}, {'id': 'A2', 'change': 'changed', 'criterionId': 'C1', 'before': 'A button.', 'after': 'A button in the toolbar.', 'reason': 'Clearer.', 'by': 'agent', 'state': 'pending'}],
      'proofs': [{'criterionId': 'C1', 'kind': 'test', 'command': {'command': 'npm', 'args': ['test', '--', 'export']}, 'passedOn': 'h1'}],
      'findings': [{'id': 'R1', 'blocking': true, 'about': 'criterion', 'text': 'Misses the header.', 'file': 'src/export.ts', 'line': 12, 'state': 'open'}],
      'reviews': [{'round': 1, 'kind': 'full', 'approved': false, 'summary': 'One thing.'}],
      'stop': {'rule': 'budget', 'reason': 'Out of time.', 'at': ''},
      'delivery': {'prUrl': 'https://example.test/pr/1', 'pullRequests': [{'repositoryId': 'a', 'branch': 'feat/a', 'prUrl': 'https://example.test/pr/1'}, {'repositoryId': 'b', 'branch': 'feat/b', 'local': true}], 'withOpenFindings': true},
      'readerSeen': {'body': 'x'},
    }));
    expect((record.id, record.state, record.alone, record.conversationId, record.read), (7, 'building', true, 'conv-1', true));
    expect(record.activeCriteria.map((c) => (c.id, c.judgement, c.accepted, c.byAgent)), [('C1', false, true, false), ('C2', true, false, true)]);
    expect(record.criteria.last.retired, isTrue);
    expect(record.openQuestions.map((q) => q.settled), [false, true, true]);
    expect(record.openMarks.single.suggestion, 'Columns align.');
    expect((record.decisions.single.byAgent, record.decisions.single.outsideSpec), (true, true));
    expect(record.pendingAmendments.single.id, 'A2');
    expect(record.proofOf('C1')!.command, 'npm test -- export');
    expect((record.findings.single.blocking, record.findings.single.file, record.findings.single.line), (true, 'src/export.ts', 12));
    expect((record.stop!.rule, record.stop!.code), ('budget', null));
    expect(record.delivery!.pullRequests, ['https://example.test/pr/1']);
    expect([for (final stayed in record.delivery!.localBranches) stayed.branch], ['feat/b']);
    expect(record.delivery!.withOpenFindings, isTrue);
    // A text Desktop sent with a path of the computer taken out is not the whole text.
    expect(holdsRedaction('It writes [path] and nothing else.'), isTrue);
    expect(holdsRedaction(record.activeCriteria.first.text), isFalse);
  });

  test('says what an Intent lacks before it can be saved', () {
    expect(intentGaps(const SpecRecord(id: 1)).map((g) => g.kind), ['title', 'problem', 'outcome', 'criteria']);
    final record = SpecRecord.fromJson(recordJson(state: 'intent', over: {
      'criteria': [criterionJson('C1', 'A.', accepted: false, by: 'agent'), criterionJson('C2', 'B.')],
      'openQuestions': [{'question': 'Q?'}],
      'marks': [{'id': 'M1', 'about': 'coverage', 'text': 'x', 'state': 'open'}],
    }));
    final gaps = intentGaps(record);
    expect(gaps.map((g) => (g.kind, g.count)), [('acceptance', 1), ('questions', 1), ('marks', 1)]);
    expect(gaps.first.ids, ['C1']);
  });

  test('a summary says at a glance where a Spec stands and whether it waits for the person', () {
    final summary = SpecSummary.fromJson({...summaryJson(recordJson(state: 'stopped', over: {'mode': 'alone', 'stop': {'rule': 'noProgress', 'reason': 'r', 'at': ''}})), 'ref': 'spec:proj/7', 'delivery': {'prUrl': 'https://example.test/pr/2'}, 'missing': ['It has no title.']});
    expect((summary.id, summary.ref, summary.state, summary.alone, summary.criteria, summary.needsPerson, summary.over), (7, 'spec:proj/7', 'stopped', true, 2, true, false));
    expect((summary.stop!.rule, summary.prUrl), ('noProgress', 'https://example.test/pr/2'));
    expect(summary.missing, ['It has no title.']);
    expect(SpecSummary.fromJson({'id': 1, 'state': 'building', 'amendments': {'pending': 1}}).needsPerson, isTrue);
    expect(SpecSummary.fromJson({'id': 1, 'state': 'closed'}).over, isTrue);
    // A card from before Specs had criteria reads as an Intent, unless it is already done or cancelled.
    expect([cardSpecState('todo', null), cardSpecState('in_progress', null), cardSpecState('done', null), cardSpecState('cancelled', null), cardSpecState('todo', summary)], ['intent', 'intent', 'closed', 'discarded', 'stopped']);
    expect(['stopped', 'building', 'delivered', 'saved', 'intent', 'closed'].map(specStateRank), [0, 0, 1, 2, 3, 4]);
  });

  test('a yes that Desktop holds, one that it let go of and what it is starting are read, of a Spec and of a plan', () {
    const kept = {'then': 'alone', 'why': 'quota', 'again': '2030-01-01T10:05:00Z'}, lapsed = {'then': 'live', 'at': '2030-01-01T10:00:00Z', 'why': 'refused', 'code': 'to-decide', 'reason': 'As the agent is told.'};
    final record = recordJson(state: 'intent');
    SpecSummary summary(Map<String, dynamic> over) => SpecSummary.fromJson({...summaryJson(record), ...over});
    SpecChain chain(Map<String, dynamic> over) => SpecChain.fromJson({'id': 'K1', 'name': 'Reports', 'state': 'draft', 'members': [], ...over});
    for (final (held, let, starts) in [
      (summary({'kept': kept}).kept, summary({'lapsed': lapsed}).lapsed, summary({'starting': 'alone'}).starting),
      (chain({'kept': kept}).kept, chain({'lapsed': lapsed}).lapsed, chain({'starting': 'alone'}).starting),
    ]) {
      expect((held?.then, held?.why, held?.again?.toUtc(), held?.asks), ('alone', 'quota', DateTime.utc(2030, 1, 1, 10, 5), false));
      expect((let?.then, let?.why, let?.refusal.code, starts), ('live', 'refused', 'to-decide', 'alone'));
    }
    expect([summary({}).kept, summary({}).lapsed, summary({}).starting, chain({}).kept, chain({}).lapsed, chain({}).starting], everyElement(isNull));
  });

  test('what comes after an Intent, a plan that another mission took up and a chain that could not start are read when Desktop says them whole', () {
    SpecSummary summary(Map<String, dynamic> over) => SpecSummary.fromJson({'id': 7, 'state': 'intent', ...over});
    expect(summary({'rest': {'state': 'failed', 'why': 'quota'}}).rest, (state: 'failed', why: 'quota'));
    expect(summary({'rest': {'state': 'writing'}}).rest, (state: 'writing', why: null));
    // One that this app does not know offers nothing.
    expect([summary({'rest': {'state': 'dreamt'}}).rest, summary({}).rest], [null, null]);
    expect(summary({'plan': {'id': 'K1', 'name': 'Reports', 'conversationId': 'c2'}}).planGone, (id: 'K1', name: 'Reports', missionId: 'c2'));
    expect(summary({'plan': {'id': 'K1', 'name': 'Reports'}}).planGone, isNull);
    HeldStart? held(Object? start) => SpecChain.fromJson({'id': 'K1', 'state': 'held', 'heldReason': 'Spec #4 could not be started.', 'heldStart': ?start}).heldStart;
    final start = held({'spec': 4, 'reason': 'As it came.', 'code': 'built-elsewhere', 'details': ['Tower']})!;
    expect([start.spec, start.why.reason, start.why.code, ...start.why.about], [4, 'As it came.', 'built-elsewhere', 'Tower']);
    expect([held(null), held({'spec': 4}), held({'reason': 'As it came.'})], [null, null, null]);
  });

  test('a plan is over once all of it is delivered, and not merged while something of it is not', () {
    SpecChain plan(List<String> states, {String state = 'running', String standing = 'working', int? asks}) => SpecChain.fromJson({
      'id': 'K1', 'name': 'Reports', 'state': state, 'standing': standing, //
      'members': [for (final (index, now) in states.indexed) {'id': index + 1, 'title': 'Step', 'state': now, if (index == states.length - 1) 'asks': ?asks}],
    });
    expect([
      for (final chain in [
        plan(['delivered', 'building']),
        plan(['closed', 'delivered'], standing: 'done'),
        plan(['closed', 'closed'], state: 'done', standing: 'done'),
        plan(['closed', 'discarded'], state: 'done', standing: 'done'),
      ])
        (chain.over, chain.unmerged),
    ], [(false, false), (true, true), (true, false), (true, false)]);
    // A step whose turn came and asks them something waits for them.
    expect([plan(['delivered', 'building']).needsPerson, plan(['delivered', 'intent'], standing: 'asks', asks: 1).needsPerson, plan(['delivered', 'stopped'], standing: 'stopped').needsPerson], [false, true, true]);
  });

  test('the standing of a Spec says how each criterion stands and what waits for the person', () {
    final record = recordJson(state: 'building', over: {
      'criteria': [criterionJson('C1', 'A.'), criterionJson('C2', 'B.'), criterionJson('C3', 'C.'), criterionJson('C4', 'D.', kind: 'judgement'), criterionJson('C5', 'E.', retiredBy: 'A1')],
      'proofs': [{'criterionId': 'C1', 'kind': 'test', 'passedOn': 'now'}, {'criterionId': 'C2', 'kind': 'test', 'passedOn': 'before'}],
      'rules': {'budget': {'minutes': 60, 'spendUsd': 4}},
    });
    final standing = SpecStanding.fromJson(standingJson(record, over: {
      'candidateHash': 'now',
      'rules': {...rulesJson, 'budget': {'minutes': 60, 'spendUsd': 4}},
      'gaps': [{'kind': 'proof', 'text': 'C3 has no proof.', 'refs': ['C3']}],
      'usage': {'workedMs': 1800000, 'spentUsd': 5, 'turns': 3, 'turnLive': true},
      'lastVerification': {'status': 'failed', 'deliverable': false, 'at': '2026-12-19T10:00:00Z', 'candidateHash': 'now', 'checks': [{'criterion': 'C1', 'kind': 'proof', 'command': 'npm test', 'repository': 'web', 'class': 'passed'}, {'kind': 'check', 'command': 'npm run lint', 'repository': 'web', 'class': 'new', 'detail': 'Two errors.'}]},
      'standing': 'working',
      'supervisor': {'log': [{'at': '2026-12-19T10:00:00Z', 'code': 'started'}, {'code': 'continued'}]},
      'workspace': {'repositories': [{'id': 'web', 'name': 'web', 'branch': 'feat/7-export'}]},
      'unread': true,
    }));
    expect(standing.record.criteria.map(standing.criterionStanding), ['verified', 'proven', 'unproven', 'judgement', 'retired']);
    expect((standing.verificationCurrent, standing.lastVerification!.checks.last.outcome, standing.lastVerification!.checks.last.detail), (true, 'new', 'Two errors.'));
    expect((standing.limitUsed.time, standing.limitUsed.spend), (.5, 1.0));
    expect((standing.standing, standing.branch, standing.unread), ('working', 'feat/7-export', true));
    expect(standing.changedRules, {'budget'});
    expect(standing.log.map((l) => l.code), ['started', 'continued']);
    expect((standing.usage!.workedMs, standing.usage!.turnLive, standing.summary.ref), (1800000, true, 'spec:proj/7'));
    // Alone, nothing waits for the person while it works.
    expect(SpecStanding.fromJson(standingJson({...record, 'mode': 'alone'})).personTasks, isEmpty);

    List<String> tasks(Map<String, dynamic> record, {List<Map<String, dynamic>> gaps = const []}) => SpecStanding.fromJson(standingJson(record, over: {'gaps': gaps})).personTasks.map((t) => t.key).toList();
    final live = recordJson(state: 'building', over: {'mode': 'live'});
    // With the person present: their go-ahead once nothing is left.
    expect(tasks(live), ['deliver']);
    expect(tasks(live, gaps: [{'kind': 'review'}]), isEmpty);
    // An amendment the agent asked for, and a Spec that stopped.
    expect(tasks({...live, 'amendments': [{'id': 'A1', 'change': 'added', 'criterionId': 'C3', 'after': 'New.', 'reason': 'r', 'by': 'agent', 'state': 'pending'}]}, gaps: [{'kind': 'amendment', 'refs': ['A1']}]), ['A1']);
    expect(tasks(recordJson(state: 'stopped', over: {'stop': {'rule': 'person', 'reason': 'Pause.', 'at': ''}})), ['stopped']);
    // The reviews ran out and findings still block: only the person can say it goes out.
    final exhausted = {...live, 'reviews': [{'round': 1, 'kind': 'full', 'approved': false}, {'round': 2, 'kind': 'check', 'approved': false}, {'round': 3, 'kind': 'check', 'approved': false}]};
    expect(tasks(exhausted, gaps: [{'kind': 'findings', 'refs': ['R1', 'R2']}]), ['findings']);
    expect(tasks(exhausted, gaps: [{'kind': 'findings', 'refs': ['R1']}, {'kind': 'verification'}]), isEmpty);
    expect(SpecStanding.fromJson(standingJson(exhausted, over: {'gaps': [{'kind': 'findings', 'refs': ['R1', 'R2']}]})).personTasks.single.refs, ['R1', 'R2']);
  });

  test('what a rail waits for: when it is tried again, what was said, and that nothing goes on meanwhile', () {
    const said = 'API Error: 529 Overloaded';
    final waits = {'since': '2026-03-02T01:10:00Z', 'next': '2026-03-02T01:15:00Z', 'said': said};
    final record = recordJson(state: 'building', over: {'mode': 'alone'});
    final standing = SpecStanding.fromJson(standingJson(record, over: {
      'standing': 'paused-provider',
      'wait': waits,
      'supervisor': {'log': [{'at': '2026-03-02T01:10:00Z', 'code': 'waiting-provider', 'detail': said}, {'code': 'started', 'detail': ''}]},
    }));
    expect((standing.wait!.next, standing.wait!.said), (DateTime.utc(2026, 3, 2, 1, 15), said));
    expect(standing.log.map((line) => line.detail), [said, null]);
    // Only what the person does would bring it back: nobody tries it.
    final row = RailRow.fromJson({'id': 7, 'standing': 'paused-signin', 'wait': {'since': '2026-03-02T01:10:00Z'}});
    expect(row.wait, (next: null, said: null));
    // One from before it says what it waits for.
    final older = SpecStanding.fromJson(standingJson(record, over: {'standing': 'working'}));
    expect((older.wait, older.goesBack, RailRow.fromJson(const {'id': 7}).wait), (null, false, null));
    expect(SpecStanding.fromJson(standingJson(record, over: {'goesBack': true})).goesBack, isTrue);
    expect(SpecStop.fromJson(const {'rule': 'specrailsFailure', 'said': said})!.said, said);
    expect(SpecStop.fromJson(const {'rule': 'budget'})!.said, isNull);
    expect([for (final one in ['paused-signin', 'paused-limit', 'queued', 'working', 'stopped', null]) isPaused(one)], [true, true, false, false, false, false]);
  });

  test('the rules of a rail: what the phone changes, and when a figure is not one', () {
    final rules = SpecRules.fromJson({...rulesJson, 'machine': {'strict': true, 'allow': ['brew install jq']}, 'personOnly': {'provided': ['The key is in 1Password.']}});
    expect((rules.machineStrict, rules.keepTheBar, rules.minutes, rules.spendUsd, rules.noProgress, rules.retries), (true, true, 240, null, (warnAt: 3, stopAt: 6), 1));
    expect(rules.machineAllow, ['brew install jq']);
    expect(rules.provided, ['The key is in 1Password.']);
    // The two lists of free text are Desktop's to change: the phone never writes them back.
    expect(rules.editable.keys, ['budget', 'keepTheBar', 'noProgress', 'specrailsFailure']);
    final changed = rules.copyWith(minutes: 30.0, spendUsd: 2.5, keepTheBar: false, noProgress: null, retries: 0);
    expect(changed.editable, {'budget': {'minutes': 30.0, 'spendUsd': 2.5}, 'keepTheBar': false, 'noProgress': null, 'specrailsFailure': {'retries': 0}});
    expect(changed.machineAllow, rules.machineAllow);
    expect(changed.provided, rules.provided);
    expect(rules.copyWith(minutes: null).minutes, isNull);
    expect(rules.copyWith(keepTheBar: false).minutes, 240);
    expect([rules.valid, rules.copyWith(minutes: 0.0).valid, rules.copyWith(spendUsd: double.nan).valid, rules.copyWith(noProgress: (warnAt: 3, stopAt: 3)).valid, rules.copyWith(retries: 11).valid, rules.copyWith(minutes: null, spendUsd: null).valid], [true, false, false, false, false, true]);
    expect(SpecRules.fromJson({...rulesJson, 'noProgress': null}).noProgress, isNull);
  });

  test('a rail row and the rails of a project', () {
    final rails = SpecRails(capacity: 2, rails: [
      RailRow.fromJson({'id': 7, 'ref': 'spec:proj/7', 'title': 'Export', 'standing': 'working', 'conversationId': 'conv-1', 'workedMs': 60000, 'spentUsd': .4, 'limit': {'minutes': 20, 'spendUsd': 3}, 'criteria': {'total': 4, 'proven': 1}, 'last': {'at': '2026-12-19T10:00:00Z', 'code': 'continued'}}),
      RailRow.fromJson({'id': 8, 'title': 'Search', 'standing': 'stopped', 'stop': {'rule': 'budget', 'reason': 'r', 'at': ''}, 'workedMs': 0, 'spentUsd': null, 'limit': {'minutes': null, 'spendUsd': null}, 'criteria': {'total': 2, 'proven': 0}}),
      RailRow.fromJson({'id': 9, 'title': 'Cart', 'standing': 'delivered', 'prUrl': 'https://example.test/pr/9'}),
    ]);
    expect(rails.working, 1);
    expect(rails.rails.map((r) => (r.id, r.moving)), [(7, true), (8, false), (9, false)]);
    final first = rails.rails.first;
    expect((first.ref, first.conversationId, first.limitMinutes, first.criteria, first.proven, first.last!.code), ('spec:proj/7', 'conv-1', 20, 4, 1, 'continued'));
    expect((rails.rails[1].stop!.rule, rails.rails[1].spentUsd, rails.rails[2].prUrl), ('budget', null, 'https://example.test/pr/9'));
  });

  test('reading a Spec is a read; changing it is not, and long work gets its time', () {
    Map<String, dynamic> call([String? op]) => {'action': 'record', 'project': 'p1', 'ref': '7', if (op != null) 'options': {'op': op}};
    expect([call(), call('state'), call('sketch'), call('rails'), call('summaries')].map(isMcpRead), everyElement(isTrue));
    expect([call('edit'), call('item'), call('accept'), call('save'), call('start'), call('deliver'), call('rule'), call('discard')].map(isMcpRead), everyElement(isFalse));
    expect(actionTimeout(call('save')), const Duration(minutes: 6));
    expect(actionTimeout(call('check')), const Duration(minutes: 6));
    expect(actionTimeout(call('agree')), const Duration(minutes: 6));
    expect(actionTimeout(call('deliver')), const Duration(minutes: 3));
    expect(actionTimeout(call('accept')), const Duration(seconds: 90));
    expect(actionTimeout(call()), const Duration(seconds: 90));
  });
}
