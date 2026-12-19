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

  static const _demoRules = {
    'machine': {'strict': true, 'allow': []},
    'keepTheBar': true,
    'budget': {'minutes': 240, 'spendUsd': null},
    'personOnly': {'provided': []},
    'noProgress': {'warnAt': 3, 'stopAt': 6},
    'specrailsFailure': {'retries': 1},
  };

  /// The sample project's Specs as Desktop answers them (`options.op: "state"`).
  static const List<Map<String, Object?>> _specs = [
    {
      'ref': 'spec:demo/14',
      'record': {
        'id': 14,
        'state': 'intent',
        'title': 'Rate-limit the password reset endpoint',
        'problem': 'Nothing stops someone from asking for password resets over and over.',
        'outcome': 'The password reset endpoint turns away an address that asks too often.',
        'conversationId': 'demo-review',
        'criteria': [
          {'id': 'C1', 'text': 'A sixth request within 15 minutes from one address answers 429 with a Retry-After header.', 'kind': 'checkable', 'accepted': true, 'proposedBy': 'person'},
          {'id': 'C2', 'text': 'Limited attempts are logged.', 'kind': 'checkable', 'accepted': false, 'proposedBy': 'agent'},
          {'id': 'C3', 'text': 'The message a limited person reads is clear and kind.', 'kind': 'judgement', 'accepted': true, 'proposedBy': 'person'},
        ],
        'constraints': ['No new dependency.'],
        'outOfScope': ['The login endpoint.'],
        'openQuestions': [
          {'question': 'Does the limit count per address or per account?'},
        ],
        'marks': [
          {'id': 'M1', 'about': 'criterion', 'criterionId': 'C2', 'text': '"Logged" does not say where one would look to see it.', 'suggestion': 'Each limited attempt adds a line with its address to the security log.', 'state': 'open'},
        ],
        'readerSeen': {'body': 'demo', 'criteria': {}},
      },
      'summary': {
        'id': 14,
        'ref': 'spec:demo/14',
        'state': 'intent',
        'conversationId': 'demo-review',
        'title': 'Rate-limit the password reset endpoint',
        'criteria': {'total': 3, 'accepted': 2, 'proven': 0, 'judgement': 1},
        'decisions': 0,
        'amendments': {'applied': 0, 'pending': 0},
        'marks': 1,
        'findings': {'open': 0, 'blocking': 0},
      },
      'rules': _demoRules,
      'gaps': [],
      'supervisor': {'log': []},
      'delivering': false,
      'unread': true,
    },
    {
      'ref': 'spec:demo/15',
      'record': {
        'id': 15,
        'state': 'building',
        'mode': 'alone',
        'title': 'Fix cart badge not updating after checkout',
        'problem': 'After a checkout the cart badge keeps the old count until a reload.',
        'outcome': 'The badge shows the right count as soon as an order completes.',
        'conversationId': 'demo-mission',
        'criteria': [
          {'id': 'C1', 'text': 'After a successful checkout the badge shows 0 without reloading.', 'kind': 'checkable', 'accepted': true, 'proposedBy': 'person'},
          {'id': 'C2', 'text': 'Adding an item afterwards shows 1.', 'kind': 'checkable', 'accepted': true, 'proposedBy': 'person'},
          {'id': 'C3', 'text': 'The badge does not flicker while the order completes.', 'kind': 'checkable', 'accepted': true, 'proposedBy': 'agent'},
          {'id': 'C4', 'text': 'It still looks right on a narrow phone.', 'kind': 'judgement', 'accepted': true, 'proposedBy': 'person'},
        ],
        'decisions': [
          {'id': 'D1', 'text': 'The cart is read again on the order.completed event, not on a timer.', 'reason': 'It is the event the checkout already sends.', 'by': 'agent'},
        ],
        'amendments': [],
        'proofs': [
          {'criterionId': 'C1', 'kind': 'test', 'command': {'command': 'npm', 'args': ['test', '--', 'cart-badge']}, 'passedOn': 'demo-hash'},
          {'criterionId': 'C2', 'kind': 'test', 'command': {'command': 'npm', 'args': ['test', '--', 'cart-badge']}, 'passedOn': 'demo-hash'},
        ],
        'findings': [],
        'reviews': [],
      },
      'summary': {
        'id': 15,
        'ref': 'spec:demo/15',
        'state': 'building',
        'mode': 'alone',
        'conversationId': 'demo-mission',
        'title': 'Fix cart badge not updating after checkout',
        'criteria': {'total': 4, 'accepted': 4, 'proven': 2, 'judgement': 1},
        'decisions': 1,
        'amendments': {'applied': 0, 'pending': 0},
        'marks': 0,
        'findings': {'open': 0, 'blocking': 0},
      },
      'rules': _demoRules,
      'candidateHash': 'demo-hash',
      'gaps': [
        {'kind': 'proof', 'text': 'C3 has no proof yet.', 'refs': ['C3']},
        {'kind': 'review', 'text': 'It has not been reviewed yet.'},
      ],
      'usage': {'workedMs': 1080000, 'spentUsd': 1.12, 'turns': 4, 'turnLive': true},
      'lastVerification': {
        'status': 'passed',
        'deliverable': false,
        'at': '2026-12-06T09:18:00Z',
        'candidateHash': 'demo-hash',
        'checks': [
          {'criterion': 'C1', 'kind': 'proof', 'command': 'npm test -- cart-badge', 'repository': 'web', 'class': 'passed'},
          {'kind': 'check', 'command': 'npm run typecheck', 'repository': 'web', 'class': 'passed'},
          {'kind': 'check', 'command': 'npm run lint', 'repository': 'web', 'class': 'preexisting', 'detail': 'Two unused imports in src/legacy/report.ts.'},
        ],
      },
      'standing': 'working',
      'supervisor': {
        'log': [
          {'at': '2026-12-06T09:00:00Z', 'code': 'started'},
          {'at': '2026-12-06T09:12:00Z', 'code': 'continued'},
        ],
      },
      'workspace': {
        'repositories': [
          {'id': 'web', 'name': 'web', 'branch': 'feat/15-fix-cart-badge-after-checkout'},
        ],
      },
      'delivering': false,
    },
    {
      'ref': 'spec:demo/19',
      'record': {
        'id': 19,
        'state': 'stopped',
        'mode': 'alone',
        'title': 'Redesign the onboarding checklist',
        'problem': 'The onboarding list is static and forgets what was done.',
        'outcome': 'A checklist that shows progress and remembers the steps already done.',
        'criteria': [
          {'id': 'C1', 'text': 'The checklist says how many steps are left.', 'kind': 'checkable', 'accepted': true, 'proposedBy': 'person'},
          {'id': 'C2', 'text': 'A step that was done stays ticked after closing and opening the app.', 'kind': 'checkable', 'accepted': true, 'proposedBy': 'person'},
        ],
        'decisions': [
          {'id': 'D1', 'text': 'Left with the steps remembered and the counter still to do.', 'reason': 'The limit ran out before the counter.', 'by': 'agent'},
        ],
        'proofs': [
          {'criterionId': 'C2', 'kind': 'test', 'command': {'command': 'npm', 'args': ['test', '--', 'onboarding']}},
        ],
        'stop': {'rule': 'budget', 'reason': 'The limit ran out.', 'at': '2026-12-05T18:02:00Z'},
      },
      'summary': {
        'id': 19,
        'ref': 'spec:demo/19',
        'state': 'stopped',
        'mode': 'alone',
        'title': 'Redesign the onboarding checklist',
        'criteria': {'total': 2, 'accepted': 2, 'proven': 1, 'judgement': 0},
        'decisions': 1,
        'amendments': {'applied': 0, 'pending': 0},
        'marks': 0,
        'findings': {'open': 0, 'blocking': 0},
        'stop': {'rule': 'budget', 'reason': 'The limit ran out.', 'at': '2026-12-05T18:02:00Z'},
      },
      'rules': {
        'machine': {'strict': true, 'allow': []},
        'keepTheBar': true,
        'budget': {'minutes': 60, 'spendUsd': 5},
        'personOnly': {'provided': []},
        'noProgress': {'warnAt': 3, 'stopAt': 6},
        'specrailsFailure': {'retries': 1},
      },
      'gaps': [
        {'kind': 'proof', 'text': 'C1 has no proof yet.', 'refs': ['C1']},
        {'kind': 'verification', 'text': 'The content is not verified.'},
        {'kind': 'review', 'text': 'It has not been reviewed yet.'},
      ],
      'usage': {'workedMs': 3600000, 'spentUsd': 3.4, 'turns': 9, 'turnLive': false},
      'standing': 'stopped',
      'supervisor': {
        'log': [
          {'at': '2026-12-05T17:00:00Z', 'code': 'started'},
          {'at': '2026-12-05T17:48:00Z', 'code': 'warned-budget'},
          {'at': '2026-12-05T18:02:00Z', 'code': 'stopped'},
        ],
      },
      'delivering': false,
    },
    {
      'ref': 'spec:demo/12',
      'record': {
        'id': 12,
        'state': 'saved',
        'title': 'Add dark mode toggle to the settings page',
        'problem': 'The app is bright at night.',
        'outcome': 'Settings has a switch that turns the whole app dark, and it is remembered.',
        'criteria': [
          {'id': 'C1', 'text': 'Settings shows a "Dark mode" switch.', 'kind': 'checkable', 'accepted': true, 'proposedBy': 'person'},
          {'id': 'C2', 'text': 'The choice is still there after closing and opening the app.', 'kind': 'checkable', 'accepted': true, 'proposedBy': 'person'},
        ],
        'readerSeen': {'body': 'demo', 'criteria': {}},
      },
      'summary': {
        'id': 12,
        'ref': 'spec:demo/12',
        'state': 'saved',
        'title': 'Add dark mode toggle to the settings page',
        'criteria': {'total': 2, 'accepted': 2, 'proven': 0, 'judgement': 0},
        'decisions': 0,
        'amendments': {'applied': 0, 'pending': 0},
        'marks': 0,
        'findings': {'open': 0, 'blocking': 0},
      },
      'rules': _demoRules,
      'gaps': [],
      'supervisor': {'log': []},
      'delivering': false,
    },
  ];

  /// One chain in the sample project: the Spec on a rail, and the saved one that waits for it.
  static const _demoChains = [
    {
      'id': 'K1',
      'name': 'Milestone 2',
      'state': 'running',
      'standing': 'working',
      'total': 2,
      'done': 0,
      'current': 15,
      'branch': 'feat/milestone-2',
      'members': [
        {'id': 15, 'ref': 'spec:demo/15', 'title': 'Fix cart badge not updating after checkout', 'state': 'building', 'mode': 'alone', 'conversationId': 'demo-mission', 'criteria': {'total': 4, 'proven': 2}, 'finished': false},
        {'id': 12, 'ref': 'spec:demo/12', 'title': 'Add dark mode toggle to the settings page', 'state': 'saved', 'criteria': {'total': 2, 'proven': 0}, 'finished': false, 'waitsFor': 15},
      ],
    },
  ];

  static const _demoRails = [
    {
      'id': 15,
      'ref': 'spec:demo/15',
      'title': 'Fix cart badge not updating after checkout',
      'standing': 'working',
      'conversationId': 'demo-mission',
      'workedMs': 1080000,
      'spentUsd': 1.12,
      'limit': {'minutes': 240, 'spendUsd': null},
      'criteria': {'total': 4, 'proven': 2},
      'last': {'at': '2026-12-06T09:12:00Z', 'code': 'continued'},
    },
    {
      'id': 19,
      'ref': 'spec:demo/19',
      'title': 'Redesign the onboarding checklist',
      'standing': 'stopped',
      'stop': {'rule': 'budget', 'reason': 'The limit ran out.', 'at': '2026-12-05T18:02:00Z'},
      'workedMs': 3600000,
      'spentUsd': 3.4,
      'limit': {'minutes': 60, 'spendUsd': 5},
      'criteria': {'total': 2, 'proven': 1},
      'last': {'at': '2026-12-05T18:02:00Z', 'code': 'stopped'},
    },
  ];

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
    // The Spec of a card: the sample project's Specs, their state and its rails.
    if (tool == 'specrails_specs' && action == 'record') {
      final options = args['options'] is Map ? args['options'] as Map : const {};
      final data = switch (options['op']) {
        'summaries' => {
          'records': [
            for (final spec in _specs)
              if (options['conversation'] == null || (spec['summary'] as Map)['conversationId'] == options['conversation']) spec['summary'],
          ],
        },
        'rails' => {'rails': _demoRails, 'capacity': 2},
        'chains' => {'chains': _demoChains},
        'state' || null => _specs.where((spec) => '${(spec['record'] as Map)['id']}' == '${args['ref']}'.split('/').last).firstOrNull,
        _ => null,
      };
      if (data == null) return McpEnvelope.failure(options['op'] == 'state' || options['op'] == null ? 'not_found' : 'demo', options['op'] == 'state' || options['op'] == null ? 'This spec has no record.' : demoNotice);
      return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'Spec.', 'data': data});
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
