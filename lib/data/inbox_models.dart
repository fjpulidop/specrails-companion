// DTOs for the Desktop "Needs you" inbox as MCP v2 serves it
// (`specrails_inbox(list, view:detail)`). Parsers are tolerant: a missing or
// unknown field never crashes the app, an unknown kind simply reads as
// "needs you" and an unknown offer is left to Desktop.

import 'mcp_client.dart';

/// What a row is about:
/// - `stopped`: a Spec stopped (a rule stopped it on a rail, or its delivery was taken back);
/// - `amendment`: the agent asked to change a criterion and waits for the answer;
/// - `delivery`: everything passes and publishing waits for the person's word;
/// - `intent`: an Intent, or a plan of several, that waits for the person to agree to it or to answer what it asks;
/// - `chain`: a chain that Specrails held, or that waits because one of its Specs stopped;
/// - `limit`: a spend limit of the project or the app is reached;
/// - `jira`: a write to Jira that failed for good;
/// - `mission`: a mission that stopped waiting for its provider's network;
/// - `question`: a mission whose card waits for a choice. Only through the cloud: Desktop's list has none.
enum InboxKind { stopped, amendment, delivery, intent, start, chain, limit, jira, mission, question, other }

InboxKind _kind(Object? v) => switch (v) {
      'stopped' => InboxKind.stopped,
      'amendment' => InboxKind.amendment,
      'delivery' => InboxKind.delivery,
      'intent' => InboxKind.intent,
      'start' => InboxKind.start,
      'chain' => InboxKind.chain,
      'limit' => InboxKind.limit,
      'jira' => InboxKind.jira,
      'mission' => InboxKind.mission,
      _ => InboxKind.other,
    };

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

/// The id a v2 ref names (`spec:shop/12` → `12`, `mission:c1` → `c1`).
String refIdOf(String ref) {
  final slash = ref.lastIndexOf('/');
  final tail = slash >= 0 ? ref.substring(slash + 1) : ref.substring(ref.indexOf(':') + 1);
  try {
    return Uri.decodeComponent(tail);
  } catch (_) {
    return tail;
  }
}

/// A spend limit that is reached right now (a `limit` row).
class InboxLimit {
  /// `project` or `app`.
  final String scope;

  /// `day`, `week` or `month`.
  final String period;
  final double limitUsd, spentUsd;
  final DateTime? resetsAt;
  const InboxLimit({required this.scope, required this.period, required this.limitUsd, required this.spentUsd, this.resetsAt});

  static InboxLimit? fromJson(Object? raw) {
    if (raw is! Map) return null;
    double num0(Object? v) => v is num ? v.toDouble() : 0;
    return InboxLimit(
      scope: raw['scope'] == 'project' ? 'project' : 'app',
      period: '${raw['period'] ?? 'day'}',
      limitUsd: num0(raw['limitUsd']),
      spentUsd: num0(raw['spentUsd']),
      resetsAt: DateTime.tryParse('${raw['resetsAt'] ?? ''}')?.toLocal(),
    );
  }
}

class InboxItem {
  final String id;
  final String projectId;
  final String projectName;
  final InboxKind kind;

  /// Empty: a mission of the cloud's copy that has none yet.
  final String title;
  final String? detail;
  final DateTime at;

  /// Desktop's state version of the row: changes when what it needs changes. A
  /// snooze only holds while it is unchanged; Done refuses a newer state.
  final String version;

  /// What the row is about: `spec:<project>/<id>`, `chain:<project>/<id>` or `mission:<id>`.
  final String? subject;

  /// Why it waits, in the app language (Desktop's own words).
  final String? why;

  /// [why] says that another computer has it, and nothing else.
  final bool elsewhere;

  /// A stopped Spec: the rule that stopped it (`budget`, `noProgress`…, `person`).
  final String? rule;

  /// The mission that defines or builds the Spec, when Desktop knows it.
  final String? missionId;

  /// A `limit` row: which limit and where it stands.
  final InboxLimit? limit;

  /// Every move Desktop offers for the row (`state.offers`), each its exact call.
  final List<McpOffer> offers;

  /// The offer Desktop recommends (its id), when it names one.
  final String? recommended;

  /// What waits, for a row that the app found in the cloud's copy and nobody
  /// words: `word` or `findings` (a delivery), or the kind of a mission's card.
  final String? waits;

  /// With [waits]: the computer that has it, by its name, and whether it takes from here what is decided.
  final String computer;
  final bool asks;
  const InboxItem({
    required this.id,
    required this.projectId,
    required this.projectName,
    required this.kind,
    required this.title,
    required this.at,
    required this.version,
    this.detail,
    this.subject,
    this.why,
    this.elsewhere = false,
    this.rule,
    this.missionId,
    this.limit,
    this.offers = const [],
    this.recommended,
    this.waits,
    this.computer = '',
    this.asks = false,
  });

