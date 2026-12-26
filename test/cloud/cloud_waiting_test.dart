import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/cloud/cloud_order_providers.dart';
import 'package:specrails_companion/data/cloud/cloud_orders.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/cloud/cloud_waiting.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/inbox_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/inbox/inbox_format.dart';
import 'package:specrails_companion/features/welcome/welcome_flow.dart';
import 'package:specrails_companion/main.dart';

import 'fake_cloud.dart';

const _prices = (project: 'p-shop', item: 'mission/m-prices');
const _delivery = 'p-shop:delivery:8', _card = 'p-shop:mission:2:0', _stopped = 'p-shop:stopped:2';

typedef _Reply = ({int status, Object? json});

_Reply _ok(Object data, {Map<String, dynamic> more = const {}}) => (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': data, ...more});

/// As the messages of a mission have their time: UTC, without saying so.
String _said(int minutes) => _ago(minutes).replaceFirst('T', ' ').replaceFirst('Z', '');

String _ago(int minutes) => DateTime.now().toUtc().subtract(Duration(minutes: minutes)).toIso8601String();

/// The missions that the cloud's copy lists, and what each one says when it is
/// read for its cards. Everything else, as in the fixture.
class _Missions {
  final rows = <Map<String, dynamic>>[];
  final read = <String, Map<String, dynamic>>{};

  /// The ones read, in order.
  final asked = <String>[];

  /// What a reading answers instead, while there is something here.
  _Reply? broken;

  void add(String id, {String title = 'Prices', String project = 'shop', String computer = 'Studio', List<Map<String, dynamic>> cards = const [], String last = 'assistant', Map<String, dynamic> row = const {}}) {
    rows.removeWhere((one) => one['ref'] == 'mission:$id');
    rows.add({'ref': 'mission:$id', 'title': title, 'project': project, 'status': 'idle', 'elsewhere': {'computer': computer}, 'updated': '2026-12-24T10:00Z', ...row});
    read[id] = {
      'ref': 'mission:$id', 'cards': cards, //
      'messageList': [{'id': '1', 'role': last == 'user' ? 'assistant' : 'user'}, {'id': '2', 'role': last}, {'id': '3', 'role': 'system', 'card': 'session-summary'}],
    };
  }

  _Reply? answer(Map<String, dynamic> frame) {
    final body = frame['body'];
    if (body is! Map || !'${frame['path']}'.endsWith('specrails_missions')) return null;
    if (body['action'] == 'list' && body['filter'] == null) return _ok({'items': rows});
    if (body['action'] != 'get' || body['fields'] == null) return null;
    final id = '${body['ref']}'.substring('mission:'.length);
    asked.add(id);
    if (broken case final broken?) return broken;
    final data = read[id];
    return data == null ? (status: 404, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'not_found', 'message': 'gone'}}) : _ok(data);
  }
}

Map<String, dynamic> _options(String id, {int ago = 5}) => {'id': id, 'kind': 'options', 'decisions': ['0', '1'], 'at': _said(ago), 'data': {'options': ['Yes', 'No']}};
Map<String, dynamic> _plan(String id, {int ago = 5}) => {'id': id, 'kind': 'workspace-plan', 'decisions': ['approve', 'dismiss'], 'at': _said(ago), 'data': {'project': 'Shop'}};

/// What can be asked about a mission of [computer]; [cards]: the ones it waits for.
Map<String, dynamic> _about(String id, {String computer = 'Studio', bool accepts = true, List<String> cards = const [], String? last, int seen = 1}) => {
  'item': 'mission/$id', 'title': 'Prices', //
  'at': {'id': 'c1', 'name': computer, 'platform': 'darwin', 'lastSeenAt': _ago(seen), 'accepts': accepts, 'compared': true, 'project': true, 'app': '5.4.0'},
  'can': [
    if (last != null) {'kind': 'mission.send', 'seen': last},
    for (final card in cards) {'kind': 'mission.card', 'seen': 'seen-$card', 'card': card, 'message': card.split(':').first, 'options': ['Yes', 'No'], 'dismiss': true},
  ],
};

/// A mission changed in the copy.
void _moved(FakeCloud cloud, String id, {String project = 'p-shop'}) => cloud.push({'type': 'mission.updated', 'projectId': project, 'conversationId': id, 'event': 'agent_done'});

/// How many times each thing was asked about.
int _asksAbout(FakeCloud cloud, String item) => cloud.asked.where((one) => one.startsWith('/v1/orders/about') && Uri.parse(one).queryParameters['item'] == item).length;

FakeCloud _cloud({bool carries = true}) => FakeCloud(state: FakeCloud.inside(), carries: carries);

Future<ProviderContainer> _app(FakeCloud cloud) async {
  final app = ProviderContainer(overrides: [cloudHostProvider.overrideWithValue(cloud), reconnectControllerProvider.overrideWithValue(null)]);
  addTearDown(app.dispose);
  app.listen(inboxCountProvider, (_, _) {});
  await app.read(cloudProvider.notifier).start();
  await pumpEventQueue(times: 100);
  return app;
}

/// Longer than the app waits for more news before it reads again.
Future<void> _news() async {
  await Future<void>.delayed(const Duration(milliseconds: 450));
  await pumpEventQueue(times: 100);
}

List<String> _ids(ProviderContainer app) => [for (final item in app.read(visibleInboxProvider)) item.id];
InboxItem _row(ProviderContainer app, String id) => app.read(visibleInboxProvider).firstWhere((item) => item.id == id);

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _wait(WidgetTester tester, [int times = 8]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _start(WidgetTester tester, FakeCloud cloud, {String language = 'en', double width = 390, double height = 844, double text = 1}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cloudHostProvider.overrideWithValue(cloud),
      cloudOfferedProvider.overrideWithValue(true),
      initialLanguageProvider.overrideWithValue(language),
      reconnectControllerProvider.overrideWithValue(null),
    ],
    child: const CompanionApp(),
  ));
  await _wait(tester, 14);
}

