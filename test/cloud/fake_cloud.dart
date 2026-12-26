import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:specrails_companion/data/cloud/cloud_door.dart';

/// The cloud's script as the tests see it: the page around the app, the door
/// and what it answers (`fixture.json`, which the page of the smoke test uses
/// too). It keeps every call.
class FakeCloud implements CloudHost, CloudDoor {
  FakeCloud({String page = 'https://companion.specrails.dev/', this.ready = true, this.carries = false, this.opened = false, this.willSayNews = false, Map<String, dynamic>? state}) : page = Uri.parse(page), now = state ?? {'session': 'out'};

  static final Object? _written = jsonDecode(File('test/cloud/fixture.json').readAsStringSync());
  static Map<String, dynamic> get fixture => _aged(_written, DateTime.now().toUtc()) as Map<String, dynamic>;

  /// `ago:5` in the fixture: five minutes before it is read, however long the tests before took.
  static Object? _aged(Object? value, DateTime now) => switch (value) {
    final Map<String, dynamic> map => {for (final MapEntry(:key, :value) in map.entries) key: _aged(value, now)},
    final List<dynamic> list => [for (final item in list) _aged(item, now)],
    final String text when text.startsWith('ago:') => now.subtract(Duration(minutes: int.parse(text.substring(4)))).toIso8601String(),
    _ => value,
  };

  /// Inside, with everything read; [over] replaces fields.
  static Map<String, dynamic> inside([Map<String, dynamic> over = const {}]) => {...fixture['state'] as Map<String, dynamic>, ...over};

  @override
  final Uri page;
  @override
  bool ready;
  Map<String, dynamic> now;
  CloudDoorOptions? options;
  final went = <String>[], calls = <String>[];
  final frames = <Map<String, dynamic>>[];

  /// What the next calls do.
  String signInAddress = 'https://cloud.specrails.dev/v1/auth/start?state=s';
  String finished = 'done', confirmed = 'done';
  bool opens = true, signsOut = true;

  /// What signing out ends with, once it has said that it is out; null, as a script from before it could say.
  String? told = 'done';

  /// It says that it is out, and then that what it kept is still there.
  bool erases = true;

  /// While it is not complete, the cloud has not been told.
  Completer<void>? telling;

  /// While they are not complete, opening and checking the answer of a sign-in take their time.
  Completer<void>? opening, checking;

  /// Its state can no longer be asked for.
  bool breaks = false;

  /// It takes what is asked and does not answer.
  bool silent = false;

  /// What a notice opened the page with, what hears the ones tapped later, and how each change of the notices goes.
  String brought = '';
  void Function(String brought)? tap;
  String changed = 'done', tested = 'asked';

  /// The letters of the computers that were compared, by their ids. Null: a script from before it could say them again.
  Map<String, String>? again;

  /// While it is not complete, they are being spelled.
  Completer<void>? spelling;

  /// While it is not complete, a look at the cloud goes on.
  Completer<void>? looking;

  /// While it is not complete, a change of the notices or a test has no answer.
  Completer<void>? deciding;

  /// It takes orders for the computers. What can be asked about each thing, by
  /// its item, and what was asked, newest first: both as the app is told them.
  final bool carries;

  /// It has one project more, with ids as those of the real cloud: the ones an address may name.
  final bool opened;
  static String get project => fixture['opened']['project'] as String;
  static String get mission => fixture['opened']['mission'] as String;
  final Map<String, Map<String, dynamic>> abouts = {
    for (final MapEntry(:key, :value) in (jsonDecode(jsonEncode({..._orders['about'] as Map, ...fixture['opened']['about'] as Map})) as Map).entries) '$key': Map<String, dynamic>.from(value as Map),
  };
  final orders = <Map<String, dynamic>>[];

  /// The rows that its list of what waits does not have, by their ids: what
  /// waits no more, and with a script from before it knew of deliveries, those.
  final unlisted = <String>{};

  /// How the next ones are, once the server has them.
  Map<String, dynamic> becomes = {'state': 'waiting'};

  /// The bodies of what was asked, as they came. What only looks at a computer goes apart.
  final sent = <Map<String, dynamic>>[], checks = <Map<String, dynamic>>[];

