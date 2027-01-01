import 'dart:convert' show jsonEncode;

import '../connection_manager.dart';
import '../models.dart' show companionProviders;
import '../rpc_channel.dart';
import '../spec_models.dart' show PersonTask, SpecAmendment, SpecStanding;

// What the person asks one of their computers to do from this phone, through
// the cloud: an order, sealed by the page's script to that one computer, which
// does it only if it takes orders from this phone. Every name and text in here
// was written on another computer: shown as plain text, never as anything else.

/// The things that can be asked. One that is not here is of a newer cloud: it draws no button.
const orderKinds = {
  'spec.start', 'spec.stop', 'spec.answer', 'spec.deliver', 'spec.discard', //
  'chain.launch', 'chain.hold', 'mission.send', 'mission.card', 'mission.stop',
};

/// The longest message a computer takes.
const orderTextMax = 20000;

/// What the person is looking at: `spec/15`, `chain/K1`, `mission/<id>`, in a project.
typedef OrderItem = ({String project, String item});

/// What would turn the text round, hide in it, look like nothing or pile up over the lines beside it.
final _tricks = RegExp(
  r'[\u0000-\u0009\u000B-\u001F\u007F-\u009F\u00AD\u034F\u061C\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B\u200E\u200F\u2028-\u202E\u2060-\u206F\u2800\u3164\uFEFF\uFFA0\uFFF9-\uFFFB\u{E0000}-\u{E0FFF}]+',
  unicode: true,
);
final _piled = RegExp(r'(\p{M}{3})\p{M}+', unicode: true);

/// What only joins or marks the letters beside it: alone, there is nothing to read.
final _empty = RegExp(r'^[\s\u200C\u200D\p{M}]*$', unicode: true);

/// A text of another computer as it can be put on screen. One line unless it
/// may have several ([lines]). What the person decides over is not cut ([max] null).
String plainText(Object? value, {int? max = 200, bool lines = false}) {
  if (value is! String) return '';
  final flat = value.replaceAll(_tricks, ' ').replaceAll(RegExp(lines ? r' {2,}' : r'\s+'), ' ').replaceAll(RegExp(r'\n{3,}'), '\n\n');
  final clean = flat.replaceAllMapped(_piled, (m) => m[1]!).trim();
  if (_empty.hasMatch(clean)) return '';
  return max == null || clean.runes.length <= max ? clean : '${String.fromCharCodes(clean.runes.take(max)).trimRight()}…';
}

String? _word(Object? value) => value is String && value.isNotEmpty ? value : null;
DateTime? _time(Object? value) => value is String ? DateTime.tryParse(value) : null;
double? _figure(Object? value) => value is num && value.isFinite && value > 0 ? value.toDouble() : null;
int _count(Object? value) => value is num && value.isFinite && value > 0 ? value.toInt() : 0;
Map<String, dynamic> _map(Object? value) => value is Map ? Map<String, dynamic>.from(value) : const {};
List<Map<String, dynamic>> _maps(Object? value) => [
  if (value is List)
    for (final row in value)
      if (row is Map) Map<String, dynamic>.from(row),
];

/// A computer of the person, as somewhere to ask something of.
class OrderPlace {
  final String id, name, platform;
  final DateTime? lastSeen;

  /// It takes orders from this phone, it has the project open, and its letters were compared here.
  final bool accepts, project, compared;

  /// Its version; null when it does not say: one from before orders.
  final String? app;

  /// The agents that can work on it, of the ones offered here. Empty when it does not say them: an earlier Specrails.
  final List<String> engines;
  const OrderPlace({required this.id, this.name = '', this.platform = '', this.lastSeen, this.accepts = false, this.project = false, this.compared = false, this.app, this.engines = const []});

  static OrderPlace? fromJson(Object? json) {
    final row = _map(json), id = _word(row['id']);
    if (id == null) return null;
    return OrderPlace(
      id: id,
      name: plainText(row['name'], max: 80),
      platform: plainText(row['platform'], max: 20),
      lastSeen: _time(row['lastSeenAt']),
      accepts: row['accepts'] == true,
      project: row['project'] == true,
      compared: row['compared'] == true,
      app: _word(row['app']),
      engines: companionProviders(row['engines']),
    );
  }

  /// Why it would not do it, as far as is known here: `not_compared`, `older`, `not_accepted` or `project_closed`.
  String? get why => !compared
      ? 'not_compared'
      : app == null
      ? 'older'
      : !accepts
      ? 'not_accepted'
      : !project
      ? 'project_closed'
      : null;

