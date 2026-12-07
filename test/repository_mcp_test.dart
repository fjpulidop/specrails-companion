import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

/// Answers MCP calls with canned v2 envelopes and records them.
class FakeMcp extends McpClient {
  final Map<String, dynamic> Function(String tool, Map<String, dynamic> args) handler;
  final calls = <Map<String, dynamic>>[];
  FakeMcp(this.handler) : super(RpcChannel((_) {}), language: () => 'en');
  @override
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) => call(tool, args);
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    return McpEnvelope.fromJson({'v': 2, 'summary': 'ok', 'ok': true, ...handler(tool, args)}, tool: tool);
  }
}

DesktopRepository repoWith(FakeMcp mcp) => DesktopRepository(RpcChannel((_) {}), mcp: mcp);

void main() {
  test('refId reads the last segment of a ref, percent-decoded', () {
    expect(refId('spec:shop/12'), '12');
    expect(refId('run:shop/a%2Fb'), 'a/b');
    expect(refId('mission:c1'), 'c1');
    expect(refId('loop:factory:implement'), 'factory:implement');
    expect(refId('3f2a-uuid'), '3f2a-uuid');
    expect(refNumber('spec:shop/7'), 7);
  });

  test('projects: every page, providers narrowed to the phone\'s engines, repository names', () async {
    final mcp = FakeMcp((tool, args) => args['cursor'] == null
        ? {
            'data': {
              'items': [
                {'ref': 'project:shop', 'id': 'p1', 'slug': 'shop', 'name': 'Shop', 'providers': ['claude', 'gemini'], 'repositories': [{'ref': 'repository:shop/r1', 'id': 'r1', 'name': 'web'}]},
              ],
            },
            'page': {'cursor': 'c2', 'truncated': true},
          }
        : {
            'data': {
              'items': [
                {'ref': 'project:blog', 'id': 'p2', 'slug': 'blog', 'name': 'Blog', 'providers': ['codex']},
              ],
            },
            'page': {'cursor': null},
          });
    final projects = await repoWith(mcp).listProjects();
    expect(projects.map((p) => (p.id, p.slug, p.name)), [('p1', 'shop', 'Shop'), ('p2', 'blog', 'Blog')]);
    expect(projects.first.providers, ['claude']);
    expect(projects.first.repositoryNames, ['web']);
    expect(mcp.calls.first, containsPair('view', 'detail'));
    expect(mcp.calls.last, containsPair('cursor', 'c2'));
  });

  test('specs: every status, paged by cursor, mapped without a body', () async {
    final mcp = FakeMcp((tool, args) => {
          'data': {
            'items': [
              if (args['cursor'] == null)
                {'ref': 'spec:shop/12', 'id': 12, 'title': 'Dark mode', 'status': 'todo', 'priority': 'high', 'labels': ['ux'], 'repositories': ['r1'], 'source': 'flow', 'flow': 'active', 'updated': '2026-12-06 10:00'}
              else
                {'ref': 'spec:shop/14', 'title': 'Rate limit', 'status': 'done'},
            ],
          },
          'page': {'cursor': args['cursor'] == null ? 'next' : null},
        });
    final tickets = await repoWith(mcp).tickets('p1');
    expect(mcp.calls.first, containsPair('filter', {'status': 'all'}));
    expect(mcp.calls.first, containsPair('limit', 100));
    expect(tickets, hasLength(2));
    final t = tickets.first;
    expect((t.id, t.title, t.status, t.priority, t.source, t.inFlow, t.description), (12, 'Dark mode', 'todo', 'high', 'flow', true, ''));
    expect(t.labels, ['ux']);
    expect(t.repositoryIds, ['r1']);
    expect(tickets.last.id, 14);
  });

  test('a failed read is an error, not an empty list', () async {
    final mcp = FakeMcp((tool, args) => {'ok': false, 'error': {'code': 'offline', 'message': 'Desktop is unreachable.'}});
    expect(repoWith(mcp).tickets('p1'), throwsException);
    expect(repoWith(mcp).jobs('p1'), throwsException);
  });

  test('runs list: the raw job status, the command and the duration', () async {
    final mcp = FakeMcp((tool, args) => {
          'data': {
            'items': [
              {'ref': 'run:shop/j1', 'title': '#12 Dark mode', 'status': 'succeeded', 'jobStatus': 'completed', 'command': '/specrails:implement #12', 'durationMs': 60000, 'provider': 'claude', 'model': 'sonnet', 'costUsd': 1.5, 'startedAt': '2026-12-06T10:00:00Z'},
              {'ref': 'run:shop/j2', 'title': 'loop: Implement', 'status': 'needs_you'},
            ],
          },
        });
    final jobs = await repoWith(mcp).jobs('p1');
    expect((jobs.first.id, jobs.first.status, jobs.first.command, jobs.first.durationMs, jobs.first.costUsd, jobs.first.model), ('j1', 'completed', '/specrails:implement #12', 60000, 1.5, 'sonnet'));
    // An older Desktop without jobStatus: the v2 word maps back.
    expect((jobs.last.status, jobs.last.command), ('running', 'loop: Implement'));
  });

  test('a run\'s detail: the run and its whole log from the transcript, earlier pages first', () async {
    final mcp = FakeMcp((tool, args) => args['cursor'] == null
        ? {
            'data': {
              'ref': 'run:shop/r1', 'title': 'Implement', 'kind': 'loop', 'jobStatus': 'failed', 'command': 'loop: Implement', 'numTurns': 12, 'provider': 'codex', 'model': 'gpt-5.5',
              'failure': {'kind': 'tests_failed', 'detail': '2 tests failed', 'step': 'build'},
              'transcript': {'total': 6, 'from': 3, 'next': 'older', 'items': [
                {'seq': 3, 'type': 'loop_step', 'payload': {'index': 1, 'title': 'build'}},
                {'seq': 4, 'type': 'assistant', 'text': 'Two tests fail.\nLooking at them.'},
                {'seq': 5, 'type': 'loop_step_end', 'payload': {'index': 1, 'status': 'failed', 'durationMs': 9000}},
              ]},
            },
          }
        : {
            'data': {
              'transcript': {'total': 6, 'from': 0, 'next': null, 'items': [
                {'seq': 0, 'type': 'loop_step', 'payload': {'index': 0, 'title': 'plan'}},
                {'seq': 1, 'type': 'log', 'text': 'planning'},
                {'seq': 2, 'type': 'loop_step_end', 'payload': {'index': 0, 'status': 'ok'}},
              ]},
            },
          });
    final detail = await repoWith(mcp).jobDetail('p1', 'r1');
    expect(mcp.calls.first['fields'], ['transcript']);
    expect(mcp.calls.last['cursor'], 'older');
    expect(mcp.calls, hasLength(2));
    final job = detail.job!;
    expect((job.id, job.status, job.numTurns, job.model, job.failureDiagnosis?['phase']), ('r1', 'failed', 12, 'gpt-5.5', 'build'));
    expect(detail.events.map((e) => e.seq), [0, 1, 2, 3, 4, 5]);
    expect(detail.events[4].text, 'Two tests fail.\nLooking at them.');
    expect(detail.events.last.payload, {'index': 1, 'status': 'failed', 'durationMs': 9000});
    expect(detail.earlier, 0);
  });

  test('queue: raw statuses, the active run and pause/resume through runs(queue)', () async {
    final mcp = FakeMcp((tool, args) => {
          'data': {
            'paused': true,
            'active': 'run:shop/j1',
            'items': [{'ref': 'run:shop/j1', 'title': '/specrails:implement #1', 'status': 'running', 'position': null}],
          },
        });
    final repo = repoWith(mcp);
    final queue = await repo.queue('p1');
    expect((queue.paused, queue.activeJobId, queue.jobs.single.status, queue.jobs.single.command), (true, 'j1', 'running', '/specrails:implement #1'));
    expect(await repo.pauseQueue('p1'), isTrue);
    expect(mcp.calls.last, containsPair('options', {'op': 'pause'}));
  });

  test('spend: totals, rates and breakdowns from insights(spend, detail), narrowed by provider', () async {
    final mcp = FakeMcp((tool, args) => {
          'data': {
            'usd': 5.0, 'runs': 4, 'tokens': 9000, 'failureRate': 0.25, 'avgCostPerRunUsd': 1.25,
            'previous': {'usd': 2, 'deltaPct': 150},
            'byModel': [{'provider': 'codex', 'model': 'gpt-5.5', 'usd': 5, 'runs': 4}],
            'bySurface': [{'surface': 'job', 'usd': 5, 'runs': 4}],
            'timeline': [{'date': '2026-12-01', 'usd': 5}],
          },
        });
    final s = await repoWith(mcp).spending('p1', provider: 'codex', period: '7d');
    expect(mcp.calls.single, containsPair('since', '7d'));
    expect(mcp.calls.single, containsPair('options', {'provider': 'codex'}));
    expect((s.totalCostUsd, s.totalRuns, s.totalTokens, s.failureRate, s.avgCostPerRun, s.deltaPct), (5.0, 4, 9000, 0.25, 1.25, 150.0));
    expect((s.byModel.single.surface, s.byModel.single.count), ('gpt-5.5', 4));
    expect((s.bySurface.single.surface, s.bySurface.single.costUsd), ('job', 5.0));
    expect((s.daily.single.date, s.daily.single.costUsd), ('2026-12-01', 5.0));
  });

  test('Add Spec model: the project\'s engines (primary first), then its spec model for that engine', () async {
    final mcp = FakeMcp((tool, args) => tool == 'specrails_projects'
        ? {'data': {'id': 'p1', 'provider': 'codex', 'providers': ['claude', 'codex', 'gemini']}}
        : {
            'data': {'provider': args['provider'], 'defaultModel': 'x', 'specModel': 'opus', 'specModels': [{'value': 'sonnet', 'label': 'Sonnet'}, {'value': 'opus', 'label': 'Opus'}]},
          });
    final info = await repoWith(mcp).defaultSpecModel('p1');
    expect(info.providers, ['codex', 'claude']);
    expect(mcp.calls.last, containsPair('provider', 'codex'));
    expect(mcp.calls.last, containsPair('project', 'p1'));
    expect(info.model, 'opus');
    expect(info.allowed.map((m) => m.value), ['sonnet', 'opus']);
  });

  test('spec and rail actions: update, trash, configure, rename (or reset), stop a rail or a run', () async {
    final mcp = FakeMcp((tool, args) => {'data': {'index': 3}});
    final repo = repoWith(mcp);
    await repo.patchTicket('p1', 12, status: 'done');
    expect(mcp.calls.last, {'tool': 'specrails_specs', 'action': 'update', 'project': 'p1', 'ref': '12', 'patch': {'status': 'done'}});
    await repo.deleteTicket('p1', 12);
    expect(mcp.calls.last, containsPair('action', 'delete'));
    await repo.setRailTickets('p1', 1, [4, 5]);
    expect(mcp.calls.last, {'tool': 'specrails_rails', 'action': 'configure', 'project': 'p1', 'rail': 1, 'config': {'specIds': [4, 5]}});
    await repo.setRailEngine('p1', 1, null);
    expect(mcp.calls.last['config'], {'engine': null});
    await repo.setRailName('p1', 1, 'Docs');
    expect(mcp.calls.last, containsPair('action', 'rename'));
    await repo.setRailName('p1', 1, '');
    expect(mcp.calls.last['config'], {'name': null});
    await repo.stopRail('p1', 2);
    expect(mcp.calls.last, {'tool': 'specrails_runs', 'action': 'stop', 'project': 'p1', 'ref': 'rail:2'});
    await repo.cancelJob('p1', 'j1');
    expect(mcp.calls.last, {'tool': 'specrails_runs', 'action': 'stop', 'project': 'p1', 'ref': 'j1'});
    expect(await repo.createRail('p1', name: 'New'), 3);
  });

  test('raw and draft specs go through specs(create); a refusal carries Desktop\'s words', () async {
    final mcp = FakeMcp((tool, args) => args['mode'] == 'verbatim'
        ? {'data': {'ref': 'spec:shop/20'}}
        : {'ok': false, 'error': {'code': 'invalid_input', 'message': 'title is required.'}});
    final repo = repoWith(mcp);
    expect((await repo.rawSpec('p1', 'Fix the badge')).ok, isTrue);
    expect(mcp.calls.last, containsPair('mode', 'verbatim'));
    final draft = await repo.commitFromDraft('p1', conversationId: 'c1', title: 'T', description: 'D', labels: ['ux'], acceptanceCriteria: ['works']);
    expect(draft.ok, isFalse);
    expect(draft.error, 'title is required.');
    expect(mcp.calls.last, containsPair('options', {'conversationId': 'c1', 'priority': 'medium', 'labels': ['ux'], 'criteria': ['works']}));
  });

  test('costly actions are offers: a rail launch for a mission, a spec request with its scope', () {
    final launch = railLaunchOffer('p1', 2, label: 'Launch rail', mode: 'implement', provider: 'codex', loopId: 'l1', targetPr: 7, mission: 'c1');
    expect(launch.tool, 'specrails_runs');
    expect(launch.args, {
      'action': 'launch', 'project': 'p1', 'target': {'rail': 2}, 'provider': 'codex',
      'options': {'mode': 'implement', 'loopId': 'l1', 'targetPr': 7, 'mission': 'mission:c1'},
    });
    final request = specRequestOffer('p1', 'Dark mode', label: 'Create spec', model: 'sonnet', scope: const ContextScope(specrails: true, contractRefine: true), engine: 'claude');
    expect(request.args['mode'], 'request');
    expect(request.args['options'], containsPair('waitMs', 0));
    expect(request.args['options'], containsPair('contractRefine', true));
    expect(request.args['options'], containsPair('aiEngine', 'claude'));
    final ran = launchedRuns(McpEnvelope.fromJson({'v': 2, 'ok': true, 'data': {'launched': [{'runs': ['run:shop/r5'], 'rail': 'rail:shop/2', 'delivery': 'delivery:shop/d9'}]}}));
    expect(ran.runIds, ['r5']);
    expect(ran.deliveryId, 'd9');
  });

  test('Explore: a chat is created, talked to and stopped through specrails_missions', () async {
    final mcp = FakeMcp((tool, args) => switch (args['action']) {
          'chat_create' => {'data': {'ref': 'chat:c-7', 'project': 'shop', 'kind': 'explore'}},
          _ => {'data': {'ref': 'chat:c-7'}},
        });
    final repo = repoWith(mcp);
    final created = await repo.createConversation('p1', model: 'sonnet', scope: const ContextScope(specrails: true), engine: 'claude');
    expect(created, (id: 'c-7', error: null));
    expect(mcp.calls.last, {
      'tool': 'specrails_missions',
      'action': 'chat_create',
      'project': 'p1',
      'model': 'sonnet',
      'provider': 'claude',
      'options': {'kind': 'explore', 'contextScope': const ContextScope(specrails: true).toJson()},
    });
    // The reply streams over the event channel: the send does not wait for it.
    expect(await repo.sendMessage('p1', 'c-7', 'How does login work?'), (ok: true, error: null));
    expect(mcp.calls.last, {'tool': 'specrails_missions', 'action': 'chat_send', 'project': 'p1', 'ref': 'chat:c-7', 'message': 'How does login work?', 'options': {'lightweight': true, 'waitMs': 0}});
    await repo.interruptStream('p1', 'c-7');
    expect(mcp.calls.last, {'tool': 'specrails_missions', 'action': 'chat_abort', 'project': 'p1', 'ref': 'chat:c-7'});
  });

  test('Explore: Desktop\'s refusal reaches the screen as its words', () async {
    final repo = repoWith(FakeMcp((_, _) => {'ok': false, 'summary': 'specrails_missions(chat_send): The AI-spawn tier is off.', 'error': {'code': 'unauthorized', 'message': 'The AI-spawn tier is off.'}}));
    final sent = await repo.sendMessage('p1', 'c-7', 'hi');
    expect(sent.ok, isFalse);
    expect(sent.error, tierDisabledMessage);
    final created = await repo.createConversation('p1', model: 'sonnet', scope: const ContextScope());
    expect(created.id, isNull);
  });
}
