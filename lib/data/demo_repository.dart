import 'desktop_repository.dart';
import 'inbox_models.dart';
import 'demo_mcp_client.dart';
import 'mcp_client.dart';
import 'models.dart';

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
  Future<List<Map<String, dynamic>>> openMissions() async => const [];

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
          id: 23,
          title: 'Show delivery times in the cart',
          description: 'The cart says which day each product arrives, before the order is paid.',
          status: 'todo',
          priority: 'medium',
          labels: ['frontend'],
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
              '_Stopped on its rail: its limit ran out._',
          status: 'in_progress',
          priority: 'medium',
          labels: ['frontend', 'ux'],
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
          id: 20,
          title: 'Prices in the cart with two decimals',
          description: 'The cart shows 12.5 where the rest of the shop shows 12.50.',
          status: 'todo',
          priority: 'low',
          labels: ['bug'],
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
  Future<SpendingSummary> spending(String pid, {String? provider, String period = '30d'}) async {
    final now = DateTime.now();
    final daily = List.generate(14, (i) {
      final d = now.subtract(Duration(days: 13 - i));
      final cost = [0.0, 1.2, 0.4, 2.8, 0.0, 1.9, 3.1, 0.6, 0.0, 2.2, 1.4, 0.8, 2.4, 1.1][i];
      return DailyPoint(date: '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}', costUsd: cost);
    });
    return SpendingSummary(
      totalCostUsd: 17.9,
      estimatedUsd: 1.6,
      totalRuns: 23,
      totalTokens: 8400000,
      deltaPct: 12.4,
      byCategory: [
        SurfaceSpend(surface: 'missions', count: 0, costUsd: 11.2),
        SurfaceSpend(surface: 'implementation', count: 0, costUsd: 5.5),
        SurfaceSpend(surface: 'code', count: 0, costUsd: 1.2),
      ],
      byModel: [
        SurfaceSpend(surface: 'claude-sonnet-4-6', count: 14, costUsd: 9.8),
        SurfaceSpend(surface: 'claude-opus-4-8', count: 5, costUsd: 6.7),
        SurfaceSpend(surface: 'claude-haiku-4-5', count: 4, costUsd: 1.4),
      ],
      daily: daily,
    );
  }

  // ─── Mutations: all blocked in demo mode ─────────────────────────────────

  @override
  Future<bool> patchTicket(String pid, int tid, {String? status, String? priority, String? title}) async => false;

  @override
  Future<bool> deleteTicket(String pid, int tid) async => false;

  @override
  Future<bool> restoreTicket(String pid, int tid) async => false;

  // ─── Inbox (demo rows: opening one shows its moves; running them is demo-only) ─
  @override
  Future<InboxSnapshot> inbox() async => InboxSnapshot.fromMcp(demoInboxItems(DateTime.now()));

  @override
  Future<McpEnvelope> openInboxItem(InboxItem item) => DemoMcpClient(language: () => 'en').call('specrails_inbox', {'action': 'open', 'ref': item.ref});

  @override
  Future<bool> dismissInboxItem(InboxItem item, {DateTime? until}) async => true;

  @override
  Future<bool> restoreInboxItem(String itemId) async => true;
}
