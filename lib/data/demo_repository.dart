import 'desktop_repository.dart';
import 'inbox_models.dart';
import 'mcp_client.dart';
import 'models.dart';

const _demoNotice = 'Demo mode — pair with Specrails Desktop to run real actions';

/// In-memory stand-in for [DesktopRepository] used by the App-Review-friendly demo
/// mode: realistic fake data, zero network. Every mutation fails with a
/// demo-mode notice (the UI also guards actions up-front via `demoGuard`).
class DemoRepository implements DesktopRepository {
  static const _pid = 'demo-project';

  // ─── Reads (fake data) ────────────────────────────────────────────────────

  @override
  Future<List<Project>> listProjects() async => [
        Project(id: _pid, name: 'acme-storefront', providers: ['claude', 'codex']),
      ];

  @override
  Future<List<String>> projectProviders(String pid) async => ['claude', 'codex'];

  @override
  Future<String> specBody(String pid, int id) async =>
      (await tickets(pid)).where((t) => t.id == id).firstOrNull?.description ?? '';

  @override
  Future<Map<String, dynamic>> providerModels(String provider, {String? model}) async => {
        'models': [
          {'value': 'claude-sonnet', 'label': 'Sonnet'},
        ],
        'model': 'claude-sonnet',
        'efforts': ['low', 'medium', 'high'],
      };

  @override
  Future<List<Map<String, dynamic>>> profiles(String pid, String provider) async => [
        {'name': 'default', 'provider': provider, 'isDefault': true},
      ];

  @override
  Future<List<Ticket>> tickets(String pid) async => [
        Ticket(
          id: 12,
          title: 'Add dark mode toggle to the settings page',
          description: '## Goal\n\nLet users switch between light and dark themes.\n\n'
              '## Acceptance criteria\n\n- Toggle persisted per user\n- Respects system preference by default\n- No flash of wrong theme on load',
          status: 'todo',
          priority: 'high',
          labels: ['frontend', 'ux'],
        ),
        Ticket(
          id: 14,
          title: 'Rate-limit the password reset endpoint',
          description: 'Add a sliding-window rate limit (5 requests / 15 min per IP) to `POST /auth/reset`. '
              'Return `429` with a `Retry-After` header.\n\n- Cover with integration tests\n- Log limited attempts',
          status: 'todo',
          priority: 'medium',
          labels: ['security', 'backend'],
        ),
        Ticket(
          id: 15,
          title: 'Fix cart badge not updating after checkout',
          description: 'After a successful checkout the cart badge in the navbar keeps the old count until a full reload. '
              'Invalidate the cart query on the `order.completed` event.',
          status: 'in_progress',
          priority: 'high',
          labels: ['bug'],
        ),
        Ticket(
          id: 19,
          title: 'Redesign the onboarding checklist',
          description: '## Goal\n\nReplace the static onboarding list with a progress checklist that remembers completed steps.\n\n'
              '_Being shaped interactively in a Flow session on Desktop._',
          status: 'in_progress',
          priority: 'medium',
          labels: ['frontend', 'ux'],
          source: 'flow',
          flowState: 'active',
        ),
        Ticket(
          id: 16,
          title: 'Add Apple Pay to the checkout flow',
          description: '## Goal\n\nOffer Apple Pay as a one-tap payment option at checkout.\n\n'
              '## Acceptance criteria\n\n- Apple Pay button on the payment step\n- Falls back gracefully when unavailable\n- Covered by checkout integration tests',
          status: 'todo',
          priority: 'high',
          labels: ['checkout', 'payments'],
        ),
        Ticket(
          id: 17,
          title: 'Search: typo tolerance for product names',
          description: 'Enable fuzzy matching (max edit distance 2) in the product search index so '
              '"snekers" still finds "sneakers". Keep exact matches ranked first.',
          status: 'todo',
          priority: 'medium',
          labels: ['search', 'ux'],
        ),
        Ticket(
          id: 18,
          title: 'Nightly job to prune abandoned carts',
          description: 'Carts untouched for 30 days should be archived by a scheduled job. '
              'Emit a metric with the number of pruned carts per run.',
          status: 'todo',
          priority: 'low',
          labels: ['backend'],
        ),
        Ticket(
          id: 7,
          title: 'Migrate product images to WebP',
          description: 'Convert the catalog images to WebP with JPEG fallback. Saved ~38% bandwidth in the spike.',
          status: 'done',
          priority: 'medium',
          labels: ['performance'],
        ),
        Ticket(
          id: 9,
          title: 'Add CSV export to the orders dashboard',
          description: 'Export the filtered order list as CSV. Includes date range and status filters.',
          status: 'done',
          priority: 'low',
          labels: ['dashboard'],
        ),
        Ticket(
          id: 11,
          title: 'Checkout: validate postal codes per country',
          description: 'Postal code validation rules per shipping country, with inline errors.',
          status: 'done',
          priority: 'medium',
          labels: ['checkout'],
        ),
      ];

