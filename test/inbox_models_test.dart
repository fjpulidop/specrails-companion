import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/inbox_providers.dart' show inboxAnnouncementBody;

import 'inbox_test_support.dart';

void main() {
  Map<String, dynamic> offer(String id, String tool, Map<String, dynamic> args, {String tier = 'write', bool off = false}) =>
      {'id': id, 'label': id, 'tier': tier, if (off) 'off': true, 'call': {'tool': tool, 'args': args}};

  group('InboxItem.fromMcp', () {
    test('reads the detail row: project, diagnosis, version and the one safe action from Desktop\'s offers', () {
      final item = InboxItem.fromMcp({
        'ref': 'inbox:p1:failed:r1',
        'kind': 'failed',
        'project': 'shop',
        'projectId': 'p1',
        'projectName': 'Shop',
        'title': 'Implement · #4',
        'detail': 'failed',
        'at': '2026-10-25T10:00:00Z',
        'subject': 'run:shop/r1',
        'diagnosis': {'kind': 'tests_failed', 'confidence': 'high', 'phase': 'test', 'rounds': 2, 'detail': 'x', 'remedies': ['retry']},
        'state': {
          'status': 'failed',
          'version': 'abc123',
          'offers': [
            offer('remedy.open-logs', 'specrails_runs', {'action': 'get', 'ref': 'run:shop/r1'}, tier: 'read'),
            offer('remedy.retry', 'specrails_runs', {'action': 'remedy', 'ref': 'run:shop/r1', 'choice': 'start_over'}, tier: 'ai-spawn'),
            offer('diagnose', 'specrails_runs', {'action': 'diagnose', 'ref': 'run:shop/r1'}, tier: 'read'),
          ],
        },
      })!;
      expect(item.id, 'p1:failed:r1');
      expect(item.ref, 'inbox:p1:failed:r1');
      expect((item.projectId, item.projectName), ('p1', 'Shop'));
      expect(item.kind, InboxKind.failed);
      expect(item.version, 'abc123');
      expect(item.actions.map((a) => a.id), [InboxActionId.retry], reason: 'logs need the desk: the next remedy is the one');
      expect(item.primary!.enabled, isTrue);
      expect(item.primary!.offer!.args, {'action': 'remedy', 'ref': 'run:shop/r1', 'choice': 'start_over'});
      expect(item.diagnosis!.kind, 'tests_failed');
      expect(item.diagnosis!.confident, isTrue);
      expect((item.diagnosis!.phase, item.diagnosis!.rounds), ('test', 2));
      expect(item.at.toUtc(), DateTime.utc(2026, 10, 25, 10));
    });

    test('a tier switched off on Desktop is kept so the button can explain itself', () {
      final item = InboxItem.fromMcp({
        'ref': 'inbox:p1:question:r1', 'kind': 'question', 'title': 't', 'at': 'x',
        'state': {'version': 'v', 'offers': [offer('answer', 'specrails_inbox', {'action': 'answer', 'ref': 'inbox:p1:question:r1'}, off: true)]},
      })!;
      expect(item.primary!.id, InboxActionId.answer);
      expect(item.primary!.enabled, isFalse);
    });

    test('picks the action the phone always offered for each kind of row', () {
      InboxAction? primary(String kind, List<Map<String, dynamic>> offers, {String? subject, String? decision}) => InboxItem.fromMcp({
            'ref': 'inbox:p1:$kind:x', 'kind': kind, 'subject': ?subject, 'decision': ?decision,
            'state': {'version': 'v', 'offers': offers},
          })!.primary;
      // An approval's one tap is Approve; Reject stays under "See options".
      expect(primary('question', [offer('approve', 'specrails_inbox', {'action': 'approve'}), offer('reject', 'specrails_inbox', {'action': 'reject'})])?.id, InboxActionId.approve);
      // A held run resumes; a budget hold resumes plainly (the run cap then asks how).
      expect(primary('blocked', [offer('resume', 'specrails_runs', {'action': 'resume', 'ref': 'run:s/r'}), offer('recover', 'specrails_runs', {'action': 'resume', 'ref': 'run:s/r', 'options': {'mode': 'recover'}})])!.offer!.args,
          {'action': 'resume', 'ref': 'run:s/r'});
      final budget = primary('budget', [offer('budget.once', 'specrails_runs', {'action': 'resume', 'ref': 'run:s/r', 'options': {'runCap': 'once'}}, tier: 'ai-spawn', off: true)])!;
      expect((budget.id, budget.enabled), (InboxActionId.resume, false));
      expect(budget.offer!.args, {'action': 'resume', 'ref': 'run:s/r'});
      // A usage limit resumes now.
      expect(primary('budget', [offer('limit.resume_now', 'specrails_runs', {'action': 'limit', 'ref': 'run:s/r', 'choice': 'resume_now'})])!.id, InboxActionId.resume);
      // A failed run's Continue resumes it; a failed delivery's does not (it is retried or decided on Desktop).
      final cont = offer('remedy.continue', 'specrails_runs', {'action': 'remedy', 'ref': 'run:s/r', 'choice': 'continue'});
      expect(primary('failed', [cont], subject: 'run:s/r')!.id, InboxActionId.resume);
      expect(primary('failed', [cont], subject: 'delivery:s/d'), isNull);
      // A top remedy the phone cannot run leaves the row to "See options".
      expect(primary('failed', [offer('remedy.copy-env-files', 'specrails_runs', {'action': 'remedy'}), offer('remedy.retry', 'specrails_runs', {'action': 'remedy', 'choice': 'start_over'})], subject: 'run:s/r'), isNull);
      // A draft PR only for a delivery on review.
      final pr = offer('decide.create_pr', 'specrails_deliveries', {'action': 'decide', 'decision': 'create_pr'});
      expect(primary('review', [pr], subject: 'delivery:s/d', decision: 'on_review')!.id, InboxActionId.createPr);
      expect(primary('review', [pr], subject: 'delivery:s/d', decision: 'pr_draft'), isNull);
      // Chains, mission cards and caps: nothing one-tap.
      expect(primary('chain', [offer('chain.resume', 'specrails_blueprint', {'action': 'chain_resume'})]), isNull);
    });

    test('a mission that lost its provider\'s network is a lost connection, retried in one tap', () {
      final resume = {'id': 'network.resume', 'label': 'Continue now', 'call': {'tool': 'specrails_missions', 'args': {'action': 'network_wait', 'ref': 'mission:m', 'options': {'op': 'resume'}}}};
      final item = InboxItem.fromMcp({
        'ref': 'inbox:p1:mission:network:m:1:network-wait:0', 'kind': 'mission', 'title': 'Overnight importer', 'detail': "API Error: Can't reach the API server",
        'state': {'version': 'v1', 'offers': [resume, {'id': 'network.cancel', 'label': 'Stop waiting', 'call': {'tool': 'specrails_missions', 'args': {'action': 'network_wait', 'ref': 'mission:m', 'options': {'op': 'cancel'}}}}]},
      })!;
      expect(item.kind, InboxKind.connection);
      expect(item.primary!.id, InboxActionId.retry);
      expect(item.primary!.offer!.args['options'], {'op': 'resume'});
      // Its notification says why the mission needs the person, in their language.
      expect(inboxAnnouncementBody(item, 'es'), 'Conexión perdida · Overnight importer');
      expect(inboxAnnouncementBody(item, 'xx'), 'Connection lost · Overnight importer');
      // Any other mission card stays a plain "needs you" row.
      expect(InboxItem.fromMcp({'ref': 'inbox:p1:mission:m:rail-launch:0', 'kind': 'mission', 'state': {'offers': []}})!.kind, InboxKind.other);
    });

    test('is tolerant: unknown kinds, missing fields and junk never throw', () {
      expect(InboxItem.fromMcp('nope'), isNull);
      expect(InboxItem.fromMcp({'ref': 1}), isNull);
      final item = InboxItem.fromMcp({'ref': 'inbox:p:from-the-future:x', 'kind': 'from-the-future', 'state': 'junk'})!;
      expect(item.kind, InboxKind.other);
      expect(item.title, 'p:from-the-future:x');
      expect(item.actions, isEmpty);
      expect(item.primary, isNull);
      expect((item.projectId, item.projectName), ('p', 'p'), reason: 'an older Desktop: the id starts with the project');
    });

    test('a spend-cap row is flagged: raising it stays on Desktop', () {
      final item = InboxItem.fromMcp({'ref': 'inbox:p:budget:cap-day', 'kind': 'budget', 'cap': {'scope': 'project'}, 'state': {'offers': []}})!;
      expect(item.isCap, isTrue);
      expect(item.primary, isNull);
    });

    test('a review row names its delivery', () {
      expect(InboxItem.fromMcp({'ref': 'inbox:p:review:d9', 'kind': 'review', 'subject': 'delivery:shop/d9'})!.deliveryId, 'd9');
    });
  });

  group('InboxSnapshot', () {
    test('skips malformed rows and lists newest first, as the phone always did', () {
      final snap = InboxSnapshot.fromMcp([
        {'ref': 'inbox:p:review:a', 'kind': 'review', 'at': '2026-10-25T09:00:00Z'},
        7,
        {'ref': ''},
        {'ref': 'inbox:p:question:b', 'kind': 'question', 'at': '2026-10-25T10:00:00Z'},
      ]);
      expect(snap.items.map((i) => i.id), ['p:question:b', 'p:review:a']);
      expect(InboxSnapshot.fromMcp(const []).items, isEmpty);
    });
  });

  test('groupInbox groups by project, keeping order of first appearance and newest-first inside', () {
    final groups = groupInbox([
      inboxItem('1', projectId: 'b', projectName: 'Bravo'),
      inboxItem('2', projectId: 'a', projectName: 'Alpha'),
      inboxItem('3', projectId: 'b', projectName: 'Bravo'),
    ]);
    expect(groups.map((g) => g.projectName), ['Bravo', 'Alpha']);
    expect(groups.first.items.map((i) => i.id), ['1', '3']);
  });

  test('a snooze key moves with the state version', () {
    expect(snoozeKey(inboxItem('x', version: 'a')), isNot(snoozeKey(inboxItem('x', version: 'b'))));
  });
}