Future<void> _openInbox(WidgetTester tester) async {
  await tester.tap(_key('open-menu'));
  await _wait(tester);
  await tester.tap(_key('menu-inbox'));
  await _wait(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('what waits on the computers', () {
    test('each card and each delivery is in the inbox once, in its place, and counts', () async {
      final app = await _app(_cloud());
      expect(_ids(app), [_delivery, _card, _stopped]);
      expect(app.read(inboxCountProvider), 3);
      final delivery = _row(app, _delivery), card = _row(app, _card);
      expect([delivery.kind, delivery.title, delivery.specId, delivery.projectId, delivery.projectName], [InboxKind.delivery, 'Taxes on the invoice', 8, 'p-shop', 'Shop']);
      expect([delivery.waits, delivery.computer, delivery.asks, delivery.mission], ['findings', 'Studio', true, null]);
      expect([card.kind, card.title, card.mission, card.specId, card.projectName], [InboxKind.question, 'Prices in several currencies', 'm-prices', null, 'Shop']);
      expect([card.waits, card.computer, card.asks], ['options', 'Studio', true]);
      // One group for the project, whoever found the row.
      expect(groupInbox(app.read(visibleInboxProvider)).single.items, hasLength(3));
    });

    test('a computer that takes no orders from here: what waits there is only to be read', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-dark', title: 'Dark theme', computer: 'Laptop', cards: [_options('4:options:0')]);
      cloud.abouts['spec/8']!
        ..['can'] = <Object>[]
        ..['at'] = {...cloud.abouts['spec/8']!['at'] as Map, 'accepts': false};
      final app = await _app(cloud), card = _row(app, 'p-shop:mission:4:options:0'), delivery = _row(app, _delivery);
      expect(_ids(app), [card.id, _delivery, _stopped]);
      expect([card.computer, card.asks, card.mission], ['Laptop', false, 'm-dark']);
      expect([delivery.waits, delivery.computer, delivery.asks, delivery.specId], ['findings', 'Studio', false, 8]);
      expect(DateTime.now().difference(card.at).inMinutes, 5);
    });

    test('a cloud that carries no orders: the cards are there too, and nothing is asked about', () async {
      final cloud = _cloud(carries: false), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-prices', cards: [_options('2:options:0')]);
      final app = await _app(cloud);
      expect(_ids(app), ['p-shop:mission:2:options:0', _stopped]);
      expect([_row(app, 'p-shop:mission:2:options:0').computer, _row(app, 'p-shop:mission:2:options:0').asks], ['Studio', false]);
      expect(cloud.asked.where((one) => one.startsWith('/v1/orders')), isEmpty);
    });

    test('of the cards of a mission, the ones that nobody has decided', () async {
      final cloud = _cloud(carries: false), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-prices', cards: [
        {'id': '1:options:0', 'kind': 'options', 'at': _said(9), 'data': <String, dynamic>{}},
        {'id': '1:workspace-plan:0', 'kind': 'workspace-plan', 'decided': 'approved', 'at': _said(8)},
        {'id': '1:workspace-plan:1', 'kind': 'workspace-plan', 'decisions': ['approve', 'dismiss'], 'at': _said(7)},
        {'id': '5:session-summary:0', 'kind': 'session-summary', 'at': _said(6)},
        _options('6:options:0', ago: 4),
        {'kind': 'options', 'decisions': ['0']},
      ]);
      final app = await _app(cloud);
      expect(_ids(app), ['p-shop:mission:6:options:0', 'p-shop:mission:1:workspace-plan:1', _stopped]);
      // What the person wrote afterwards is an answer to the options, and says nothing of a plan.
      missions.add('m-prices', cards: [_plan('1:workspace-plan:1', ago: 7), _options('6:options:0', ago: 4)], last: 'user');
      cloud.push({'type': 'mission.updated', 'projectId': 'p-shop', 'conversationId': 'm-prices', 'event': 'agent_done'});
      await _news();
      expect(_ids(app), ['p-shop:mission:1:workspace-plan:1', _stopped]);
    });

    test('nothing of what is at work, put away, deleted, or in no project', () async {
      final cloud = _cloud(carries: false), missions = _Missions();
      cloud.answer = missions.answer;
      missions
        ..add('m-1', cards: [_options('1:options:0')], row: {'status': 'running'})
        ..add('m-2', cards: [_options('2:options:0')], row: {'elsewhere': {'computer': 'Studio', 'workingSince': _ago(3)}})
        ..add('m-3', cards: [_options('3:options:0')], row: {'archived': true})
        ..add('m-4', cards: [_options('4:options:0')], project: 'not-here')
        ..add('m-5', cards: [_options('5:options:0')]);
      missions.read.remove('m-5');
      final app = await _app(cloud);
      expect(_ids(app), [_stopped]);
      expect(missions.asked, ['m-5']);
    });

    test('a mission or a Spec that its computer has no more is not there to be answered', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      missions
        ..add('m-1', cards: [_options('1:options:0')])
        ..add('m-2', cards: [_options('2:options:0')]);
      // The first is not in the copy any more; the computer of the second has left the account.
      cloud.abouts['mission/m-2'] = {..._about('m-2'), 'at': null};
      cloud.abouts.remove('spec/8');
      cloud.unlisted.add(_delivery);
      expect(_ids(await _app(cloud)), [_stopped]);
    });

    test('a delivery waits only of a Spec that a computer builds with the person', () async {
      final cloud = _cloud();
      Map<String, dynamic> spec(int id, Map<String, dynamic> more) => {'id': id, 'ref': 'spec:shop/$id', 'title': 'Spec $id', 'state': 'building', 'hold': {'kind': 'elsewhere', 'reason': 'Studio has it.'}, ...more};
      cloud.answer = (frame) => switch (frame['body']) {
        {'project': 'p-shop', 'options': {'op': 'summaries'}} => _ok({'records': [spec(20, {'mode': 'alone'}), spec(21, {'state': 'closed'}), spec(22, {'hold': null}), spec(23, {}), spec(24, {'state': 'delivered', 'mode': 'live'})]}),
        {'options': {'op': 'state'}, 'ref': final ref} => _ok({'record': {'title': 'Spec', 'updatedAt': _ago('$ref'.endsWith('23') ? 1 : 2)}}),
        _ => null,
      };
      cloud.unlisted.add(_delivery);
      for (final id in [20, 21, 22, 23, 24]) {
        cloud.abouts['spec/$id'] = {...cloud.abouts['spec/8']!, 'item': 'spec/$id', 'can': [{'kind': 'spec.deliver', 'seen': 'seen-$id', 'waits': 'word', 'findings': <Object>[]}]};
      }
      final app = await _app(cloud);
      expect(_ids(app), ['p-shop:delivery:23', 'p-shop:delivery:24', _card, _stopped]);
      expect(_row(app, 'p-shop:delivery:23').waits, 'word');
    });

    test('a long list is read to its end', () async {
      final cloud = _cloud(carries: false), missions = _Missions();
      cloud.answer = (frame) {
        final body = frame['body'];
        if (body is! Map || !'${frame['path']}'.endsWith('specrails_missions') || body['action'] != 'list' || body['filter'] != null) return missions.answer(frame);
        return body['cursor'] == null ? _ok({'items': [missions.rows.first]}, more: {'page': {'cursor': 'next'}}) : _ok({'items': [missions.rows.last]});
      };
      missions
        ..add('m-1', cards: [_options('1:options:0', ago: 1)])
        ..add('m-2', cards: [_options('2:options:0', ago: 2)]);
      expect(_ids(await _app(cloud)), ['p-shop:mission:1:options:0', 'p-shop:mission:2:options:0', _stopped]);
    });
  });

  group('until it is answered', () {
    test('somewhere else: it goes when that comes, and only what changed is opened again', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      for (final id in ['m-1', 'm-2']) {
        missions.add(id, cards: [_options('$id:options:0')]);
        cloud.abouts['mission/$id'] = _about(id, cards: ['$id:options:0']);
      }
      final app = await _app(cloud);
      expect(_ids(app).toSet(), {'p-shop:mission:m-1:options:0', 'p-shop:mission:m-2:options:0', _delivery, _stopped});
      expect(missions.asked, ['m-1', 'm-2']);

      missions.add('m-1');
      cloud.abouts['mission/m-1'] = _about('m-1');
      cloud.push({'type': 'mission.updated', 'projectId': 'p-shop', 'conversationId': 'm-1', 'event': 'agent_done'});
      await _news();
      expect(_ids(app).toSet(), {'p-shop:mission:m-2:options:0', _delivery, _stopped});
      expect(missions.asked, ['m-1', 'm-2', 'm-1']);

      cloud.abouts['spec/8']!['can'] = <Object>[];
      cloud.unlisted.add(_delivery);
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await _news();
      expect(_ids(app), ['p-shop:mission:m-2:options:0', _stopped]);
      // The project went, with everything in it.
      cloud.answer = (frame) => '${frame['path']}'.endsWith('specrails_projects') ? _ok({'items': <Object>[]}) : '${frame['path']}'.endsWith('specrails_inbox') ? _ok({'items': <Object>[]}) : missions.answer(frame);
      cloud.push({'type': 'hub.projects'});
      await _news();
      expect(_ids(app), isEmpty);
      expect(missions.asked, hasLength(3));
    });

    test('from this phone: at once, while it goes and until it comes back; not done, it waits again', () async {
      final cloud = _cloud(), app = await _app(cloud);
      final can = OrderCan.fromJson(cloud.can('mission/m-prices', 'mission.card'))!, asked = app.read(ordersAskedProvider.notifier);
      final leaving = asked.ask(_prices, can, to: 'c1', says: {'answer': 1});
      await pumpEventQueue(times: 1);
      expect(_ids(app), [_delivery, _stopped]);
      final seen = <int>{};
      app.listen(inboxCountProvider, (_, count) => seen.add(count));
      await leaving;
      await _news();
      expect(_ids(app), [_delivery, _stopped]);
      cloud.moves('o1', {'state': 'running'});
      await _news();
      expect(_ids(app), [_delivery, _stopped]);
      expect(seen, isEmpty, reason: 'it did not come and go meanwhile');
      cloud.moves('o1', {'state': 'refused', 'code': 'agent'});
      await _news();
      expect(_ids(app), [_delivery, _card, _stopped]);

      seen.clear();
      await asked.ask(_prices, can, to: 'c1', says: {'answer': 0});
      // Done there, and what it changed is still on its way here: the copy goes on saying that it waits.
      cloud.moves('o2', {'state': 'done'});
      await _news();
      expect([_ids(app), seen], [[_delivery, _stopped], {2}]);
    });

    test('a delivery let out from this phone does not wait meanwhile', () async {
      final cloud = _cloud(), app = await _app(cloud);
      const spec = (project: 'p-shop', item: 'spec/8');
      await app.read(ordersAskedProvider.notifier).ask(spec, OrderCan.fromJson(cloud.can('spec/8', 'spec.deliver'))!, to: 'c1', says: {'through': ['F1', 'F2']});
      expect(_ids(app), [_card, _stopped]);
      await _news();
      expect(_ids(app), [_card, _stopped]);
      cloud.moves('o1', {'state': 'expired'});
      await _news();
      expect(_ids(app), [_delivery, _card, _stopped]);
    });

    test('a delivery that went out does not wait again while the copy still says so; one that waits anew does', () async {
      final cloud = _cloud(), app = await _app(cloud), shown = <int>{};
      const spec = (project: 'p-shop', item: 'spec/8');
      final can = cloud.can('spec/8', 'spec.deliver');
      await app.read(ordersAskedProvider.notifier).ask(spec, OrderCan.fromJson(can)!, to: 'c1', says: {'through': ['F1', 'F2']});
      app.listen(inboxCountProvider, (_, count) => shown.add(count));
      // The script does not offer it again while its document is the same, and lists it until it changes.
      cloud.abouts['spec/8']!['can'] = <Object>[];
      cloud.moves('o1', {'state': 'done'});
      await _news();
      // Something else of the project changed.
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await _news();
      expect([_ids(app), shown], [[_card, _stopped], isEmpty]);
      cloud.abouts['spec/8']!['can'] = [{...can, 'seen': 'seen-again'}];
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await _news();
      expect(_ids(app), [_delivery, _card, _stopped]);
    });

    test('what was being read when it changed is not taken for how it is now', () async {
      final cloud = _cloud(carries: false), missions = _Missions(), slow = Completer<void>();
      cloud.answer = missions.answer;
      cloud.holdsBack = (frame) => frame['body'] is Map && (frame['body'] as Map)['fields'] != null && missions.asked.length == 1 ? slow.future : null;
      missions.add('m-prices', cards: [_options('2:options:0')]);
      final app = await _app(cloud);
      expect(_ids(app), [_stopped]);
      missions.add('m-prices');
      cloud.push({'type': 'mission.updated', 'projectId': 'p-shop', 'conversationId': 'm-prices', 'event': 'agent_done'});
      slow.complete();
      await pumpEventQueue(times: 100);
      expect(_ids(app), [_stopped]);
      await _news();
      expect([missions.asked.length, _ids(app)], [2, [_stopped]]);
    });

    test('what cannot be read for a moment stays as it was known, and it is said', () async {
      final cloud = _cloud(carries: false), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-prices', cards: [_options('2:options:0')]);
      final app = await _app(cloud);
      expect(app.read(wholeInboxProvider).failed, isFalse);
      missions.broken = (status: 503, json: {'error': 'not_yet'});
      cloud.push({'type': 'mission.updated', 'projectId': 'p-shop', 'conversationId': 'm-prices', 'event': 'agent_done'});
      await _news();
      expect([_ids(app), app.read(wholeInboxProvider).failed], [['p-shop:mission:2:options:0', _stopped], true]);
      missions.broken = null;
      await app.read(inboxProvider.notifier).refresh();
      expect([_ids(app), app.read(wholeInboxProvider).failed], [['p-shop:mission:2:options:0', _stopped], false]);
    });

    test('without a connection it is all there, from what was kept', () async {
      final cloud = FakeCloud(state: FakeCloud.inside({'offline': true}), carries: true);
      expect(_ids(await _app(cloud)), [_delivery, _card, _stopped]);
    });

    test('signing out leaves nothing of it', () async {
      final cloud = _cloud(), app = await _app(cloud);
      expect(_ids(app), hasLength(3));
      cloud.say({'session': 'out'});
      await pumpEventQueue(times: 100);
      expect([_ids(app), app.read(cloudWaitingProvider).rows], [isEmpty, isEmpty]);
    });
  });

  group('one row for each delivery, whoever finds it', () {
    /// The script lists the deliveries, or it is one from before it did.
    FakeCloud script({required bool lists}) => _cloud()..unlisted.addAll([if (!lists) _delivery]);
    bool isThere(ProviderContainer app) => _ids(app).contains(_delivery);
    final tomorrow = DateTime.now().add(const Duration(days: 1));

    /// The page opened again with [cloud]: whether the row is there, and whether it was for a moment.
    Future<(bool, bool)> opened(FakeCloud cloud) async {
      final app = ProviderContainer(overrides: [cloudHostProvider.overrideWithValue(cloud), reconnectControllerProvider.overrideWithValue(null)]);
      var wasThere = false;
      app.listen(visibleInboxProvider, (_, rows) => wasThere |= rows.any((row) => row.id == _delivery));
      // The list comes first, and what can be asked about each thing after it.
      final looked = Completer<void>();
      cloud.holdsBack = (frame) => '${frame['path']}'.startsWith('/v1/orders/about') ? looked.future : null;
      await app.read(cloudProvider.notifier).start();
      await pumpEventQueue(times: 100);
      expect(_ids(app), [_stopped]);
      looked.complete();
      await pumpEventQueue(times: 100);
      final isIt = isThere(app);
      app.dispose();
      return (isIt, wasThere);
    }

    test('the same row with either script', () async {
      List<Object?> all(InboxItem item) => [item.kind, item.title, item.projectId, item.projectName, item.specId, item.mission, item.version, item.waits, item.computer, item.asks, item.elsewhere, DateTime.now().difference(item.at).inMinutes];
      final before = await _app(script(lists: false)), after = await _app(script(lists: true));
      expect(_ids(before), [_delivery, _card, _stopped]);
      expect(_ids(after), _ids(before));
      expect(all(_row(after, _delivery)), all(_row(before, _delivery)));
      expect(all(_row(after, _delivery)).sublist(6, 10), ['findings:seen-8-deliver', 'findings', 'Studio', true]);
    });

    test('until the app has looked at it, it says what waits and who has it with the words of the script', () async {
      final cloud = script(lists: true), slow = Completer<void>();
      cloud.holdsBack = (frame) => '${frame['path']}'.startsWith('/v1/orders/about') ? slow.future : null;
      final app = await _app(cloud), row = _row(app, _delivery);
      expect([row.waits, row.computer, row.asks, row.specId, row.why], ['findings', '', false, 8, 'Studio, another computer, has it: here it can only be read.']);
      slow.complete();
      await pumpEventQueue(times: 100);
      expect([_row(app, _delivery).computer, _row(app, _delivery).asks], ['Studio', true]);
    });

    test('put away, it stays so whoever finds it, also when the script changes, and does not show for a moment', () async {
      for (final first in [true, false]) {
        SharedPreferences.setMockInitialValues({});
        final app = await _app(script(lists: first));
        await app.read(inboxSnoozeProvider.notifier).snooze(_row(app, _delivery), tomorrow);
        expect(isThere(app), isFalse);
        for (final then in [!first, first, !first]) {
          expect(await opened(script(lists: then)), (false, false), reason: '$first, $then');
        }
        // Its computer takes no more orders from here: only the script finds it.
        final cloud = script(lists: true);
        cloud.abouts['spec/8']!['can'] = <Object>[];
        expect(await opened(cloud), (false, false), reason: '$first, only listed');
      }
    });

    test('put away before the app had looked at it: the same', () async {
      final cloud = script(lists: true), slow = Completer<void>();
      cloud.holdsBack = (frame) => '${frame['path']}'.startsWith('/v1/orders/about') ? slow.future : null;
      final app = await _app(cloud);
      await app.read(inboxSnoozeProvider.notifier).snooze(_row(app, _delivery), tomorrow);
      slow.complete();
      await pumpEventQueue(times: 100);
      expect(isThere(app), isFalse);
      expect(await opened(script(lists: false)), (false, false));
    });

    test('it comes back when what it waits for changes, or when the person brings it back', () async {
      final cloud = script(lists: true), app = await _app(cloud), snooze = app.read(inboxSnoozeProvider.notifier), row = _row(app, _delivery);
      await snooze.snooze(row, tomorrow);
      await app.read(inboxProvider.notifier).refresh();
      await snooze.unsnooze(row);
      expect(isThere(app), isTrue);
      await snooze.snooze(row, tomorrow);
      expect(isThere(app), isFalse);
      cloud.abouts['spec/8']!['can'] = [{...cloud.can('spec/8', 'spec.deliver'), 'seen': 'seen-again'}];
      cloud.answer = (frame) {
        final usual = cloud.usual(frame);
        return '${frame['path']}'.endsWith('specrails_inbox') ? (status: 200, json: jsonDecode(jsonEncode(usual.json).replaceAll('31e95aa63a831a10', '77c0d1f2a3b4e5f6'))) : null;
      };
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await _news();
      expect(isThere(app), isTrue);
    });
  });

  group('case by case, as on the computer that has it', () {
    test('a card that another one takes the place of: only the new one waits', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-1', cards: [_options('a1:options:0', ago: 9)]);
      cloud.abouts['mission/m-1'] = _about('m-1', cards: ['a1:options:0']);
      final app = await _app(cloud);
      expect(_ids(app), [_delivery, 'p-shop:mission:a1:options:0', _stopped]);
      // The first one stays in the conversation, and nobody waits for it.
      missions.add('m-1', cards: [{'id': 'a1:options:0', 'kind': 'options', 'at': _said(9)}, _options('a2:options:0', ago: 1)]);
      cloud.abouts['mission/m-1'] = _about('m-1', cards: ['a2:options:0']);
      _moved(cloud, 'm-1');
      await _news();
      expect(_ids(app), ['p-shop:mission:a2:options:0', _delivery, _stopped]);
    });

    test('a card whose answer expired on its way waits again', () async {
      final cloud = _cloud(), app = await _app(cloud);
      await app.read(ordersAskedProvider.notifier).ask(_prices, OrderCan.fromJson(cloud.can('mission/m-prices', 'mission.card'))!, to: 'c1', says: {'answer': 1});
      await _news();
      expect(_ids(app), [_delivery, _stopped]);
      cloud.moves('o1', {'state': 'expired'});
      await _news();
      expect(_ids(app), [_delivery, _card, _stopped]);
    });

    test('a mission that is stopped: what its computer still waits for, and nothing else', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-1', cards: [_options('a1:options:0', ago: 9)], row: {'elsewhere': {'computer': 'Studio', 'workingSince': _ago(1)}});
      cloud.abouts['mission/m-1'] = _about('m-1');
      final app = await _app(cloud);
      expect(_ids(app), [_delivery, _stopped]);
      // Stopped before it said anything: the question from before is the last thing it said.
      missions.add('m-1', cards: [_options('a1:options:0', ago: 9), _plan('a0:workspace-plan:0')], last: 'user');
      cloud.abouts['mission/m-1'] = _about('m-1', cards: ['a1:options:0']);
      _moved(cloud, 'm-1');
      await _news();
      expect(_ids(app), [_delivery, 'p-shop:mission:a1:options:0', _stopped]);
    });

    test('a mission that another computer takes: one row, with who has it now', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-1', cards: [_options('a1:options:0', ago: 9)]);
      cloud.abouts['mission/m-1'] = _about('m-1', cards: ['a1:options:0']);
      final app = await _app(cloud);
      const id = 'p-shop:mission:a1:options:0';
      expect([_row(app, id).computer, _row(app, id).asks], ['Studio', true]);
      missions.add('m-1', computer: 'Laptop', cards: [_options('a1:options:0', ago: 9)]);
      cloud.abouts['mission/m-1'] = _about('m-1', computer: 'Laptop', accepts: false);
      _moved(cloud, 'm-1');
      await _news();
      expect(_ids(app), [_delivery, id, _stopped]);
      expect([_row(app, id).computer, _row(app, id).asks], ['Laptop', false]);
    });

    test('a computer that begins or stops taking orders says so at once', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-1', cards: [_options('a1:options:0')]);
      cloud.abouts['mission/m-1'] = _about('m-1', cards: ['a1:options:0']);
      final app = await _app(cloud);
      expect(_row(app, 'p-shop:mission:a1:options:0').asks, isTrue);
      cloud.abouts['mission/m-1'] = _about('m-1', accepts: false);
      // What a computer says of itself is told as a change of who builds what, in every project.
      for (final type in ['ticket_updated', 'spec_record_updated', 'spec_chain_updated']) {
        cloud.push({'type': type, 'projectId': 'p-shop'});
      }
      await _news();
      expect(_row(app, 'p-shop:mission:a1:options:0').asks, isFalse);
    });

    test('a delivery, until it is let out, closed or stopped', () async {
      final cloud = _cloud();
      var spec = <String, dynamic>{'id': 30, 'ref': 'spec:shop/30', 'title': 'Invoices', 'state': 'building', 'mode': 'live', 'hold': {'kind': 'elsewhere', 'reason': 'Studio has it.'}};
      cloud.answer = (frame) => switch (frame['body']) {
        {'project': 'p-shop', 'options': {'op': 'summaries'}} => _ok({'records': [spec]}),
        {'options': {'op': 'state'}} => _ok({'record': {'title': 'Invoices', 'updatedAt': _ago(1)}}),
        _ => null,
      };
      Map<String, dynamic> about(String? waits) => {...cloud.abouts['spec/8']!, 'item': 'spec/30', 'can': [if (waits != null) {'kind': 'spec.deliver', 'seen': 'seen-$waits', 'waits': waits, 'findings': [if (waits == 'findings') {'id': 'F1', 'text': 'It rounds twice.'}]}]};
      Future<List<String>> then(Map<String, dynamic> more, String? waits, ProviderContainer app) async {
        spec = {...spec, ...more};
        cloud.abouts['spec/30'] = about(waits);
        cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
        await _news();
        return [for (final id in _ids(app)) if (id.contains(':delivery:')) id];
      }

      cloud.abouts['spec/30'] = about(null);
      cloud.unlisted.add(_delivery);
      final app = await _app(cloud);
      expect(await then({}, 'word', app), ['p-shop:delivery:30']);
      final first = _row(app, 'p-shop:delivery:30').version;
      expect(await then({}, 'findings', app), ['p-shop:delivery:30']);
      expect(_row(app, 'p-shop:delivery:30').version, isNot(first));
      expect(await then({'state': 'delivered'}, null, app), isEmpty);
      // Delivered, and changed since: that waits again.
      expect(await then({}, 'word', app), ['p-shop:delivery:30']);
      expect(await then({'state': 'closed'}, 'word', app), isEmpty);
      expect(await then({'state': 'stopped'}, 'word', app), isEmpty);
      // One of a chain is built alone and delivers by itself: what waits there is the chain, which the list says.
      expect(await then({'state': 'building', 'mode': 'alone'}, 'word', app), isEmpty);
    });

    test('several computers: each thing with its own', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      missions
        ..add('m-1', cards: [_options('a1:options:0', ago: 1)])
        ..add('m-2', computer: 'Laptop', cards: [_options('a2:options:0', ago: 3)]);
      cloud.abouts['mission/m-1'] = _about('m-1', cards: ['a1:options:0']);
      cloud.abouts['mission/m-2'] = _about('m-2', computer: 'Laptop', cards: ['a2:options:0']);
      final app = await _app(cloud);
      expect([for (final item in app.read(visibleInboxProvider)) (item.mission ?? '${item.specId}', item.computer)], [('m-1', 'Studio'), ('m-2', 'Laptop'), ('8', 'Studio'), ('2', '')]);
    });

    test('an older Desktop, which says less: its cards are there to be read, and no field is needed', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-old', cards: [{'id': 'a1:options:0', 'kind': 'options', 'decisions': ['0']}]);
      missions.rows.single
        ..remove('elsewhere')
        ..remove('status')
        ..['title'] = null
        ..['updated'] = _said(12);
      missions.read['m-old']!.remove('messageList');
      cloud.abouts['mission/m-old'] = {..._about('m-old'), 'at': {'id': 'c2', 'name': 'Studio'}};
      cloud.abouts['spec/8']!['at'] = {'id': 'c2', 'name': 'Studio', 'compared': true};
      cloud.abouts['spec/8']!['can'] = <Object>[];
      cloud.unlisted.add(_delivery);
      final app = await _app(cloud), card = _row(app, 'p-shop:mission:a1:options:0');
      expect(_ids(app), [card.id, _stopped]);
      expect([card.asks, card.computer, DateTime.now().difference(card.at).inMinutes], [false, 'Studio', 12]);
    });

    test('the same project in another profile, by its own name: each row leads to its own', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = (frame) => switch (frame['body']) {
        {'action': 'list'} when '${frame['path']}'.endsWith('specrails_projects') => _ok({'items': [for (final id in ['shop', 'shop-2']) {'id': 'p-$id', 'ref': 'project:$id', 'slug': id, 'name': 'Shop'}]}),
        {'project': 'p-shop-2', 'options': {'op': 'summaries'}} => _ok({'records': <Object>[]}),
        _ => missions.answer(frame),
      };
      missions
        ..add('m-1', cards: [_options('a1:options:0', ago: 1)])
        ..add('m-2', project: 'shop-2', cards: [_options('a2:options:0', ago: 2)]);
      cloud.abouts['mission/m-1'] = _about('m-1', cards: ['a1:options:0']);
      cloud.abouts['mission/m-2'] = _about('m-2', cards: ['a2:options:0']);
      final app = await _app(cloud);
      expect([for (final item in app.read(visibleInboxProvider)) if (item.kind == InboxKind.question) (item.projectId, item.mission)], [('p-shop', 'm-1'), ('p-shop-2', 'm-2')]);
      expect(groupInbox(app.read(visibleInboxProvider)).map((group) => group.projectId), ['p-shop', 'p-shop-2']);
    });

    test('a card that two missions show, as when one goes on from another, is there once', () async {
      final cloud = _cloud(carries: false), missions = _Missions();
      cloud.answer = missions.answer;
      missions
        ..add('m-1', cards: [_options('a1:options:0'), _options('a1:options:0')])
        ..add('m-2', cards: [_options('a1:options:0')]);
      final app = await _app(cloud);
      expect(_ids(app).toSet(), hasLength(_ids(app).length));
      expect(_row(app, 'p-shop:mission:a1:options:0').mission, 'm-1');
    });
  });

  group('answered with words from this phone', () {
    Future<(FakeCloud, _Missions, ProviderContainer)> asks({int seen = 1}) async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-1', cards: [_options('a1:options:0', ago: 9)]);
      cloud.abouts['mission/m-1'] = _about('m-1', cards: ['a1:options:0'], last: 'a1', seen: seen);
      final app = await _app(cloud);
      expect(_ids(app), [_delivery, 'p-shop:mission:a1:options:0', _stopped]);
      return (cloud, missions, app);
    }

    const item = (project: 'p-shop', item: 'mission/m-1');
    Future<void> says(FakeCloud cloud, ProviderContainer app, String text) =>
        app.read(ordersAskedProvider.notifier).ask(item, OrderCan.fromJson(cloud.can('mission/m-1', 'mission.send'))!, to: 'c1', says: {'text': text});

    test('it does not wait while they go nor until its agent begins, as its own screen shows it', () async {
      final (cloud, missions, app) = await asks();
      final seen = <int>{};
      final leaving = says(cloud, app, 'The second one, in blue');
      await pumpEventQueue(times: 1);
      expect(_ids(app), [_delivery, _stopped]);
      app.listen(inboxCountProvider, (_, count) => seen.add(count));
      await leaving;
      await _news();
      cloud.moves('o1', {'state': 'running'});
      await _news();
      cloud.moves('o1', {'state': 'done'});
      await _news();
      expect([_ids(app), seen], [[_delivery, _stopped], isEmpty]);
      // Its agent answers with another question, all within the same minute: that one does wait.
      missions.add('m-1', cards: [_options('a3:options:0', ago: 0)]);
      cloud.abouts['mission/m-1'] = _about('m-1', cards: ['a3:options:0'], last: 'a3');
      _moved(cloud, 'm-1');
      await _news();
      expect(_ids(app), ['p-shop:mission:a3:options:0', _delivery, _stopped]);
    });

    test('words that did not get there answer nothing', () async {
      final (cloud, _, app) = await asks();
      await says(cloud, app, 'Yes');
      cloud.moves('o1', {'state': 'refused', 'code': 'agent'});
      await _news();
      expect(_ids(app), [_delivery, 'p-shop:mission:a1:options:0', _stopped]);
    });

    test('with its computer away they may wait for an hour: so does the question', () async {
      final (cloud, _, app) = await asks(seen: 40);
      await says(cloud, app, 'Yes');
      expect(_ids(app), [_delivery, 'p-shop:mission:a1:options:0', _stopped]);
      await _news();
      expect(_ids(app), [_delivery, 'p-shop:mission:a1:options:0', _stopped]);
    });
  });

  group('with a lot in the cloud', () {
    test('looking again opens nothing that has not changed, and is told once', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      for (var i = 0; i < 40; i++) {
        missions.add('m-$i', cards: [_options('a$i:options:0', ago: i + 1)]);
        cloud.abouts['mission/m-$i'] = _about('m-$i', cards: ['a$i:options:0']);
      }
      final app = await _app(cloud);
      expect(app.read(inboxCountProvider), 42);
      // Each answer comes by itself, as the ones of the script.
      cloud.holdsBack = (_) => Future.delayed(Duration.zero);
      var told = 0;
      app.listen(cloudWaitingProvider, (_, _) => told++);
      _moved(cloud, 'm-7');
      await _news();
      await app.read(inboxProvider.notifier).refresh();
      await app.read(inboxProvider.notifier).refresh();
      expect(missions.asked, hasLength(41));
      expect([_asksAbout(cloud, 'mission/m-7'), _asksAbout(cloud, 'mission/m-8')], [2, 1]);
      expect(told, lessThan(10));
      expect(app.read(inboxCountProvider), 42);
    });

    test('of the questions of a project the last ones, as many as Desktop lists; the rest of what waits is all there', () async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      for (var i = 0; i < 70; i++) {
        missions.add('m-$i', cards: [_options('a$i:options:0', ago: 0)]);
        cloud.abouts['mission/m-$i'] = _about('m-$i', cards: ['a$i:options:0']);
      }
      final app = await _app(cloud), ids = _ids(app);
      expect(ids.where((id) => id.contains(':mission:')), hasLength(50));
      expect(ids, containsAll([_delivery, _stopped, 'p-shop:mission:a0:options:0', 'p-shop:mission:a49:options:0']));
      expect(missions.asked, hasLength(50));
      // One of them is answered: the next one takes its place.
      missions.add('m-3', row: {'status': 'running'});
      _moved(cloud, 'm-3');
      await _news();
      expect(_ids(app), contains('p-shop:mission:a50:options:0'));
      expect(app.read(inboxCountProvider), 52);
    });

    test('a mission that the copy cannot open does not leave the rest as if there were no connection', () async {
      final cloud = _cloud(carries: false), missions = _Missions();
      cloud.answer = (frame) => '${frame['path']}'.endsWith('specrails_inbox')
          ? _ok({'items': <Object>[]})
          : frame['body'] is Map && (frame['body'] as Map)['ref'] == 'mission:m-1'
          ? (status: 409, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'not_available', 'message': 'Not here.', 'retryable': false}})
          : missions.answer(frame);
      missions.add('m-1', cards: [_options('a1:options:0')]);
      final app = await _app(cloud), inbox = app.read(wholeInboxProvider);
      expect([_ids(app), inbox.failed, inbox.loadedOnce], [isEmpty, false, true]);
    });
  });

  test('with a computer connected directly nothing is looked for: its own list is the inbox', () async {
    FlutterSecureStorage.setMockInitialValues({'specrails-companion.desktop': jsonEncode(const DesktopConnection(token: 't', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd1').toJson())});
    final cloud = _cloud();
    final app = ProviderContainer(overrides: [cloudHostProvider.overrideWithValue(cloud), reconnectControllerProvider.overrideWithValue(null)]);
    addTearDown(app.dispose);
    app.listen(inboxCountProvider, (_, _) {});
    await app.read(desktopProvider.notifier).loadFromStore();
    await app.read(cloudProvider.notifier).start();
    await pumpEventQueue(times: 100);
    await app.read(cloudWaitingProvider.notifier).refresh();
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(cloud.asked, isEmpty);
    expect(app.read(wholeInboxProvider), same(app.read(inboxProvider)));
  });

  group('on screen', () {
    testWidgets('says what waits as Desktop says it and which computer has it; the number on the way in agrees', (tester) async {
      await _start(tester, _cloud());
      expect(find.descendant(of: _key('menu-badge'), matching: find.text('3')), findsOneWidget);
      expect(find.text('Need you:\u00a03'), findsOneWidget);
      await _openInbox(tester);
      String headline(String id) => tester.widget<Text>(_key('inbox-headline-$id')).data!;
      expect(headline(_delivery), 'It is on Studio.');
      expect(headline(_card), 'The mission asks you something. It is on Studio.');
      expect(find.textContaining('Review findings still block it', findRichText: true), findsOneWidget);
      expect(find.textContaining('Decision', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap leads to the card in its mission, and to the delivery in its Spec', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _openInbox(tester);
      await tester.tap(_key('inbox-open-$_delivery'));
      await _wait(tester, 12);
      expect(_key('spec-deliver-findings'), findsOneWidget);
      await tester.pageBack();
      await _wait(tester, 12);
      await tester.tap(_key('inbox-open-$_card'));
      await _wait(tester, 12);
      // Opening it answers nothing; what is answered there is not in the inbox any more.
      expect(cloud.sent, isEmpty);
      await tester.tap(find.descendant(of: _key('order-card-2:0'), matching: find.text('The one of the customer')));
      await _wait(tester, 12);
      expect(cloud.sent.single['answer'], 1);
      await _openInbox(tester);
      expect([_key('inbox-row-$_delivery').evaluate().length, _key('inbox-row-$_card').evaluate().length], [1, 0]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('that nothing waits is said only once everything was looked at', (tester) async {
      final cloud = _cloud(carries: false), missions = _Missions(), slow = Completer<void>();
      cloud.answer = (frame) => '${frame['path']}'.endsWith('specrails_inbox') ? _ok({'items': <Object>[]}) : missions.answer(frame);
      cloud.holdsBack = (frame) => frame['body'] is Map && (frame['body'] as Map)['fields'] != null ? slow.future : null;
      missions.add('m-prices');
      await _start(tester, cloud);
      await _openInbox(tester);
      expect([_key('inbox-loading').evaluate().length, _key('inbox-empty').evaluate().length], [1, 0]);
      slow.complete();
      await _wait(tester);
      expect([_key('inbox-loading').evaluate().length, _key('inbox-empty').evaluate().length], [0, 1]);
    });

    testWidgets('a mission without a title has the words of the language', (tester) async {
      final cloud = _cloud(), missions = _Missions();
      cloud.answer = missions.answer;
      missions.add('m-1', cards: [_options('a1:options:0', ago: 1)]);
      missions.rows.single['title'] = null;
      cloud.abouts['mission/m-1'] = _about('m-1', cards: ['a1:options:0']);
      await _start(tester, cloud, language: 'es');
      expect(find.descendant(of: _key('needs-you-p-shop:mission:a1:options:0'), matching: find.text('Misión sin título')), findsOneWidget);
      await _openInbox(tester);
      expect(find.descendant(of: _key('inbox-row-p-shop:mission:a1:options:0'), matching: find.text('Misión sin título')), findsOneWidget);
    });

    for (final (language, width, height, text) in [('de', 320.0, 568.0, 1.0), ('fr', 320.0, 568.0, 1.6), ('ja', 390.0, 844.0, 1.0), ('pt', 844.0, 390.0, 1.3)]) {
      testWidgets('fits $language at ${width.toInt()} by ${height.toInt()}, letters $text', (tester) async {
        final cloud = _cloud(), missions = _Missions();
        cloud.answer = missions.answer;
        missions.add('m-prices', title: 'A title that is quite long for what it is about, and goes on', cards: [_plan('2:workspace-plan:0'), _options('2:0')]);
        await _start(tester, cloud, language: language, width: width, height: height, text: text);
        expect(tester.takeException(), isNull);
        await _openInbox(tester);
        expect(find.byType(SplashGate), findsOneWidget);
        expect(_key('inbox-row-$_card'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('every kind has its own words in the eight languages', (tester) async {
      const said = ['The mission asks you something.', 'Ready: waits for your word', 'Review findings still block it'];
      expect(translations.keys, hasLength(8));
      for (final MapEntry(key: language, value: words) in translations.entries) {
        for (final key in said) {
          expect(words[key], language == 'en' ? isNotNull : allOf(isNotNull, isNot(key)), reason: '$language: $key');
        }
      }
      InboxItem item(String waits, {InboxKind kind = InboxKind.question, bool asks = false, String computer = 'Studio'}) => InboxItem(id: 'x', projectId: 'p', projectName: 'P', kind: kind, title: 'T', at: DateTime(2026), version: '', waits: waits, computer: computer, asks: asks);
      late List<String?> lines;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          final ready = item('word', kind: InboxKind.delivery, asks: true), blocked = item('findings', kind: InboxKind.delivery);
          lines = [
            for (final one in [ready, blocked]) ...[inboxKindLabel(context, one), inboxHeadline(context, one)],
            inboxHeadline(context, item('workspace-plan')),
            inboxHeadline(context, item('options', computer: '')),
          ];
          return const SizedBox.shrink();
        }),
      ));
      expect(lines, [
        // The kind says what for: the line below says only where.
        'Ready: waits for your word',
        'It is on Studio.',
        'Review findings still block it',
        'It is on Studio. Here you only read it.',
        'Workspace plan · It is on Studio. Here you only read it.',
        'The mission asks you something. It is on Your computer. Here you only read it.',
      ]);
    });
  });
}
