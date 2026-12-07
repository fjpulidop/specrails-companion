import 'inbox_models.dart';
import 'models.dart';
import 'rpc_channel.dart';

/// Typed access to the desktop's `/v1` allow-list. Calls travel over the WebRTC
/// DataChannel as RPC (the desktop authorizes the device once at pairing, so no
/// per-call token is needed). Reads tolerate the desktop app's existing JSON
/// shapes; actions return success booleans.
class DesktopRepository {
  final RpcChannel _rpc;
  DesktopRepository(this._rpc);

  static const _b = '/v1';
  String _p(String pid) => '$_b/projects/${Uri.encodeComponent(pid)}';

  Future<List<Project>> listProjects() async {
    final r = await _rpc.getJson('$_b/projects');
    _ensureOk(r, 'projects');
    return extractList(r.json, 'projects').map(Project.fromJson).toList();
  }

  Future<List<Ticket>> tickets(String pid) async {
    final r = await _rpc.getJson('${_p(pid)}/tickets');
    _ensureOk(r, 'tickets');
    return extractList(r.json, 'tickets').map(Ticket.fromJson).toList();
  }

  Future<List<Job>> jobs(String pid) async {
    final r = await _rpc.getJson('${_p(pid)}/jobs');
    _ensureOk(r, 'jobs');
    return extractList(r.json, 'jobs').map(Job.fromJson).toList();
  }

  /// A failed RPC (timeout / disconnect / server error) must surface as an error
  /// so the UI shows "Could not load" — not a silent empty list that reads as
  /// "no items". `getJson` already replays a cached value as `ok` when one
  /// exists, so this only throws on a genuine, uncached failure.
  void _ensureOk(RpcResult r, String what) {
    if (r.ok) return;
    final detail = (r.json is Map && (r.json as Map)['error'] != null)
        ? (r.json as Map)['error']
        : 'status ${r.status}';
    throw Exception('Failed to load $what ($detail)');
  }

  Future<Job?> job(String pid, String jid) async {
    final r = await _rpc.getJson('${_p(pid)}/jobs/${Uri.encodeComponent(jid)}');
    if (!r.ok) return null;
    final m = r.map;
    final inner = (m['job'] is Map<String, dynamic>) ? m['job'] as Map<String, dynamic> : m;
    return Job.fromJson(inner);
  }

  /// Job + its historical events (so a finished job still shows a log).
  Future<({Job? job, List<JobEvent> events})> jobDetail(String pid, String jid) async {
    final r = await _rpc.getJson('${_p(pid)}/jobs/${Uri.encodeComponent(jid)}');
    if (!r.ok) return (job: null, events: const <JobEvent>[]);
    final m = r.map;
    final inner = (m['job'] is Map<String, dynamic>) ? m['job'] as Map<String, dynamic> : m;
    final events = ((m['events'] ?? const []) as List)
        .map((e) => JobEvent.fromJson(e as Map<String, dynamic>))
        // Lines that say something, plus the step boundaries and the run's
        // close: the phone groups the log by step as Desktop does.
        .where((e) => (const {'assistant', 'user', 'log', 'result'}.contains(e.type) && e.text.trim().isNotEmpty) || e.payload != null)
        .toList();
    return (job: Job.fromJson(inner), events: events);
  }

  /// A loop run's engine (its provider and model live there, not on the job).
  Future<({String? provider, String? model})> loopRunEngine(String pid, String id) async {
    final r = await _rpc.getJson('${_p(pid)}/loop-runs/${Uri.encodeComponent(id)}');
    if (!r.ok) return (provider: null, model: null);
    final run = r.map['loopRun'] is Map ? r.map['loopRun'] as Map : r.map;
    return (provider: run['provider']?.toString(), model: run['model']?.toString());
  }

  Future<QueueSnapshot> queue(String pid) async {
    final r = await _rpc.getJson('${_p(pid)}/queue');
    return QueueSnapshot.fromJson(r.map);
  }

  Future<List<Map<String, dynamic>>> rails(String pid) async {
    final r = await _rpc.getJson('${_p(pid)}/rails');
    final rails = extractList(r.json, 'rails');
    // Running state lives in the top-level `activeJobs` map (keyed by railIndex),
    // NOT on each rail. Fold it back in so the UI knows which rail is running.
    final aj = r.map['activeJobs'];
    if (aj is Map) {
      for (final rail in rails) {
        final idx = rail['railIndex'];
        final active = aj['$idx'] ?? aj[idx];
        if (active is Map) {
          rail['jobId'] = active['jobId'];
          rail['status'] = 'running';
        }
      }
    }
    // rails-as-loops: a rail running a Loop reports via `activeLoopRuns` (not
    // `activeJobs`) — fold it in too, otherwise a loop-running rail shows idle.
    // The entries carry the loop identity + resolved provider/model so the UI can
    // label the run instead of showing the stale persisted `mode`/null engine.
    final alr = r.map['activeLoopRuns'];
    if (alr is Map) {
      for (final rail in rails) {
        final idx = rail['railIndex'];
        final active = alr['$idx'] ?? alr[idx];
        if (active is Map) {
          rail['status'] = 'running';
          rail['loopRunId'] = active['loopRunId'];
          if (active['loopId'] != null) rail['loopId'] = active['loopId'];
          if (active['loopName'] != null) rail['loopName'] = active['loopName'];
          if (active['provider'] != null) rail['loopProvider'] = active['provider'];
          if (active['model'] != null) rail['loopModel'] = active['model'];
          if (active['iteration'] != null) rail['iteration'] = active['iteration'];
        }
      }
    }
    return rails;
  }