  /// It has said something in the last minutes.
  bool isThere(DateTime now, {Duration within = const Duration(minutes: 10)}) => lastSeen != null && now.difference(lastSeen!) < within;
}

/// One thing that can be asked now, with what it was offered with.
class OrderCan {
  final String kind;

  /// What says that the person was looking at what is there. It goes back exactly as it came.
  final String? seen;

  /// Who has it now, when launching takes it from there.
  final String? from;

  /// The change of a criterion that is answered.
  final SpecAmendment? change;

  /// What a delivery waits for (`word` or `findings`), and the findings that block it.
  final String? waits;
  final List<({String id, String text})> findings;

  /// The card of a mission that is answered, the message it hangs from and its options.
  final String? card, message;
  final List<String> options;

  /// None of its options is wanted: that can be answered too.
  final bool dismiss;

  /// The limits the Spec is saved with.
  final double? minutes, spendUsd;

  /// How many pictures may go with a message.
  final int pictures;
  const OrderCan(this.kind, {this.seen, this.from, this.change, this.waits, this.findings = const [], this.card, this.message, this.options = const [], this.dismiss = false, this.minutes, this.spendUsd, this.pictures = 0});

  /// Null for what this app does not know, and for what is not whole: there is no button for half a question.
  static OrderCan? fromJson(Object? json) {
    final row = _map(json), kind = row['kind'];
    if (kind is! String || !orderKinds.contains(kind)) return null;
    final seen = _word(row['seen']), from = _word(row['from']);
    if (kind == 'mission.stop') return OrderCan(kind, seen: seen);
    if (seen == null) return null;
    switch (kind) {
      case 'spec.answer':
        final change = _change(row['change']);
        return change == null ? null : OrderCan(kind, seen: seen, change: change);
      case 'spec.deliver':
        final waits = row['waits'], rows = row['findings'];
        final findings = [for (final one in _maps(rows)) (id: _word(one['id']) ?? '', text: plainText(one['text'], max: null, lines: true))];
        final whole = findings.every((one) => one.id.isNotEmpty) && findings.length == (rows is List ? rows.length : 0);
        // The person lets through the ones they see, so all of them have to be there to be seen.
        if (!whole || waits != 'word' && waits != 'findings' || (waits == 'findings') == findings.isEmpty) return null;
        return OrderCan(kind, seen: seen, waits: waits as String, findings: findings);
      case 'mission.card':
        final card = _word(row['card']), given = row['options'];
        final options = [if (given is List) for (final one in given) plainText(one, max: null, lines: true)], dismiss = row['dismiss'] == true;
        if (card == null || options.any((one) => one.isEmpty) || options.isEmpty && !dismiss) return null;
        return OrderCan(kind, seen: seen, card: card, message: _word(row['message']), options: options, dismiss: dismiss);
      default:
        final rules = _map(row['rules']);
        return OrderCan(kind, seen: seen, from: from, minutes: _figure(rules['minutes']), spendUsd: _figure(rules['spendUsd']), pictures: switch (row['pictures']) { final int most when kind == 'mission.send' && most > 0 => most, _ => 0 });
    }
  }

  static SpecAmendment? _change(Object? json) {
    final row = _map(json), id = _word(row['id']);
    final what = switch (row['what']) { 'add' => 'added', 'change' => 'changed', 'retire' => 'retired', _ => null };
    if (id == null || what == null) return null;
    String? text(Object? value) => value is String && value.isNotEmpty ? plainText(value, max: null, lines: true) : null;
    return SpecAmendment(id: id, change: what, criterionId: plainText(row['criterion'], max: 40), before: text(row['before']), after: text(row['after']), reason: text(row['reason']) ?? '', state: 'pending');
  }

  /// What tells one thing to ask from another of the same item.
  String get key => [kind, ?change?.id, ?card].join(' ');

  /// What goes back with the order, as it was offered.
  Map<String, Object?> get back => {'seen': ?(kind == 'mission.stop' ? null : seen), 'from': ?from, 'change': ?change?.id, 'card': ?card};
}

/// The agent a build is asked for with: the words of the computer it goes to.
typedef OrderEngine = ({String provider, String? model, String? effort});

/// What a computer takes as the name of an agent, a model or an effort.
final _engineWord = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ._:/@+[\]-]{0,199}$');