  static Map<String, dynamic> get _orders => fixture['orders'] as Map<String, dynamic>;

  /// What can be asked about [item] now, by its kind.
  Map<String, dynamic> can(String item, String kind) => Map<String, dynamic>.from((abouts[item]!['can'] as List).firstWhere((one) => (one as Map)['kind'] == kind) as Map);

  /// One moved: the app is told.
  void moves(String id, Map<String, dynamic> how) {
    final order = orders.firstWhere((one) => one['id'] == id)..addAll(how);
    push({'type': 'cloud.order', 'order': {...order}});
  }

  /// Replaces what is answered: status and JSON, or null for the fixture's.
  ({int status, Object? json})? Function(Map<String, dynamic> frame)? answer;

  /// What an answer waits for before it is given, when it waits for something.
  Future<void>? Function(Map<String, dynamic> frame)? holdsBack;

  /// The tools as `tool action[ op]`, in the order they were asked.
  List<String> get asked => [for (final frame in frames) if (frame['type'] == 'rpc') _name(frame).join(' ')];

  static List<String> _name(Map<String, dynamic> frame) {
    final path = '${frame['path']}', body = frame['body'];
    if (body is! Map) return [path];
    return [path.split('/').last, '${body['action']}', if (body['options'] case {'op': final String op}) op];
  }

  void say(Map<String, dynamic> state) {
    now = state;
    options!.onState(this.state);
  }

  /// A frame Desktop would push.
  void push(Map<String, dynamic> frame) => options!.onFrame(jsonEncode(frame));

  // ── The page ──
  @override
  Future<CloudDoor> open(CloudDoorOptions options) async {
    calls.add('open');
    await opening?.future;
    if (!opens) throw StateError('no storage');
    this.options = options;
    return this;
  }

  @override
  void go(String address) => went.add(address);
  @override
  void reload() => calls.add('reload');
  @override
  String takeOpening() {
    final taken = brought;
    brought = '';
    return taken;
  }

  @override
  void hearOpenings(void Function(String brought) hear) => tap = hear;

  // ── The door ──
  @override
  CloudState get state => breaks ? throw StateError('broken') : CloudState.parse(jsonEncode(now));
  @override
  Future<String> beginSignIn() async => signInAddress;
  @override
  Future<String> finishSignIn(String answer) async {
    calls.add('finish $answer');
    await checking?.future;
    return finished;
  }

  @override
  Future<String> confirm(String computerId, String letters) async {
    calls.add('confirm $computerId $letters');
    return confirmed;
  }

  @override
  bool get spellsAgain => again != null;
  @override
  Future<String?> letters(String computerId) async {
    calls.add('letters $computerId');
    await spelling?.future;
    return again?[computerId];
  }

  @override
  Future<void> refresh() async {
    calls.add('refresh');
    await looking?.future;
    // One that went well has a time. Out of reach, nothing moves.
    if (options != null && now['session'] == 'in' && now['offline'] != true) say({...now, 'syncedAt': DateTime.now().toUtc().toIso8601String()});
  }

  @override
  void send(String frame) {
    final asked = jsonDecode(frame) as Map<String, dynamic>;
    frames.add(asked);
    if (asked['type'] != 'rpc' || silent) return;
    final reply = answer?.call(asked) ?? _fromFixture(asked), held = holdsBack?.call(asked);
    void say() => push({'type': 'rpc_result', 'id': asked['id'], 'status': reply.status, 'json': reply.json});
    held == null ? scheduleMicrotask(say) : held.then((_) => say());
  }

  @override
  Future<String?> signOut() async {
    calls.add('sign out');
    if (!signsOut) throw StateError('no network');
    say({'session': 'out'});
    if (!erases) throw StateError('no storage');
    await telling?.future;
    return told;
  }

  /// What is new, as a script that says it does: all of it seen but [unseen], by their titles.
  static List<Map<String, dynamic>> news([Set<String> unseen = const {}]) => [for (final one in fixture['news'] as List) {...one as Map<String, dynamic>, 'seen': !unseen.contains(one['title'])}];

