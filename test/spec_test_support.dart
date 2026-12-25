import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/data/spec_repository.dart';

/// Desktop's `specrails_specs(record)` for a test: answers each call from
/// [answer] (by its `options.op`; null reads the record) and keeps the calls.
class FakeSpecMcp extends McpClient {
  /// The data of the answer, or an `error` map to refuse.
  final Map<String, dynamic> Function(String? op, Map<String, dynamic> args) answer;
  final calls = <Map<String, dynamic>>[];

  /// While there is one, what changes something waits for it.
  Completer<void>? busy;
  FakeSpecMcp(this.answer) : super(RpcChannel((_) {}), language: () => 'en');

  /// The calls that change something, as `op` and its options.
  List<Map<String, dynamic>> get changes => [
    for (final c in calls)
      if (!isMcpRead(c)) {...Map<String, dynamic>.from(c['options'] as Map), 'ref': ?c['ref'], 'patch': ?c['patch']},
  ];

  @override
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) => call(tool, args);

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({...args});
    if (busy case final busy? when !isMcpRead(args)) await busy.future;
    final options = args['options'] is Map ? args['options'] as Map : const {};
    final data = answer(options['op'] as String?, args);
    if (data['error'] is Map) return McpEnvelope.fromJson({'v': 2, 'ok': false, 'summary': '${(data['error'] as Map)['message'] ?? ''}', 'error': data['error']}, tool: tool);
    return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': '', 'data': data}, tool: tool);
  }
}

const rulesJson = {
  'machine': {'strict': true, 'allow': []},
  'keepTheBar': true,
  'budget': {'minutes': 240, 'spendUsd': null},
  'personOnly': {'provided': []},
  'noProgress': {'warnAt': 3, 'stopAt': 6},
  'specrailsFailure': {'retries': 1},
};

Map<String, dynamic> criterionJson(String id, String text, {String kind = 'checkable', bool accepted = true, String by = 'person', String? retiredBy}) =>
    {'id': id, 'text': text, 'kind': kind, 'accepted': accepted, 'proposedBy': by, 'retiredBy': ?retiredBy};

/// A Spec as Desktop holds it; [over] replaces fields of the record.
Map<String, dynamic> recordJson({int id = 7, String state = 'saved', Map<String, dynamic> over = const {}}) => {
  'id': id,
  'state': state,
  'title': 'Export customers',
  'problem': 'People copy the list by hand.',
  'outcome': 'The list can be exported as CSV.',
  'criteria': [criterionJson('C1', 'There is an Export button.'), criterionJson('C2', 'The CSV has the visible columns.')],
  'constraints': ['No new dependency.'],
  'outOfScope': ['Excel format.'],
  'openQuestions': [],
  'marks': [],
  'decisions': [],
  'amendments': [],
  'proofs': [],
  'findings': [],
  'reviews': [],
  'rules': {},
  ...over,
};

Map<String, dynamic> summaryJson(Map<String, dynamic> record) {
  final criteria = [for (final c in record['criteria'] as List) if ((c as Map)['retiredBy'] == null) c];
  final proofs = record['proofs'] as List;
  return {
    'id': record['id'],
    'state': record['state'],
    'mode': ?record['mode'],
    'conversationId': ?record['conversationId'],
    'title': record['title'],
    'criteria': {
      'total': criteria.length,
      'accepted': criteria.where((c) => c['accepted'] == true).length,
      'proven': criteria.where((c) => proofs.any((p) => (p as Map)['criterionId'] == c['id'])).length,
      'judgement': criteria.where((c) => c['kind'] == 'judgement').length,
    },
    'decisions': (record['decisions'] as List).length,
    'amendments': {'applied': 0, 'pending': (record['amendments'] as List).where((a) => (a as Map)['state'] == 'pending').length},
    'marks': (record['marks'] as List).where((m) => (m as Map)['state'] == 'open').length,
    'findings': {'open': 0, 'blocking': 0},
    'stop': ?record['stop'],
  };
}

/// What `options.op: "state"` answers for [record]; [over] adds or replaces.
Map<String, dynamic> standingJson(Map<String, dynamic> record, {Map<String, dynamic> over = const {}}) =>
    {'ref': 'spec:proj/${record['id']}', 'record': record, 'summary': summaryJson(record), 'rules': rulesJson, 'gaps': [], 'supervisor': {'log': []}, 'delivering': false, ...over};

/// A screen over a Desktop that serves Specs through [mcp].
Widget specApp(FakeSpecMcp mcp, Widget child, {List<dynamic> overrides = const []}) => ProviderScope(
  overrides: [specRepositoryProvider.overrideWithValue(SpecRepository(mcp)), ...overrides.cast()],
  child: MaterialApp(theme: buildAppTheme(), home: Scaffold(body: SingleChildScrollView(child: child))),
);
