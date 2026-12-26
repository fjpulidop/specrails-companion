import 'dart:async';
import 'dart:convert';
import 'dart:math' show max;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/data/spec_repository.dart';
import 'spec_test_support.dart';

typedef Json = Map<String, dynamic>;
List<Json> _maps(Object? raw) => [for (final e in raw is List ? raw : const []) e as Json];

/// A question with an answer that is recommended, one that is not, and one that says what to be careful with.
Json whoIsTold() => {
  'question': 'Who else is told?',
  'changes': 'With a table of eight, the kitchen may have bought for it.',
  'options': [
    {'text': 'The restaurant, by email', 'recommended': true, 'criteria': [{'text': 'The restaurant gets an email.'}]},
    {'text': 'Nobody'},
    {'text': 'Everybody who was invited', 'careful': 'They never gave their address to the restaurant.', 'criteria': [{'text': 'Everybody who was invited gets an email.'}]},
  ],
};

/// A question nobody recommends an answer to: everything waits for it.
Json whoAnswers() => {
  'question': 'Who answers for a table of eight?',
  'options': [{'text': 'The kitchen'}, {'text': 'The manager'}],
};

/// An Intent as Desktop holds it, read and with nothing left but the person's yes; [over] replaces fields of the record.
Json intentJson({int id = 7, Json over = const {}}) => jsonDecode(jsonEncode(recordJson(id: id, state: 'intent', over: {
  'conversationId': 'mission-1',
  'title': 'Cancel a booking',
  'problem': 'Whoever wants to cancel has to call.',
  'outcome': 'Whoever booked a table can cancel it themselves.',
  'constraints': [],
  'outOfScope': [],
  'criteria': [
    {...criterionJson('C1', 'My bookings has a button to cancel each one.', accepted: false, by: 'agent'), 'shown': 'npm test -- bookings'},
    criterionJson('C2', 'A cancelled table can be booked again.', accepted: false, by: 'agent'),
  ],
  'openQuestions': [whoIsTold()],
  'decisions': [
    {
      'id': 'D1',
      'text': 'The two hours count in the time of the restaurant.',
      'reason': 'As the emails count them.',
      'by': 'agent',
      'defining': true,
      'otherwise': {'text': 'In the time of whoever booked', 'careful': 'Somebody travelling could cancel too late.'},
    },
  ],
  'readerSeen': 'h1',
  'reading': {'state': 'done', 'round': 1},
  ...over,
}))) as Json;

Json markJson(String id, {String criterion = 'C2', String text = 'It does not say how soon.', String? suggestion}) =>
    {'id': id, 'about': 'criterion', 'criterionId': criterion, 'text': text, 'suggestion': ?suggestion, 'state': 'open'};

/// Desktop with one project, as far as the card of an Intent and of a plan
/// need it: it holds the Specs of a test and does with them what they ask for.
class IntentDesk extends McpClient {
  final Map<int, Json> records;

  /// The Specs of its plan `K1`, in order.
  final List<int> plan;

  /// It says which yes it holds until what it is given to has been read, and which one did not go ahead.
  bool saysKept;
  final kept = <Object, String>{};

  /// What else it says of a yes it holds (`why` and when it tries `again`; `asks`), by what it was given to.
  final holding = <Object, Json>{};

  /// The yeses that waited here and did not go ahead, by what they were given to, and each Intent as they had it when they gave one.
  final lapsed = <Object, Json>{};
  final had = <int, Json>{};

  /// Saved, and being started: how, by what it is.
  final starting = <Object, String>{};

  /// How what comes after an Intent stands, when that can be defined too, by its number.
  final rest = <int, Json>{};

  /// The repositories where nobody has committed anything.
  List<Json> noCommits = const [];

  /// What it answers instead, once each, by operation.
  final answers = <String, List<Json>>{};

  /// While there is one, what changes something waits for it.
  Completer<void>? busy;
  bool offline = false;

  /// The Specs whose reading gets no answer now.
  final silent = <int>{};

  /// How many of the next acts are done and their answer does not arrive.
  int lost = 0;

  /// The presses it has taken, by their name, and the readings it was asked for and is still at.
  final _presses = <Object?>{};
  final _checks = <int, Completer<void>>{};

  /// The Auto Check of the whole plan.
  Json? planCheck;