  /// One of them, which nobody has seen; [over] replaces fields.
  static Map<String, dynamic> newsOf(String title, [Map<String, dynamic> over = const {}]) => {...news({title}).singleWhere((one) => one['title'] == title), ...over};

  /// These have just come, or happened again. There is no more of [gone], by their titles.
  void hears(List<Map<String, dynamic>> more, {Set<String> gone = const {}}) => say({
    ...now,
    'news': [...more, for (final one in now['news'] as List) if (!gone.contains((one as Map)['title']) && !more.any((other) => other['key'] == one['key'])) one],
  });

  /// Its script says what is new, and has not looked at everything yet.
  final bool willSayNews;
  @override
  bool get saysNews => willSayNews || now['news'] != null;

  /// The titles of what its script has as seen.
  Set<String> get had => {for (final one in now['news'] as List) if ((one as Map)['seen'] == true) '${one['title']}'};

  @override
  void seen(String keys) {
    calls.add('seen $keys');
    final told = jsonDecode(keys) as List;
    // It keeps it before it says it.
    scheduleMicrotask(() => say({...now, 'news': [for (final one in now['news'] as List) {...one as Map<String, dynamic>, if (told.contains(one['key'])) 'seen': true}]}));
  }

  /// Notices that can be had, off until they are turned on; [over] replaces fields.
  static Map<String, dynamic> notices([Map<String, dynamic> over = const {}]) => {...fixture['notices'] as Map<String, dynamic>, ...over};

  @override
  Future<String> setNotices(String change) async {
    calls.add('notices $change');
    await deciding?.future;
    if (changed != 'done' && changed != 'not_told') return changed;
    final had = now['notices'] as Map<String, dynamic>, asked = jsonDecode(change) as Map<String, dynamic>, wanted = asked.remove('computers') as Map? ?? const {};
    final computers = [for (final one in had['computers'] as List) {...one as Map<String, dynamic>, 'wanted': wanted[one['id']] ?? one['wanted']}];
    say({
      ...now,
      'notices': {
        ...had, ...asked, 'computers': computers, if (changed == 'not_told') 'problem': 'not_told', //
        'until': DateTime.now().toUtc().add(const Duration(days: 41)).toIso8601String(),
        // With none that may, there are none.
        if (!computers.any((one) => one['wanted'] == true)) 'on': false,
      },
    });
    return changed;
  }

  @override
  Future<String> testNotices(String computerId) async {
    calls.add('test $computerId');
    await deciding?.future;
    return tested;
  }

  @override
  void speak(String language) => calls.add('speak $language');
  @override
  void close() => calls.add('close');

  ({int status, Object? json}) _ofOrders(String method, Uri asked, Map<String, dynamic> body) {
    ({int status, Object? json}) no(int status, String code) => (status: status, json: {'error': code});
    switch (asked.pathSegments.skip(2).toList()) {
      case ['about']:
        final item = asked.queryParameters['item'], about = abouts[item];
        if (about == null) return no(404, 'not_there');
        final own = [for (final order in orders) if (order['item'] == item && order['kind'] != 'check') order];
        // What is under way is not offered again.
        bool free(Map can) => can['kind'] == 'mission.send' || !own.any((order) => const {'sending', 'waiting', 'running'}.contains(order['state']) && (order['kind'] == can['kind'] || order['kind'] == 'spec.stop' || order['kind'] == 'spec.discard'));
        return (status: 200, json: {...about, 'can': [for (final can in about['can'] as List) if (can is! Map || free(can)) can], 'orders': own});
      case []:
        if (method == 'GET') return (status: 200, json: {'orders': orders.take(50).toList()});
        final item = '${body['item']}', kind = '${body['kind']}', about = abouts[item];
        if (now['offline'] == true) return no(503, 'offline');
        final places = [?about?['at'] as Map?, ...?(about?['places'] as List?)], to = places.cast<Map>().where((place) => place['id'] == body['to']).firstOrNull;
        if (about == null || to == null) return no(409, 'changed');
        if (kind != 'check' && !(about['can'] as List).any((can) => (can as Map)['kind'] == kind && can['seen'] == body['seen'])) return no(409, 'changed');
        (kind == 'check' ? checks : sent).add(body);
        final at = DateTime.now().toUtc();
        orders.insert(0, {
          'id': 'o${checks.length + sent.length}', 'to': {'id': to['id'], 'name': to['name']}, 'kind': kind, 'project': body['project'], 'item': item, 'title': about['title'], //
          'at': at.toIso8601String(), 'expiresAt': at.add(const Duration(minutes: 60)).toIso8601String(), ...becomes,
        });
        // The script tells it before it answers.
        moves('${orders.first['id']}', const {});
        return (status: 200, json: {'order': {...orders.first}});
      case [final id]:
        final order = orders.where((one) => one['id'] == id).firstOrNull;
        return order == null ? no(404, 'not_there') : (status: 200, json: {'order': order});
      case [final id, 'cancel']:
        final order = orders.where((one) => one['id'] == id).firstOrNull;
        if (order == null) return no(404, 'not_there');
        if (order['state'] == 'sending' || order['state'] == 'waiting') moves(id, {'state': 'cancelled'});
        return (status: 200, json: {'order': {...order}});
    }
    return no(404, 'not_there');
  }

