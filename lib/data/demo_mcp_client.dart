import 'mcp_client.dart';
import 'rpc_channel.dart';

/// Demo stand-in for Desktop's MCP surface: one delivery waiting for review,
/// with a summary, changed files and a diff, so the review screens can be
/// explored without a Desktop. Decisions answer with the demo notice.
class DemoMcpClient extends McpClient {
  DemoMcpClient({required super.language}) : super(RpcChannel((_) {}));

  static const _ref = 'delivery:demo/d1';
  static const demoNotice = 'Demo · observation only. Pair Desktop to send messages or run actions.';

  static const _offers = [
    {
      'id': 'decide.create_pr',
      'label': 'Create the pull request',
      'tier': 'destructive',
      'needsConfirm': true,
      'effect': 'Opens a PR on the remote for review.',
      'call': {'tool': 'specrails_deliveries', 'args': {'action': 'decide', 'ref': _ref, 'decision': 'create_pr'}},
    },
    {
      'id': 'decide.request_changes',
      'label': 'Request changes',
      'tier': 'ai-spawn',
      'needsConfirm': true,
      'effect': 'Starts a new revision with your note.',
      'call': {'tool': 'specrails_deliveries', 'args': {'action': 'decide', 'ref': _ref, 'decision': 'request_changes'}},
    },
  ];

  static const _demoSettings = <String, Map<String, Object?>>{
    'general': {'values': {'prePrompt': 'Prefer small, reviewable changes. Keep the storefront accessible.', 'jiraPostClarifications': false, 'baselineOnTouch': true}},
    'agent_instructions': {'values': {'instructions': ''}, 'effective': 'global'},
    'runtime': {'values': {'enabled': true, 'approvalBeforeArchive': false}},
    'verification': {'values': {'verification': [{'label': 'Tests', 'command': 'npm test'}, {'label': 'Types', 'command': 'npm run typecheck'}], 'setup': []}},
    'subagents': {'values': {'allowSubagents': true}},
    'branch': {'values': {'integrationBranch': 'main'}, 'effectiveBranch': 'main'},
    'env': {'values': {'agentEnvMode': 'minimal', 'worktreeEnvFiles': false, 'worktreeEnvPassthrough': ['STRIPE_TEST_KEY', 'DATABASE_URL']}},
    'budget': {'values': {'dailyBudgetUsd': 20, 'weeklyBudgetUsd': null, 'monthlyBudgetUsd': 200, 'runCapUsd': 5, 'jobCostThresholdUsd': 2, 'reviewWipLimit': 3}},
    'telemetry': {'values': {'pipelineTelemetryEnabled': true, 'agentAuditRetentionDays': 30}},
    'guardrails': {'values': {'noSecretsInDiff': true, 'testsMustPass': true}},
  };

  static const _item = {
    'ref': _ref,
    'title': '#12 Checkout: totals with taxes',
    'specs': ['spec:demo/12'],
    'decision': 'on_review',
    'status': 'ready_for_review',
    'label': 'Ready for review',
    'needsYou': true,
    'createdAt': '2026-12-06 09:05:00',
    'updatedAt': '2026-12-06T09:20:00Z',
  };

  /// An earlier attempt at the same spec, whose implementation failed.
  static const _earlier = {
    'ref': 'delivery:demo/d-11',
    'title': '#12 Checkout: totals with taxes',
    'specs': ['spec:demo/12'],
    'decision': 'discarded',
    'status': 'discarded',
    'label': 'Discarded',
    'needsYou': false,
    'outcome': 'failed',
    'createdAt': '2026-12-05 17:40:00',
    'updatedAt': '2026-12-05T18:02:00Z',
  };