  @override
  Future<List<Map<String, dynamic>>> rails(String pid) async => [
        {
          'railIndex': 0,
          'ticketIds': [12],
          'mode': 'implement',
          'profileName': null,
          'aiEngine': 'claude',
          'name': 'Frontend',
        },
        {
          'railIndex': 1,
          'ticketIds': [14],
          'mode': 'implement',
          'profileName': null,
          'aiEngine': null,
          'name': null,
          // Folded-in running state (matches DesktopRepository.rails behavior).
          'jobId': 'demo-job-2',
          'status': 'running',
        },
        {
          'railIndex': 2,
          'ticketIds': [15],
          'mode': 'implement',
          'profileName': null,
          'aiEngine': null,
          'name': 'Quality',
          // rails-as-loops: a rail running a custom Loop (folded from activeLoopRuns).
          'status': 'running',
          'loopRunId': 'demo-loop-run-1',
          'loopId': 'loop-coverage',
          'loopName': 'Coverage Climb',
          'loopProvider': 'claude',
          'loopModel': 'claude-sonnet-4-6',
          'iteration': 3,
        },
      ];

  /// The published loop library (the built-in Implement included).
  @override
  Future<List<Map<String, dynamic>>> loops() async => [
        {'id': 'factory:implement', 'name': 'Implement', 'status': 'published', 'builtin': true},
        {'id': 'loop-coverage', 'name': 'Coverage Climb', 'status': 'published', 'builtin': false},
        {'id': 'loop-ship', 'name': 'Ship & Green', 'status': 'published', 'builtin': false},
      ];

  @override
  Future<List<Map<String, dynamic>>> factoryLoops() async => [for (final l in await loops()) if (l['builtin'] == true) l];

  static final _jobs = [
    Job(
      id: 'demo-job-2',
      command: '/specrails:implement #14 --yes',
      status: 'running',
      startedAt: DateTime.now().subtract(const Duration(minutes: 4)).toIso8601String(),
      model: 'claude-sonnet-4-6',
      numTurns: 18,
      tokensIn: 412000,
      tokensOut: 9800,
    ),
    Job(
      id: 'demo-job-1',
      command: '/specrails:implement #15 --yes',
      status: 'completed',
      startedAt: DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
      finishedAt: DateTime.now().subtract(const Duration(hours: 2, minutes: 38)).toIso8601String(),
      costUsd: 1.83,
      model: 'claude-sonnet-4-6',
      durationMs: 22 * 60 * 1000,
      numTurns: 64,
      tokensIn: 1480000,
      tokensOut: 38200,
    ),
    Job(
      id: 'demo-job-0',
      command: '/specrails:implement #7 --yes',
      status: 'completed',
      startedAt: DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
      finishedAt: DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
      costUsd: 2.41,
      model: 'claude-opus-4-8',
      durationMs: 31 * 60 * 1000,
      numTurns: 81,
    ),
    // A loop run that stopped: no model or turns on the job (they live on the
    // loop run and its close), a diagnosis, and a log grouped by step.
    Job(
      id: 'demo-job-f',
      command: 'loop: Intent → Spec #9',
      status: 'failed',
      startedAt: DateTime.now().subtract(const Duration(days: 2)).toIso8601String(),
      finishedAt: DateTime.now().subtract(const Duration(days: 2)).toIso8601String(),
      costUsd: 0.404,
      provider: 'codex',
      durationMs: 124 * 1000,
      failureDiagnosis: {'kind': 'verification_missing', 'phase': 'check', 'detail': 'No verification command is configured for this project.'},
    ),
  ];

