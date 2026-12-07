import 'inbox_models.dart';
import 'mcp_client.dart';
import 'models.dart';
import 'rpc_channel.dart';

/// Typed access to Desktop for the screens. Projects, specs, rails, runs, the
/// queue, loops, profiles and spend go through Desktop's MCP v2 tools
/// (`POST /v1/mcp/:tool`, the same surface an MCP client gets: permission
/// tiers, confirmations, localized text); the inbox and the Explore chat still
/// use the `/v1` routes. Calls travel over the WebRTC DataChannel as RPC (the
/// desktop authorizes the device once at pairing). Reads replay their last
/// answer while Desktop is unreachable; actions return success booleans.
class DesktopRepository {
  final RpcChannel _rpc;
  final McpClient _mcp;
  DesktopRepository(this._rpc, {McpClient? mcp}) : _mcp = mcp ?? McpClient(_rpc, language: () => 'en');

  static const _b = '/v1';
  String _p(String pid) => '$_b/projects/${Uri.encodeComponent(pid)}';

  /// Pages a list read to the end (bounded): every item of every page.
  Future<List<Map<String, dynamic>>> _all(String tool, Map<String, dynamic> args, String what, {int maxPages = 20}) async {
    final out = <Map<String, dynamic>>[];
    String? cursor;
    for (var page = 0; page < maxPages; page++) {
      final env = await _mcp.read(tool, {...args, 'cursor': ?cursor});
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

  /// The same for a `/v1` read: `getJson` already replays a cached value as
  /// `ok` when one exists, so this only throws on a genuine, uncached failure.
  void _ensureRestOk(RpcResult r, String what) {
    if (r.ok) return;
    final detail = (r.json is Map && (r.json as Map)['error'] != null) ? (r.json as Map)['error'] : 'status ${r.status}';
    throw Exception('Failed to load $what ($detail)');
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

  /// The project's runs, newest first (one page of 100).
  Future<List<Job>> jobs(String pid) async {
    final env = await _mcp.read('specrails_runs', {'action': 'list', 'project': pid, 'limit': 100});
    _ensureOk(env, 'jobs');
    return _items(env.data).map(Job.fromMcp).toList();
  }

  Future<Job?> job(String pid, String jid) async {
    final env = await _mcp.read('specrails_runs', {'action': 'get', 'project': pid, 'ref': jid});
    return env.ok ? Job.fromMcp(env.data) : null;
  }

  /// A run and its whole log (`fields:[transcript]`): every event that says
  /// something, with the step boundaries and the run's close, oldest first.
  /// Read page by page (newest first) up to [pages] pages; [earlier] counts
  /// the events of a very long run that stay on Desktop.
  Future<({Job? job, List<JobEvent> events, int earlier})> jobDetail(String pid, String jid, {int pages = 20}) async {
    final args = {'action': 'get', 'project': pid, 'ref': jid, 'view': 'detail', 'fields': ['transcript']};
    final env = await _mcp.read('specrails_runs', args);
    if (!env.ok) return (job: null, events: const <JobEvent>[], earlier: 0);
    List<JobEvent> eventsOf(Object? transcript) => [
          for (final item in (transcript is Map && transcript['items'] is List ? transcript['items'] as List : const []))
            if (item is Map) JobEvent.fromTranscript(item),
        ];
    var transcript = env.data['transcript'];
    final events = eventsOf(transcript);
    for (var page = 1; page < pages && transcript is Map && transcript['next'] is String; page++) {
      final more = await _mcp.read('specrails_runs', {...args, 'cursor': transcript['next']});
      if (!more.ok) break;
      transcript = more.data['transcript'];
      events.insertAll(0, eventsOf(transcript));
    }
    final earlier = transcript is Map ? (_toInt(transcript['from']) ?? 0) : 0;
    return (job: Job.fromMcp(env.data), events: events, earlier: earlier);
  }

  Future<QueueSnapshot> queue(String pid) async {
    final env = await _mcp.read('specrails_runs', {'action': 'queue', 'project': pid});
    _ensureOk(env, 'queue');
    return QueueSnapshot.fromMcp(env.data);
  }

  /// The project's rails in the shape the screens read (`railIndex`,
  /// `ticketIds`, `aiEngine`…), with the running state folded in: `status:
  /// running` plus `jobId` (a job) or `loopRunId` and the loop's identity and
  /// engine (a loop run).
  Future<List<Map<String, dynamic>>> rails(String pid) async {
    final env = await _mcp.read('specrails_rails', {'action': 'list', 'project': pid, 'limit': 100});
    _ensureOk(env, 'rails');
    return _items(env.data).map(railFromMcp).toList();
  }

  /// Published loops of the library (built-ins included) for the Loop picker.
  /// Empty when Loops are off on Desktop.
  Future<List<Map<String, dynamic>>> loops() async {
    final env = await _mcp.read('specrails_integrations', {'action': 'loops_list', 'limit': 100});
    if (!env.ok) return const [];
    return [for (final l in _items(env.data)) if (l['status'] == 'published') l];
  }

  /// The built-in loops (Implement…): the library's `builtin` entries.
  Future<List<Map<String, dynamic>>> factoryLoops() async => [for (final l in await loops()) if (l['builtin'] == true) l];

  /// A project's agent profiles for [provider].
  Future<List<Map<String, dynamic>>> profiles(String pid, String provider) async {
    final env = await _mcp.read('specrails_providers', {'action': 'profiles_list', 'project': pid, 'provider': provider});
    _ensureOk(env, 'profiles');
    return _items(env.data);
  }

  Future<List<Map<String, dynamic>>> activity(String pid) async {
    final r = await _rpc.getJson('${_p(pid)}/activity');
    return extractList(r.json, 'activity');
  }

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

  /// The model Add Spec writes with for [provider] (default: the project's
  /// primary engine), the spec models it allows and the project's engines.
  Future<DefaultSpecModel> defaultSpecModel(String pid, {String? provider}) async {
    final providers = provider == null ? await projectProviders(pid) : const <String>[];
    final engine = provider ?? providers.firstOrNull ?? 'claude';
    final env = await _mcp.read('specrails_providers', {'action': 'models', 'provider': engine, 'project': pid});
    _ensureOk(env, 'models');
    return DefaultSpecModel(
      model: '${env.data['specModel'] ?? env.data['defaultModel'] ?? ''}',
      allowed: [
        for (final m in (env.data['specModels'] is List ? env.data['specModels'] as List : const []))
          if (m is Map) SpecModelOption(value: '${m['value'] ?? ''}', label: '${m['label'] ?? m['value'] ?? ''}'),
      ],
      providers: providers,
    );
  }

  // ─── Actions ────────────────────────────────────────────────────────────

  Future<bool> _act(String tool, Map<String, dynamic> args) async => (await _mcp.call(tool, args)).ok;

  Future<bool> patchTicket(String pid, int tid, {String? status, String? priority, String? title}) => _act('specrails_specs', {
        'action': 'update',
        'project': pid,
        'ref': '$tid',
        'patch': {'status': ?status, 'priority': ?priority, 'title': ?title},
      });

  /// Moves the spec to Desktop's trash (restorable there).
  /// Moves a spec to Desktop's trash ([restoreTicket] brings it back).
  Future<bool> deleteTicket(String pid, int tid) => _act('specrails_specs', {'action': 'delete', 'project': pid, 'ref': '$tid'});

  Future<bool> restoreTicket(String pid, int tid) => _act('specrails_specs', {'action': 'restore', 'project': pid, 'ref': '$tid'});

  /// A new rail ([name] or the default "Rail N"); its index, or null.
  Future<int?> createRail(String pid, {String? name}) async {
    final env = await _mcp.call('specrails_rails', {'action': 'create', 'project': pid, 'name': ?name});
    return env.ok ? (env.data['index'] as num?)?.toInt() : null;
  }

  /// Set a rail's AI engine (provider). `engine: null` clears the override and
  /// falls back to the project's primary provider.
  Future<bool> setRailEngine(String pid, int railIndex, String? engine) =>
      _act('specrails_rails', {'action': 'configure', 'project': pid, 'rail': railIndex, 'config': {'engine': engine}});

  /// Set a rail's display name (synced to Specrails Desktop). `name: null` or an
  /// empty string clears it back to the default "Rail N" label.
  Future<bool> setRailName(String pid, int railIndex, String? name) => (name == null || name.trim().isEmpty)
      ? _act('specrails_rails', {'action': 'configure', 'project': pid, 'rail': railIndex, 'config': {'name': null}})
      : _act('specrails_rails', {'action': 'rename', 'project': pid, 'rail': railIndex, 'name': name.trim()});

  /// Stops every run on the rail.
  Future<bool> stopRail(String pid, int railIndex) => _act('specrails_runs', {'action': 'stop', 'project': pid, 'ref': 'rail:$railIndex'});

  Future<bool> setRailTickets(String pid, int railIndex, List<int> ticketIds) =>
      _act('specrails_rails', {'action': 'configure', 'project': pid, 'rail': railIndex, 'config': {'specIds': ticketIds}});

  /// Stops a run (job or loop run).
  Future<bool> cancelJob(String pid, String jid) => _act('specrails_runs', {'action': 'stop', 'project': pid, 'ref': jid});

  Future<bool> pauseQueue(String pid) => _act('specrails_runs', {'action': 'queue', 'project': pid, 'options': {'op': 'pause'}});
  Future<bool> resumeQueue(String pid) => _act('specrails_runs', {'action': 'queue', 'project': pid, 'options': {'op': 'resume'}});

  /// Raw spec: the text becomes the spec as written (no AI).
  Future<({bool ok, String? error})> rawSpec(String pid, String prompt, {String? title}) async {
    final env = await _mcp.call('specrails_specs', {'action': 'create', 'project': pid, 'mode': 'verbatim', 'body': prompt, 'title': ?title});
    return (ok: env.ok, error: env.ok ? null : _failure(env));
  }

  Future<({bool ok, String? error})> commitFromDraft(
    String pid, {
    required String conversationId,
    required String title,
    String? description,
    String priority = 'medium',
    List<String> labels = const [],
    List<String> acceptanceCriteria = const [],
  }) async {
    final env = await _mcp.call('specrails_specs', {
      'action': 'create',
      'project': pid,
      'mode': 'draft',
      'title': title,
      'body': ?description,
      'options': {
        'conversationId': conversationId,
        'priority': priority,
        if (labels.isNotEmpty) 'labels': labels,
        if (acceptanceCriteria.isNotEmpty) 'criteria': acceptanceCriteria,
      },
    });
    return (ok: env.ok, error: env.ok ? null : _failure(env));
  }

  /// Desktop's words for a refused action (or the tier switch that refused it).
  static String _failure(McpEnvelope env) => env.tierDisabled
      ? tierDisabledMessage
      : (env.errorMessage ?? (env.summary.isNotEmpty ? env.summary : (env.errorCode ?? 'error')));

  // ─── Explore chat (`/v1`) ─────────────────────────────────────────────────
  Future<({String? id, String? error})> createConversation(String pid, {required String model, required ContextScope scope, String? engine}) async {
    final r = await _rpc.postJson('${_p(pid)}/chat/conversations', {
      'kind': 'explore',
      'model': model,
      'aiEngine': ?engine,
      'contextScope': scope.toJson(),
    });
    if (!r.ok) return (id: null, error: r.errorText);
    final conv = (r.map['conversation'] is Map<String, dynamic>) ? r.map['conversation'] as Map<String, dynamic> : r.map;
    return (id: conv['id']?.toString(), error: null);
  }

  Future<({bool ok, String? error})> sendMessage(String pid, String cid, String text) async {
    final r = await _rpc.postJson('${_p(pid)}/chat/conversations/${Uri.encodeComponent(cid)}/messages', {'text': text, 'lightweight': true});
    return (ok: r.ok, error: r.ok ? null : (r.errorText));
  }

  Future<void> interruptStream(String pid, String cid) async {
    await _rpc.deleteJson('${_p(pid)}/chat/conversations/${Uri.encodeComponent(cid)}/messages/stream');
  }

  Future<SpecDraft?> specDraft(String pid, String cid) async {
    final r = await _rpc.getJson('${_p(pid)}/chat/conversations/${Uri.encodeComponent(cid)}/spec-draft');
    if (!r.ok) return null;
    return SpecDraft.fromJson(r.map);
  }

  // ─── Needs-you inbox (decision remote) ───────────────────────────────────
  /// The Desktop inbox across the projects this device may see, with the safe
  /// actions each row offers. Never read through the persistent RPC cache: an
  /// old decision list must not outlive the state it described.
  Future<InboxSnapshot> inbox() async {
    final r = await _rpc.request('GET', '$_b/inbox');
    _ensureRestOk(r, 'inbox');
    return InboxSnapshot.fromJson(r.json);
  }

  /// The question a paused run waits on, or null when none is pending.
  Future<String?> inboxQuestion(String pid, String runId) async {
    final r = await _rpc.getJson('${_p(pid)}/inbox/runs/${Uri.encodeComponent(runId)}/question');
    _ensureRestOk(r, 'question');
    final m = r.map;
    return m['pending'] == true && m['question'] is String ? m['question'] as String : null;
  }

  Future<InboxOutcome> answerQuestion(String pid, String runId, String answer) async =>
      _inboxOutcome(await _rpc.postJson('${_p(pid)}/inbox/answer', {'runId': runId, 'answer': answer}));

  /// Resume a paused run. A run held at its per-run cap answers with
  /// [InboxOverBudget] (`isRunCap`); resend with [ignoreCap] or [raiseTo].
  Future<InboxOutcome> resumeRun(String pid, String runId, {bool ignoreCap = false, double? raiseTo}) async =>
      _inboxOutcome(await _rpc.postJson('${_p(pid)}/inbox/resume', {
        'runId': runId,
        if (ignoreCap) 'runCap': 'ignore',
        'runCapUsd': ?raiseTo,
      }));

  Future<InboxOutcome> retryRun(String pid, String sourceId, int railIndex) async =>
      _inboxOutcome(await _rpc.postJson('${_p(pid)}/inbox/retry', {'sourceId': sourceId, 'railIndex': railIndex}));

  Future<InboxOutcome> createDraftPr(String pid, String prDeliveryId) async =>
      _inboxOutcome(await _rpc.postJson('${_p(pid)}/inbox/create-pr', {'prDeliveryId': prDeliveryId, 'expectedDecision': 'on_review'}));

  /// Snooze ([until]) or mark Done (no [until]) a row on Desktop, at the
  /// version the person saw. Shared with Desktop and MCP: Desktop hides it from
  /// every surface, and a new version brings it back. False when Desktop
  /// refused or could not be reached (an older Desktop has no such route).
  Future<bool> dismissInboxItem(InboxItem item, {DateTime? until}) async {
    final r = await _rpc.postJson('$_b/inbox/dismissals', {
      'itemId': item.id,
      'version': item.version,
      if (until != null) 'until': until.toUtc().toIso8601String(),
    });
    return r.ok;
  }

  /// Bring a snoozed or done row back everywhere.
  Future<bool> restoreInboxItem(String itemId) async =>
      (await _rpc.deleteJson('$_b/inbox/dismissals/${Uri.encodeComponent(itemId)}')).ok;

  static const _staleCodes = {
    'no_pending_question',
    'relaunch_source_stale',
    'relaunch_source_missing',
    'relaunch_source_active',
    'relaunch_source_busy',
    'runtime_run_active',
    'runtime_run_completed',
    'stale_decision',
  };

  InboxOutcome _inboxOutcome(RpcResult r) {
    final m = r.map;
    if (r.ok) return InboxDone(prUrl: m['prUrl'] is String ? m['prUrl'] as String : null);
    final error = '${m['error'] ?? ''}';
    if (r.status == 403 && error == 'tier_disabled') return const InboxTierOff();
    if (r.status == 409 && error == 'daily_budget_exceeded') {
      double num0(Object? v) => v is num ? v.toDouble() : 0;
      return InboxOverBudget(period: '${m['period'] ?? 'day'}', budgetUsd: num0(m['budgetUsd']), spentUsd: num0(m['spentUsd']));
    }
    if (r.status == 404 || _staleCodes.contains(error)) return const InboxStale();
    if (r.status == 0 || r.status == 408) return const InboxFailed('offline');
    final detail = m['detail'] ?? m['error'];
    return InboxFailed(detail == null ? 'HTTP ${r.status}' : '$detail');
  }
}

/// A `specrails_rails(list)` item in the shape the rail screens read.
Map<String, dynamic> railFromMcp(Map<String, dynamic> m) {
  final run = m['run'] is String ? refId(m['run']) : null;
  final loop = m['runKind'] == 'loop';
  return {
    'railIndex': (m['index'] as num?)?.toInt() ?? int.tryParse(refId(m['ref'])) ?? 0,
    'ticketIds': [for (final s in (m['specs'] is List ? m['specs'] as List : const [])) ?refNumber(s)],
    'mode': m['mode'],
    'profileName': m['profile'],
    'aiEngine': m['engine'],
    'name': m['name'],
    'availability': ?m['availability'],
    if (run != null) ...{
      'status': 'running',
      if (loop) 'loopRunId': run else 'jobId': run,
      'loopId': ?m['loop'],
      'loopName': ?m['loopName'],
      'loopProvider': ?m['provider'],
      'loopModel': ?m['model'],
      'iteration': ?m['iteration'],
      'hold': ?m['hold'],
    },
    if (m['delivery'] is String) 'prDeliveryId': refId(m['delivery']),
    'decision': ?m['decision'],
  };
}

/// Launching rail [railIndex] (`specrails_runs(launch)`): an offer to run
/// through `runMcpOffer`, which shows Desktop's cost preview and asks before
/// it spends. [mission]: the mission the run reports to.
McpOffer railLaunchOffer(
  String pid,
  int railIndex, {
  required String label,
  required String mode,
  String? provider,
  String? model,
  String? effort,
  String? profile,
  String? loopId,
  String? baseBranch,
  int? targetPr,
  String? mission,
}) =>
    McpOffer(
      id: 'launch',
      label: label,
      tier: 'ai-spawn',
      needsConfirm: true,
      tool: 'specrails_runs',
      args: {
        'action': 'launch',
        'project': pid,
        'target': {'rail': railIndex},
        'provider': ?provider,
        'model': ?model,
        'effort': ?effort,
        'options': {
          'mode': mode,
          'loopId': ?loopId,
          'profile': ?profile,
          'baseBranch': ?baseBranch,
          'targetPr': ?targetPr,
          if (mission != null) 'mission': 'mission:$mission',
        },
      },
    );

/// The runs a launch started (`data.launched[].runs`) as run ids, and the
/// delivery it opened, if any.
({List<String> runIds, String? deliveryId}) launchedRuns(McpEnvelope env) {
  final launched = [for (final l in (env.data['launched'] is List ? env.data['launched'] as List : const [])) if (l is Map) l];
  return (
    runIds: [for (final l in launched) for (final r in (l['runs'] is List ? l['runs'] as List : const [])) refId(r)],
    deliveryId: [for (final l in launched) if (l['delivery'] is String) refId(l['delivery'])].firstOrNull,
  );
}

/// Quick spec (`specrails_specs(create, mode:request)`): the spec agent writes
/// the spec from [idea]. Costly, so it runs through `runMcpOffer` (preview and
/// a yes first). The answer is `pending` with the request id the
/// `spec_gen_done` / `spec_gen_error` frames carry.
McpOffer specRequestOffer(
  String pid,
  String idea, {
  required String label,
  required String model,
  required ContextScope scope,
  String? engine,
}) =>
    McpOffer(
      id: 'create',
      label: label,
      tier: 'ai-spawn',
      needsConfirm: true,
      tool: 'specrails_specs',
      args: {
        'action': 'create',
        'project': pid,
        'mode': 'request',
        'body': idea,
        'options': {
          'model': model,
          'aiEngine': ?engine,
          'contextScope': scope.toJson(),
          'contractRefine': scope.contractRefine,
          'waitMs': 0,
        },
      },
    );

int? _toInt(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
