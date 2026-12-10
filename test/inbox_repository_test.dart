import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

/// Desktop's MCP surface as the inbox reaches it: canned v2 envelopes per
/// call, every call recorded with whether it may come from the offline cache.
class _Mcp extends McpClient {
  Map<String, dynamic> Function(String tool, Map<String, dynamic> args) reply;
  final calls = <Map<String, dynamic>>[];
  _Mcp(this.reply) : super(RpcChannel((_) {}), language: () => 'en');

  @override
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) => _answer(tool, args, cached: true);
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) => _answer(tool, args, cached: false);

  Future<McpEnvelope> _answer(String tool, Map<String, dynamic> args, {required bool cached}) async {
    calls.add({'tool': tool, 'cached': cached, ...args});
    return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'ok', ...reply(tool, args)}, tool: tool);
  }

  Map<String, dynamic> get last => calls.last;
}

Map<String, dynamic> _offer(String id, String tool, Map<String, dynamic> args, {String tier = 'write', bool off = false}) => {
      'id': id,
      'label': id,
      'tier': tier,
      if (off) 'off': true,
      'call': {'tool': tool, 'args': args},
    };

/// A detail row of `specrails_inbox(list, view: detail)`.
Map<String, dynamic> _row(String id, String kind, {String? subject, String? decision, List<Map<String, dynamic>> offers = const [], String at = '2026-10-25T10:00:00Z', String project = 'p1'}) => {
      'ref': 'inbox:$id',
      'kind': kind,
      'project': 'shop',
      'projectId': project,
      'projectName': 'Shop',
      'title': 'T $id',
      'at': at,
      'subject': ?subject,
      'decision': ?decision,
      'state': {'status': 'needs_you', 'version': 'v-$id', 'offers': offers},
    };

final _questionRow = _row('p1:question:r1', 'question', subject: 'run:shop/r1', offers: [
  _offer('answer', 'specrails_inbox', {'action': 'answer', 'ref': 'inbox:p1:question:r1'}),
  _offer('open', 'specrails_runs', {'action': 'get', 'ref': 'run:shop/r1'}, tier: 'read'),
]);
final _budgetRow = _row('p1:budget:r5', 'budget', subject: 'run:shop/r5', offers: [
  _offer('budget.once', 'specrails_runs', {'action': 'resume', 'ref': 'run:shop/r5', 'options': {'runCap': 'once'}}, tier: 'ai-spawn'),
  _offer('budget.raise', 'specrails_runs', {'action': 'resume', 'ref': 'run:shop/r5', 'options': {'runCapUsd': null}}, tier: 'ai-spawn'),
]);
final _failedRow = _row('p1:failed:r2', 'failed', subject: 'run:shop/r2', offers: [
  _offer('remedy.open-logs', 'specrails_runs', {'action': 'get', 'ref': 'run:shop/r2'}, tier: 'read'),
  _offer('remedy.retry', 'specrails_runs', {'action': 'remedy', 'ref': 'run:shop/r2', 'choice': 'start_over'}, tier: 'ai-spawn'),
  _offer('diagnose', 'specrails_runs', {'action': 'diagnose', 'ref': 'run:shop/r2'}, tier: 'read'),
]);
final _reviewRow = _row('p1:review:d9', 'review', subject: 'delivery:shop/d9', decision: 'on_review', offers: [
  _offer('decide.create_pr', 'specrails_deliveries', {'action': 'decide', 'ref': 'delivery:shop/d9', 'decision': 'create_pr'}, tier: 'destructive'),
  _offer('decide.merge_local', 'specrails_deliveries', {'action': 'decide', 'ref': 'delivery:shop/d9', 'decision': 'merge_local'}, tier: 'destructive'),
]);

InboxItem _item(Map<String, dynamic> row) => InboxItem.fromMcp(row)!;

