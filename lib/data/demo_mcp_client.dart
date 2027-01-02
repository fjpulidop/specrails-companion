import 'demo_intents.dart';
import 'demo_schedule.dart';
import 'mcp_client.dart';
import 'rpc_channel.dart';

/// The demo's "Needs you" inbox, as `specrails_inbox(list, view: detail)`
/// answers it: a Spec its rail stopped at its limit, an Intent that asks
/// something, and a mission that lost its provider's network. [now]: when the
/// demo is shown.
List<Map<String, Object?>> demoInboxItems(DateTime now) {
  McpOfferJson offer(String id, String label, String tool, Map<String, Object?> args, {String tier = 'write', List<String>? needs, String? effect}) => {
    'id': id,
    'label': label,
    'tier': tier,
    'effect': ?effect,
    'needs': ?needs,
    'call': {'tool': tool, 'args': args},
  };
  Map<String, Object?> record(String op, [Map<String, Object?> options = const {}]) => {'action': 'record', 'ref': 'spec:demo/19', 'options': {'op': op, ...options}};
  return [
    {
      'ref': 'inbox:demo-project:stopped:19',
      'kind': 'stopped',
      'project': 'demo',
      'projectId': 'demo-project',
      'projectName': 'acme-storefront',
      'title': 'Redesign the onboarding checklist',
      'detail': 'The limit ran out.',
      'at': now.subtract(const Duration(hours: 3)).toUtc().toIso8601String(),
      'subject': 'spec:demo/19',
      'stop': {'rule': 'budget', 'reason': 'The limit ran out.'},
      'state': {
        'status': 'needs_you',
        'version': 'demo-19',
        'hold': {'kind': 'stopped', 'reason': 'Stopped by its limit: 1 h of work and \$5.00 are used up.'},
        'offers': [
          offer('build.alone', 'Build it alone again', 'specrails_specs', record('start', {'mode': 'alone'}), tier: 'ai-spawn', effect: 'It goes back on its rail with its rules.'),
          offer('build.live', 'Build it with me', 'specrails_specs', record('start', {'mode': 'live'}), tier: 'ai-spawn'),
          offer('limit.raise', 'Give it more room', 'specrails_specs', record('rule', {'rule': 'budget'}), needs: ['options.value']),
          offer('discard', 'Discard the Spec', 'specrails_specs', record('discard')),
          offer('open', 'Open the Spec', 'specrails_specs', {'action': 'record', 'ref': 'spec:demo/19'}, tier: 'read'),
        ],
      },
    },
    {
      'ref': 'inbox:demo-project:intent:16',
      'kind': 'intent',
      'project': 'demo',
      'projectId': 'demo-project',
      'projectName': 'acme-storefront',
      'title': 'Add Apple Pay to the checkout flow',
      'detail': 'Which address does the order go to?',
      'at': now.subtract(const Duration(minutes: 40)).toUtc().toIso8601String(),
      'subject': 'spec:demo/16',
      'state': {
        'status': 'needs_you',
        'version': 'demo-16',
        'hold': {'kind': 'question', 'reason': 'One question only you can answer holds it back.'},
        'offers': <McpOfferJson>[],
      },
    },
    {
      'ref': 'inbox:demo-project:mission:demo-review',
      'kind': 'mission',
      'project': 'demo',
      'projectId': 'demo-project',
      'projectName': 'acme-storefront',
      'title': 'Review the accessibility spec',
      'detail': 'Codex could not be reached.',
      'at': now.subtract(const Duration(minutes: 12)).toUtc().toIso8601String(),
      'subject': 'mission:demo-review',
      'state': {
        'status': 'needs_you',
        'version': 'demo-net',
        'hold': {'kind': 'network', 'reason': 'Waiting for the network ended: Codex could not be reached.'},
        'offers': [
          offer('network.resume', 'Retry now', 'specrails_missions', {'action': 'network_wait', 'ref': 'mission:demo-review', 'options': {'op': 'resume'}}, tier: 'ai-spawn'),
          offer('network.wait', 'Wait for the network', 'specrails_missions', {'action': 'network_wait', 'ref': 'mission:demo-review', 'options': {'op': 'wait'}}),
          offer('network.cancel', 'Stop waiting', 'specrails_missions', {'action': 'network_wait', 'ref': 'mission:demo-review', 'options': {'op': 'cancel'}}),
          offer('open', 'Open the mission', 'specrails_missions', {'action': 'get', 'ref': 'mission:demo-review'}, tier: 'read'),
        ],
        'recommended': 'network.resume',
      },
    },
  ];
}