  /// What it says of its Specs while another computer has them.
  String? elsewhere;

  /// The mission where an Intent goes on once a yes to it is taken back.
  String? goesOnIn;

  /// What it says with each Spec of the project they are in.
  Json project = const {};
  final _said = <String, Json>{};
  final calls = <Json>[];
  IntentDesk(Iterable<Json> records, {this.plan = const [], this.saysKept = true}) : records = {for (final r in records) r['id'] as int: r}, super(RpcChannel((_) {}), language: () => 'en');

  /// The acts that reached it, as `op` and its options, without the name of each press, which is another each time.
  List<Json> get acts => [for (final c in calls) if (!isMcpRead(c)) {...c['options'] as Json, 'patch': ?c['patch']}..remove('press')];
  Json get record => records.values.first;

  static Json refusal(String code, [Json more = const {}]) => {'error': {'code': 'conflict', 'backendCode': code, 'message': code, ...more}};

  static String _hash(Object? what) => jsonEncode(what).hashCode.toUnsigned(32).toRadixString(16).padLeft(16, '0');
  static bool _reading(Json r) => const {'reading', 'settling'}.contains((r['reading'] as Map?)?['state']);

  Json? view(Json r) {
    if (r['state'] != 'intent') return null;
    final questions = _maps(r['openQuestions']), open = [for (final m in _maps(r['marks'])) if (m['state'] == 'open') m['id']];
    final waits = questions.any((q) => q['answer'] == null && q['delegated'] != true && !_maps(q['options']).any((o) => o['recommended'] == true));
    final words = {...r}..removeWhere((field, _) => const {'marks', 'reading', 'autoCheck'}.contains(field)), reading = (r['reading'] as Map?)?['state'];
    return {
      'stage': _reading(r) || (r['autoCheck'] as Map?)?['state'] == 'running'
          ? 'checking'
          : '${r['outcome']}'.isEmpty || _maps(r['criteria']).isEmpty
          ? 'incomplete'
          : reading == 'failed'
          ? 'failed'
          : waits
          ? 'asks'
          : reading == null || (r['reading'] as Map)['after'] != null
          ? 'unread'
          : 'ready',
      'asks': questions.where((q) => q['settledBy'] == null).length,
      'small': (r['small'] as Map?)?['on'] == true,
      'looked': true,
      'version': _hash([words, open]),
      'words': _hash(words),
    };
  }

  /// What stands of their yes to [it].
  Json _yes(Object it) => {
    if (saysKept) ...{'kept': kept[it] == null ? null : {'then': kept[it], ...?holding[it]}, 'lapsed': lapsed[it]},
    'starting': ?starting[it],
  };

  Json standing(int id) {
    final r = records[id]!;
    return standingJson(r, over: {
      'summary': {...summaryJson(r), 'intent': ?view(r), ..._yes(id), 'rest': ?rest[id]},
      if (r['agreed'] != null && r['proofs'] is List && (r['proofs'] as List).isEmpty) 'undoable': true,
      ..._yes(id),
      'had': ?had[id],
      if (noCommits.isNotEmpty) 'noCommits': noCommits,
      ...project,
    });
  }

  /// A yes that it held to [it] does not go ahead.
  void lapse(Object it, String why, [Json more = const {}]) {
    lapsed[it] = {'then': kept.remove(it), 'at': '2030-01-01T10:00:00Z', 'why': why, ...more};
  }

  Json _chain() {
    final steps = [for (final id in plan) records[id]!], views = [for (final r in steps) ?view(r)], first = view(steps.first);
    const order = ['checking', 'incomplete', 'failed', 'asks', 'unread', 'ready'];
    views.sort((a, b) => order.indexOf('${a['stage']}').compareTo(order.indexOf('${b['stage']}')));
    final launched = steps.any((r) => r['state'] != 'intent' && r['state'] != 'saved'), done = steps.where((r) => r['state'] == 'closed' || r['state'] == 'delivered').length;
    final now = steps.where((r) => r['state'] != 'closed' && r['state'] != 'delivered').firstOrNull;
    return {
      'id': 'K1',
      'name': 'Points for every purchase',
      'state': launched ? 'running' : 'draft',
      'standing': !launched ? views.isEmpty ? 'ready' : 'plan' : now == null ? 'done' : now['state'] == 'intent' ? 'asks' : 'working',
      'total': steps.length,
      'done': done,
      'conversationId': 'mission-1',
      'current': ?now?['id'],
      'members': [for (final r in steps) {'id': r['id'], 'title': r['title'], 'state': r['state'], if (launched) 'asks': ?view(r)?['asks']}],
      ..._yes('K1'),
      'autoCheck': ?planCheck,
      if (views.isNotEmpty && !launched) 'intent': {...views.first, 'first': {'id': steps.first['id'], 'stage': first?['stage'] ?? 'ready', 'asks': first?['asks'] ?? 0}, 'asks': views.fold<int>(0, (n, v) => n + (v['asks'] as int)), 'version': _hash([for (final r in steps) view(r)?['version']]), 'words': _hash([for (final r in steps) view(r)?['words']])},
    };
  }

