import '../core/desktop_connection.dart';
import '../core/pinned_http.dart';
import 'models.dart';

/// Typed access to the gateway's /v1 allow-list. Every call carries the device
/// token via the pinned client. Reads tolerate the desktop app's existing JSON shapes;
/// actions return success booleans.
class DesktopRepository {
  final DesktopConnection conn;
  DesktopRepository(this.conn);

  PinnedHttp get _http => PinnedHttp(fingerprint: conn.fingerprint, token: conn.token);
  String get _b => '${conn.baseUrl}/v1';
  String _p(String pid) => '$_b/projects/${Uri.encodeComponent(pid)}';

  Future<List<Project>> listProjects() async {
    final r = await _http.getJson('$_b/projects');
    return extractList(r.json, 'projects').map(Project.fromJson).toList();
  }

  Future<List<Ticket>> tickets(String pid) async {
    final r = await _http.getJson('${_p(pid)}/tickets');
    return extractList(r.json, 'tickets').map(Ticket.fromJson).toList();
  }

  Future<List<Job>> jobs(String pid) async {
    final r = await _http.getJson('${_p(pid)}/jobs');
    return extractList(r.json, 'jobs').map(Job.fromJson).toList();
  }

  Future<Job?> job(String pid, String jid) async {
    final r = await _http.getJson('${_p(pid)}/jobs/${Uri.encodeComponent(jid)}');
    if (!r.ok) return null;
    final m = r.map;
    final inner = (m['job'] is Map<String, dynamic>) ? m['job'] as Map<String, dynamic> : m;
    return Job.fromJson(inner);
  }

  /// Job + its historical events (so a finished job still shows a log).
  Future<({Job? job, List<JobEvent> events})> jobDetail(String pid, String jid) async {
    final r = await _http.getJson('${_p(pid)}/jobs/${Uri.encodeComponent(jid)}');
    if (!r.ok) return (job: null, events: const <JobEvent>[]);
    final m = r.map;
    final inner = (m['job'] is Map<String, dynamic>) ? m['job'] as Map<String, dynamic> : m;
    final events = ((m['events'] ?? const []) as List)
        .map((e) => JobEvent.fromJson(e as Map<String, dynamic>))
        .where((e) => const {'assistant', 'user', 'log', 'result'}.contains(e.type) && e.text.trim().isNotEmpty)
        .toList();
    return (job: Job.fromJson(inner), events: events);
  }

  Future<QueueSnapshot> queue(String pid) async {
    final r = await _http.getJson('${_p(pid)}/queue');
    return QueueSnapshot.fromJson(r.map);
  }

  Future<List<Map<String, dynamic>>> rails(String pid) async {
    final r = await _http.getJson('${_p(pid)}/rails');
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
    return rails;
  }

  Future<List<Map<String, dynamic>>> activity(String pid) async {
    final r = await _http.getJson('${_p(pid)}/activity');
    return extractList(r.json, 'activity');
  }

  Future<SpendingSummary> spending(String pid, {String? provider}) async {
    final q = provider != null ? '&provider=${Uri.encodeComponent(provider)}' : '';
    final r = await _http.getJson('${_p(pid)}/spending?period=30d$q');
    return SpendingSummary.fromJson(r.map);
  }

  // ─── Actions ────────────────────────────────────────────────────────────
  Future<bool> patchTicket(String pid, int tid, {String? status, String? priority, String? title}) async {
    final body = <String, dynamic>{};
    if (status != null) body['status'] = status;
    if (priority != null) body['priority'] = priority;
    if (title != null) body['title'] = title;
    final r = await _http.patchJson('${_p(pid)}/tickets/$tid', body);
    return r.ok;
  }

  Future<bool> deleteTicket(String pid, int tid) async {
    final r = await _http.deleteJson('${_p(pid)}/tickets/$tid');
    return r.ok;
  }

  Future<({bool ok, String? error})> launchRail(String pid, int railIndex, {required String mode, String? profileName, String? aiEngine, String? model}) async {
    final body = <String, dynamic>{'mode': mode};
    if (profileName != null) body['profileName'] = profileName;
    if (aiEngine != null) body['aiEngine'] = aiEngine;
    if (model != null) body['model'] = model; // ultracode model
    final r = await _http.postJson('${_p(pid)}/rails/$railIndex/launch', body);
    return (ok: r.ok, error: r.ok ? null : (r.map['error']?.toString() ?? 'HTTP ${r.status}'));
  }

  /// Set a rail's AI engine (provider). `engine: null` clears the override and
  /// falls back to the project's primary provider.
  Future<bool> setRailEngine(String pid, int railIndex, String? engine) async {
    final r = await _http.putJson('${_p(pid)}/rails/$railIndex/engine', {'aiEngine': engine});
    return r.ok;
  }