typedef McpOfferJson = Map<String, Object?>;

/// Demo stand-in for Desktop's MCP surface: the sample project's Specs, its
/// rails and chain, its inbox, today and its spend limits, so the screens can
/// be explored without a Desktop. Every change answers with the demo notice.
class DemoMcpClient extends McpClient {
  DemoMcpClient({required super.language}) : super(RpcChannel((_) {}));

  static const demoNotice = 'Demo · observation only. Pair Desktop to send messages or run actions.';

  static const _demoSettings = <String, Map<String, Object?>>{
    'agent_instructions': {'values': {'instructions': ''}, 'effective': 'global'},
    'verification': {'values': {'verification': [{'label': 'Tests', 'command': 'npm test'}, {'label': 'Types', 'command': 'npm run typecheck'}], 'setup': []}},
    'subagents': {'values': {'allowSubagents': true}},
    'branch': {'values': {'integrationBranch': 'main'}, 'effectiveBranch': 'main'},
    'env': {'values': {'agentEnvMode': 'minimal', 'worktreeEnvFiles': false, 'worktreeEnvPassthrough': ['STRIPE_TEST_KEY', 'DATABASE_URL']}},
    'budget': {'values': {'dailyBudgetUsd': 20, 'weeklyBudgetUsd': null, 'monthlyBudgetUsd': 200}},
    'telemetry': {'values': {'agentAuditRetentionDays': 30}},
  };

