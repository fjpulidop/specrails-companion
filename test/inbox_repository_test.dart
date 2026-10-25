import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

/// A repository over an RPC channel whose "desktop" answers from [reply].
class _Wire {
  final frames = <Map<String, dynamic>>[];
  late final RpcChannel rpc;
  late final DesktopRepository repo;
  int status = 200;
  Object? json = <String, dynamic>{};

  _Wire() {
    rpc = RpcChannel((frame) {
      frames.add(frame);
      scheduleMicrotask(() => rpc.complete({'id': frame['id'], 'status': status, 'json': json}));
    });
    repo = DesktopRepository(rpc);
  }

  Map<String, dynamic> get last => frames.last;
}

void main() {
  test('inbox reads GET /v1/inbox (never the persistent read cache) and parses safe actions', () async {
    final w = _Wire()
      ..json = {
        'items': [
          {
            'id': 'p1:question:r1', 'projectId': 'p1', 'projectName': 'P', 'kind': 'question', 'title': 'T', 'at': '2026-10-25T10:00:00Z', 'version': 'v',
            'companion': {'actions': [{'id': 'answer', 'enabled': true}], 'runId': 'r1'},
          }
        ],
        'generatedAt': '2026-10-25T10:00:00Z',
      };
    final snap = await w.repo.inbox();
    expect(w.last['method'], 'GET');
    expect(w.last['path'], '/v1/inbox');
    expect(snap.items.single.primary!.id, InboxActionId.answer);
  });

  test('a failed read throws so the screen shows an error instead of an empty inbox', () async {
    final w = _Wire()..status = 502;
    await expectLater(w.repo.inbox(), throwsException);
  });

  test('inboxQuestion returns the pending question, or null when none waits', () async {
    final w = _Wire()..json = {'pending': true, 'question': 'Which DB?'};
    expect(await w.repo.inboxQuestion('p 1', 'r1'), 'Which DB?');
    expect(w.last['path'], '/v1/projects/p%201/inbox/runs/r1/question');
    w.json = {'pending': false};
    expect(await w.repo.inboxQuestion('p1', 'r1'), isNull);
  });

  test('answer, resume, retry and create-pr post to the narrow gateway routes', () async {
    final w = _Wire();
    expect(await w.repo.answerQuestion('p1', 'r1', 'SQLite'), isA<InboxDone>());
    expect([w.last['method'], w.last['path'], w.last['body']], ['POST', '/v1/projects/p1/inbox/answer', {'runId': 'r1', 'answer': 'SQLite'}]);

    await w.repo.resumeRun('p1', 'r1');
    expect([w.last['path'], w.last['body']], ['/v1/projects/p1/inbox/resume', {'runId': 'r1'}]);
    await w.repo.resumeRun('p1', 'r1', ignoreCap: true);
    expect(w.last['body'], {'runId': 'r1', 'runCap': 'ignore'});
    await w.repo.resumeRun('p1', 'r1', raiseTo: 7.5);
    expect(w.last['body'], {'runId': 'r1', 'runCapUsd': 7.5});

    await w.repo.retryRun('p1', 'run:r1', 2);
    expect([w.last['path'], w.last['body']], ['/v1/projects/p1/inbox/retry', {'sourceId': 'run:r1', 'railIndex': 2}]);

    w.json = {'ok': true, 'prUrl': 'https://github.com/x/y/pull/9'};
    final done = await w.repo.createDraftPr('p1', 'd1') as InboxDone;
    expect(done.prUrl, 'https://github.com/x/y/pull/9');
    expect([w.last['path'], w.last['body']], ['/v1/projects/p1/inbox/create-pr', {'prDeliveryId': 'd1', 'expectedDecision': 'on_review'}]);
  });

  group('outcomes', () {
    test('a turned-off tier', () async {
      final w = _Wire()..status = 403..json = {'error': 'tier_disabled', 'tier': 'write'};
      expect(await w.repo.answerQuestion('p1', 'r1', 'x'), isA<InboxTierOff>());
    });

    test('a run held at its cost cap carries the figures for the Continue / Raise choice', () async {
      final w = _Wire()..status = 409..json = {'error': 'daily_budget_exceeded', 'period': 'run', 'budgetUsd': 5, 'spentUsd': 5.4};
      final out = await w.repo.resumeRun('p1', 'r1') as InboxOverBudget;
      expect(out.isRunCap, isTrue);
      expect(out.spentUsd, 5.4);
      expect(out.budgetUsd, 5.0);
    });

    test('state that moved on Desktop is stale, not an error', () async {
      final w = _Wire()..status = 409..json = {'error': 'no_pending_question'};
      expect(await w.repo.answerQuestion('p1', 'r1', 'x'), isA<InboxStale>());
      w.json = {'error': 'relaunch_source_stale'};
      expect(await w.repo.retryRun('p1', 'd1', 0), isA<InboxStale>());
      w.status = 404;
      w.json = {'error': 'Definition run not found'};
      expect(await w.repo.resumeRun('p1', 'r1'), isA<InboxStale>());
    });

    test('offline and server errors fail with a detail', () async {
      final w = _Wire()..status = 0..json = {'error': 'offline'};
      expect((await w.repo.retryRun('p1', 'd1', 0) as InboxFailed).detail, 'offline');
      w.status = 500;
      w.json = {'error': 'boom', 'detail': 'disk full'};
      expect((await w.repo.retryRun('p1', 'd1', 0) as InboxFailed).detail, 'disk full');
    });
  });
}