  /// Auto Check ends reading [id]: with [marks] it would still change, or because it could not. What was held goes on, or they are told why it does not.
  void reads(int id, {List<Json> marks = const [], bool fails = false}) {
    final r = records[id]!..['reading'] = {'state': fails ? 'failed' : 'done', 'round': 1};
    (r['marks'] as List).addAll(marks);
    _checks.remove(id)?.complete();
    for (final (it, all) in [(id as Object, [r]), ('K1' as Object, [for (final step in plan) records[step]!])]) {
      if (!all.contains(r) || all.any(_reading)) continue;
      if (kept[it] == null) continue;
      if (marks.isNotEmpty || fails) {
        lapse(it, fails ? 'unread' : 'marks');
      } else {
        _agreed(all, kept.remove(it)!);
      }
    }
  }

  void _agreed(List<Json> all, String then) {
    for (final (index, r) in all.indexed) {
      had.remove(r['id']);
      // Built with them, a later step that is not complete, or asks them something, stays as it is until its turn.
      if (then == 'live' && index > 0 && !const {'ready', null}.contains(view(r)?['stage'])) {
        if (view(r)?['stage'] == 'asks') {
          kept[r['id'] as int] = 'save';
          holding[r['id'] as int] = {'asks': true};
        }
        continue;
      }
      for (final q in _maps(r['openQuestions']).where((q) => q['answer'] == null && q['delegated'] != true)) {
        final option = _maps(q['options']).firstWhere((o) => o['recommended'] == true);
        _settle(r, q, {'answer': option['text'], 'settledBy': 'recommended'}, option);
      }
      for (final c in _maps(r['criteria'])) {
        c['accepted'] = true;
      }
      r['agreed'] = {'at': '2030-01-01T10:00:0${r['id']}Z', 'then': then, 'from': 'phone'};
      r['state'] = then == 'save' || index > 0 ? 'saved' : 'building';
      if (then == 'alone') r['mode'] = 'alone';
    }
  }

  void _reopen(Json r) {
    r..['state'] = 'intent'..remove('agreed')..remove('mode');
    for (final q in _maps(r['openQuestions']).where((q) => q['settledBy'] == 'recommended')) {
      _settle(r, q, const {}, null);
    }
  }

  /// The number of its next criterion. One that has been used is never used again, whatever became of what had it.
  int _nextCriterion(Json r) => _lastCriterion[r['id'] as int] = [_lastCriterion[r['id']] ?? 0, for (final c in _maps(r['criteria'])) int.parse('${c['id']}'.substring(1))].reduce(max) + 1;
  final _lastCriterion = <int, int>{};

