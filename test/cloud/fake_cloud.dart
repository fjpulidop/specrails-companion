import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:specrails_companion/data/cloud/cloud_door.dart';

/// The cloud's script as the tests see it: the page around the app, the door
/// and what it answers (`fixture.json`, which the page of the smoke test uses
/// too). It keeps every call.
class FakeCloud implements CloudHost, CloudDoor {
  FakeCloud({String page = 'https://companion.specrails.dev/', this.ready = true, Map<String, dynamic>? state}) : page = Uri.parse(page), now = state ?? {'session': 'out'};

  static final Map<String, dynamic> fixture = _aged(jsonDecode(File('test/cloud/fixture.json').readAsStringSync())) as Map<String, dynamic>;

  /// `ago:5` in the fixture: five minutes before the test.
  static Object? _aged(Object? value) => switch (value) {
    final Map<String, dynamic> map => {for (final MapEntry(:key, :value) in map.entries) key: _aged(value)},
    final List<dynamic> list => [for (final item in list) _aged(item)],
    final String text when text.startsWith('ago:') => DateTime.now().toUtc().subtract(Duration(minutes: int.parse(text.substring(4)))).toIso8601String(),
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

  /// While they are not complete, opening and checking the answer of a sign-in take their time.
  Completer<void>? opening, checking;

  /// Its state can no longer be asked for.
  bool breaks = false;

  /// It takes what is asked and does not answer.
  bool silent = false;

  /// Replaces what is answered: status and JSON, or null for the fixture's.
  ({int status, Object? json})? Function(Map<String, dynamic> frame)? answer;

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
  Future<void> refresh() async => calls.add('refresh');

  @override
  void send(String frame) {
    final asked = jsonDecode(frame) as Map<String, dynamic>;
    frames.add(asked);
    if (asked['type'] != 'rpc' || silent) return;
    final reply = answer?.call(asked) ?? _fromFixture(asked);
    scheduleMicrotask(() => push({'type': 'rpc_result', 'id': asked['id'], 'status': reply.status, 'json': reply.json}));
  }

  @override
  Future<void> signOut() async {
    calls.add('sign out');
    if (!signsOut) throw StateError('no network');
    now = {'session': 'out'};
  }

  @override
  void close() => calls.add('close');

  static ({int status, Object? json}) _fromFixture(Map<String, dynamic> frame) {
    if (frame['path'] == '/v1/capabilities') return (status: 200, json: fixture['capabilities']);
    final body = (frame['body'] as Map?) ?? const {}, filter = body['filter'];
    final name = _name(frame).join(' ');
    final about = ['${body['ref'] ?? ''}'.split(RegExp('[:/]')).last, '${body['project'] ?? (filter is Map ? filter['project'] : '')}'].firstWhere((id) => id.isNotEmpty, orElse: () => '');
    final answers = fixture['answers'] as Map, key = answers.containsKey('$name @$about') ? '$name @$about' : name;
    if (!answers.containsKey(key)) {
      return (status: 409, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'not_available', 'message': 'The cloud does not keep this.'}});
    }
    var data = answers[key];
    // The Specs of one mission.
    if (body['options'] case {'conversation': final String mission}) {
      data = {'records': [for (final row in (data as Map)['records'] as List) if ((row as Map)['conversationId'] == mission) row]};
    }
    return (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': data, ...?(fixture['extra'] as Map)[key] as Map?});
  }
}