/// What a computer has to build something with, as it says it itself.
class OrderCheck {
  /// `free` (nobody builds it), `here` (that computer does), `elsewhere` or `missing` (it does not have it yet).
  final String item;
  final List<({String name, String why})> tools;
  final List<String> variables, repositories;

  /// Something was not looked at in time.
  final bool unchecked;
  final List<OrderAgent> agents;
  final int total, taken;
  const OrderCheck({this.item = 'free', this.tools = const [], this.variables = const [], this.repositories = const [], this.unchecked = false, this.agents = const [], this.total = 0, this.taken = 0});

  static OrderCheck? fromJson(Object? json) {
    if (json is! Map) return null;
    final row = _map(json), missing = _map(row['missing']), places = _map(row['places']);
    List<String> names(Object? value) => [if (value is List) for (final one in value) if (plainText(one) case final name when name.isNotEmpty) name];
    return OrderCheck(
      item: _word(row['item']) ?? 'free',
      tools: [for (final tool in _maps(missing['tools'])) if (plainText(tool['name'], max: 80) case final name when name.isNotEmpty) (name: name, why: _word(tool['why']) ?? '')],
      variables: names(missing['variables']),
      repositories: names(missing['repositories']),
      unchecked: missing['unchecked'] == true,
      agents: [for (final agent in _maps(row['agents'])) ?OrderAgent.fromJson(agent)],
      total: _count(places['total']),
      taken: _count(places['taken']),
    );
  }

  /// Nothing can be launched there as it is now.
  bool get stops => agents.isEmpty || item == 'missing';
}

/// An agent that can work on that computer now, with its models and efforts.
class OrderAgent {
  final String id, name;
  final bool usual;
  final List<({String id, String name, bool usual})> models;
  final List<String> efforts;
  const OrderAgent({required this.id, required this.name, this.usual = false, this.models = const [], this.efforts = const []});

  static OrderAgent? fromJson(Map<String, dynamic> row) {
    final id = _named(row['id']);
    if (id == null) return null;
    final name = plainText(row['name'], max: 80), efforts = row['efforts'];
    return OrderAgent(
      id: id,
      name: name.isEmpty ? id : name,
      usual: row['usual'] == true,
      models: [
        for (final model in _maps(row['models']))
          if (_named(model['id']) case final model_?) (id: model_, name: switch (plainText(model['name'], max: 80)) { '' => model_, final name => name }, usual: model['usual'] == true),
      ],
      efforts: [if (efforts is List) for (final effort in efforts) ?_named(effort)],
    );
  }

  /// One that could not be asked for is not offered.
  static String? _named(Object? value) => value is String && _engineWord.hasMatch(value) ? value : null;
}

/// Something asked of a computer, and how it goes.
class CloudOrder {
  final String id, toId, toName, kind, project, item, title;
  final DateTime? at, expiresAt;

  /// `sending`, `waiting`, `running`, `done`, `refused`, `failed`, `unknown`, `expired` or `cancelled`.
  final String state;

  /// Why, as a word of the app, and in the words of that computer.
  final String? code, detail;

  /// The Specs that would come with it.
  final List<({int spec, String title})> comes;
  final OrderCheck? check;
  const CloudOrder({required this.id, this.toId = '', this.toName = '', required this.kind, this.project = '', this.item = '', this.title = '', this.at, this.expiresAt, this.state = 'unknown', this.code, this.detail, this.comes = const [], this.check});

  static const _states = {'sending', 'waiting', 'running', 'done', 'refused', 'failed', 'expired', 'cancelled'};

  static CloudOrder? fromJson(Object? json) {
    final row = _map(json), id = _word(row['id']);
    if (id == null) return null;
    final to = _map(row['to']), detail = plainText(row['detail'], max: 500, lines: true);
    return CloudOrder(
      id: id,
      toId: _word(to['id']) ?? '',
      toName: plainText(to['name'], max: 80),
      kind: _word(row['kind']) ?? '',
      project: _word(row['project']) ?? '',
      item: _word(row['item']) ?? '',
      title: plainText(row['title']),
      at: _time(row['at']),
      expiresAt: _time(row['expiresAt']),
      // A state this app does not know is not a good one to promise anything about.
      state: _states.contains(row['state']) ? row['state'] as String : 'unknown',
      code: _word(row['code']),
      detail: detail.isEmpty ? null : detail,
      comes: [for (final one in _maps(row['comes'])) if (_count(one['spec']) case final spec when spec > 0) (spec: spec, title: plainText(one['title']))],
      check: OrderCheck.fromJson(row['check']),
    );
  }