  /// Settles a question, or opens it: what the answer before wrote goes and what it took comes back; what this one brings is written, and what it takes goes.
  void _settle(Json r, Json q, Json settled, Json? option) {
    final next = _nextCriterion(r), criteria = r['criteria'] as List, gone = {for (final w in _maps(q['wrote'])) w['id']}, was = q['took'] as Map? ?? const {};
    criteria.removeWhere((c) => gone.contains((c as Map)['id']));
    for (final list in const ['criteria', 'decisions']) {
      for (final each in _maps(was[list])) {
        (r[list] as List).insert(each['at'] as int, each['was']);
      }
    }
    for (final line in const ['outcome', 'seeing']) {
      if (was[line] case {'was': final before}) r[line] = before;
    }
    q..remove('answer')..remove('delegated')..remove('settledBy')..remove('wrote')..remove('took')..addAll(settled);
    final drop = option?['drop'] as List? ?? const [], took = <String, dynamic>{
      for (final list in const ['criteria', 'decisions'])
        if ([for (final (at, item) in _maps(r[list]).indexed) if (drop.contains(item['id']) && item['proposedBy'] != 'person' && item['by'] != 'person') {'at': at, 'was': item}] case final each when each.isNotEmpty) list: each,
      for (final line in const ['outcome', 'seeing'])
        if (option?[line] != null) line: {'was': r[line] ?? '', 'is': option![line]},
    };
    for (final list in const ['criteria', 'decisions']) {
      for (final each in _maps(took[list])) {
        (r[list] as List).remove(each['was']);
      }
    }
    for (final line in const ['outcome', 'seeing']) {
      if (took[line] case {'is': final now}) r[line] = now;
    }
    if (took.isNotEmpty) q['took'] = took;
    final wrote = [for (final (i, item) in _maps(option?['criteria']).indexed) {'id': 'C${next + i}', 'text': item['text']}];
    _lastCriterion[r['id'] as int] = next + wrote.length - 1;
    criteria.addAll([for (final w in wrote) criterionJson(w['id'] as String, w['text'] as String, accepted: false, by: 'agent')]);
    if (wrote.isNotEmpty) q['wrote'] = wrote;
  }

  /// They answer question [at] of its Intent with one of its options.
  void settle(int at, {required int option}) => _item(record, {'question': at, 'option': option});

  /// Null once it is done; its refusal when what it is about is not there.
  Json? _item(Json r, Json o) {
    final criteria = _maps(r['criteria']), questions = _maps(r['openQuestions']);
    if (o['question'] case final int at) {
      final asked = questions.elementAtOrNull(at), option = o['option'] is int ? _maps(asked?['options']).elementAtOrNull(o['option'] as int) : null;
      if (asked == null || o['asked'] != null && asked['question'] != o['asked'] || o['chosen'] != null && option?['text'] != o['chosen']) return refusal('changed-since');
    }
    if (o['criterion'] != null && !criteria.any((c) => c['id'] == o['criterion'] && c['retiredBy'] == null)) return refusal('unknown-criterion');
    if (o['question'] case final int at) {
      final q = questions[at], option = o['option'] is int ? _maps(q['options'])[o['option'] as int] : null;
      final answer = option == null ? o['answer'] : option['text'];
      _settle(r, q, {
        'answer': ?answer,
        if (o['delegated'] == true) 'delegated': true,
        if (o['open'] != true) 'settledBy': 'person',
      }, option);
    } else if (o['decision'] != null) {
      final d = _maps(r['decisions']).firstWhere((d) => d['id'] == o['decision']);
      final was = d['turned'] ?? {'text': d['text']};
      if (o['back'] == true) {
        d..['text'] = was['text']..remove('turned');
      } else {
        d..['turned'] = was..['text'] = o['instead'] ?? d['otherwise']['text'];
      }
    } else if (o['small'] != null) {
      r['small'] = {'on': o['small'], 'by': 'person'};
    } else if (o['criterion'] != null) {
      final c = criteria.firstWhere((c) => c['id'] == o['criterion']);
      if (o['remove'] == true) c['retiredBy'] = 'person';
      if (o['text'] != null) c..['text'] = o['text']..['accepted'] = true..['proposedBy'] = 'person';
      if (o['shown'] != null) c['shown'] = o['shown'];
      if (o['kind'] != null) c['kind'] = o['kind'];
    } else {
      (r['criteria'] as List).add(criterionJson('C${_nextCriterion(r)}', '${o['text']}', kind: '${o['kind'] ?? 'checkable'}'));
    }
    for (final m in _maps(r['marks'])) {
      if ((o['answers'] as List?)?.contains(m['id']) ?? false) m['state'] = 'resolved';
    }
    return null;
  }

