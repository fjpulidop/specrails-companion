import 'inbox_models.dart';
import 'mcp_client.dart';
import 'mission_models.dart' show modelCatalogOf;
import 'models.dart';
import 'rpc_channel.dart';

/// Typed access to Desktop for the screens: everything goes through
/// Desktop's MCP v2 tools (`POST /v1/mcp/:tool`, the same surface an MCP client
/// gets: permission tiers, confirmations, localized text). Calls travel over the WebRTC DataChannel as RPC (the
/// desktop authorizes the device once at pairing). Reads replay their last
/// answer while Desktop is unreachable; actions return success booleans.
class DesktopRepository {
  final McpClient _mcp;
  DesktopRepository(RpcChannel rpc, {McpClient? mcp}) : _mcp = mcp ?? McpClient(rpc, language: () => 'en');

  /// Pages a list read to the end (bounded): every item of every page.
  /// [cached]: replayed from the offline cache while Desktop is unreachable.
  Future<List<Map<String, dynamic>>> _all(String tool, Map<String, dynamic> args, String what, {int maxPages = 20, bool cached = true}) async {
    final out = <Map<String, dynamic>>[];
    String? cursor;
    for (var page = 0; page < maxPages; page++) {
      final pageArgs = {...args, 'cursor': ?cursor};
      final env = cached ? await _mcp.read(tool, pageArgs) : await _mcp.call(tool, pageArgs);
      _ensureOk(env, what);
      out.addAll(_items(env.data));
      cursor = env.cursor;
      if (cursor == null) break;
    }
    return out;
  }

  static List<Map<String, dynamic>> _items(Map<String, dynamic> data) => [
        for (final e in (data['items'] is List ? data['items'] as List : const []))
          if (e is Map) Map<String, dynamic>.from(e),
      ];

  /// A failed read (offline with nothing cached, refused, Desktop error) must
  /// surface as an error so the UI shows "Could not load" — not a silent empty
  /// list that reads as "no items".
  void _ensureOk(McpEnvelope env, String what) {
    if (env.ok) return;
    throw Exception('Failed to load $what (${env.errorCode ?? env.errorMessage ?? 'error'})');
  }

  // ─── Reads ──────────────────────────────────────────────────────────────

  Future<List<Project>> listProjects() async =>
      (await _all('specrails_projects', {'action': 'list', 'view': 'detail', 'limit': 100}, 'projects')).map(Project.fromMcp).toList();

  /// The engines a project has (its primary first when it says which).
  Future<List<String>> projectProviders(String pid) async {
    final env = await _mcp.read('specrails_projects', {'action': 'get', 'project': pid});
    _ensureOk(env, 'project');
    final primary = env.data['provider'];
    final all = companionProviders(env.data['providers']);
    return [if (all.contains(primary)) '$primary', ...all.where((p) => p != primary)];
  }

  /// The whole backlog (every status), paged by cursor. Spec bodies are not
  /// in the list: [specBody] reads one when a screen shows it.
  Future<List<Ticket>> tickets(String pid) async =>
      (await _all('specrails_specs', {'action': 'list', 'project': pid, 'filter': {'status': 'all'}, 'limit': 100}, 'tickets')).map(Ticket.fromMcp).toList();

  /// A spec's full text (its description, Contract Layer included).
  Future<String> specBody(String pid, int id) async {
    final env = await _mcp.read('specrails_specs', {'action': 'get', 'project': pid, 'ref': '$id', 'view': 'detail', 'fields': ['criteria']});
    _ensureOk(env, 'spec');
    return '${env.data['body'] ?? ''}';
  }

  /// Every mission that was not put away, of every project, as rows: the ones at work first, then the newest.
  Future<List<Map<String, dynamic>>> openMissions() => _all('specrails_missions', {'action': 'list', 'limit': 100}, 'missions', cached: false);

  /// Spend over [period]: `7d`, `30d` (default) or `90d`, for one [provider] or all.
  Future<SpendingSummary> spending(String pid, {String? provider, String period = '30d'}) async {
    final env = await _mcp.read('specrails_insights', {
      'action': 'spend',
      'project': pid,
      'since': const {'7d', '30d', '90d'}.contains(period) ? period : '30d',
      'view': 'detail',
      if (provider != null) 'options': {'provider': provider},
    });
    return env.ok ? SpendingSummary.fromMcp(env.data) : SpendingSummary.empty();
  }

  /// A provider's models and the efforts [model] takes (the default model's
  /// when null), as the mission pickers read them.
  Future<Map<String, dynamic>> providerModels(String provider, {String? model}) async {
    final env = await _mcp.read('specrails_providers', {'action': 'models', 'provider': provider});
    _ensureOk(env, 'models');
    return modelCatalogOf(env.data, model: model);
  }

  // ─── Actions ────────────────────────────────────────────────────────────

  Future<bool> _act(String tool, Map<String, dynamic> args) async => (await _mcp.call(tool, args)).ok;

  Future<bool> patchTicket(String pid, int tid, {String? status, String? priority, String? title}) => _act('specrails_specs', {
        'action': 'update',
        'project': pid,
        'ref': '$tid',
        'patch': {'status': ?status, 'priority': ?priority, 'title': ?title},
      });

  /// Moves a spec to Desktop's trash ([restoreTicket] brings it back).
  Future<bool> deleteTicket(String pid, int tid) => _act('specrails_specs', {'action': 'delete', 'project': pid, 'ref': '$tid'});

  Future<bool> restoreTicket(String pid, int tid) => _act('specrails_specs', {'action': 'restore', 'project': pid, 'ref': '$tid'});

  // ─── Needs-you inbox ──────────────────────────────────────────────────────
  /// The Desktop inbox across the projects this device may see, each row with
  /// Desktop's offers. Never read through the offline cache: an old decision
  /// list must not outlive the state it described.
  Future<InboxSnapshot> inbox() async {
    final items = await _all('specrails_inbox', {'action': 'list', 'view': 'detail', 'limit': 100}, 'inbox', cached: false);
    return InboxSnapshot.fromMcp(items);
  }

  /// One row opened (`specrails_inbox(open)`): why it waits and every offer,
  /// each the exact call the phone runs.
  Future<McpEnvelope> openInboxItem(InboxItem item) => _mcp.call('specrails_inbox', {'action': 'open', 'ref': item.ref});

  /// Snooze ([until]) or mark Done (no [until]) a row on Desktop. Shared with
  /// Desktop and MCP: Desktop hides it from every surface. Done is about the
  /// state the person saw: Desktop refuses it when the row changed since (a new
  /// state stays in front of them). False when Desktop refused or could not
  /// be reached.
  Future<bool> dismissInboxItem(InboxItem item, {DateTime? until}) async {
    final env = until != null
        ? await _mcp.call('specrails_inbox', {'action': 'snooze', 'ref': item.ref, 'until': until.toUtc().toIso8601String()})
        : await _mcp.call('specrails_inbox', {'action': 'done', 'ref': item.ref, if (item.version.isNotEmpty) 'options': {'version': item.version}});
    return env.ok;
  }

  /// Bring a snoozed or done row back everywhere.
  Future<bool> restoreInboxItem(String itemId) async =>
      (await _mcp.call('specrails_inbox', {'action': 'done', 'ref': inboxRefOf(itemId), 'options': {'undo': true}})).ok;
}