  @override
  Future<List<Job>> jobs(String pid) async => _jobs;

  @override
  Future<Job?> job(String pid, String jid) async =>
      _jobs.where((j) => j.id == jid).firstOrNull;

  static List<JobEvent> _loopEvents() {
    var seq = 0;
    JobEvent log(String text) => JobEvent(seq: ++seq, type: 'log', text: text);
    JobEvent say(String text) => JobEvent(seq: ++seq, type: 'assistant', text: text);
    JobEvent step(int i, String title) => JobEvent(seq: ++seq, type: 'loop_step', text: '', payload: {'index': i, 'kind': 'ai-step', 'title': title});
    JobEvent end(int i, String status, int ms) => JobEvent(seq: ++seq, type: 'loop_step_end', text: '', payload: {'index': i, 'status': status, 'durationMs': ms});
    return [
      log('Role route: codex/gpt-6.2-sol — Configured base role selection'),
      step(0, 'derive'),
      log('[deriver] tool tasks.md'),
      log('[deriver] tool status'),
      log('[deriver] tool validate'),
      say('The spec has 3 tasks and five requirements. I derived the change `simple-informational-page`.'),
      log('[runtime] step_succeeded: derive'),
      end(0, 'ok', 38000),
      step(1, 'tag'),
      log('Core loaded the pinned OpenSpec apply skill and current planning context for this turn.'),
      say("I'm using the pinned `openspec-apply-change` skill. The spec-driven workflow has 3 of 3 implementation tasks complete. I'll check which tests can demonstrate the five requirements."),
      log('[fixer] tool load_skill'),
      log('[fixer] shell [path] -lc "git status --short --untracked-files=all && git log -5 --oneline --decorate && git ls-files"'),
      log('[fixer] shell [path] -lc "git diff --name-status main...HEAD && git diff --name-status main && sed -n \'1,150p\' cart.test.ts"'),
      log('[fixer] tool write_progress'),
      log('[runtime] step_succeeded: tag'),
      end(1, 'ok', 52000),
      step(2, 'check'),
      log('[runtime] step_blocked: check — no verification command is configured for this project and the plan proposed none, so the run cannot check any change. Add a check the run can execute (for example a "test" script in package.json, or a verification command in the project settings), then retry the run.'),
      end(2, 'failed', 4000),
      JobEvent(seq: ++seq, type: 'loop_completion', text: '', payload: {
        'version': 1, 'execution': 'core', 'steps': 3, 'deciderEvaluations': 0, 'turns': null, 'costUsd': 0.404, 'costUncertain': false, 'engineVersion': 2,
        'completion': {'ok': false, 'verified': false, 'reasons': ['No verification command is configured'], 'blocker': {'kind': 'setup', 'reason': 'verification', 'command': '', 'args': [], 'cwd': '', 'requiredAction': 'Add a test script or a verification command in the project settings, then retry the run.'}},
        'core': null,
      }),
    ];
  }