  /// The global Loop catalog (published custom loops) for the rail Loop picker.
  /// Returns `[]` when Loops are disabled on the desktop (the route 404s).
  Future<List<Map<String, dynamic>>> loops() async {
    final r = await _rpc.getJson('$_b/loops');
    return r.ok ? extractList(r.json, 'loops') : const [];
  }

  /// The built-in "factory" loops (Implement; older desktops also list retired ones).
  /// Desktop edits built-ins in place; the phone only lists and launches them.
  Future<List<Map<String, dynamic>>> factoryLoops() async {
    final r = await _rpc.getJson('$_b/loops/factory');
    return r.ok ? extractList(r.json, 'factoryLoops') : const [];
  }

  /// A single loop run's live/terminal state — the running surface for a
  /// loop-backed rail (a loop run has no jobId, so it can't be tailed via /jobs).
  Future<Map<String, dynamic>?> loopRun(String pid, String id) async {
    final r = await _rpc.getJson('${_p(pid)}/loop-runs/${Uri.encodeComponent(id)}');
    final lr = r.map['loopRun'];
    return r.ok && lr is Map ? Map<String, dynamic>.from(lr) : null;
  }

  Future<List<Map<String, dynamic>>> activity(String pid) async {
    final r = await _rpc.getJson('${_p(pid)}/activity');
    return extractList(r.json, 'activity');
  }

  /// Spend over [period]: `7d`, `30d` (default) or `90d`.
  Future<SpendingSummary> spending(String pid, {String? provider, String period = '30d'}) async {
    final q = provider != null ? '&provider=${Uri.encodeComponent(provider)}' : '';
    final r = await _rpc.getJson('${_p(pid)}/spending?period=${const {'7d', '30d', '90d'}.contains(period) ? period : '30d'}$q');
    return SpendingSummary.fromJson(r.map);
  }

  // ─── Actions ────────────────────────────────────────────────────────────
  Future<bool> patchTicket(String pid, int tid, {String? status, String? priority, String? title}) async {
    final body = <String, dynamic>{};
    if (status != null) body['status'] = status;
    if (priority != null) body['priority'] = priority;
    if (title != null) body['title'] = title;
    final r = await _rpc.patchJson('${_p(pid)}/tickets/$tid', body);
    return r.ok;
  }

  Future<bool> deleteTicket(String pid, int tid) async {
    final r = await _rpc.deleteJson('${_p(pid)}/tickets/$tid');
    return r.ok;
  }

  Future<({bool ok, String? error})> launchRail(
    String pid,
    int railIndex, {
    required String mode,
    String? profileName,
    String? aiEngine,
    String? model,
    String? loopId,
    String? reasoningEffort,
  }) async {
    // The frozen path is bare `{mode}` (a v1 desktop maps factory modes back).
    // When a Loop is picked, also send `loopId`: a rails-as-loops desktop runs it
    // via the LoopRunManager; an older desktop simply ignores the stripped field.
    final body = <String, dynamic>{'mode': mode};
    if (profileName != null) body['profileName'] = profileName;
    if (aiEngine != null) body['aiEngine'] = aiEngine;
    if (model != null) body['model'] = model; // optional per-launch model, validated against the rail engine
    if (loopId != null) body['loopId'] = loopId;
    if (reasoningEffort != null) body['reasoning_effort'] = reasoningEffort;
    final r = await _rpc.postJson('${_p(pid)}/rails/$railIndex/launch', body);
    return (ok: r.ok, error: r.ok ? null : (r.errorText));
  }

  /// Set a rail's AI engine (provider). `engine: null` clears the override and
  /// falls back to the project's primary provider.
  Future<bool> setRailEngine(String pid, int railIndex, String? engine) async {
    final r = await _rpc.putJson('${_p(pid)}/rails/$railIndex/engine', {'aiEngine': engine});
    return r.ok;
  }

  /// Set a rail's display name (synced to Specrails Desktop). `name: null` or an
  /// empty string clears it back to the default "Rail N" label.
  Future<bool> setRailName(String pid, int railIndex, String? name) async {
    final r = await _rpc.putJson('${_p(pid)}/rails/$railIndex/name', {'name': name});
    return r.ok;
  }

