// DTOs for the Desktop "Needs you" inbox as MCP v2 serves it
// (`specrails_inbox(list, view:detail)`). Parsers are tolerant: a missing or
// unknown field never crashes the app, an unknown kind or offer simply offers
// nothing.

import 'mcp_client.dart';

/// What a row is about. Order is the lamp's urgency order in the UI.
/// `connection`: a mission whose provider could not be reached stopped waiting
/// for the network and needs the person (Desktop's `network-wait` mission card).
enum InboxKind { question, review, blocked, connection, failed, budget, jira, other }

InboxKind _kind(Object? v) => switch (v) {
      'question' => InboxKind.question,
      'review' => InboxKind.review,
      'blocked' => InboxKind.blocked,
      'failed' => InboxKind.failed,
      'budget' => InboxKind.budget,
      'jira' => InboxKind.jira,
      _ => InboxKind.other,
    };

/// A one-tap decision the phone offers on a row. Each runs one of the offers
/// Desktop makes for the item (its `state.offers`); merge, discard, settings
/// and the rest stay in "See options" or on Desktop.
enum InboxActionId { answer, approve, resume, retry, createPr }

class InboxAction {
  final InboxActionId id;

  /// `false` when the MCP permission tier behind the action is off on Desktop.
  final bool enabled;

  /// The Desktop offer it runs (its exact tool call).
  final McpOffer? offer;
  const InboxAction(this.id, {this.enabled = true, this.offer});
}

bool _runCall(McpOffer o, String action) => o.tool == 'specrails_runs' && o.args['action'] == action;

/// The one safe action a row offers, chosen from Desktop's offers the way the
/// phone always chose it: answer a question; resume a held run (a budget hold
/// resumes plainly first, so a run cap asks how to go on); for a failed or
/// blocked run, its top remedy when that is Continue (a run) or Start over;
/// a draft PR for a delivery on review. Null when none applies.
InboxAction? primaryInboxAction(InboxKind kind, String? subject, String? decision, List<McpOffer> offers) {
  InboxAction of(InboxActionId id, McpOffer offer) => InboxAction(id, enabled: !offer.off, offer: offer);
  McpOffer? find(bool Function(McpOffer o) test) => offers.where(test).firstOrNull;
  if (kind == InboxKind.question) {
    final answer = find((o) => o.id == 'answer' && o.tool == 'specrails_inbox');
    if (answer != null) return of(InboxActionId.answer, answer);
    // An approval: Approve is the one tap; Reject stays under the row's options.
    final approve = find((o) => o.id == 'approve' && o.tool == 'specrails_inbox');
    return approve == null ? null : of(InboxActionId.approve, approve);
  }
  final resume = find((o) => _runCall(o, 'resume') && o.id == 'resume');
  if (resume != null) return of(InboxActionId.resume, resume);
  final budget = find((o) => _runCall(o, 'resume'));
  if (budget != null) {
    return of(
      InboxActionId.resume,
      McpOffer(id: 'resume', label: budget.label, tier: budget.tier, needsConfirm: budget.needsConfirm, off: budget.off, tool: budget.tool, args: {'action': 'resume', 'ref': budget.args['ref']}),
    );
  }
  final limit = find((o) => _runCall(o, 'limit') && o.args['choice'] == 'resume_now');
  if (limit != null) return of(InboxActionId.resume, limit);
  if (kind == InboxKind.failed || kind == InboxKind.blocked) {
    // The top remedy a phone can act on (logs and spec edits need the desk).
    final remedy = find((o) => o.id.startsWith('remedy.') && o.id != 'remedy.open-logs' && o.id != 'remedy.edit-spec');
    if (remedy?.id == 'remedy.continue' && (subject ?? '').startsWith('run:')) return of(InboxActionId.resume, remedy!);
    if (remedy?.id == 'remedy.retry') return of(InboxActionId.retry, remedy!);
  }
  // A mission that stopped waiting for its provider's network: one tap continues it.
  final network = find((o) => o.id == 'network.resume' && o.tool == 'specrails_missions');
  if (network != null) return of(InboxActionId.retry, network);
  if (kind == InboxKind.review && decision == 'on_review') {
    final pr = find((o) => o.id == 'decide.create_pr');
    if (pr != null) return of(InboxActionId.createPr, pr);
  }
  return null;
}

/// The `inbox:<id>` ref of an item id (written as MCP writes it).
String inboxRefOf(String id) => 'inbox:${RegExp(r'^[A-Za-z0-9._~:@-]+$').hasMatch(id) ? id : Uri.encodeComponent(id)}';

