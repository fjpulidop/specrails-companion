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
                {'ref': 'spec:shop/12', 'id': 12, 'title': 'Dark mode', 'status': 'todo', 'priority': 'high', 'labels': ['ux'], 'repositories': ['r1'], 'source': 'jira', 'updated': '2026-12-06 10:00'}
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
    expect((t.id, t.title, t.status, t.priority, t.source, t.description), (12, 'Dark mode', 'todo', 'high', 'jira', ''));
    expect(t.labels, ['ux']);
    expect(t.repositoryIds, ['r1']);
    expect(tickets.last.id, 14);
  });

  test('a failed read is an error, not an empty list', () async {
    final mcp = FakeMcp((tool, args) => {'ok': false, 'error': {'code': 'offline', 'message': 'Desktop is unreachable.'}});
    expect(repoWith(mcp).tickets('p1'), throwsException);
    expect(repoWith(mcp).listProjects(), throwsException);
  });

  test('spend: totals and breakdowns from insights(spend, detail), narrowed by provider', () async {
    final mcp = FakeMcp((tool, args) => {
          'data': {
            'usd': 5.0, 'estimatedUsd': 1.5, 'runs': 4, 'tokens': 9000,
            'previous': {'usd': 2, 'deltaPct': 150},
            'byModel': [{'provider': 'codex', 'model': 'gpt-5.5', 'usd': 5, 'runs': 4}],
            'byCategory': [{'category': 'missions', 'usd': 5, 'estimatedUsd': 1.5}],
            'timeline': [{'date': '2026-12-01', 'usd': 5}],
          },
        });
    final s = await repoWith(mcp).spending('p1', provider: 'codex', period: '7d');
    expect(mcp.calls.single, containsPair('since', '7d'));
    expect(mcp.calls.single, containsPair('options', {'provider': 'codex'}));
    expect((s.totalCostUsd, s.estimatedUsd, s.totalRuns, s.totalTokens, s.deltaPct), (5.0, 1.5, 4, 9000, 150.0));
    expect((s.byModel.single.surface, s.byModel.single.count), ('gpt-5.5', 4));
    expect((s.byCategory.single.surface, s.byCategory.single.costUsd), ('missions', 5.0));
    expect((s.daily.single.date, s.daily.single.costUsd), ('2026-12-01', 5.0));
  });

  test('spend: every day of the period, also when only the ones with something come', () async {
    final now = DateTime.now();
    String ago(int days) => DateTime(now.year, now.month, now.day - days).toIso8601String().substring(0, 10);
    Future<List<(String, double)>> told(String period, List<(String, double)> days) async {
      final mcp = FakeMcp((tool, args) => {
            'data': {'usd': 1, 'period': {'name': period}, 'timeline': [for (final (date, usd) in days) {'date': date, 'usd': usd}]},
          });
      return [for (final day in (await repoWith(mcp).spending('p1', period: '7d')).daily) (day.date, day.costUsd)];
    }

    expect(await told('7d', [(ago(5), 2), (ago(1), 3)]), [(ago(7), 0), (ago(6), 0), (ago(5), 2), (ago(4), 0), (ago(3), 0), (ago(2), 0), (ago(1), 3), (ago(0), 0)]);
    // All of them there, of a period without a number of days, or nothing at all: as it came.
    final all = [for (var i = 6; i >= 0; i--) (ago(i), i.toDouble())];
    expect(await told('7d', all), all);
    expect(await told('all', [(ago(40), 1)]), [(ago(40), 1)]);
    expect(await told('7d', []), isEmpty);
  });

  test('card actions: update, trash and restore through specs', () async {
    final mcp = FakeMcp((tool, args) => {'data': {'index': 3}});
    final repo = repoWith(mcp);
    await repo.patchTicket('p1', 12, status: 'done');
    expect(mcp.calls.last, {'tool': 'specrails_specs', 'action': 'update', 'project': 'p1', 'ref': '12', 'patch': {'status': 'done'}});
    expect(await repo.deleteTicket('p1', 12), isTrue);
    expect(mcp.calls.last, {'tool': 'specrails_specs', 'action': 'delete', 'project': 'p1', 'ref': '12'});
    expect(await repo.restoreTicket('p1', 12), isTrue);
    expect(mcp.calls.last, {'tool': 'specrails_specs', 'action': 'restore', 'project': 'p1', 'ref': '12'});
  });

  test('a provider\'s models and efforts for the mission pickers; the project\'s engines, primary first', () async {
    final mcp = FakeMcp((tool, args) => tool == 'specrails_projects'
        ? {'data': {'id': 'p1', 'provider': 'codex', 'providers': ['claude', 'codex', 'gemini']}}
        : {'data': {'provider': args['provider'], 'defaultModel': 'gpt-6', 'models': [{'value': 'gpt-6', 'label': 'GPT-6', 'efforts': ['low', 'high']}]}});
    final repo = repoWith(mcp);
    expect(await repo.projectProviders('p1'), ['codex', 'claude']);
    final catalog = await repo.providerModels('codex');
    expect(mcp.calls.last, {'tool': 'specrails_providers', 'action': 'models', 'provider': 'codex'});
    expect(catalog['models'], isNotEmpty);
  });
}
