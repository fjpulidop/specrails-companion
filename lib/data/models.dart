// Hand-written DTOs for v1. The drift-proof generator (scripts/generate-mobile-
// types.mjs in the desktop repo) will replace these from server/types.ts later; the
// parsers are deliberately tolerant of camelCase/snake_case + missing fields so a
// schema tweak never crashes the app.
import 'dart:convert';

T? _pick<T>(Map<String, dynamic> m, List<String> keys) {
  for (final k in keys) {
    final v = m[k];
    if (v != null) return v as T;
  }
  return null;
}

double? _toDouble(dynamic v) => v == null ? null : (v as num).toDouble();
int? _toInt(dynamic v) => v == null ? null : (v as num).toInt();

class Project {
  final String id;
  final String name;
  final List<String> providers;
  final List<String> repositoryNames;

  /// Desktop's short project name, used in MCP refs (`mission:<id>`, `delivery:<slug>/<id>`).
  final String? slug;
  Project({required this.id, required this.name, required this.providers, this.repositoryNames = const [], this.slug});
  factory Project.fromJson(Map<String, dynamic> m) => Project(
        id: (m['id'] ?? '').toString(),
        slug: m['slug'] is String ? m['slug'] as String : null,
        name: (m['name'] ?? m['slug'] ?? 'Project').toString(),
        providers: companionProviders(m['providers']),
        repositoryNames: m['repositories'] is List ? (m['repositories'] as List).whereType<Map>().map((e) => '${e['name'] ?? 'Repository'}').toList() : const [],
      );
}

/// Flow states (Desktop `metadata.flow.state`) in which a spec is still being
/// built interactively in a Desktop Flow session. Any other value — delivered,
/// handed_off, discarded, needs-review, unknown or missing — shows no label.
const openFlowStates = {'active', 'paused'};

/// Reads `metadata.flow.state` without trusting the payload's shape.
String? _flowState(dynamic metadata) {
  if (metadata is! Map) return null;
  final flow = metadata['flow'];
  if (flow is! Map) return null;
  final state = flow['state'];
  return state is String && state.isNotEmpty ? state : null;
}

class Ticket {
  final int id;
  final String title;
  final String description;
  final String status;
  final String? priority;
  final List<String> labels;
  final List<String> repositoryIds;
  final String? source;
  /// Raw `metadata.flow.state` from Desktop, if any. Use [inFlow]/[flowPaused].
  final String? flowState;
  Ticket({required this.id, required this.title, required this.description, required this.status, this.priority, required this.labels, this.repositoryIds = const [], this.source, this.flowState});

  /// True while a Desktop Flow session (active or paused) owns this spec.
  bool get inFlow => flowState != null && openFlowStates.contains(flowState);
  bool get flowPaused => flowState == 'paused';

  factory Ticket.fromJson(Map<String, dynamic> m) => Ticket(
        id: _toInt(m['id']) ?? 0,
        title: (m['title'] ?? '').toString(),
        description: (m['description'] ?? '').toString(),
        status: (m['status'] ?? 'todo').toString(),
        priority: m['priority']?.toString(),
        labels: ((m['labels'] ?? const []) as List).map((e) => e.toString()).toList(),
        repositoryIds: ((m['repositoryIds'] ?? const []) as List).whereType<String>().toList(),
        source: m['source'] is String ? m['source'] as String : null,
        flowState: _flowState(m['metadata']),
      );
}

class Job {
  final String id;
  final String command;
  final String status;
  final String? startedAt;
  final String? finishedAt;
  final double? costUsd;
  final String? model;
  final int? durationMs;
  final int? numTurns;
  final int? tokensIn;
  final int? tokensOut;

  /// The provider that ran it (a loop's model lives on its loop run).
  final String? provider;

  /// Desktop's reading of why a failed run stopped (`kind`, `phase`, `detail`…).
  final Map<String, dynamic>? failureDiagnosis;
  Job({
    required this.id,
    required this.command,
    required this.status,
    this.startedAt,
    this.finishedAt,
    this.costUsd,
    this.model,
    this.durationMs,
    this.numTurns,
    this.tokensIn,
    this.tokensOut,
    this.provider,
    this.failureDiagnosis,
  });
  factory Job.fromJson(Map<String, dynamic> m) => Job(
        id: (m['id'] ?? '').toString(),
        command: (m['command'] ?? '').toString(),
        status: (m['status'] ?? 'queued').toString(),
        startedAt: _pick<String>(m, ['startedAt', 'started_at']),
        finishedAt: _pick<String>(m, ['finishedAt', 'finished_at']),
        costUsd: _toDouble(_pick(m, ['total_cost_usd', 'totalCostUsd'])),
        model: m['model']?.toString(),
        durationMs: _toInt(_pick(m, ['duration_ms', 'durationMs'])),
        numTurns: _toInt(_pick(m, ['num_turns', 'numTurns'])),
        tokensIn: _toInt(_pick(m, ['tokens_in', 'tokensIn'])),
        tokensOut: _toInt(_pick(m, ['tokens_out', 'tokensOut'])),
        provider: m['provider']?.toString(),
        failureDiagnosis: m['failureDiagnosis'] is Map ? Map<String, dynamic>.from(m['failureDiagnosis'] as Map) : null,
      );
}