  @override
  Future<({Job? job, List<JobEvent> events, int earlier, RunMoves moves})> jobDetail(String pid, String jid, {int pages = 20}) async {
    final j = await job(pid, jid);
    if (jid == 'demo-job-f') {
      // What Desktop offers a failed run: continue (recommended), go on to review, start over.
      McpOffer remedy(String id, String label, String choice, {String? effect}) =>
          McpOffer(id: id, label: label, effect: effect, tier: 'ai-spawn', needsConfirm: true, tool: 'specrails_runs', args: {'action': 'remedy', 'ref': 'run:$jid', 'choice': choice});
      return (
        job: j,
        events: _loopEvents(),
        earlier: 0,
        moves: RunMoves(
          offers: [
            remedy('remedy.continue', 'Continue', 'continue', effect: 'Resumes from the failed step with the same spec.'),
            remedy('remedy.continue-to-review', 'Continue to review', 'continue_to_review'),
            remedy('remedy.retry', 'Start over', 'start_over'),
          ],
          recommended: 'remedy.continue',
        ),
      );
    }
    return (
      job: j,
      events: [
        JobEvent(seq: 1, type: 'assistant', text: "I'll start by reading the spec and locating the affected modules.\n\n## Plan\n\n1. Reproduce the failing flow\n2. Patch the event handler\n3. Add a regression test"),
        JobEvent(seq: 2, type: 'log', text: '[tool: Read] {"file_path":"src/cart/badge.ts"}'),
        JobEvent(seq: 3, type: 'log', text: '[tool: Grep] {"pattern":"order.completed"}'),
        JobEvent(seq: 4, type: 'assistant', text: 'Found it — the `order.completed` listener updates the store but never invalidates the `cartCount` query. Applying the fix with `queryClient.invalidateQueries([\'cartCount\'])` and adding a test that asserts the badge re-renders.'),
        JobEvent(seq: 5, type: 'log', text: '[exec] → exit 0 npm test -- cart-badge'),
        JobEvent(seq: 6, type: 'result', text: '✅ **Done.** Cart badge now refreshes on checkout.\n\n- `src/cart/badge.ts` — invalidate on `order.completed`\n- `src/cart/__tests__/badge.test.tsx` — regression test\n\nAll 214 tests pass.'),
      ],
      earlier: 0,
      moves: const RunMoves(),
    );
  }

  @override
  Future<QueueSnapshot> queue(String pid) async =>
      QueueSnapshot(jobs: _jobs, paused: false, activeJobId: 'demo-job-2');


  @override
  Future<SpendingSummary> spending(String pid, {String? provider, String period = '30d'}) async {
    final now = DateTime.now();
    final daily = List.generate(14, (i) {
      final d = now.subtract(Duration(days: 13 - i));
      final cost = [0.0, 1.2, 0.4, 2.8, 0.0, 1.9, 3.1, 0.6, 0.0, 2.2, 1.4, 0.8, 2.4, 1.1][i];
      return DailyPoint(date: '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}', costUsd: cost);
    });
    return SpendingSummary(
      totalCostUsd: 17.9,
      totalRuns: 23,
      totalTokens: 8400000,
      failureRate: 0.087,
      avgCostPerRun: 0.78,
      deltaPct: 12.4,
      bySurface: [
        SurfaceSpend(surface: 'job', count: 9, costUsd: 11.2),
        SurfaceSpend(surface: 'quick-spec', count: 6, costUsd: 2.9),
        SurfaceSpend(surface: 'explore-spec', count: 5, costUsd: 2.6),
        SurfaceSpend(surface: 'ai-edit', count: 3, costUsd: 1.2),
      ],
      byModel: [
        SurfaceSpend(surface: 'claude-sonnet-4-6', count: 14, costUsd: 9.8),
        SurfaceSpend(surface: 'claude-opus-4-8', count: 5, costUsd: 6.7),
        SurfaceSpend(surface: 'claude-haiku-4-5', count: 4, costUsd: 1.4),
      ],
      daily: daily,
    );
  }

  @override
  Future<DefaultSpecModel> defaultSpecModel(String pid, {String? provider}) async => DefaultSpecModel(
        model: 'sonnet',
        allowed: [
          SpecModelOption(value: 'haiku', label: 'Haiku — fastest'),
          SpecModelOption(value: 'sonnet', label: 'Sonnet — balanced'),
          SpecModelOption(value: 'opus', label: 'Opus — deepest'),
        ],
        providers: ['claude', 'codex'],
      );

  // ─── Mutations: all blocked in demo mode ─────────────────────────────────