  OrderItem get about => (project: project, item: item);

  /// It can still be taken back: it is not known to have begun.
  bool get isWaiting => state == 'sending' || state == 'waiting';
  bool get isOpen => isWaiting || state == 'running';

  /// It never left this phone.
  bool get neverLeft => code == 'not_sent' && (state == 'failed' || state == 'expired');
}

/// What can be asked about one thing now, of whom, and what was asked already.
class OrderAbout {
  final String title;

  /// False: it could not be read, so nothing can be asked.
  final bool known;

  /// Who has it now; null: nobody.
  final OrderPlace? at;
  final List<OrderCan> can;

  /// Where it could be launched.
  final List<OrderPlace> places;
  final List<CloudOrder> orders;

  /// All that the script said, with the moment in which each computer was last
  /// there as it is said: that it is there now, or how many minutes ago it was.
  final String? told;
  const OrderAbout({this.title = '', this.at, this.can = const [], this.places = const [], this.orders = const [], this.known = true, this.told});

  static const unread = OrderAbout(known: false);

  /// [kinds]: what the script says that it can carry. [now]: when it is read.
  factory OrderAbout.fromJson(Map<String, dynamic> json, Set<String> kinds, {DateTime? now}) {
    final at = OrderPlace.fromJson(json['at']), read = now ?? DateTime.now();
    return OrderAbout(
      title: plainText(json['title']),
      at: at,
      can: [
        for (final row in json['can'] is List ? json['can'] as List : const [])
          if (OrderCan.fromJson(row) case final can? when kinds.contains(can.kind) && (at != null || isLaunch(can.kind))) can,
      ],
      places: [for (final row in json['places'] is List ? json['places'] as List : const []) ?OrderPlace.fromJson(row)],
      orders: readOrders(json['orders']),
      told: jsonEncode({...json, 'at': _asSaid(_map(json['at']), read), 'places': [for (final row in _maps(json['places'])) _asSaid(row, read)]}),
    );
  }

  static Map<String, dynamic> _asSaid(Map<String, dynamic> row, DateTime now) {
    final place = OrderPlace.fromJson(row), seen = place?.lastSeen;
    return {...row, 'lastSeenAt': seen == null ? null : place!.isThere(now) ? 'there' : now.difference(seen).inMinutes};
  }

  /// A launch goes where the person says; everything else, to who has it.
  static bool isLaunch(String kind) => kind == 'spec.start' || kind == 'chain.launch';

  OrderCan? of(String kind) => can.where((one) => one.kind == kind).firstOrNull;
  OrderCan? answerTo(String change) => can.where((one) => one.change?.id == change).firstOrNull;

  /// It says what [other], read before, does: nothing of it on screen would
  /// change. Of one kept for long no computer would be there any more.
  bool saysAs(OrderAbout? other, DateTime now) {
    if (other == null || told == null || told != other.told) return false;
    final before = [other.at, ...other.places];
    return [at, ...places].indexed.every((one) => !(one.$2?.isThere(now) ?? false) || before[one.$1]!.isThere(now, within: const Duration(minutes: 5)));
  }

  /// The same questions as [other], asked over the same: what is on screen still goes with them.
  bool asksAs(OrderAbout? other) => other != null && other.known == known && other.can.length == can.length && [for (final (index, one) in can.indexed) one.key == other.can[index].key && one.seen == other.can[index].seen].every((same) => same);
}

/// What waits for the person on a Spec. What can be answered from here is told
/// with the words it was offered with, so what they read is what they answer.
List<PersonTask> personTasksOf(SpecStanding standing, OrderAbout? about) {
  final tasks = standing.personTasks, deliver = about?.of('spec.deliver');
  final settled = {for (final change in standing.record.amendments) if (!change.pending) change.id};
  if (about == null) return tasks;
  return [
    for (final can in about.can)
      if (can.change case final change? when !settled.contains(change.id)) PersonTask('amendment', amendment: change),
    for (final task in tasks)
      if (task.amendment == null || about.answerTo(task.amendment!.id) == null)
        if (deliver == null || !const {'deliver', 'redeliver', 'findings'}.contains(task.kind)) task,
    if (deliver != null)
      PersonTask(deliver.waits == 'findings' ? 'findings' : tasks.any((task) => task.kind == 'redeliver') ? 'redeliver' : 'deliver', refs: [for (final one in deliver.findings) plainText(one.id, max: 40)]),
  ];
}