  /// [more] over [base]: lists go on, everything else is put in place.
  static Object? _with(Object? base, Object? more) => switch ((base, more)) {
    (final Map<String, dynamic> base, final Map<String, dynamic> more) => {...base, for (final MapEntry(:key, :value) in more.entries) key: _with(base[key], value)},
    (final List<dynamic> base, final List<dynamic> more) => [...base, ...more],
    _ => more ?? base,
  };

  late final Map<String, dynamic> _answers = [if (carries) _orders['more'], if (opened) fixture['opened']['answers']].fold<Object?>(fixture['answers'], _with) as Map<String, dynamic>;

  /// What it answers when nobody says otherwise, to change a part of it.
  ({int status, Object? json}) usual(Map<String, dynamic> frame) => _fromFixture(frame);

  ({int status, Object? json}) _fromFixture(Map<String, dynamic> frame) {
    if (frame['path'] == '/v1/capabilities') {
      return (status: 200, json: carries ? _with(fixture['capabilities'], {'features': {'orders': _orders['kinds']}}) : fixture['capabilities']);
    }
    final asked = Uri.parse('${frame['path']}');
    if (carries && asked.path.startsWith('/v1/orders')) return _ofOrders('${frame['method']}', asked, Map<String, dynamic>.from(frame['body'] as Map? ?? const {}));
    final body = (frame['body'] as Map?) ?? const {}, filter = body['filter'];
    final name = _name(frame).join(' ');
    final about = ['${body['ref'] ?? ''}'.split(RegExp('[:/]')).last, '${body['project'] ?? (filter is Map ? filter['project'] : '')}'].firstWhere((id) => id.isNotEmpty, orElse: () => '');
    // A mission read for its cards is another answer than the one its screen is drawn from.
    final cards = '$name cards @$about', forCards = body['fields'] is List && (body['fields'] as List).contains('cards');
    final answers = _answers, key = forCards && answers.containsKey(cards) ? cards : answers.containsKey('$name @$about') ? '$name @$about' : name;
    if (!answers.containsKey(key)) {
      // What it has of others and not of this one is not there.
      if (const {'specrails_missions get', 'specrails_specs get', 'specrails_specs record state'}.contains(name)) return (status: 404, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'not_found', 'message': 'It is not there.'}});
      return (status: 409, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'not_available', 'message': 'The cloud does not keep this.'}});
    }
    var data = answers[key];
    if (key == 'specrails_inbox list') data = {'items': [for (final row in (data as Map)['items'] as List) if (!unlisted.any((id) => (row as Map)['ref'] == 'inbox:$id')) row]};
    // The Specs of one mission.
    if (body['options'] case {'conversation': final String mission}) {
      data = {'records': [for (final row in (data as Map)['records'] as List) if ((row as Map)['conversationId'] == mission) row]};
    }
    return (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': data, ...?(fixture['extra'] as Map)[key] as Map?});
  }
}
