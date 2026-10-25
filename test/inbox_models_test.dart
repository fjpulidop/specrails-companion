import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/inbox_models.dart';

import 'inbox_test_support.dart';

void main() {
  group('InboxItem.fromJson', () {
    test('reads the gateway row with its safe actions and identities', () {
      final item = InboxItem.fromJson({
        'id': 'p1:failed:r1',
        'projectId': 'p1',
        'projectName': 'Shop',
        'kind': 'failed',
        'title': 'Implement · #4',
        'detail': 'failed',
        'at': '2026-10-25T10:00:00.000Z',
        'version': 'completed:failed::tests_failed:high',
        'action': 'open-run',
        'subjectId': 'r1',
        'diagnosis': {'kind': 'tests_failed', 'confidence': 'high', 'phase': 'test', 'rounds': 2, 'detail': 'x', 'remedies': ['retry']},
        'companion': {
          'actions': [
            {'id': 'retry', 'tier': 'ai-spawn', 'enabled': true},
            {'id': 'merge', 'tier': 'x', 'enabled': true},
          ],
          'sourceId': 'run:r1',
          'railIndex': 2,
        },
      })!;
      expect(item.kind, InboxKind.failed);
      expect(item.actions.map((a) => a.id), [InboxActionId.retry], reason: 'an unknown action is never offered');
      expect(item.primary!.enabled, isTrue);
      expect(item.sourceId, 'run:r1');
      expect(item.railIndex, 2);
      expect(item.diagnosis!.kind, 'tests_failed');
      expect(item.diagnosis!.confident, isTrue);
      expect(item.diagnosis!.rounds, 2);
      expect(item.at.toUtc(), DateTime.utc(2026, 10, 25, 10));
    });

    test('a disabled tier is kept so the button can explain itself', () {
      final item = InboxItem.fromJson({
        'id': 'a', 'projectId': 'p', 'kind': 'question', 'title': 't', 'at': 'x', 'version': 'v',
        'companion': {'actions': [{'id': 'answer', 'enabled': false}], 'runId': 'r'},
      })!;
      expect(item.primary!.enabled, isFalse);
    });

    test('is tolerant: unknown kinds, missing fields and junk never throw', () {
      expect(InboxItem.fromJson('nope'), isNull);
      expect(InboxItem.fromJson({'id': 1}), isNull);
      final item = InboxItem.fromJson({'id': 'a', 'projectId': 'p', 'kind': 'from-the-future'})!;
      expect(item.kind, InboxKind.other);
      expect(item.title, 'a');
      expect(item.actions, isEmpty);
      expect(item.primary, isNull);
      expect(item.projectName, 'p');
    });

    test('a spend-cap row is flagged: raising it stays on Desktop', () {
      final item = InboxItem.fromJson({'id': 'a', 'projectId': 'p', 'kind': 'budget', 'action': 'raise-cap', 'companion': {'actions': []}})!;
      expect(item.isCap, isTrue);
      expect(item.primary, isNull);
    });
  });

  group('InboxSnapshot', () {
    test('skips malformed rows and survives a non-map body', () {
      final snap = InboxSnapshot.fromJson({
        'items': [
          {'id': 'a', 'projectId': 'p', 'kind': 'review'},
          7,
          {'id': 'b'},
        ],
        'generatedAt': '2026-10-25T10:00:00Z',
      });
      expect(snap.items.map((i) => i.id), ['a']);
      expect(InboxSnapshot.fromJson(null).items, isEmpty);
      expect(InboxSnapshot.fromJson({'items': 'x'}).items, isEmpty);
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