  /// The ref MCP calls address the row by.
  String get ref => inboxRefOf(id);

  /// The Spec the row is about, when it is about one.
  int? get specId => (subject ?? '').startsWith('spec:') ? int.tryParse(refIdOf(subject!)) : null;

  /// The chain the row is about, when it is about one.
  String? get chainId => (subject ?? '').startsWith('chain:') ? refIdOf(subject!) : null;

  /// The mission to open: the one the row is about, else the one building its Spec.
  String? get mission => (subject ?? '').startsWith('mission:') ? refIdOf(subject!) : missionId;

  /// The move Desktop recommends, else none.
  McpOffer? get primary => recommended == null ? null : offers.where((o) => o.id == recommended).firstOrNull;

  /// An item of `specrails_inbox(list, view: detail)` or the data of `open`.
  static InboxItem? fromMcp(Object? raw, {Map? state}) {
    if (raw is! Map || raw['ref'] is! String) return null;
    final id = inboxIdOf(raw['ref']);
    if (id.isEmpty) return null;
    String? str(Object? v) => v is String && v.isNotEmpty ? v : null;
    final st = state ?? (raw['state'] is Map ? raw['state'] as Map : const {});
    final hold = st['hold'] is Map ? st['hold'] as Map : const {};
    final stop = raw['stop'] is Map ? raw['stop'] as Map : const {};
    final projectId = str(raw['projectId']) ?? id.split(':').first;
    return InboxItem(
      id: id,
      projectId: projectId,
      projectName: str(raw['projectName']) ?? str(raw['project']) ?? projectId,
      kind: _kind(raw['kind']),
      title: str(raw['title']) ?? id,
      detail: str(raw['detail']),
      at: DateTime.tryParse('${raw['at']}')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
      version: '${st['version'] ?? ''}',
      subject: str(raw['subject']),
      why: str(hold['reason']) ?? str(raw['why']),
      elsewhere: hold['kind'] == 'elsewhere',
      rule: str(stop['rule']) ?? str(raw['rule']),
      missionId: str(raw['mission']) == null ? null : refIdOf(raw['mission'] as String),
      limit: InboxLimit.fromJson(raw['limit']),
      offers: [for (final o in (st['offers'] is List ? st['offers'] as List : const [])) ?McpOffer.fromJson(o)],
      recommended: str(st['recommended']),
    );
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
    return InboxSnapshot(_sorted([for (final e in raw) ?InboxItem.fromMcp(e)]), at ?? DateTime.now());
  }

  /// The same list with [more] in their place; what it already has is not repeated.
  InboxSnapshot withMore(Iterable<InboxItem> more) {
    final had = {for (final item in items) item.id};
    return InboxSnapshot(_sorted([...items, for (final item in more) if (had.add(item.id)) item]), generatedAt);
  }

  static List<InboxItem> _sorted(List<InboxItem> items) => items
    ..sort((a, b) {
      final byAge = b.at.compareTo(a.at);
      return byAge != 0 ? byAge : a.id.compareTo(b.id);
    });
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

/// What an offer does on the phone.
enum InboxOfferUse {
  /// Runs its call (a change, Desktop asking first when it must).
  run,

  /// Opens the Spec it reads.
  openSpec,

  /// Opens the mission it reads.
  openMission,

  /// Opens the spend limits it reads.
  openLimits,

  /// Raises a spend limit: the phone asks the new amount first.
  raiseLimit,

  /// Not on the phone (its tool is not served here, or it needs what the phone cannot give).
  desktop,
}

/// The Spec an offer opens ("Open its Spec": a read of its state), or null when it opens none.
int? openedSpecId(McpOffer offer) =>
    inboxOfferUse(offer, served: true) == InboxOfferUse.openSpec ? int.tryParse(refIdOf('${offer.args['ref'] ?? ''}')) : null;

/// How the phone uses [offer], given whether this Desktop serves its call.
InboxOfferUse inboxOfferUse(McpOffer offer, {required bool served}) {
  final action = '${offer.args['action'] ?? ''}';
  final options = offer.args['options'] is Map ? offer.args['options'] as Map : const {};
  if (offer.tool == 'specrails_specs' && action == 'record' && (options['op'] == null || options['op'] == 'state') && '${offer.args['ref'] ?? ''}'.startsWith('spec:')) return InboxOfferUse.openSpec;
  if (offer.tool == 'specrails_missions' && action == 'get') return InboxOfferUse.openMission;
  if (offer.tool == 'specrails_insights' && action == 'limits') return served ? InboxOfferUse.openLimits : InboxOfferUse.desktop;
  if (!served) return InboxOfferUse.desktop;
  if (offer.tool == 'specrails_insights' && action == 'limits_set') return InboxOfferUse.raiseLimit;
  return offer.needs.isEmpty ? InboxOfferUse.run : InboxOfferUse.desktop;
}