  /// A criterion of what is saved, and why.
  Json? _amend(Json r, Json o) {
    final criteria = _maps(r['criteria']), made = r['amendments'] as List, id = 'A${made.length + 1}', c = criteria.where((c) => c['id'] == o['criterion'] && c['retiredBy'] == null).firstOrNull;
    if (o['change'] != 'added' && c == null) return refusal('unknown-criterion');
    final at = c?['id'] ?? 'C${_nextCriterion(r)}';
    made.add({'id': id, 'change': o['change'], 'criterionId': at, 'before': ?c?['text'], 'after': ?o['text'], 'reason': o['reason'], 'by': 'person', 'state': 'applied'});
    if (c == null) (r['criteria'] as List).add(criterionJson(at as String, '${o['text']}', kind: '${o['kind']}'));
    if (o['change'] == 'changed') c!..['text'] = o['text']..['kind'] = o['kind'];
    if (o['change'] == 'retired') c!['retiredBy'] = id;
    return null;
  }

  /// What it holds is for the words the Intent had: written over, it lets go of it. One that only waited for an answer goes on with it.
  Json _do(String? op, int? id, Json o, Json args) {
    final before = id == null ? null : view(records[id]!)?['words'], done = _done(op, id, o, args);
    if (id != null && op != null && view(records[id]!)?['words'] != before) {
      for (final it in [id, if (plan.contains(id)) 'K1']) {
        final then = kept.remove(it), asks = holding.remove(it)?['asks'] == true;
        lapsed.remove(it);
        if (then != null && asks && view(records[id]!)?['stage'] == 'ready') _agreed([records[id]!], then);
      }
    }
    return done;
  }

  Json _done(String? op, int? id, Json o, Json args) {
    if (answers[op] case final waiting? when waiting.isNotEmpty) return waiting.removeAt(0);
    switch (op) {
      case 'summaries':
        return {'records': [for (final id in records.keys) standing(id)['summary']]};
      case 'rails':
        return {'rails': [], 'capacity': 3};
      case 'chains':
        return {'chains': [if (plan.isNotEmpty) _chain()]};
      case 'sketch':
        return {'html': '<p>How it will look</p>'};
      case 'agree' || 'agree_chain':
        final all = id != null ? [records[id]!] : [for (final step in plan) records[step]!], it = id ?? 'K1' as Object, then = '${o['then']}';
        final now = id != null ? view(records[id]!) : _chain()['intent'] as Json?;
        if (_presses.contains(o['press'])) return {if (id == null) 'chain': _chain() else ...standing(id), 'kept': ?kept.containsKey(it) ? {'then': kept[it]} : null};
        if (now == null) return refusal('not-an-intent');
        if (o['seen'] != now['version']) return refusal('changed-since');
        // What nobody has read is read first.
        final unread = [for (final r in all) if (const {'unread', 'failed'}.contains(view(r)?['stage'])) r];
        if (unread.isNotEmpty || all.any(_reading)) {
          if (!saysKept) return refusal('not-sufficient');
          for (final r in unread) {
            r['reading'] = {'state': 'reading', 'round': 1};
          }
          _presses.add(o['press']);
          kept[it] = then;
          lapsed.remove(it);
          for (final r in all) {
            had[r['id'] as int] = jsonDecode(jsonEncode(r)) as Json;
          }
          return {if (id == null) 'chain': _chain() else ...standing(id), 'kept': {'then': then}};
        }
        _presses.add(o['press']);
        lapsed.remove(it);
        _agreed(all, then);
        return {if (id == null) 'chain': _chain() else ...standing(id), if (then != 'save') 'started': {'mode': then, 'conversationId': all.first['conversationId']}};
      case 'undo' || 'undo_chain':
        if (kept.remove(id ?? 'K1') == null && o['waiting'] != true) (id != null ? [records[id]!] : [for (final step in plan) records[step]!]).forEach(_reopen);
        return id != null ? standing(id) : {'chain': _chain()};
      case 'auto_check' || 'stop_auto_check':
        records[id]!['autoCheck'] = {'state': op == 'auto_check' ? 'running' : 'stopped', 'pass': 1, 'maxPasses': 2};
      case 'auto_check_chain' || 'stop_auto_check_chain':
        planCheck = {'state': op == 'auto_check_chain' ? 'running' : 'stopped', 'total': plan.length, 'done': 0};
        return {'chain': _chain()};
      case 'check':
        records[id]!['reading'] = {'state': 'reading', 'round': 1};
      case 'edit':
        records[id]!.addAll(args['patch'] as Json);
      case 'filled_in':
        final d = _maps(records[id]!['decisions']).firstWhere((d) => d['id'] == o['decision']);
        o['filledIn'] == false ? d.remove('filledIn') : d['filledIn'] = {'at': '2030-01-01T10:00:00Z', 'by': 'person'};
      case 'launch_chain':
        for (final (index, step) in plan.indexed) {
          records[step]!..['state'] = index > 0 ? 'saved' : 'building'..['mode'] = 'alone';
        }
        return {'chain': _chain()};
      case 'dismiss':
        _maps(records[id]!['marks']).firstWhere((m) => m['id'] == o['mark'])['state'] = 'dismissed';
      case 'ask_agent':
        return {'ref': 'spec:proj/$id', 'asked': true};
      case 'define_later':
        rest[id!] = {'state': 'writing'};
      case 'item':
        if (_item(records[id]!, o) case final refused?) return refused;
      case 'amend':
        if (_amend(records[id]!, o) case final refused?) return refused;
    }
    // Asked about no Spec, it says the rules of the project.
    return id == null ? {'rules': rulesJson} : standing(id);
  }