void main() {
  test('inbox reads every page of specrails_inbox(list, detail), never from the offline cache', () async {
    final mcp = _Mcp((tool, args) => args['cursor'] == null
        ? {'data': {'items': [_questionRow]}, 'page': {'cursor': 'c2', 'truncated': true}}
        : {'data': {'items': [_reviewRow]}, 'page': {'cursor': null}});
    final snap = await DesktopRepository(RpcChannel((_) {}), mcp: mcp).inbox();
    expect(mcp.calls.map((c) => [c['tool'], c['action'], c['view'], c['limit'], c['cached']]).toList(), [
      ['specrails_inbox', 'list', 'detail', 100, false],
      ['specrails_inbox', 'list', 'detail', 100, false],
    ]);
    expect(mcp.last['cursor'], 'c2');
    expect(snap.items.map((i) => i.id), ['p1:question:r1', 'p1:review:d9']);
    expect(snap.items.first.primary!.id, InboxActionId.answer);
  });

  test('a failed read throws so the screen shows an error instead of an empty inbox', () async {
    final mcp = _Mcp((_, _) => {'ok': false, 'error': {'code': 'internal', 'message': 'boom'}});
    await expectLater(DesktopRepository(RpcChannel((_) {}), mcp: mcp).inbox(), throwsException);
  });

  test('inboxQuestion opens the item: its question, or null when nothing waits any more', () async {
    final mcp = _Mcp((_, _) => {'data': {'question': {'kind': 'question', 'text': 'Which DB?', 'options': []}}});
    final repo = DesktopRepository(RpcChannel((_) {}), mcp: mcp);
    expect(await repo.inboxQuestion(_item(_questionRow)), 'Which DB?');
    expect([mcp.last['action'], mcp.last['ref']], ['open', 'inbox:p1:question:r1']);
    mcp.reply = (_, _) => {'ok': false, 'error': {'code': 'not_found', 'message': 'gone'}};
    expect(await repo.inboxQuestion(_item(_questionRow)), isNull);
    mcp.reply = (_, _) => {'ok': false, 'error': {'code': 'offline', 'message': 'x'}};
    await expectLater(repo.inboxQuestion(_item(_questionRow)), throwsException);
  });

  test('answer, resume, retry and create-pr run the offers Desktop made, with the person\'s input', () async {
    final mcp = _Mcp((_, _) => {'data': {}});
    final repo = DesktopRepository(RpcChannel((_) {}), mcp: mcp);
    expect(await repo.answerQuestion(_item(_questionRow), 'SQLite'), isA<InboxDone>());
    expect(mcp.last, {'tool': 'specrails_inbox', 'cached': false, 'action': 'answer', 'ref': 'inbox:p1:question:r1', 'answer': 'SQLite'});

    // A budget hold resumes plainly first: a per-run cap then asks how to go on.
    final budget = _item(_budgetRow);
    await repo.resumeRun(budget);
    expect(mcp.last, {'tool': 'specrails_runs', 'cached': false, 'action': 'resume', 'ref': 'run:shop/r5'});
    await repo.resumeRun(budget, ignoreCap: true);
    expect(mcp.last['options'], {'runCap': 'ignore'});
    await repo.resumeRun(budget, raiseTo: 7.5);
    expect(mcp.last['options'], {'runCapUsd': 7.5});

    await repo.retryRun(_item(_failedRow));
    expect(mcp.last, {'tool': 'specrails_runs', 'cached': false, 'action': 'remedy', 'ref': 'run:shop/r2', 'choice': 'start_over'});

    mcp.reply = (_, _) => {'data': {'prUrl': 'https://github.com/x/y/pull/9'}};
    final done = await repo.createDraftPr(_item(_reviewRow)) as InboxDone;
    expect(done.prUrl, 'https://github.com/x/y/pull/9');
    expect(mcp.last, {'tool': 'specrails_deliveries', 'cached': false, 'action': 'decide', 'ref': 'delivery:shop/d9', 'decision': 'create_pr'});
  });

  test('a held call comes back for a yes, and the yes resends it with the token', () async {
    final mcp = _Mcp((tool, args) => args['confirm'] != null
        ? {'data': {}}
        : {
            'ok': false,
            'summary': 'Confirm',
            'error': {
              'code': 'confirmation_required',
              'message': 'Confirm',
              'confirmToken': 'tok-1',
              'preview': {'effect': 'Starts over Implement · #4.', 'class': 'costly', 'reversible': true, 'cost': {'forecastUsd': 1.2}},
              'resend': {'tool': 'specrails_runs', 'args': {'action': 'remedy', 'ref': 'run:shop/r2', 'choice': 'start_over', 'confirm': 'tok-1'}},
            },
          });
    final repo = DesktopRepository(RpcChannel((_) {}), mcp: mcp);
    final held = await repo.retryRun(_item(_failedRow)) as InboxConfirm;
    expect(held.confirmation.effect, 'Starts over Implement · #4.');
    expect(held.confirmation.forecastUsd, 1.2);
    expect(await repo.confirmInboxAction(held.confirmation), isA<InboxDone>());
    expect(mcp.last, containsPair('confirm', 'tok-1'));
  });

  test('snooze and done carry the ref (done the version the person saw); undo brings it back', () async {
    final mcp = _Mcp((_, _) => {'data': {}});
    final repo = DesktopRepository(RpcChannel((_) {}), mcp: mcp);
    final item = _item(_questionRow);
    expect(await repo.dismissInboxItem(item, until: DateTime.utc(2026, 10, 25, 11)), isTrue);
    expect(mcp.last, {'tool': 'specrails_inbox', 'cached': false, 'action': 'snooze', 'ref': 'inbox:p1:question:r1', 'until': '2026-10-25T11:00:00.000Z'});
    expect(await repo.dismissInboxItem(item), isTrue);
    expect(mcp.last, {'tool': 'specrails_inbox', 'cached': false, 'action': 'done', 'ref': 'inbox:p1:question:r1', 'options': {'version': 'v-p1:question:r1'}});
    expect(await repo.restoreInboxItem('p1:question:r1'), isTrue);
    expect(mcp.last, {'tool': 'specrails_inbox', 'cached': false, 'action': 'done', 'ref': 'inbox:p1:question:r1', 'options': {'undo': true}});
    mcp.reply = (_, _) => {'ok': false, 'error': {'code': 'stale', 'message': 'changed'}};
    expect(await repo.dismissInboxItem(item), isFalse);
  });

  group('outcomes', () {
    Future<InboxOutcome> retryAnswering(Map<String, dynamic> error) =>
        DesktopRepository(RpcChannel((_) {}), mcp: _Mcp((_, _) => {'ok': false, 'error': error})).retryRun(_item(_failedRow));

    test('a turned-off tier', () async {
      expect(await retryAnswering({'code': 'unauthorized', 'message': 'AI-spawn is off'}), isA<InboxTierOff>());
    });

    test('a run held at its cost cap carries the figures for the Continue / Raise choice', () async {
      final out = await retryAnswering({'code': 'budget_exceeded', 'message': 'cap', 'budget': {'scope': 'project', 'period': 'run', 'budgetUsd': 5, 'spentUsd': 5.4}}) as InboxOverBudget;
      expect(out.isRunCap, isTrue);
      expect(out.spentUsd, 5.4);
      expect(out.budgetUsd, 5.0);
      final daily = await retryAnswering({'code': 'budget_exceeded', 'message': 'cap', 'budget': {'scope': 'desktop', 'period': 'day', 'budgetUsd': 10, 'spentUsd': 11}}) as InboxOverBudget;
      expect(daily.isRunCap, isFalse);
    });

    test('state that moved on Desktop is stale, not an error', () async {
      for (final code in ['stale', 'held', 'not_found', 'conflict']) {
        expect(await retryAnswering({'code': code, 'message': 'x'}), isA<InboxStale>(), reason: code);
      }
    });

    test('offline and server errors fail with a detail', () async {
      expect((await retryAnswering({'code': 'offline', 'message': 'x'}) as InboxFailed).detail, 'offline');
      expect((await retryAnswering({'code': 'internal', 'message': 'disk full'}) as InboxFailed).detail, 'disk full');
    });

    test('a row whose action Desktop no longer offers is stale, and nothing is sent', () async {
      final mcp = _Mcp((_, _) => {'data': {}});
      final bare = _item(_row('p1:failed:r3', 'failed', subject: 'run:shop/r3'));
      expect(await DesktopRepository(RpcChannel((_) {}), mcp: mcp).retryRun(bare), isA<InboxStale>());
      expect(mcp.calls, isEmpty);
    });
  });
}