  /// Reads answer as calls do (no Desktop, nothing to cache).
  @override
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) => call(tool, args);

  /// Launches, spec generation and every other change answer with the demo
  /// notice (the screens show it where the action was made).
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    final action = args['action'];
    // Every mission (All missions), as Desktop lists them: working first.
    if (tool == 'specrails_missions' && action == 'list' && (args['filter'] is! Map || !(args['filter'] as Map).containsKey('project'))) {
      final filter = args['filter'] is Map ? args['filter'] as Map : const {};
      const all = [
        {'ref': 'mission:demo-mission', 'title': 'Checkout across web and API', 'project': 'demo-project', 'status': 'running'},
        {'ref': 'mission:demo-review', 'title': 'Review the accessibility spec', 'project': 'demo-project', 'status': 'idle', 'favorite': true},
      ];
      return McpEnvelope.fromJson({
        'v': 2,
        'ok': true,
        'summary': 'Missions.',
        'data': {
          'items': [
            // No archived samples; Favorites keeps the starred one.
            if (filter['archived'] != true)
              for (final m in all)
                if (filter['favorite'] != true || m['favorite'] == true) m,
          ],
        },
      });
    }
    // The menu's search over the sample missions and specs.
    if (action == 'search' && (tool == 'specrails_missions' || tool == 'specrails_specs')) {
      final q = '${args['query'] ?? ''}'.toLowerCase();
      final pool = tool == 'specrails_missions'
          ? const [
              {'ref': 'mission:demo-mission', 'title': 'Checkout across web and API', 'project': 'demo-project', 'status': 'running'},
              {'ref': 'mission:demo-review', 'title': 'Review the accessibility spec', 'project': 'demo-project', 'status': 'idle'},
            ]
          : const [
              {'ref': 'spec:demo/12', 'title': 'Add dark mode toggle to the settings page', 'status': 'todo'},
              {'ref': 'spec:demo/16', 'title': 'Add Apple Pay to the checkout flow', 'status': 'todo'},
              {'ref': 'spec:demo/21', 'title': 'Checkout: validate postal codes per country', 'status': 'done'},
            ];
      return McpEnvelope.fromJson({
        'v': 2,
        'ok': true,
        'summary': 'Search.',
        'data': {
          'items': [for (final item in pool) if ('${item['title']}'.toLowerCase().contains(q)) item],
        },
      });
    }
    // A project's settings, as Desktop would read them (changes stay demo-only).
    if (tool == 'specrails_settings' && action == 'get') {
      final wanted = args['options'] is Map && (args['options'] as Map)['sections'] is List ? ((args['options'] as Map)['sections'] as List).cast<Object>() : const <Object>[];
      return McpEnvelope.fromJson({
        'v': 2,
        'ok': true,
        'summary': 'Project settings.',
        'data': {
          'sections': {for (final s in wanted) if (_demoSettings.containsKey(s)) '$s': _demoSettings[s]},
        },
      });
    }
    // A project's trash, as Desktop lists it (restoring stays demo-only).
    if (action == 'trash' && (tool == 'specrails_missions' || tool == 'specrails_specs')) {
      final missions = tool == 'specrails_missions';
      return McpEnvelope.fromJson({
        'v': 2,
        'ok': true,
        'summary': 'Recently deleted.',
        'data': {
          'retentionDays': 30,
          'items': missions
              ? [{'ref': 'mission:demo-old', 'title': 'Try a new checkout layout', 'deleted': '2026-12-02T10:00Z', 'purgeAt': '2027-01-01T10:00Z'}]
              : [{'ref': 'spec:demo/15', 'title': 'Old promo banner', 'status': 'todo', 'deleted': '2026-12-03T09:00Z', 'purge': '2027-01-02T09:00Z'}],
        },
      });
    }
    // A spec's notes for its next launch.
    if (tool == 'specrails_specs' && action == 'get' && args['fields'] is List && (args['fields'] as List).contains('addenda')) {
      return McpEnvelope.fromJson({
        'v': 2,
        'ok': true,
        'summary': 'Spec.',
        'data': {
          'addenda': [
            {'ref': 'addendum:demo/16:n1', 'kind': 'change-request', 'status': 'open', 'body': 'Keep the existing card form as a fallback when Apple Pay is unavailable.'},
          ],
        },
      });
    }
    if (tool != 'specrails_deliveries' || action == 'decide') return McpEnvelope.failure('demo', demoNotice);
    if (action == 'list') {
      return McpEnvelope.fromJson({
        'v': 2,
        'ok': true,
        'summary': '2 deliveries; 1 waits for you.',
        'data': {
          'items': [_item, _earlier],
        },
      });
    }
    final fields = args['fields'] is List ? args['fields'] as List : const [];
    return McpEnvelope.fromJson({
      'v': 2,
      'ok': true,
      'summary': '#12: Ready for review.',
      'data': {
        ..._item,
        'specs': [
          {'ref': 'spec:demo/12', 'title': 'Checkout totals include taxes'},
        ],
        'base': 'main',
        'branch': 'specrails/rail-1-checkout-taxes',
        'loop': 'Implement',
        'review': {
          'variant': 'success',
          'counts': {'succeeded': 1, 'failed': 0, 'total': 1},
          'whatChanged': [
            {'spec': 12, 'text': 'Totals now add the tax rate of the shipping country.'},
          ],
          'checks': [
            {'code': 'filesChanged', 'values': {'files': 2, 'added': 18, 'removed': 3}},
            {'code': 'testFilesChanged', 'values': {'count': 1}},
            {'code': 'hostCommandPassed', 'values': {'label': 'npm test', 'exitCode': 0, 'seconds': 14}},
          ],
          'watch': [],
          'humanChecks': 1,
        },
        'mergePreview': {'status': 'clean', 'conflictFileCount': 0},
        if (fields.contains('changes'))
          'changes': {
            'available': true,
            'totals': {'files': 2, 'additions': 14, 'deletions': 3},
            'files': [
              {'path': 'src/checkout/totals.ts', 'status': 'modified', 'add': 9, 'del': 3},
              {'path': 'src/checkout/totals.test.ts', 'status': 'modified', 'add': 5, 'del': 0},
            ],
          },
        if (fields.contains('file_diff'))
          'file_diff': {
            'path': args['path'],
            'status': 'modified',
            'binary': false,
            'hunks': [
              {
                'header': '@@ -10,6 +10,12 @@',
                'text': ' export function total(lines: Line[], country: Country) {\n-  return lines.reduce((sum, l) => sum + l.price, 0)\n+  const rate = taxRate(country)\n+  return lines.reduce((sum, l) => sum + round(l.price * (1 + rate)), 0)\n }',
              },
            ],
          },
        if (fields.contains('ci'))
          'ci': {
            'fixAvailable': false,
            'prs': const [],
          },
      },
      'state': {'status': 'ready_for_review', 'label': 'Ready for review', 'offers': _offers, 'version': 'demo1'},
    });
  }
}