  @override
  Future<bool> patchTicket(String pid, int tid, {String? status, String? priority, String? title}) async => false;

  @override
  Future<bool> deleteTicket(String pid, int tid) async => false;

  @override
  Future<bool> restoreTicket(String pid, int tid) async => false;

  @override
  Future<int?> createRail(String pid, {String? name}) async => null;

  @override
  Future<bool> setRailEngine(String pid, int railIndex, String? engine) async => false;

  @override
  Future<bool> setRailName(String pid, int railIndex, String? name) async => false;

  @override
  Future<bool> stopRail(String pid, int railIndex) async => false;

  @override
  Future<bool> setRailTickets(String pid, int railIndex, List<int> ticketIds) async => false;

  @override
  Future<bool> cancelJob(String pid, String jid) async => false;

  @override
  Future<bool> pauseQueue(String pid) async => false;

  @override
  Future<bool> resumeQueue(String pid) async => false;

  @override
  Future<({bool ok, String? error})> rawSpec(String pid, String prompt, {String? title}) async =>
      (ok: false, error: _demoNotice);

  @override
  Future<({String? id, String? error})> createConversation(String pid,
          {required String model, required ContextScope scope, String? engine}) async =>
      (id: null, error: _demoNotice);

  @override
  Future<({bool ok, String? error})> sendMessage(String pid, String cid, String text) async =>
      (ok: false, error: _demoNotice);

  @override
  Future<void> interruptStream(String pid, String cid) async {}

  @override
  Future<({bool ok, String? error})> commitFromDraft(
    String pid, {
    required String conversationId,
    required String title,
    String? description,
    String priority = 'medium',
    List<String> labels = const [],
    List<String> acceptanceCriteria = const [],
  }) async =>
      (ok: false, error: _demoNotice);

  // ─── Inbox (demo rows, no actions) ───────────────────────────────────────
  @override
  Future<InboxSnapshot> inbox() async {
    final now = DateTime.now();
    return InboxSnapshot([
      InboxItem(
        id: '$_pid:question:demo-1',
        projectId: _pid,
        projectName: 'acme-storefront',
        kind: InboxKind.question,
        title: 'Add dark mode toggle · #12',
        at: now.subtract(const Duration(minutes: 7)),
        version: 'paused::',
        actions: const [InboxAction(InboxActionId.answer)],
        subject: 'run:acme-storefront/demo-1',
      ),
      InboxItem(
        id: '$_pid:review:demo-2',
        projectId: _pid,
        projectName: 'acme-storefront',
        kind: InboxKind.review,
        title: 'Rate-limit the password reset endpoint · #14',
        at: now.subtract(const Duration(hours: 2)),
        version: 'on_review::none',
        actions: const [InboxAction(InboxActionId.createPr)],
        subject: 'delivery:acme-storefront/demo-2',
        decision: 'on_review',
      ),
    ], now);
  }

  @override
  Future<String?> inboxQuestion(InboxItem item) async => 'Should the toggle also follow the system theme by default?';

  @override
  Future<bool> dismissInboxItem(InboxItem item, {DateTime? until}) async => true;

  @override
  Future<bool> restoreInboxItem(String itemId) async => true;

  @override
  Future<InboxOutcome> answerQuestion(InboxItem item, String answer) async => const InboxFailed(_demoNotice);

  @override
  Future<InboxOutcome> resumeRun(InboxItem item, {bool ignoreCap = false, double? raiseTo}) async => const InboxFailed(_demoNotice);

  @override
  Future<InboxOutcome> approve(InboxItem item) async => const InboxFailed(_demoNotice);

  @override
  Future<InboxOutcome> retryRun(InboxItem item) async => const InboxFailed(_demoNotice);

  @override
  Future<InboxOutcome> createDraftPr(InboxItem item) async => const InboxFailed(_demoNotice);

  @override
  Future<InboxOutcome> confirmInboxAction(McpConfirmation confirmation) async => const InboxFailed(_demoNotice);
}