/// Of those, what is asked at the foot of its screen. What was left empty for them holds nothing back: it is on its page.
List<PersonTask> footTasksOf(SpecStanding standing, OrderAbout? about) => [for (final task in personTasksOf(standing, about)) if (task.kind != 'fill-in') task];

/// What was asked, newest first. What only looks at a computer is not something the person asked for.
List<CloudOrder> readOrders(Object? json) => [
  if (json is List)
    for (final row in json)
      if (CloudOrder.fromJson(row) case final order? when order.kind != 'check') order,
];

/// How asking for something went: the order, or why there is none.
class OrderAnswer {
  final CloudOrder? order;
  final String? code, detail;
  const OrderAnswer({this.order, this.code, this.detail});
}

/// The orders of this phone, through the page's script. It asks once: what
/// happens to the network is the script's to mend, always with the same order.
class CloudOrders {
  final ConnectionManager _session;

  /// What the script says that it can carry.
  final Set<String> kinds;
  const CloudOrders(this._session, this.kinds);

  /// What the script tells by itself: an order that moved, something that changed.
  Stream<Map<String, dynamic>> get news => _session.messages;

  Future<OrderAbout> about(OrderItem item) async => OrderAbout.fromJson(await _read('/v1/orders/about?project=${Uri.encodeQueryComponent(item.project)}&item=${Uri.encodeQueryComponent(item.item)}'), kinds);

  /// The computers where a mission of the project can be, the ones that can take it first.
  Future<List<OrderPlace>> places(String project) async => [
    for (final row in (await _read('/v1/orders/places?project=${Uri.encodeQueryComponent(project)}'))['places'] as List? ?? const []) ?OrderPlace.fromJson(row),
  ];

  /// The last ones, newest first.
  Future<List<CloudOrder>> list() async => readOrders((await _read('/v1/orders'))['orders']);

  Future<CloudOrder?> follow(String id) async => CloudOrder.fromJson((await _read('/v1/orders/${Uri.encodeComponent(id)}'))['order']);

  /// [can] goes back as it was offered; [says]: what the person decided.
  Future<OrderAnswer> send(OrderItem item, OrderCan can, {required String to, Map<String, Object?> says = const {}}) =>
      _ask('/v1/orders', {'to': to, 'project': item.project, 'kind': can.kind, 'item': item.item, ...can.back, ...says});

  /// Asks [to] what it has to build something with. It changes nothing there.
  Future<OrderAnswer> check(OrderItem item, {required String to}) => _ask('/v1/orders', {'to': to, 'project': item.project, 'kind': 'check', 'item': item.item});

  Future<OrderAnswer> cancel(String id) => _ask('/v1/orders/${Uri.encodeComponent(id)}/cancel', const {});

  Future<Map<String, dynamic>> _read(String path) async {
    final result = await _session.rpc.request('GET', path);
    if (!result.ok) throw OrdersUnread(result.map['error'] is String ? result.map['error'] as String : 'http_${result.status}', passing: result.status == 0 || result.status == 408 || result.status == 503);
    return result.map;
  }

  Future<OrderAnswer> _ask(String path, Map<String, Object?> body) async {
    final RpcResult result = await _session.rpc.request('POST', path, body: body, timeout: const Duration(seconds: 45));
    final order = result.ok ? CloudOrder.fromJson(result.map['order']) : null;
    if (order != null) return OrderAnswer(order: order);
    final code = _word(result.map['error']);
    // Cut in the middle, broken while it was done, or an answer that says nothing: nobody knows whether it left.
    if (result.ok || result.status == 408 || result.status == 0 && code != 'offline' || code == null || code == 'internal') return const OrderAnswer(code: 'no_answer');
    final detail = plainText(result.map['detail'], max: 500, lines: true);
    return OrderAnswer(code: code, detail: detail.isEmpty ? null : detail);
  }
}

/// What can be asked could not be read. [passing]: it may be readable in a moment.
class OrdersUnread implements Exception {
  final String code;
  final bool passing;
  const OrdersUnread(this.code, {this.passing = false});
  @override
  String toString() => 'OrdersUnread($code)';
}
