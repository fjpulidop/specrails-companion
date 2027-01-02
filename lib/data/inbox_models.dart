// DTOs for the Desktop "Needs you" inbox as MCP v2 serves it
// (`specrails_inbox(list, view:detail)`). Parsers are tolerant: a missing or
// unknown field never crashes the app, an unknown kind simply reads as
// "needs you" and an unknown offer is left to Desktop.

import 'mcp_client.dart';
import 'spec_models.dart' show HeldStart, LapsedYes, NotStarted, SpecStop, heldStartOf, lapsedYesOf, notStartedOf;

/// What a row is about:
/// - `stopped`: a Spec stopped (a rule stopped it on a rail, or its delivery was taken back);
/// - `amendment`: the agent asked to change a criterion and waits for the answer;
/// - `delivery`: everything passes and publishing waits for the person's word;
/// - `intent`: an Intent, or a plan of several, that waits for the person to agree to it or to answer what it asks, or that says why their yes did not go ahead;
/// - `start`: what they said yes to building could not start;
/// - `chain`: a chain that Specrails held, or that waits because one of its Specs stopped;
/// - `finished`: a plan ended, told once, while something of it is not merged;
/// - `abandoned`: a Spec or a chain that a computer that is no longer in the account was building;
/// - `limit`: a spend limit of the project or the app is reached;
/// - `mission`: a mission that stopped waiting for its provider's network;
/// - `engine`: an engine, or git, that Specs built alone wait for and only the person can put right. One of them asks for all;
/// - `question`: a mission whose card waits for a choice. Only through the cloud: Desktop's list has none.
enum InboxKind { stopped, amendment, delivery, intent, start, chain, finished, abandoned, limit, mission, engine, missing, left, question, other }