  static int? _id(Json args) => int.tryParse('${args['ref'] ?? ''}'.split('/').last);
  static final _unreachable = McpEnvelope.failure('offline', 'Desktop is unreachable. Retry when connected.', status: 0);

  /// As the phone reads: while Desktop does not answer, what it said last.
  @override
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) async {
    final asked = jsonEncode(args);
    calls.add(jsonDecode(asked) as Json);
    if (offline || silent.contains(_id(args))) return _said[asked] == null ? _unreachable : McpEnvelope.fromJson(_said[asked]!, tool: tool, remembered: true);
    return McpEnvelope.fromJson(_said[asked] = _answer(args), tool: tool);
  }

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add(jsonDecode(jsonEncode(args)) as Json);
    if (offline) return _unreachable;
    if (busy case final busy?) await busy.future;
    final answer = _answer(args), id = _id(args);
    if ((args['options'] as Map)['op'] == 'check' && answer['ok'] == true) await (_checks[id!] ??= Completer()).future;
    return lost > 0 && lost-- > 0 ? _unreachable : McpEnvelope.fromJson(answer, tool: tool);
  }

  Json _answer(Json args) {
    final o = args['options'] is Map ? Json.from(args['options'] as Map) : <String, dynamic>{};
    final data = _do(o['op'] as String?, _id(args), o, args), error = data['error'];
    return jsonDecode(jsonEncode({
      'v': 2,
      'ok': error is! Map,
      'summary': error is Map ? error['message'] : '',
      if (elsewhere != null) 'state': {'hold': {'kind': 'elsewhere', 'reason': elsewhere}},
      if (goesOnIn != null && const {'undo', 'undo_chain'}.contains(o['op'])) 'refs': {'mission': 'mission:$goesOnIn'},
      if (error is Map) 'error': error else 'data': data,
    })) as Json;
  }
}

/// What a phone keeps of what it read.
class KeptReads implements RpcReadCache {
  final _kept = <String, String>{};
  @override
  String? read(String key) => _kept[key];
  @override
  void write(String key, String value) => _kept[key] = value;
  @override
  void remove(String key) => _kept.remove(key);
  @override
  Future<void> clear() async => _kept.clear();
}

/// [screen] on a phone over [desktop]. It is as tall as it takes to see all of it at once.
Future<void> openOn(WidgetTester tester, McpClient desktop, Widget screen, {String language = 'en', double letters = 1, Size size = const Size(390, 2600), List<Override> overrides = const []}) async {
  tester.view..physicalSize = size..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [specRepositoryProvider.overrideWithValue(SpecRepository(desktop)), ...overrides],
    child: MaterialApp(
      theme: buildAppTheme(),
      locale: Locale(language),
      supportedLocales: languageNames.keys.map(Locale.new).toList(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(letters)), child: child!),
      home: screen,
    ),
  ));
  await goBy(tester);
}

/// A second goes by: what was asked for is there, and what moved has stopped.
Future<void> goBy(WidgetTester tester, [int seconds = 1]) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// What is in front is read again, as it is when Desktop says that something moved.
Future<void> hears(WidgetTester tester) async {
  refreshSpecsWith(ProviderScope.containerOf(tester.element(find.byType(Scaffold).last), listen: false).invalidate, 'p1');
  await tester.pump();
  await tester.pump();
}

/// Presses what [key] names, and lets what it does happen.
Future<void> pressOn(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await goBy(tester);
}
