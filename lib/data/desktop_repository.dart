import 'inbox_models.dart';
import 'mcp_client.dart';
import 'mission_models.dart' show modelCatalogOf;
import 'models.dart';
import 'rpc_channel.dart';

/// Typed access to Desktop for the screens. Projects, specs, rails, runs, the
/// queue, loops, profiles, spend, the inbox and the Explore chat go through
/// Desktop's MCP v2 tools (`POST /v1/mcp/:tool`, the same surface an MCP client
/// gets: permission tiers, confirmations, localized text). Calls travel over the WebRTC DataChannel as RPC (the
/// desktop authorizes the device once at pairing). Reads replay their last
/// answer while Desktop is unreachable; actions return success booleans.
class DesktopRepository {
  final RpcChannel _rpc;
  final McpClient _mcp;
  DesktopRepository(this._rpc, {McpClient? mcp}) : _mcp = mcp ?? McpClient(_rpc, language: () => 'en');

  static const _b = '/v1';

  /// Ref ids MCP writes as they are (others percent-encoded).
  static final _safeRefId = RegExp(r'^[A-Za-z0-9._~:@-]+$');
  String _p(String pid) => '$_b/projects/${Uri.encodeComponent(pid)}';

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

  // ─── Explore chat ─────────────────────────────────────────────────────────
  /// A new Explore conversation (`specrails_missions(chat_create)`): its id
  /// (the one the `chat_stream` / `spec_draft.update` frames carry).
  Future<({String? id, String? error})> createConversation(String pid, {required String model, required ContextScope scope, String? engine}) async {
    final env = await _mcp.call('specrails_missions', {
      'action': 'chat_create',
      'project': pid,
      'model': model,
      'provider': ?engine,
      'options': {'kind': 'explore', 'contextScope': scope.toJson()},
    });
    if (!env.ok) return (id: null, error: _failure(env));
    final ref = env.data['ref'];
    return ref is String && ref.isNotEmpty ? (id: refId(ref), error: null) : (id: null, error: _failure(env));
  }

  /// Sends a turn; the reply streams over the event channel, so this does not wait for it.
  Future<({bool ok, String? error})> sendMessage(String pid, String cid, String text) async {
    final env = await _mcp.call('specrails_missions', {
      'action': 'chat_send',
      'project': pid,
      'ref': _chatRef(cid),
      'message': text,
      'options': {'lightweight': true, 'waitMs': 0},
    });
    return (ok: env.ok, error: env.ok ? null : _failure(env));
  }

  static String _chatRef(String cid) => 'chat:${_safeRefId.hasMatch(cid) ? cid : Uri.encodeComponent(cid)}';

  Future<void> interruptStream(String pid, String cid) async {
    await _mcp.call('specrails_missions', {'action': 'chat_abort', 'project': pid, 'ref': _chatRef(cid)});
  }

  // ─── Needs-you inbox (decision remote) ───────────────────────────────────
  /// The Desktop inbox across the projects this device may see, each row with
  /// Desktop's offers. Never read through the offline cache: an old decision
  /// list must not outlive the state it described.
  Future<InboxSnapshot> inbox() async {
    final items = await _all('specrails_inbox', {'action': 'list', 'view': 'detail', 'limit': 100}, 'inbox', cached: false);
    return InboxSnapshot.fromMcp(items);
  }

  /// The question a paused run waits on, or null when none is pending.
  Future<String?> inboxQuestion(InboxItem item) async {
    final env = await _mcp.read('specrails_inbox', {'action': 'open', 'ref': item.ref});
    // Answered (or gone) since the list was read: nothing waits any more.
    if (!env.ok && env.errorCode == 'not_found') return null;
    _ensureOk(env, 'question');
    final question = env.data['question'];
    return question is Map && question['kind'] != 'approval' && question['text'] is String && (question['text'] as String).trim().isNotEmpty
        ? question['text'] as String
        : null;
  }

  Future<InboxOutcome> answerQuestion(InboxItem item, String answer) => _inboxAction(item, InboxActionId.answer, extra: {'answer': answer});

  /// Resume a held run (or continue a failed one). Desktop may ask for a yes
  /// first ([InboxConfirm]). A run held at its per-run cap answers with
  /// [InboxOverBudget] (`isRunCap`); resend with [ignoreCap] or [raiseTo].
  Future<InboxOutcome> resumeRun(InboxItem item, {bool ignoreCap = false, double? raiseTo}) => _inboxAction(
        item,
        InboxActionId.resume,
        options: {if (ignoreCap) 'runCap': 'ignore', 'runCapUsd': ?raiseTo},
      );

  /// Approve what the agent asks for (an approval card).
  Future<InboxOutcome> approve(InboxItem item) => _inboxAction(item, InboxActionId.approve);

  /// Start the failed attempt over on its rail, from the same source.
  Future<InboxOutcome> retryRun(InboxItem item) => _inboxAction(item, InboxActionId.retry);

  /// Push the branch and open a draft PR (Desktop always asks first).
  Future<InboxOutcome> createDraftPr(InboxItem item) => _inboxAction(item, InboxActionId.createPr);

  /// Resend an action Desktop held for the person's yes.
  Future<InboxOutcome> confirmInboxAction(McpConfirmation confirmation) async => inboxOutcomeOf(await _mcp.confirm(confirmation));

  Future<InboxOutcome> _inboxAction(InboxItem item, InboxActionId id, {Map<String, dynamic> extra = const {}, Map<String, dynamic> options = const {}}) async {
    final offer = item.actions.where((a) => a.id == id).firstOrNull?.offer;
    if (offer == null) return const InboxStale();
    final call = options.isEmpty ? offer : offer.withOptions(options);
    return inboxOutcomeOf(await _mcp.run(call, extra: extra));
  }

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

/// Launching a mission's rail-launch card [cardId] with the person's edits
/// (`specrails_missions(card_decide, launch)`): Desktop assigns the specs,
/// launches and records the launch on the card's message in one call. Costly:
/// it runs through `runMcpOffer` (cost preview and a yes first).
McpOffer railCardLaunchOffer(
  String mission,
  String cardId, {
  required String label,
  required Object rail,
  required List<int> specIds,
  required String mode,
  String? railName,
  String? provider,
  String? model,
  String? effort,
  String? profile,
  String? loopId,
  String? baseBranch,
  int? targetPr,
}) =>
    McpOffer(
      id: 'launch',
      label: label,
      tier: 'ai-spawn',
      needsConfirm: true,
      tool: 'specrails_missions',
      args: {
        'action': 'card_decide',
        'ref': 'mission:$mission',
        'cardId': cardId,
        'decision': 'launch',
        'provider': ?provider,
        'model': ?model,
        'effort': ?effort,
        'options': {
          'rail': rail,
          'railName': ?railName,
          'specIds': specIds,
          'mode': mode,
          'loopId': ?loopId,
          'profile': ?profile,
          'baseBranch': ?baseBranch,
          'targetPr': ?targetPr,
        },
      },
    );

/// What a card launch started: its rail and its runs (ids).
({int? railIndex, List<String> runIds}) cardLaunchOf(McpEnvelope env) => (
      railIndex: env.data['rail'] == null ? null : refNumber(env.data['rail']),
      runIds: [for (final r in (env.data['runs'] is List ? env.data['runs'] as List : const [])) refId(r)],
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