  /// The sample project's Specs as Desktop answers them (`options.op: "state"`).
  static const List<Map<String, Object?>> _specs = [
    ...demoIntents,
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
      'rules': demoRules,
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
      'rules': demoRules,
      'gaps': [],
      'supervisor': {'log': []},
      'delivering': false,
    },
    {
      'ref': 'spec:demo/23',
      'record': {
        'id': 23,
        'state': 'saved',
        'title': 'Show delivery times in the cart',
        'problem': 'Nobody knows when the order arrives until they have paid.',
        'outcome': 'The cart says which day each product arrives.',
        'criteria': [
          {'id': 'C1', 'text': 'Each product of the cart shows its delivery day.', 'kind': 'checkable', 'accepted': true, 'proposedBy': 'person'},
          {'id': 'C2', 'text': 'The day changes when the address changes.', 'kind': 'checkable', 'accepted': true, 'proposedBy': 'person'},
        ],
        'readerSeen': {'body': 'demo', 'criteria': {}},
      },
      'summary': {
        'id': 23,
        'ref': 'spec:demo/23',
        'state': 'saved',
        'title': 'Show delivery times in the cart',
        'criteria': {'total': 2, 'accepted': 2, 'proven': 0, 'judgement': 0},
        'decisions': 0,
        'amendments': {'applied': 0, 'pending': 0},
        'marks': 0,
        'findings': {'open': 0, 'blocking': 0},
      },
      'rules': demoRules,
      'gaps': [],
      'supervisor': {'log': []},
      'delivering': false,
    },
  ];

  /// One chain in the sample project: the Spec on a rail, and the saved one that waits for it.
  static const _demoArchived = [
    {
      'kind': 'chain', 'id': 'K2', 'name': 'Milestone 1', 'outcome': 'completed', 'at': '2026-12-02T17:20:00Z', 'done': 2, 'total': 2, 'prUrl': 'https://github.com/example/shop/pull/12', 'merged': true,
      'members': [
        {'id': 3, 'ref': 'spec:demo/3', 'title': 'Show the total in the cart', 'state': 'closed'},
        {'id': 4, 'ref': 'spec:demo/4', 'title': 'Remember the last address', 'state': 'closed'},
      ],
    },
  ];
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
        {'id': 15, 'ref': 'spec:demo/15', 'title': 'Fix cart badge not updating after checkout', 'state': 'building', 'mode': 'alone', 'standing': 'working', 'conversationId': 'demo-mission', 'criteria': {'total': 4, 'proven': 2}, 'finished': false},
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
    // What starts by itself at an hour (changes stay demo-only).
    if (tool == 'specrails_specs' && action == 'schedule') {
      final options = args['options'] is Map ? args['options'] as Map : const {};
      if (options['op'] != null) return McpEnvelope.failure('demo', demoNotice);
      return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'Scheduled.', 'data': options['view'] == 'mobile_new' ? demoScheduleChoices(DateTime.now()) : demoSchedule(DateTime.now())});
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
        'archived_rails' => {'archived': _demoArchived},
        'chains' => {'chains': _demoChains},
        'sketch' => const {'html': demoSketch},
        'state' || null => _specs.where((spec) => '${(spec['record'] as Map)['id']}' == '${args['ref']}'.split('/').last).firstOrNull,
        _ => null,
      };
      if (data == null) return McpEnvelope.failure(options['op'] == 'state' || options['op'] == null ? 'not_found' : 'demo', options['op'] == 'state' || options['op'] == null ? 'This spec has no record.' : demoNotice);
      return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'Spec.', 'data': data});
    }
    // The inbox: its rows, and one opened (why it waits and every move).
    if (tool == 'specrails_inbox' && (action == 'list' || action == 'open')) {
      final items = demoInboxItems(DateTime.now());
      if (action == 'list') return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': '3 things wait for you.', 'data': {'items': items, 'total': items.length}});
      final item = items.where((i) => i['ref'] == args['ref']).firstOrNull;
      if (item == null) return McpEnvelope.failure('not_found', 'That no longer waits for you.');
      final state = item['state'] as Map;
      return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': '${(state['hold'] as Map)['reason']}', 'data': {...item}..remove('state'), 'state': state});
    }
    // Today: what waits, what is built, today's spend.
    if (tool == 'specrails_overview' && action == 'app') {
      return McpEnvelope.fromJson({
        'v': 2,
        'ok': true,
        'summary': '1 Spec being built, 3 need you. Spent \$4.18 today.',
        'data': {
          'mood': 'needs_you',
          'counts': {'needsYou': 3, 'building': 1, 'delivered': 0, 'projects': 1, 'missionsRunning': 1},
          'needsYou': [
            for (final i in demoInboxItems(DateTime.now()))
              {'ref': i['ref'], 'kind': i['kind'], 'project': 'demo', 'title': i['title'], 'why': ((i['state'] as Map)['hold'] as Map)['reason']},
          ],
          'building': [
            {'ref': 'spec:demo/15', 'title': 'Fix cart badge not updating after checkout', 'standing': 'working', 'proven': '2/4'},
          ],
          'delivered': [],
          'spend': {'todayUsd': 4.18},
        },
      });
    }
    if (tool == 'specrails_insights') {
      return switch (action) {
        'spend' => McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'Spent \$4.18 today.', 'data': {'usd': 4.18, 'byProvider': [{'provider': 'claude', 'usd': 3.4, 'runs': 9}, {'provider': 'codex', 'usd': 0.78, 'runs': 3}]}}),
        'usage' => McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'Claude: 41% of the 5-hour window.', 'data': {'providers': [{'provider': 'claude', 'plan': 'Max', 'windows': [{'id': '5h', 'label': '5-hour window', 'usedPct': 41}, {'id': 'week', 'label': 'Weekly', 'usedPct': 18}]}]}}),
        'quota' => McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'No provider is limited.', 'data': {'providers': []}}),
        'limits' => McpEnvelope.fromJson({
          'v': 2,
          'ok': true,
          'summary': 'Spent \$4.18 of \$20.00 today.',
          'data': {
            'scope': args['scope'] ?? 'app',
            'limits': {'day': 20, 'week': null, 'month': 200},
            'caps': [{'period': 'day', 'budgetUsd': 20, 'spentUsd': 4.18, 'exhausted': false}],
            'today': {'usd': 4.18},
            'held': [],
          },
        }),
        _ => McpEnvelope.failure('demo', demoNotice),
      };
    }
    return McpEnvelope.failure('demo', demoNotice);
  }
}