class QueueSnapshot {
  final List<Job> jobs;
  final String? activeJobId;
  final bool paused;
  QueueSnapshot({required this.jobs, this.activeJobId, required this.paused});
  factory QueueSnapshot.fromJson(Map<String, dynamic> m) => QueueSnapshot(
        jobs: ((m['jobs'] ?? const []) as List).map((e) => Job.fromJson(e as Map<String, dynamic>)).toList(),
        activeJobId: _pick<String>(m, ['activeJobId', 'active_job_id']),
        paused: (m['paused'] ?? false) as bool,
      );
}

class SurfaceSpend {
  final String surface;
  final int count;
  final double costUsd;
  SurfaceSpend({required this.surface, required this.count, required this.costUsd});
  factory SurfaceSpend.fromJson(Map<String, dynamic> m) => SurfaceSpend(
        surface: (m['surface'] ?? m['model'] ?? '—').toString(),
        count: _toInt(m['count']) ?? 0,
        costUsd: _toDouble(m['costUsd']) ?? 0,
      );
}

class DailyPoint {
  final String date;
  final double costUsd;
  DailyPoint({required this.date, required this.costUsd});
  factory DailyPoint.fromJson(Map<String, dynamic> m) => DailyPoint(
        date: (m['date'] ?? '').toString(),
        costUsd: _toDouble(_pick(m, ['totalCostUsd', 'costUsd'])) ?? 0,
      );
}

class SpendingSummary {
  final double totalCostUsd;
  final int totalRuns;
  final int totalTokens;
  final double failureRate;
  final double avgCostPerRun;
  final double? deltaPct;
  final List<SurfaceSpend> bySurface;
  final List<SurfaceSpend> byModel;
  final List<DailyPoint> daily;
  SpendingSummary({
    required this.totalCostUsd,
    required this.totalRuns,
    required this.totalTokens,
    required this.failureRate,
    required this.avgCostPerRun,
    required this.deltaPct,
    required this.bySurface,
    required this.byModel,
    required this.daily,
  });
  factory SpendingSummary.empty() => SpendingSummary(
        totalCostUsd: 0,
        totalRuns: 0,
        totalTokens: 0,
        failureRate: 0,
        avgCostPerRun: 0,
        deltaPct: null,
        bySurface: const [],
        byModel: const [],
        daily: const [],
      );
  factory SpendingSummary.fromJson(Map<String, dynamic> m) {
    final s = (m['summary'] ?? m) as Map<String, dynamic>;
    List<SurfaceSpend> surf(String key) =>
        ((m[key] ?? const []) as List).map((e) => SurfaceSpend.fromJson(e as Map<String, dynamic>)).toList();
    return SpendingSummary(
      totalCostUsd: _toDouble(_pick(s, ['totalCostUsd', 'total_cost_usd'])) ?? 0,
      totalRuns: _toInt(_pick(s, ['totalRuns', 'total_runs'])) ?? 0,
      totalTokens: _toInt(s['totalTokens']) ?? 0,
      failureRate: _toDouble(s['failureRate']) ?? 0,
      avgCostPerRun: _toDouble(s['avgCostPerRun']) ?? 0,
      deltaPct: _toDouble(s['deltaPct']),
      bySurface: surf('bySurface'),
      byModel: surf('byModel'),
      daily: ((m['dailyTimeline'] ?? const []) as List).map((e) => DailyPoint.fromJson(e as Map<String, dynamic>)).toList(),
    );
  }
}

class JobEvent {
  final int seq;
  final String type;
  final String text;

