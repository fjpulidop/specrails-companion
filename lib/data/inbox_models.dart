// DTOs for the Desktop "Needs you" inbox as the paired gateway serves it
// (`GET /v1/inbox`). Parsers are tolerant: a missing or unknown field never
// crashes the app, an unknown kind or action simply offers nothing.

/// What a row is about. Order is the lamp's urgency order in the UI.
enum InboxKind { question, review, blocked, failed, budget, jira, other }

InboxKind _kind(Object? v) => switch (v) {
      'question' => InboxKind.question,
      'review' => InboxKind.review,
      'blocked' => InboxKind.blocked,
      'failed' => InboxKind.failed,
      'budget' => InboxKind.budget,
      'jira' => InboxKind.jira,
      _ => InboxKind.other,
    };

/// A decision the phone may run. Mirrors the gateway's closed set; everything
/// else (merge, discard, force-push, settings) stays on Desktop.
enum InboxActionId { answer, resume, retry, createPr }

InboxActionId? _action(Object? v) => switch (v) {
      'answer' => InboxActionId.answer,
      'resume' => InboxActionId.resume,
      'retry' => InboxActionId.retry,
      'create-pr' => InboxActionId.createPr,
      _ => null,
    };

class InboxAction {
  final InboxActionId id;

  /// `false` when the MCP permission tier behind the action is off on Desktop.
  final bool enabled;
  const InboxAction(this.id, {this.enabled = true});
}

/// Why a failed / blocked run stopped, in the fields the phone needs.
class InboxDiagnosis {
  final String kind;
  final bool confident;
  final String? phase;
  final int? rounds;
  final String? detail;
  const InboxDiagnosis({required this.kind, required this.confident, this.phase, this.rounds, this.detail});

  static InboxDiagnosis? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = raw['kind'];
    if (kind is! String) return null;
    return InboxDiagnosis(
      kind: kind,
      confident: raw['confidence'] == 'high',
      phase: raw['phase'] is String ? raw['phase'] as String : null,
      rounds: raw['rounds'] is num ? (raw['rounds'] as num).toInt() : null,
      detail: raw['detail'] is String ? raw['detail'] as String : null,
    );
  }
}

class InboxItem {
  final String id;
  final String projectId;
  final String projectName;
  final InboxKind kind;
  final String title;
  final String? detail;
  final DateTime at;

  /// Changes when the underlying state changes; a snooze only holds while it is unchanged.
  final String version;
  final InboxDiagnosis? diagnosis;
  final List<InboxAction> actions;

  /// Identities the gateway wants posted back with an action.
  final String? runId;
  final String? sourceId;
  final int? railIndex;
  final String? expectedDecision;

  /// The inbox cap payload of a "budget reached" row (Raise happens on Desktop).
  final bool isCap;
  const InboxItem({
    required this.id,
    required this.projectId,
    required this.projectName,
    required this.kind,
    required this.title,
    required this.at,
    required this.version,
    this.detail,
    this.diagnosis,
    this.actions = const [],
    this.runId,
    this.sourceId,
    this.railIndex,
    this.expectedDecision,
    this.isCap = false,
  });

  /// The one inline button: the first offered action.
  InboxAction? get primary => actions.isEmpty ? null : actions.first;

  static InboxItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], projectId = raw['projectId'];
    if (id is! String || projectId is! String) return null;
    final companion = raw['companion'] is Map ? raw['companion'] as Map : const {};
    final actions = <InboxAction>[];
    for (final a in (companion['actions'] is List ? companion['actions'] as List : const [])) {
      if (a is! Map) continue;
      final aid = _action(a['id']);
      if (aid != null) actions.add(InboxAction(aid, enabled: a['enabled'] != false));
    }
    String? str(Object? v) => v is String && v.isNotEmpty ? v : null;
    return InboxItem(
      id: id,
      projectId: projectId,
      projectName: str(raw['projectName']) ?? projectId,
      kind: _kind(raw['kind']),
      title: str(raw['title']) ?? id,
      detail: str(raw['detail']),
      at: DateTime.tryParse('${raw['at']}')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
      version: '${raw['version'] ?? ''}',
      diagnosis: InboxDiagnosis.fromJson(raw['diagnosis']),
      actions: actions,
      runId: str(companion['runId']),
      sourceId: str(companion['sourceId']),
      railIndex: companion['railIndex'] is num ? (companion['railIndex'] as num).toInt() : null,
      expectedDecision: str(companion['expectedDecision']),
      isCap: raw['action'] == 'raise-cap',
    );
  }
}

class InboxSnapshot {
  final List<InboxItem> items;
  final DateTime generatedAt;
  const InboxSnapshot(this.items, this.generatedAt);
  static final empty = InboxSnapshot(const [], DateTime.fromMillisecondsSinceEpoch(0));

  factory InboxSnapshot.fromJson(Object? raw) {
    final m = raw is Map ? raw : const {};
    final items = <InboxItem>[];
    for (final e in (m['items'] is List ? m['items'] as List : const [])) {
      final item = InboxItem.fromJson(e);
      if (item != null) items.add(item);
    }
    return InboxSnapshot(items, DateTime.tryParse('${m['generatedAt']}') ?? DateTime.now());
  }
}

class InboxGroup {
  final String projectId;
  final String projectName;
  final List<InboxItem> items;
  const InboxGroup(this.projectId, this.projectName, this.items);
}

/// Groups by project (a project's first row decides group order, so the newest
/// waiting thing leads), keeping the server's newest-first order inside each.
List<InboxGroup> groupInbox(Iterable<InboxItem> items) {
  final order = <String>[];
  final byProject = <String, List<InboxItem>>{};
  final names = <String, String>{};
  for (final item in items) {
    if (!byProject.containsKey(item.projectId)) order.add(item.projectId);
    byProject.putIfAbsent(item.projectId, () => []).add(item);
    names[item.projectId] = item.projectName;
  }
  return [for (final id in order) InboxGroup(id, names[id]!, byProject[id]!)];
}

/// A snooze key: an item hides only while its state version is unchanged.
String snoozeKey(InboxItem item) => '${item.id}|${item.version}';

/// What an action ended in.
sealed class InboxOutcome {
  const InboxOutcome();
}

class InboxDone extends InboxOutcome {
  /// e.g. the draft PR URL when one was created.
  final String? prUrl;
  const InboxDone({this.prUrl});
}

/// The run is held by a spend cap; `period == 'run'` offers Continue / Raise.
class InboxOverBudget extends InboxOutcome {
  final String period;
  final double budgetUsd;
  final double spentUsd;
  const InboxOverBudget({required this.period, required this.budgetUsd, required this.spentUsd});
  bool get isRunCap => period == 'run';
}

/// The permission tier behind the action is off on Desktop.
class InboxTierOff extends InboxOutcome {
  const InboxTierOff();
}

/// The thing changed on Desktop before the tap landed (nothing pending, stale).
class InboxStale extends InboxOutcome {
  const InboxStale();
}

class InboxFailed extends InboxOutcome {
  final String? detail;
  const InboxFailed([this.detail]);
}