  /// Set a rail's display name (synced to Specrails Desktop). `name: null` or an
  /// empty string clears it back to the default "Rail N" label.
  Future<bool> setRailName(String pid, int railIndex, String? name) async {
    final r = await _http.putJson('${_p(pid)}/rails/$railIndex/name', {'name': name});
    return r.ok;
  }

  Future<bool> stopRail(String pid, int railIndex) async {
    final r = await _http.postJson('${_p(pid)}/rails/$railIndex/stop');
    return r.ok;
  }

  Future<bool> setRailTickets(String pid, int railIndex, List<int> ticketIds) async {
    final r = await _http.putJson('${_p(pid)}/rails/$railIndex/tickets', {'ticketIds': ticketIds});
    return r.ok;
  }

  Future<bool> cancelJob(String pid, String jid) async {
    final r = await _http.deleteJson('${_p(pid)}/jobs/${Uri.encodeComponent(jid)}');
    return r.ok;
  }

  Future<bool> pauseQueue(String pid) async => (await _http.postJson('${_p(pid)}/queue/pause')).ok;
  Future<bool> resumeQueue(String pid) async => (await _http.postJson('${_p(pid)}/queue/resume')).ok;

  /// Quick spec spawns an AI generation on the desktop, which can take well over the
  /// default request timeout — give it a generous window and surface the real
  /// server error (e.g. an invalid model) instead of a generic failure.
  Future<({bool ok, String? error})> quickSpec(String pid, String prompt, {bool contractRefine = false}) async {
    final r = await _http.request(
      'POST',
      '${_p(pid)}/tickets/generate-spec',
      body: {'prompt': prompt, 'contractRefine': contractRefine},
      timeout: const Duration(seconds: 180),
    );
    return (ok: r.ok, error: r.ok ? null : (r.map['error']?.toString() ?? 'HTTP ${r.status}'));
  }

  Future<({bool ok, String? error})> rawSpec(String pid, String prompt, {String? title}) async {
    final body = <String, dynamic>{'prompt': prompt};
    if (title != null) body['title'] = title;
    final r = await _http.postJson('${_p(pid)}/tickets/from-prompt', body);
    return (ok: r.ok, error: r.ok ? null : (r.map['error']?.toString() ?? 'HTTP ${r.status}'));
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
    final r = await _http.request(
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
    if (!r.ok) return (ok: false, error: r.map['error']?.toString() ?? 'HTTP ${r.status}', requestId: null);
    return (ok: true, error: null, requestId: r.map['requestId']?.toString());
  }

  // ─── Models + Explore chat ────────────────────────────────────────────────
  Future<DefaultSpecModel> defaultSpecModel(String pid, {String? provider}) async {
    final q = provider != null ? '?provider=${Uri.encodeComponent(provider)}' : '';
    final r = await _http.getJson('${_p(pid)}/default-spec-model$q');
    return DefaultSpecModel.fromJson(r.map);
  }

  Future<({String? id, String? error})> createConversation(String pid, {required String model, required ContextScope scope, String? engine}) async {
    final r = await _http.postJson('${_p(pid)}/chat/conversations', {
      'kind': 'explore',
      'model': model,
      'aiEngine': ?engine,
      'contextScope': scope.toJson(),
    });
    if (!r.ok) return (id: null, error: r.map['error']?.toString() ?? 'HTTP ${r.status}');
    final conv = (r.map['conversation'] is Map<String, dynamic>) ? r.map['conversation'] as Map<String, dynamic> : r.map;
    return (id: conv['id']?.toString(), error: null);
  }

  Future<({bool ok, String? error})> sendMessage(String pid, String cid, String text) async {
    final r = await _http.postJson('${_p(pid)}/chat/conversations/${Uri.encodeComponent(cid)}/messages', {'text': text, 'lightweight': true});
    return (ok: r.ok, error: r.ok ? null : (r.map['error']?.toString() ?? 'HTTP ${r.status}'));
  }

  Future<void> interruptStream(String pid, String cid) async {
    await _http.deleteJson('${_p(pid)}/chat/conversations/${Uri.encodeComponent(cid)}/messages/stream');
  }

  Future<SpecDraft?> specDraft(String pid, String cid) async {
    final r = await _http.getJson('${_p(pid)}/chat/conversations/${Uri.encodeComponent(cid)}/spec-draft');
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
    final r = await _http.postJson('${_p(pid)}/tickets/from-draft', {
      'conversationId': conversationId,
      'title': title,
      'description': ?description,
      'priority': priority,
      if (labels.isNotEmpty) 'labels': labels,
      if (acceptanceCriteria.isNotEmpty) 'acceptanceCriteria': acceptanceCriteria,
    });
    return (ok: r.ok, error: r.ok ? null : (r.map['error']?.toString() ?? 'HTTP ${r.status}'));
  }
}