/// The item id an `inbox:<id>` ref names.
String inboxIdOf(Object? ref) {
  final s = '${ref ?? ''}';
  final id = s.startsWith('inbox:') ? s.substring(6) : s;
  try {
    return Uri.decodeComponent(id);
  } catch (_) {
    return id;
  }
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

  /// Desktop's state version of the row: changes when what it needs changes. A
  /// snooze only holds while it is unchanged; Done refuses a newer state.
  final String version;
  final InboxDiagnosis? diagnosis;
  final List<InboxAction> actions;

  /// The run or delivery the row is about (`run:<project>/<id>`, `delivery:…`).
  final String? subject;

  /// A delivery row's decision (`on_review`…).
  final String? decision;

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
    this.subject,
    this.decision,
    this.isCap = false,
  });

  /// The ref MCP calls address the row by.
  String get ref => inboxRefOf(id);

  /// The one inline button: the first offered action.
  InboxAction? get primary => actions.isEmpty ? null : actions.first;

  /// The delivery a review row is about.
  String get deliveryId => (subject ?? '').startsWith('delivery:') ? refIdOf(subject!) : id.split(':').last;

  /// An item of `specrails_inbox(list, view: detail)`.
  static InboxItem? fromMcp(Object? raw) {
    if (raw is! Map || raw['ref'] is! String) return null;
    final id = inboxIdOf(raw['ref']);
    if (id.isEmpty) return null;
    String? str(Object? v) => v is String && v.isNotEmpty ? v : null;
    final state = raw['state'] is Map ? raw['state'] as Map : const {};
    final offers = [for (final o in (state['offers'] is List ? state['offers'] as List : const [])) ?McpOffer.fromJson(o)];
    // Desktop lists it as a mission card; its moves say it is a lost connection.
    final kind = offers.any((o) => o.id == 'network.resume' && o.tool == 'specrails_missions') ? InboxKind.connection : _kind(raw['kind']);
    final subject = str(raw['subject']);
    final decision = str(raw['decision']);
    final projectId = str(raw['projectId']) ?? id.split(':').first;
    final primary = primaryInboxAction(kind, subject, decision, offers);
    return InboxItem(
      id: id,
      projectId: projectId,
      projectName: str(raw['projectName']) ?? str(raw['project']) ?? projectId,
      kind: kind,
      title: str(raw['title']) ?? id,
      detail: str(raw['detail']),
      at: DateTime.tryParse('${raw['at']}')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
      version: '${state['version'] ?? ''}',
      diagnosis: InboxDiagnosis.fromJson(raw['diagnosis']),
      actions: [?primary],
      subject: subject,
      decision: decision,
      isCap: raw['cap'] is Map,
    );
  }
}

/// The id a v2 ref names (`delivery:shop/d1` → `d1`).
String refIdOf(String ref) {
  final slash = ref.lastIndexOf('/');
  final tail = slash >= 0 ? ref.substring(slash + 1) : ref.substring(ref.indexOf(':') + 1);
  try {
    return Uri.decodeComponent(tail);
  } catch (_) {
    return tail;
  }
}

class InboxSnapshot {
  final List<InboxItem> items;
  final DateTime generatedAt;
  const InboxSnapshot(this.items, this.generatedAt);
  static final empty = InboxSnapshot(const [], DateTime.fromMillisecondsSinceEpoch(0));

  /// The items of every page of `specrails_inbox(list, view: detail)`, newest
  /// first (ties by id), as the phone has always listed them.
  factory InboxSnapshot.fromMcp(Iterable<Object?> raw, {DateTime? at}) {
    final items = [for (final e in raw) ?InboxItem.fromMcp(e)];
    items.sort((a, b) {
      final byAge = b.at.compareTo(a.at);
      return byAge != 0 ? byAge : a.id.compareTo(b.id);
    });
    return InboxSnapshot(items, at ?? DateTime.now());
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

/// Desktop holds the action until the person says yes: its preview and the
/// token to resend with (the confirmation sheet shows it).
class InboxConfirm extends InboxOutcome {
  final McpConfirmation confirmation;
  const InboxConfirm(this.confirmation);
}

class InboxFailed extends InboxOutcome {
  final String? detail;
  const InboxFailed([this.detail]);
}

/// What an inbox action's MCP answer means for the row.
InboxOutcome inboxOutcomeOf(McpEnvelope env) {
  if (env.needsConfirmation) return InboxConfirm(env.confirmation!);
  if (env.ok) return InboxDone(prUrl: env.data['prUrl'] is String ? env.data['prUrl'] as String : null);
  switch (env.errorCode) {
    case 'unauthorized':
      return const InboxTierOff();
    case 'budget_exceeded':
      final cap = env.error['budget'] is Map ? env.error['budget'] as Map : const {};
      double num0(Object? v) => v is num ? v.toDouble() : 0;
      return InboxOverBudget(period: '${cap['period'] ?? 'day'}', budgetUsd: num0(cap['budgetUsd']), spentUsd: num0(cap['spentUsd']));
    // The item, run or delivery moved on before the tap landed (answered, relaunched, decided).
    case 'stale' || 'held' || 'not_found' || 'conflict':
      return const InboxStale();
    case 'offline':
      return const InboxFailed('offline');
  }
  return InboxFailed(env.errorMessage ?? (env.summary.isNotEmpty ? env.summary : env.errorCode));
}