  Future<bool> stopRail(String pid, int railIndex) async {
    final r = await _rpc.postJson('${_p(pid)}/rails/$railIndex/stop');
    return r.ok;
  }

  Future<bool> setRailTickets(String pid, int railIndex, List<int> ticketIds) async {
    final r = await _rpc.putJson('${_p(pid)}/rails/$railIndex/tickets', {'ticketIds': ticketIds});
    return r.ok;
  }

  Future<bool> cancelJob(String pid, String jid) async {
    final r = await _rpc.deleteJson('${_p(pid)}/jobs/${Uri.encodeComponent(jid)}');
    return r.ok;
  }

  Future<bool> pauseQueue(String pid) async => (await _rpc.postJson('${_p(pid)}/queue/pause')).ok;
  Future<bool> resumeQueue(String pid) async => (await _rpc.postJson('${_p(pid)}/queue/resume')).ok;

  /// Quick spec spawns an AI generation on the desktop, which can take well over the
  /// default request timeout — give it a generous window and surface the real
  /// server error (e.g. an invalid model) instead of a generic failure.
  Future<({bool ok, String? error})> quickSpec(String pid, String prompt, {bool contractRefine = false}) async {
    final r = await _rpc.request(
      'POST',
      '${_p(pid)}/tickets/generate-spec',
      body: {'prompt': prompt, 'contractRefine': contractRefine},
      timeout: const Duration(seconds: 180),
    );
    return (ok: r.ok, error: r.ok ? null : (r.errorText));
  }

  Future<({bool ok, String? error})> rawSpec(String pid, String prompt, {String? title}) async {
    final body = <String, dynamic>{'prompt': prompt};
    if (title != null) body['title'] = title;
    final r = await _rpc.postJson('${_p(pid)}/tickets/from-prompt', body);
    return (ok: r.ok, error: r.ok ? null : (r.errorText));
  }

  /// Quick spec is fire-and-forget on the desktop: the POST returns 202 + a
  /// requestId immediately; the real ticket arrives later via the spec_gen_done
  /// WS event (or spec_gen_error). The caller should track that requestId.
  Future<({bool ok, String? error, String? requestId})> quickSpecScoped(
    String pid,
    String idea, {
    required String model,
    required ContextScope scope,
    String? engine,
  }) async {
    final r = await _rpc.request(
      'POST',
      '${_p(pid)}/tickets/generate-spec',
      body: {
        'prompt': idea, // gateway maps prompt→idea
        'model': model,
        'aiEngine': ?engine,
        'contractRefine': scope.contractRefine,
        'contextScope': scope.toJson(),
      },
      timeout: const Duration(seconds: 30),
    );
    if (!r.ok) return (ok: false, error: r.errorText, requestId: null);
    return (ok: true, error: null, requestId: r.map['requestId']?.toString());
  }

  // ─── Models + Explore chat ────────────────────────────────────────────────
  Future<DefaultSpecModel> defaultSpecModel(String pid, {String? provider}) async {
    final q = provider != null ? '?provider=${Uri.encodeComponent(provider)}' : '';
    final r = await _rpc.getJson('${_p(pid)}/default-spec-model$q');
    return DefaultSpecModel.fromJson(r.map);
  }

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

  Future<({bool ok, String? error})> commitFromDraft(
    String pid, {
    required String conversationId,
    required String title,
    String? description,
    String priority = 'medium',
    List<String> labels = const [],
    List<String> acceptanceCriteria = const [],
  }) async {
    final r = await _rpc.postJson('${_p(pid)}/tickets/from-draft', {
      'conversationId': conversationId,
      'title': title,
      'description': ?description,
      'priority': priority,
      if (labels.isNotEmpty) 'labels': labels,
      if (acceptanceCriteria.isNotEmpty) 'acceptanceCriteria': acceptanceCriteria,
    });
    return (ok: r.ok, error: r.ok ? null : (r.errorText));
  }

  // ─── Needs-you inbox (decision remote) ───────────────────────────────────
  /// The Desktop inbox across the projects this device may see, with the safe
  /// actions each row offers. Never read through the persistent RPC cache: an
  /// old decision list must not outlive the state it described.
  Future<InboxSnapshot> inbox() async {
    final r = await _rpc.request('GET', '$_b/inbox');
    _ensureOk(r, 'inbox');
    return InboxSnapshot.fromJson(r.json);
  }

  /// The question a paused run waits on, or null when none is pending.
  Future<String?> inboxQuestion(String pid, String runId) async {
    final r = await _rpc.getJson('${_p(pid)}/inbox/runs/${Uri.encodeComponent(runId)}/question');
    _ensureOk(r, 'question');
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
