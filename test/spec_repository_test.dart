import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/spec_repository.dart';
import 'spec_test_support.dart';

void main() {
  test('reads the Specs of a project, the Spec of a mission, one Spec and the rails', () async {
    final record = recordJson(state: 'building', over: {'mode': 'alone', 'conversationId': 'conv-1'});
    final mcp = FakeSpecMcp((op, args) => switch (op) {
      'summaries' => {
        'records': (args['options'] as Map)['conversation'] == 'none' ? [] : [{...summaryJson(record), 'ref': 'spec:proj/7'}, if ((args['options'] as Map)['conversation'] == 'conv-1') summaryJson(recordJson(id: 9, state: 'intent'))],
      },
      'rails' => {
        'rails': [{'id': 7, 'title': 'Export customers', 'standing': 'working', 'workedMs': 1000, 'limit': {'minutes': 240, 'spendUsd': null}, 'criteria': {'total': 2, 'proven': 0}}],
        'capacity': 2,
      },
      _ => standingJson(record, over: {'standing': 'working'}),
    });
    final repo = SpecRepository(mcp);
    final summaries = await repo.summaries('p1');
    expect(summaries.keys, [7]);
    expect((summaries[7]!.state, summaries[7]!.ref), ('building', 'spec:proj/7'));
    final ofMission = (await repo.ofMission('p1', 'conv-1'))!;
    expect(ofMission.id, 7);
    expect([for (final other in ofMission.beside) other.id], [9]);
    expect(await repo.ofMission('p1', 'none'), isNull);
    final standing = await repo.standing('p1', 7);
    expect((standing.record.id, standing.standing), (7, 'working'));
    final rails = await repo.rails('p1');
    expect((rails.capacity, rails.rails.single.standing, rails.working), (2, 'working', 1));
    expect(mcp.calls, [
      {'action': 'record', 'project': 'p1', 'options': {'op': 'summaries'}},
      {'action': 'record', 'project': 'p1', 'options': {'op': 'summaries', 'conversation': 'conv-1'}},
      {'action': 'record', 'project': 'p1', 'options': {'op': 'summaries', 'conversation': 'none'}},
      {'action': 'record', 'project': 'p1', 'ref': '7', 'options': {'op': 'state'}},
      {'action': 'record', 'project': 'p1', 'options': {'op': 'rails'}},
    ]);
    expect(mcp.changes, isEmpty);
  });

  test('a read Desktop refuses is an error, never an empty list', () async {
    final repo = SpecRepository(FakeSpecMcp((_, _) => {'error': {'code': 'unauthorized', 'message': 'off'}}));
    await expectLater(repo.summaries('p1'), throwsException);
    await expectLater(repo.standing('p1', 7), throwsException);
    await expectLater(repo.rails('p1'), throwsException);
    await expectLater(repo.ofMission('p1', 'c'), throwsException);
  });

  test('every change is the same action Desktop and MCP clients use, with its options', () async {
    final mcp = FakeSpecMcp((_, _) => {});
    final repo = SpecRepository(mcp);
    await repo.edit('p1', 7, {'title': 'New'});
    await repo.item('p1', 7, criterion: 'C1', text: 'Clearer.', judgement: true);
    await repo.item('p1', 7, criterion: 'C2', remove: true);
    await repo.item('p1', 7, text: 'One more.');
    await repo.item('p1', 7, question: 0, answer: 'Semicolon.');
    await repo.item('p1', 7, question: 1, delegated: true);
    await repo.accept('p1', 7);
    await repo.accept('p1', 7, criteria: ['C1']);
    await repo.dismiss('p1', 7, 'M1');
    await repo.check('p1', 7);
    await repo.save('p1', 7);
    await repo.start('p1', 7, 'alone', conversation: 'conv-1');
    await repo.start('p1', 7, 'live');
    await repo.answer('p1', 7, 'A1', accept: false);
    await repo.amend('p1', 7, change: 'changed', criterion: 'C1', text: 'Clearer.', judgement: true, reason: 'Why not.');
    await repo.amend('p1', 7, change: 'retired', criterion: 'C2', reason: 'Gone.');
    await repo.rule('p1', 7, 'budget', value: {'minutes': 30, 'spendUsd': null});
    await repo.rule('p1', 7, 'noProgress', value: null);
    await repo.rule('p1', 7, 'budget', reset: true);
    await repo.projectRule('p1', 'keepTheBar', false);
    await repo.takeBack('p1', 7, 'Wrong branch.');
    await repo.discard('p1', 7);
    await repo.restore('p1', 7);
    await repo.close('p1', 7);
    expect(mcp.changes, [
      {'op': 'edit', 'ref': '7', 'patch': {'title': 'New'}},
      {'op': 'item', 'criterion': 'C1', 'text': 'Clearer.', 'kind': 'judgement', 'ref': '7'},
      {'op': 'item', 'criterion': 'C2', 'remove': true, 'ref': '7'},
      {'op': 'item', 'text': 'One more.', 'ref': '7'},
      {'op': 'item', 'question': 0, 'answer': 'Semicolon.', 'ref': '7'},
      {'op': 'item', 'question': 1, 'delegated': true, 'ref': '7'},
      {'op': 'accept', 'ref': '7'},
      {'op': 'accept', 'criteria': ['C1'], 'ref': '7'},
      {'op': 'dismiss', 'mark': 'M1', 'ref': '7'},
      {'op': 'check', 'ref': '7'},
      {'op': 'save', 'ref': '7'},
      {'op': 'start', 'mode': 'alone', 'conversation': 'conv-1', 'ref': '7'},
      {'op': 'start', 'mode': 'live', 'ref': '7'},
      {'op': 'answer', 'amendment': 'A1', 'accept': false, 'ref': '7'},
      {'op': 'amend', 'change': 'changed', 'criterion': 'C1', 'text': 'Clearer.', 'kind': 'judgement', 'reason': 'Why not.', 'ref': '7'},
      {'op': 'amend', 'change': 'retired', 'criterion': 'C2', 'reason': 'Gone.', 'ref': '7'},
      {'op': 'rule', 'rule': 'budget', 'value': {'minutes': 30, 'spendUsd': null}, 'ref': '7'},
      // Null is a value (the rule is off); leaving it out goes back to the project's.
      {'op': 'rule', 'rule': 'noProgress', 'value': null, 'ref': '7'},
      {'op': 'rule', 'rule': 'budget', 'ref': '7'},
      {'op': 'rule', 'rule': 'keepTheBar', 'value': false},
      {'op': 'take_back', 'reason': 'Wrong branch.', 'ref': '7'},
      {'op': 'discard', 'ref': '7'},
      {'op': 'restore', 'ref': '7'},
      {'op': 'close', 'ref': '7'},
    ]);
  });

  test('what is settled of an Intent goes out by its place, with the question that was read', () async {
    final mcp = FakeSpecMcp((_, _) => {});
    final repo = SpecRepository(mcp);
    await repo.settle('p1', 7, 0, asked: 'Who is told?', option: 1, chosen: 'Nobody');
    await repo.settle('p1', 7, 0, asked: 'Who is told?', answer: 'The kitchen.');
    await repo.settle('p1', 7, 1, asked: 'Which colour?', delegated: true);
    await repo.settle('p1', 7, 1, asked: 'Which colour?');
    // With a path taken out it is not what Desktop has.
    await repo.settle('p1', 7, 2, asked: 'Is it in [path]?', option: 0, chosen: 'In [path]');
    await repo.turn('p1', 7, 'D1');
    await repo.turn('p1', 7, 'D1', instead: 'In the time of Madrid.');
    await repo.turn('p1', 7, 'D1', back: true);
    await repo.item('p1', 7, criterion: 'C1', text: 'Clearer.', shown: 'npm test', answers: ['M1']);
    await repo.item('p1', 7, criterion: 'C1', shown: '');
    await repo.small('p1', 7, true);
    await repo.askAgent('p1', 7, mark: 'M1');
    await repo.autoCheck('p1', 7);
    await repo.stopAutoCheck('p1', 7);
    await repo.autoCheckChain('p1', 'K1');
    await repo.stopAutoCheckChain('p1', 'K1');
    await repo.undo('p1', 7);
    await repo.undoChain('p1', 'K1');
    expect(mcp.changes, [
      {'op': 'item', 'question': 0, 'asked': 'Who is told?', 'option': 1, 'chosen': 'Nobody', 'ref': '7'},
      {'op': 'item', 'question': 0, 'asked': 'Who is told?', 'answer': 'The kitchen.', 'ref': '7'},
      {'op': 'item', 'question': 1, 'asked': 'Which colour?', 'delegated': true, 'ref': '7'},
      {'op': 'item', 'question': 1, 'asked': 'Which colour?', 'open': true, 'ref': '7'},
      {'op': 'item', 'question': 2, 'option': 0, 'ref': '7'},
      {'op': 'item', 'decision': 'D1', 'turn': true, 'ref': '7'},
      {'op': 'item', 'decision': 'D1', 'instead': 'In the time of Madrid.', 'ref': '7'},
      {'op': 'item', 'decision': 'D1', 'back': true, 'ref': '7'},
      {'op': 'item', 'criterion': 'C1', 'text': 'Clearer.', 'shown': 'npm test', 'answers': ['M1'], 'ref': '7'},
      {'op': 'item', 'criterion': 'C1', 'shown': '', 'ref': '7'},
      {'op': 'item', 'small': true, 'ref': '7'},
      {'op': 'ask_agent', 'mark': 'M1', 'ref': '7'},
      {'op': 'auto_check', 'ref': '7'},
      {'op': 'stop_auto_check', 'ref': '7'},
      {'op': 'auto_check_chain', 'chain': 'K1'},
      {'op': 'stop_auto_check_chain', 'chain': 'K1'},
      {'op': 'undo', 'ref': '7'},
      {'op': 'undo_chain', 'chain': 'K1'},
    ]);
  });

  group('the yes to an Intent', () {
    const read = '00000000000000a1', other = '00000000000000b2';

    /// Desktop asking once more before it does it, about the [version] it has now.
    Map<String, dynamic> asking(String version, Map<String, dynamic> args) => {
      'error': {'code': 'confirmation_required', 'message': 'Confirm.', 'confirmToken': 'tok', 'preview': {'effect': 'It is built.', 'version': version}, 'resend': {'tool': SpecRepository.tool, 'args': args}},
    };

    test('is given once more by itself when Desktop asks about what they read', () async {
      final mcp = FakeSpecMcp((op, args) => args['confirm'] == 'tok' ? {'started': {'at': 'now'}} : asking(read, args));
      final repo = SpecRepository(mcp);
      expect((await repo.agree('p1', 7, then: 'live', seen: read, press: 'a')).ok, isTrue);
      expect((await repo.agreeChain('p1', 'K1', then: 'alone', seen: read, press: 'b', decided: true)).ok, isTrue);
      final one = {'op': 'agree', 'then': 'live', 'seen': read, 'press': 'a', 'ref': '7'}, plan = {'op': 'agree_chain', 'chain': 'K1', 'then': 'alone', 'seen': read, 'press': 'b', 'decided': true};
      expect(mcp.changes, [one, one, plan, plan]);
      expect([for (final call in mcp.calls) call['confirm']], [null, 'tok', null, 'tok']);
    });

    test('is never given to anything else', () async {
      final mcp = FakeSpecMcp((_, args) => asking(other, args));
      final answer = await SpecRepository(mcp).agree('p1', 7, then: 'live', seen: read, press: 'a');
      expect([answer.errorCode, mcp.calls.length], ['changed-since', 1]);
    });

    test('is not repeated when Desktop asks again', () async {
      final mcp = FakeSpecMcp((_, args) => asking(read, args));
      final answer = await SpecRepository(mcp).agree('p1', 7, then: 'live', seen: read, press: 'a');
      expect([answer.ok, answer.errorCode, mcp.calls.length], [false, 'changed-since', 2]);
    });

    test('comes back with what Desktop says when it does not take it', () async {
      final mcp = FakeSpecMcp((_, _) => {'error': {'code': 'to-decide', 'message': 'Something first.', 'needs': {'place': {'running': 1, 'most': 1}}}});
      final answer = await SpecRepository(mcp).agree('p1', 7, then: 'alone', seen: read, press: 'a');
      expect([answer.errorCode, answer.error['needs'], mcp.calls.length], ['to-decide', {'place': {'running': 1, 'most': 1}}, 1]);
    });
  });

  test('the sketch is read as it is, and there may be none', () async {
    final mcp = FakeSpecMcp((_, args) => args['ref'] == '7' ? {'ref': 'spec:p/7', 'html': '<h1>My bookings</h1>', 'hash': 'h'} : {'error': {'code': 'not_found', 'message': 'None.'}});
    final repo = SpecRepository(mcp);
    expect([await repo.sketch('p1', 7), await repo.sketch('p1', 8)], ['<h1>My bookings</h1>', null]);
    expect(mcp.changes, isEmpty);
  });

  test('work that takes minutes is asked again while Desktop says it is still running', () async {
    var asked = 0;
    final mcp = FakeSpecMcp((op, _) => ++asked < 3 ? {'running': true, 'elapsedMs': asked * 45000} : {'delivered': true});
    final elapsed = <Duration>[];
    final env = await SpecRepository(mcp).deliver('p1', 7, acceptOpenFindings: true, onProgress: elapsed.add);
    expect((env.ok, env.data['delivered'], asked), (true, true, 3));
    expect(elapsed, const [Duration(seconds: 45), Duration(seconds: 90)]);
    expect(mcp.changes.first, {'op': 'deliver', 'accept': true, 'ref': '7'});
    // A refusal ends it at once, whatever it was doing.
    final refused = FakeSpecMcp((_, _) => {'error': {'code': 'conflict', 'message': 'Not building.'}});
    expect((await SpecRepository(refused).verify('p1', 7)).ok, isFalse);
    expect((await SpecRepository(refused).review('p1', 7)).errorMessage, 'Not building.');
    expect(refused.calls, hasLength(2));
  });
}