InboxKind _kind(Object? v) => switch (v) {
      'stopped' => InboxKind.stopped,
      'amendment' => InboxKind.amendment,
      'delivery' => InboxKind.delivery,
      'intent' => InboxKind.intent,
      'start' => InboxKind.start,
      'chain' => InboxKind.chain,
      'finished' => InboxKind.finished,
      'abandoned' => InboxKind.abandoned,
      'limit' => InboxKind.limit,
      'mission' => InboxKind.mission,
      'engine' => InboxKind.engine,
      'missing' => InboxKind.missing,
      'left' => InboxKind.left,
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

/// What only the person can put right of an engine, or of git (an `engine` row).
class InboxEngine {
  /// `claude`, `codex`… or `git`.
  final String of;

  /// `signin`, or `engine`: it does not start, or keeps failing.
  final String why;

  /// What signs it in, typed on its computer, when there is such a thing.
  final String? command;
  const InboxEngine({required this.of, required this.why, this.command});

  static InboxEngine? fromJson(Object? raw) => raw is! Map || '${raw['of'] ?? ''}'.isEmpty
      ? null
      : InboxEngine(of: '${raw['of']}', why: '${raw['why'] ?? ''}', command: raw['command'] is String ? raw['command'] as String : null);

  /// Interface key for what it needs.
  String get needs => of == 'git' ? 'Git needs you' : why == 'signin' ? 'Sign-in needed' : 'The agent keeps failing';

  /// The same with its [name], where nothing else says which it is. [tr] words it in the app's language.
  String needsOf(String name, String Function(String key) tr) => of == 'git' ? tr(needs) : '${tr(needs)} · $name';

  /// Desktop calls it as its program ("Claude Code"), and the app "Claude" everywhere. One of the person's own is as they named it.
  String _called(String title) => title.toLowerCase().startsWith(of) ? '${of[0].toUpperCase()}${of.substring(1)}' : title;
}

class InboxItem {
  final String id;
  final String projectId;
  final String projectName;
  final InboxKind kind;

  /// Empty: a mission that has none yet.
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

  /// A stopped Spec: what stopped it.
  final SpecStop? stop;

  /// An `intent` row: how many things it asks that only they can answer, and the yes they gave to it that did not go ahead.
  final int questions;
  final LapsedYes? lapsed;

  /// A `start` row: why its building could not begin.
  final NotStarted? notStarted;

  /// A `delivery` row: `findings` when the reviews ran out and something still blocks it, `word` when only theirs is missing.
  final String? delivery;

  /// A `chain` or `finished` row: whether it is held, the Spec that could not start when it is for that, and how many of its Specs are done.
  final ({bool isHeld, HeldStart? start, int done, int total})? chain;

  /// The mission that defines or builds the Spec, when Desktop knows it.
  final String? missionId;

  /// A `limit` row: which limit and where it stands.
  final InboxLimit? limit;

  /// An `engine` row: which one, and what it needs.
  final InboxEngine? engine;

  /// A `missing` or `left` row: how many of the Specs and chains of that hour wait for it, and whether they wait for anything but to be given another one.
  final ({int count, bool isOver})? schedule;

  /// Every move Desktop offers for the row (`state.offers`), each its exact call.
  final List<McpOffer> offers;

  /// The offer Desktop recommends (its id), when it names one.
  final String? recommended;

  /// The other versions that this same state is known by: the app and the list
  /// of the cloud's script may find the same row, each with its own name for it.
  final Set<String> also;

  /// What waits, for a row of the cloud's copy that the app words by itself:
  /// `word` or `findings` (a delivery), or the kind of a mission's card.
  final String? waits;

  /// The computer that has it, by its name (empty while it is not known): with
  /// [waits], and of an `abandoned` row, the one that left it. [asks]: whether it
  /// takes from here what is decided.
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
    this.stop,
    this.questions = 0,
    this.lapsed,
    this.notStarted,
    this.delivery,
    this.chain,
    this.missionId,
    this.limit,
    this.engine,
    this.schedule,
    this.offers = const [],
    this.recommended,
    this.also = const {},
    this.waits,
    this.computer = '',
    this.asks = false,
  });

  /// This row, that the app found, when the list has it too. The app's own says
  /// more; what it lacks is taken from [listed].
  InboxItem _listedAs(InboxItem listed) => InboxItem(
    id: id, projectId: projectId, projectName: projectName, kind: kind, title: title.isEmpty ? listed.title : title, detail: detail ?? listed.detail, at: at, //
    version: version, also: {...also, if (listed.version.isNotEmpty) listed.version}, subject: subject ?? listed.subject, why: why, elsewhere: elsewhere, stop: stop ?? listed.stop, //
    questions: listed.questions, lapsed: listed.lapsed, notStarted: listed.notStarted, delivery: delivery ?? listed.delivery, chain: listed.chain, //
    missionId: missionId ?? listed.missionId, limit: limit ?? listed.limit, engine: engine ?? listed.engine, schedule: schedule ?? listed.schedule, offers: offers, recommended: recommended, waits: waits, computer: computer, asks: asks,
  );

  /// This row, that only the list has, when it is known which computer has it.
  InboxItem _on(String computer) => waits == null || computer.isEmpty
      ? this
      : InboxItem(
          id: id, projectId: projectId, projectName: projectName, kind: kind, title: title, detail: detail, at: at, version: version, also: also, subject: subject, stop: stop, //
          questions: questions, lapsed: lapsed, notStarted: notStarted, delivery: delivery, chain: chain, missionId: missionId, limit: limit, engine: engine, schedule: schedule, offers: offers, recommended: recommended, //
          waits: waits, computer: computer,
        );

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
    Map of(String part) => raw[part] is Map ? raw[part] as Map : const {};
    int count(Object? v) => v is num ? v.toInt() : 0;
    final delivery = of('delivery'), intent = of('intent'), chain = of('chain'), rule = str(raw['rule']);
    final elsewhere = hold['kind'] == 'elsewhere', waits = delivery['waits'];
    final projectId = str(raw['projectId']) ?? id.split(':').first, title = str(raw['title']) ?? id, engine = InboxEngine.fromJson(raw['engine']);
    return InboxItem(
      id: id,
      projectId: projectId,
      projectName: str(raw['projectName']) ?? str(raw['project']) ?? projectId,
      kind: _kind(raw['kind']),
      title: raw['untitled'] == true ? '' : engine?._called(title) ?? title,
      detail: str(raw['detail']),
      at: DateTime.tryParse('${raw['at']}')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
      version: '${st['version'] ?? ''}',
      subject: str(raw['subject']),
      why: str(hold['reason']) ?? str(raw['why']),
      elsewhere: elsewhere,
      stop: SpecStop.fromJson(raw['stop']) ?? (rule == null ? null : SpecStop(rule: rule)),
      questions: count(intent['asks']),
      lapsed: lapsedYesOf(intent['lapsed']),
      notStarted: notStartedOf(raw['start']),
      delivery: waits == 'word' || waits == 'findings' ? waits as String : null,
      chain: chain.isEmpty ? null : (isHeld: chain['standing'] == 'held', start: heldStartOf(chain['heldStart']), done: count(chain['done']), total: count(chain['total'])),
      computer: str(raw['computer']) ?? '',
      missionId: str(raw['mission']) == null ? null : refIdOf(raw['mission'] as String),
      limit: InboxLimit.fromJson(raw['limit']),
      engine: engine,
      schedule: raw['schedule'] is! Map ? null : (count: count(of('schedule')['count']), isOver: of('schedule')['why'] == 'over'),
      offers: [for (final o in (st['offers'] is List ? st['offers'] as List : const [])) ?McpOffer.fromJson(o)],
      recommended: str(st['recommended']),
      // A computer says it of its own with its reason; of another one's, the reason only says who has it.
      waits: elsewhere && (waits == 'word' || waits == 'findings') ? waits as String : null,
    );
  }
}

/// What the app knows of a delivery that it has no row of its own for: the
/// computer that has it, and whether the person has given their word already.
typedef DeliveryNote = ({String computer, bool answered});

/// What the app found by itself in the cloud's copy: its rows, and what it knows of others that the list may have, by their ids.
typedef InboxFound = ({List<InboxItem> rows, Map<String, DeliveryNote> notes});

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

  /// The same list with what the app [found] in its place. Each thing is there
  /// once, whoever found it, and what was answered is not there, also while the
  /// list has it still.
  InboxSnapshot withFound(InboxFound found) {
    final own = <String, InboxItem>{};
    for (final item in found.rows) {
      own.putIfAbsent(item.id, () => item);
    }
    return InboxSnapshot(
      _sorted([
        for (final item in items)
          if (own.remove(item.id) case final mine?)
            mine._listedAs(item)
          else if (found.notes[item.id]?.answered != true)
            item._on(found.notes[item.id]?.computer ?? ''),
        ...own.values,
      ]),
      generatedAt,
    );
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

/// The same by each version that its state is known by: any of them is that state.
Set<String> snoozeKeys(InboxItem item) => {snoozeKey(item), for (final version in item.also) '${item.id}|$version'};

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