  /// The structured payload of step boundaries and the run's close
  /// (`loop_step`, `loop_step_end`, `loop_graph`, `loop_completion`).
  final Map<String, dynamic>? payload;
  JobEvent({required this.seq, required this.type, required this.text, this.payload});
  factory JobEvent.fromJson(Map<String, dynamic> m) {
    final type = (m['event_type'] ?? '').toString();
    Map<String, dynamic>? payload;
    if (structuralJobEvents.contains(type)) {
      final raw = m['payload'];
      try {
        final decoded = raw is String ? jsonDecode(raw) : raw;
        if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return JobEvent(seq: _toInt(m['seq']) ?? 0, type: type, text: payload == null ? _extractEventText(m['payload']) : '', payload: payload);
  }
}

/// Events that shape a run's log (its steps and its close) rather than say
/// anything themselves.
const structuralJobEvents = {'loop_step', 'loop_step_end', 'loop_graph', 'loop_completion'};

/// Pull a human-readable snippet out of a stream-json event payload.
String _extractEventText(dynamic payload) {
  if (payload == null) return '';
  dynamic p = payload;
  if (p is String) {
    try {
      p = jsonDecode(p);
    } catch (_) {
      return p.length > 400 ? p.substring(0, 400) : p;
    }
  }
  if (p is Map) {
    final msg = p['message'];
    if (msg is Map && msg['content'] is List) {
      final parts = (msg['content'] as List)
          .whereType<Map>()
          .where((c) => c['type'] == 'text' && c['text'] is String)
          .map((c) => c['text'] as String);
      final joined = parts.join(' ').trim();
      if (joined.isNotEmpty) return joined;
    }
    for (final k in ['text', 'line', 'result', 'content', 'subtype']) {
      if (p[k] is String && (p[k] as String).trim().isNotEmpty) return p[k] as String;
    }
  }
  return '';
}

// ─── Add Spec: models, context scope, explore draft ─────────────────────────

class SpecModelOption {
  final String value;
  final String label;
  SpecModelOption({required this.value, required this.label});
  factory SpecModelOption.fromJson(Map<String, dynamic> m) =>
      SpecModelOption(value: (m['value'] ?? '').toString(), label: (m['label'] ?? m['value'] ?? '').toString());
}

class DefaultSpecModel {
  final String model;
  final List<SpecModelOption> allowed;
  final List<String> providers;
  DefaultSpecModel({required this.model, required this.allowed, required this.providers});
  factory DefaultSpecModel.fromJson(Map<String, dynamic> m) => DefaultSpecModel(
        model: (m['model'] ?? '').toString(),
        allowed: ((m['allowed'] ?? const []) as List).map((e) => SpecModelOption.fromJson(e as Map<String, dynamic>)).toList(),
        providers: companionProviders(m['providers']),
      );
}

class ContextScope {
  final bool specrails, openspec, full, mcp, contractRefine, userMcp;
  const ContextScope({
    this.specrails = false,
    this.openspec = false,
    this.full = false,
    this.mcp = false,
    this.contractRefine = false,
    this.userMcp = false,
  });
  Map<String, dynamic> toJson() => {
        'specrails': specrails,
        'openspec': openspec,
        'full': full,
        'mcp': mcp,
        'contractRefine': contractRefine,
        'userMcp': userMcp,
      };
}

/// The 6 preset stops of the desktop app's Context Awareness slider (Minimal→Desktop).
/// Quick mode is capped at index 4 (Max); Explore allows all 6.
class ScopePreset {
  final String id;
  final String blurb;
  final ContextScope scope;
  const ScopePreset(this.id, this.blurb, this.scope);
}

const kScopePresets = <ScopePreset>[
  ScopePreset('Minimal', '1× · fastest · no specs', ContextScope()),
  ScopePreset('Light', '1.3× · Specrails specs', ContextScope(specrails: true)),
  ScopePreset('Standard', '1.6× · Specrails + OpenSpec', ContextScope(specrails: true, openspec: true)),
  ScopePreset('Rich', '2× · full repo read', ContextScope(specrails: true, openspec: true, full: true)),
  ScopePreset('Max', '4× · read + Contract Layer', ContextScope(specrails: true, openspec: true, full: true, contractRefine: true)),
  ScopePreset('Desktop', '4–6× · all + MCPs', ContextScope(specrails: true, openspec: true, full: true, mcp: true, contractRefine: true, userMcp: true)),
];

class ChatMessage {
  final String role; // 'user' | 'assistant'
  String text;
  final bool streaming;
  ChatMessage({required this.role, required this.text, this.streaming = false});
}

class SpecDraft {
  final String? title;
  final String? description;
  final String? priority;
  final List<String> labels;
  final List<String> acceptanceCriteria;
  final List<String> chips;
  final bool ready;
  SpecDraft({this.title, this.description, this.priority, this.labels = const [], this.acceptanceCriteria = const [], this.chips = const [], this.ready = false});
  factory SpecDraft.fromJson(Map<String, dynamic> m) {
    final d = (m['draft'] is Map<String, dynamic>) ? m['draft'] as Map<String, dynamic> : m;
    return SpecDraft(
      title: d['title']?.toString(),
      description: d['description']?.toString(),
      priority: d['priority']?.toString(),
      labels: ((d['labels'] ?? const []) as List).map((e) => e.toString()).toList(),
      acceptanceCriteria: ((d['acceptanceCriteria'] ?? const []) as List).map((e) => e.toString()).toList(),
      chips: ((m['chips'] ?? const []) as List).map((e) => e.toString()).toList(),
      ready: m['ready'] == true,
    );
  }
  bool get committable => (title ?? '').trim().isNotEmpty;
}

/// Extract a list payload that may arrive as a bare array or under a named key.
List<Map<String, dynamic>> extractList(dynamic json, String key) {
  if (json is List) return json.cast<Map<String, dynamic>>();
  if (json is Map<String, dynamic>) {
    final v = json[key];
    if (v is List) return v.cast<Map<String, dynamic>>();
  }
  return const [];
}

/// The engines the Companion offers: Claude and Codex. Desktop may list more
/// (Gemini, Kimi…); they are not chosen from the phone.
const companionProviderIds = ['claude', 'codex'];

/// [raw] (Desktop's provider list) narrowed to [companionProviderIds], in
/// Desktop's order.
List<String> companionProviders(Object? raw) => [
  for (final p in (raw is List ? raw : const []))
    if (companionProviderIds.contains('$p')) '$p',
];
