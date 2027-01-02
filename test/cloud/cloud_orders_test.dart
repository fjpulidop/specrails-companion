import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/cloud/cloud_order_providers.dart';
import 'package:specrails_companion/data/cloud/cloud_orders.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/inbox_providers.dart';
import 'package:specrails_companion/data/mission_drafts.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/outcome_notifications.dart';
import 'package:specrails_companion/data/prefs_cache.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/data/spec_notifications.dart';
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/features/cloud/order_words.dart';

import 'fake_cloud.dart';

const _spec3 = (project: 'p-shop', item: 'spec/3');
const _export = (project: 'p-shop', item: 'mission/m-export');

/// The words a computer can refuse an order with, as Desktop has them (`ORDER_REFUSALS`), and the ones of the page's script.
const _refusals = [
  'not_opened', 'bad_order', 'clock', 'expired', 'out_of_order', 'not_accepted', 'too_many', 'project_closed', 'not_there', 'elsewhere', 'interrupted', //
  'changed', 'not_to_start', 'more_comes', 'commands', 'agent', 'repository', 'fetch', 'no_access', 'base_branch', 'limit', 'findings', 'only_there', 'built_alone',
  'not_compared', 'offline', 'not_available', 'too_many_orders', 'slow_down', 'not_yet', 'not_sent', 'no_answer',
];

Future<ProviderContainer> _app(FakeCloud cloud, {List<dynamic> overrides = const []}) async {
  final app = ProviderContainer(overrides: [cloudHostProvider.overrideWithValue(cloud), reconnectControllerProvider.overrideWithValue(null), ...overrides.cast()]);
  addTearDown(app.dispose);
  app.listen(sourceProvider, (_, _) {});
  app.listen(cloudOrdersProvider, (_, _) {});
  app.listen(ordersAskedProvider, (_, _) {});
  await app.read(cloudProvider.notifier).start();
  await pumpEventQueue();
  return app;
}

Future<OrderAbout> _about(ProviderContainer app, OrderItem item) async {
  app.listen(orderAboutProvider(item), (_, _) {});
  await pumpEventQueue();
  return app.read(orderAboutProvider(item)).value!;
}

OrderAbout _read(Map<String, dynamic> json, {Set<String> kinds = const {...orderKinds, 'spec.rewrite'}}) => OrderAbout.fromJson(json, kinds);
const _at = {'id': 'c1', 'name': 'Studio', 'accepts': true, 'compared': true, 'project': true, 'app': '5.4.0'};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('what can be asked is the same while it says the same, of computers that are as they were', () {
    final now = DateTime.now();
    Map<String, dynamic> seen(int minutes) => {..._at, 'lastSeenAt': now.subtract(Duration(minutes: minutes, seconds: 30)).toUtc().toIso8601String()};
    OrderAbout read(int at, {int other = 0, String title = 'Export', int later = 0}) =>
        OrderAbout.fromJson({'title': title, 'at': seen(at), 'places': [seen(other)]}, orderKinds, now: now.add(Duration(minutes: later)));
    expect(read(0).saysAs(read(1), now), isTrue);
    expect(read(0, title: 'Import').saysAs(read(0), now), isFalse);
    expect(read(12, other: 90).saysAs(read(12, other: 90), now), isTrue);
    expect(read(12).saysAs(read(9), now), isFalse, reason: 'it is not there any more');
    expect(read(13).saysAs(read(12), now), isFalse, reason: 'how long ago is said');
    expect(read(12, later: 1).saysAs(read(12), now), isFalse, reason: 'and it is a minute more');
    expect(read(0).saysAs(read(6), now), isFalse, reason: 'kept, it would soon say that nobody is there');
    expect(read(0).saysAs(null, now), isFalse);
    expect(OrderAbout.unread.saysAs(OrderAbout.unread, now), isFalse);
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('what can be asked', () {
    test('a kind this app does not know, one the script does not carry and one that is not whole have no button', () {
      final about = _read({
        'at': _at,
        'can': [
          {'kind': 'spec.rewrite', 'seen': 's'},
          {'kind': 'check', 'seen': 's'},
          {'kind': 'spec.stop'},
          {'kind': 'spec.stop', 'seen': ''},
          {'kind': 'spec.answer', 'seen': 's'},
          {'kind': 'spec.answer', 'seen': 's', 'change': {'id': 'A1', 'what': 'rename'}},
          {'kind': 'spec.deliver', 'seen': 's', 'waits': 'patience', 'findings': <Object>[]},
          // It says that findings block and does not say which; or one of them cannot be read.
          {'kind': 'spec.deliver', 'seen': 's', 'waits': 'findings', 'findings': <Object>[]},
          {'kind': 'spec.deliver', 'seen': 's', 'waits': 'findings', 'findings': [{'id': 'F1', 'text': 'One.'}, 7]},
          {'kind': 'spec.deliver', 'seen': 's', 'waits': 'word', 'findings': [{'id': 'F1', 'text': 'One.'}]},
          {'kind': 'mission.card', 'seen': 's', 'options': ['Yes']},
          {'kind': 'mission.card', 'seen': 's', 'card': '2:0', 'options': ['Yes', 7]},
          {'kind': 'mission.card', 'seen': 's', 'card': '2:0', 'options': <Object>[]},
          'spec.stop', null, 4,
        ],
      });
      expect(about.can, isEmpty);
      final carried = {'at': _at, 'can': [{'kind': 'spec.stop', 'seen': 's'}, {'kind': 'spec.discard', 'seen': 's'}]};
      expect(_read(carried, kinds: {'spec.discard'}).can.map((can) => can.kind), ['spec.discard']);
      // Nobody has it: there is nobody to ask, except to launch it.
      expect(_read({...carried, 'at': null, 'can': [...carried['can']! as List, {'kind': 'spec.start', 'seen': 's'}]}).can.map((can) => can.kind), ['spec.start']);
      for (final broken in <Map<String, dynamic>>[{}, {'at': 3, 'can': 'all', 'places': {}, 'orders': 'none'}, {'at': {'name': 'Studio'}}]) {
        expect((_read(broken).at, _read(broken).can.length, _read(broken).places.length, _read(broken).orders.length), (null, 0, 0, 0));
      }
    });

    test('fields of a later version are left alone, and what is known is read', () {
      final about = _read({
        'title': 'Export', 'later': true, 'at': {..._at, 'later': 1},
        'can': [{'kind': 'spec.start', 'seen': 's1', 'from': 'c1', 'rules': {'minutes': 90, 'spendUsd': 5, 'later': 1}, 'later': []}],
        'places': [{..._at, 'lastSeenAt': '2026-01-02T03:04:05.000Z'}, {'name': 'no id'}],
        'orders': [{'id': 'o1', 'to': {'id': 'c1', 'name': 'Studio'}, 'kind': 'spec.fly', 'state': 'dreaming', 'later': 1}, {'id': 'o2', 'kind': 'check', 'state': 'done'}, {'kind': 'spec.stop'}],
      });
      expect((about.can.single.minutes, about.can.single.spendUsd, about.can.single.from, about.can.single.seen), (90, 5, 'c1', 's1'));
      expect(about.places.single.id, 'c1');
      // One of a kind that is not known is told, without promising anything; a look at a computer is not something that was asked.
      expect(about.orders.map((order) => (order.id, order.kind, order.state, order.isOpen)), [('o1', 'spec.fly', 'unknown', false)]);
    });

    test('why a computer cannot be asked: the first thing to put right', () {
      String? why(Map<String, Object?> over) => OrderPlace.fromJson({..._at, ...over})!.why;
      expect(why({}), isNull);
      expect(why({'compared': false, 'accepts': false}), 'not_compared');
      expect(why({'app': null, 'accepts': false}), 'older');
      expect(why({'accepts': false, 'project': false}), 'not_accepted');
      expect(why({'project': false}), 'project_closed');
      // Only a clear yes is a yes.
      expect(OrderPlace.fromJson({'id': 'c1', 'accepts': 'true', 'compared': 1, 'project': 'yes', 'app': 4})!.why, 'not_compared');
      final now = DateTime.now();
      expect(OrderPlace(id: 'a', lastSeen: now.subtract(const Duration(minutes: 3))).isThere(now), isTrue);
      expect(OrderPlace(id: 'a', lastSeen: now.subtract(const Duration(hours: 1))).isThere(now), isFalse);
      expect(const OrderPlace(id: 'a').isThere(now), isFalse);
    });

    test('words of another computer cannot turn the text round, hide in it or grow over the screen', () {
      final name = OrderPlace.fromJson({..._at, 'name': 'Stu\u202Edio\u0000\n\n  evil\u200B${'x' * 400}'})!.name;
      expect(name, startsWith('Stu dio evil'));
      expect(name.runes.length, 81);
      expect(plainText('a${'\u0301' * 40}b'), 'a\u0301\u0301\u0301b');
      expect(plainText('one\n\n\n\n\ntwo', lines: true), 'one\n\ntwo');
      expect(plainText('one\ntwo'), 'one two');
      // Cut by letters, never in the middle of one.
      expect(plainText('\u{1F600}' * 5, max: 2), '\u{1F600}\u{1F600}…');
      expect(plainText('\u{1F469}\u200D\u{1F680}'), '\u{1F469}\u200D\u{1F680}');
      expect(plainText({'not': 'text'}), '');
      // A name that would look empty has none.
      for (final blank in ['\u00AD\u00AD', '\u3164', '\u115F\u1160', '\u{E0041}\u{E0042}', '\u200D\u200D', '\u2800', '\u034F', '\uFE0F']) {
        expect(plainText(blank), '', reason: blank.runes.map((rune) => rune.toRadixString(16)).join(' '));
      }
      // What the person decides over is there whole.
      final long = 'word ' * 3000, about = _read({'at': _at, 'can': [
        {'kind': 'spec.answer', 'seen': 's', 'change': {'id': 'A1', 'what': 'change', 'after': long, 'reason': long}},
        {'kind': 'spec.deliver', 'seen': 's', 'waits': 'findings', 'findings': [{'id': 'F\u202E1', 'text': long}]},
        {'kind': 'mission.card', 'seen': 's', 'card': '2:0', 'options': [long]},
      ]});
      expect([about.can[0].change!.after, about.can[0].change!.reason, about.can[1].findings.single.text, about.can[2].options.single], everyElement(long.trim()));
      // The mark of a finding goes back as it came, and is shown as text.
      expect(about.can[1].findings.single.id, 'F\u202E1');
      final order = CloudOrder.fromJson({'id': 'o1', 'kind': 'spec.stop', 'state': 'refused', 'detail': 'y' * 5000, 'title': ['no']})!;
      expect((order.detail!.length, order.title), (501, ''));
    });

    test('an agent, a model or an effort that no computer would take is not offered', () {
      final check = OrderCheck.fromJson({
        'agents': [
          {'id': 'claude', 'name': 'Claude Code', 'usual': true, 'models': [{'id': 'opus', 'usual': true}, {'id': '--danger'}, {'id': 'a b\nc'}], 'efforts': ['high', '-x', 9]},
          {'id': '; rm', 'name': 'Bad'}, {'name': 'No id'},
        ],
        'missing': {'tools': [{'name': 'Node 24', 'why': 'too_old'}, {'why': 'missing'}], 'variables': ['KEY', 3], 'repositories': 'x', 'unchecked': true}, 'places': {'total': 3, 'taken': -2},
      })!;
      expect(check.agents.single.models.map((model) => (model.id, model.name, model.usual)), [('opus', 'opus', true)]);
      expect(check.agents.single.efforts, ['high']);
      expect([check.tools.length, check.variables, check.repositories, check.unchecked, check.total, check.taken, check.stops], [1, ['KEY'], isEmpty, true, 3, 0, false]);
      expect(OrderCheck.fromJson({'item': 'free'})!.stops, isTrue);
      expect(OrderCheck.fromJson('no'), isNull);
    });

    test('what the person reads of a change is what they answer; one already answered is not asked again', () {
      SpecStanding standing(List<Map<String, Object?>> amendments) => SpecStanding.fromJson({'record': {'id': 3, 'state': 'building', 'mode': 'alone', 'amendments': amendments}});
      const shown = {'id': 'A1', 'change': 'changed', 'criterionId': 'C1', 'after': 'What this copy says.', 'state': 'pending'};
      final about = _read({'at': _at, 'can': [{'kind': 'spec.answer', 'seen': 's', 'change': {'id': 'A1', 'what': 'change', 'criterion': 'C1', 'after': 'What it was offered with.', 'reason': 'Because.'}}]});
      expect(personTasksOf(standing([shown]), about).map((task) => task.amendment!.after), ['What it was offered with.']);
      expect(personTasksOf(standing([{...shown, 'state': 'applied'}]), about), isEmpty);
      expect(personTasksOf(standing([shown]), null).single.amendment!.after, 'What this copy says.');
      final deliver = _read({'at': _at, 'can': [{'kind': 'spec.deliver', 'seen': 's', 'waits': 'findings', 'findings': [{'id': 'F1', 'text': 'One.'}]}]});
      expect(personTasksOf(standing([]), deliver).map((task) => (task.kind, task.refs.join())), [('findings', 'F1')]);
      final marked = _read({'at': _at, 'can': [{'kind': 'spec.deliver', 'seen': 's', 'waits': 'findings', 'findings': [{'id': 'F\u202E1', 'text': 'One.'}]}]});
      expect(personTasksOf(standing([]), marked).single.refs, ['F 1']);
    });
  });

  group('asking', () {
    test('each thing carries what it was offered with, exactly, and what the person decided: nothing else', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final orders = app.read(cloudOrdersProvider)!;
      Future<Map<String, dynamic>> body(String item, String kind, {String to = 'c1', Map<String, Object?> says = const {}}) async {
        cloud.orders.clear();
        final about = await orders.about((project: 'p-shop', item: item));
        expect((await orders.send((project: 'p-shop', item: item), about.of(kind)!, to: to, says: says)).order, isNotNull);
        return cloud.sent.last;
      }

      const shop = 'p-shop';
      expect(await body('spec/2', 'spec.start', to: 'c6'), {'to': 'c6', 'project': shop, 'kind': 'spec.start', 'item': 'spec/2', 'seen': 'seen-2', 'from': 'c1'});
      expect(await body('spec/3', 'spec.stop'), {'to': 'c1', 'project': shop, 'kind': 'spec.stop', 'item': 'spec/3', 'seen': 'seen-build-3'});
      expect(await body('spec/3', 'spec.discard'), {'to': 'c1', 'project': shop, 'kind': 'spec.discard', 'item': 'spec/3', 'seen': 'seen-3'});
      expect(await body('spec/3', 'spec.answer', says: {'accept': false}), {'to': 'c1', 'project': shop, 'kind': 'spec.answer', 'item': 'spec/3', 'seen': 'seen-A1', 'change': 'A1', 'accept': false});
      expect(await body('spec/8', 'spec.deliver', says: {'acceptFindings': ['F1', 'F2']}), {'to': 'c1', 'project': shop, 'kind': 'spec.deliver', 'item': 'spec/8', 'seen': 'seen-8-deliver', 'acceptFindings': ['F1', 'F2']});
      expect(await body('chain/K1', 'chain.launch', to: 'c6'), {'to': 'c6', 'project': shop, 'kind': 'chain.launch', 'item': 'chain/K1', 'seen': 'seen-K1'});
      expect(await body('mission/m-export', 'mission.send', says: {'text': 'Go on.'}), {'to': 'c1', 'project': shop, 'kind': 'mission.send', 'item': 'mission/m-export', 'seen': '3', 'text': 'Go on.'});
      expect(await body('mission/m-export', 'mission.stop'), {'to': 'c1', 'project': shop, 'kind': 'mission.stop', 'item': 'mission/m-export'});
      expect(await body('mission/m-prices', 'mission.card', says: {'answer': 1}), {'to': 'c1', 'project': shop, 'kind': 'mission.card', 'item': 'mission/m-prices', 'seen': 'seen-card', 'card': '2:0', 'answer': 1});
      await orders.check((project: shop, item: 'spec/4'), to: 'c6');
      expect(cloud.checks.single, {'to': 'c6', 'project': shop, 'kind': 'check', 'item': 'spec/4'});
      // A phone never says yes to a command, nor changes limits.
      expect(jsonEncode([cloud.sent, cloud.checks]), isNot(matches('commands|rules|minutes|spendUsd')));
    });

    test('why nothing was asked, and when nobody knows whether it was', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final orders = app.read(cloudOrdersProvider)!, about = await orders.about(_spec3), stop = about.of('spec.stop')!;
      Future<(String?, String?)> answered(int status, Object? json) async {
        cloud.answer = (frame) => frame['method'] == 'POST' ? (status: status, json: json) : null;
        final answer = await orders.send(_spec3, stop, to: 'c1');
        expect(answer.order, isNull);
        return (answer.code, answer.detail);
      }

      expect(await answered(409, {'error': 'changed'}), ('changed', null));
      expect(await answered(503, {'error': 'offline'}), ('offline', null));
      expect(await answered(429, {'error': 'too_many_orders', 'detail': '  50 of 50 \u202E'}), ('too_many_orders', '50 of 50'));
      expect(await answered(429, {'error': 'slow_down'}), ('slow_down', null));
      expect(await answered(400, {'error': 'something_new'}), ('something_new', null));
      expect(await answered(408, null), ('no_answer', null));
      expect(await answered(500, 'oops'), ('no_answer', null));
      // It may have been written down before that broke.
      expect(await answered(500, {'error': 'internal'}), ('no_answer', null));
      // A yes that does not say what was asked is not a yes.
      expect(await answered(200, {'order': 'done'}), ('no_answer', null));
      expect(await answered(200, null), ('no_answer', null));
    });

    test('two taps on the same thing are one order, and what is under way is not asked for again', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final asked = app.read(ordersAskedProvider.notifier);
      var about = await _about(app, _spec3);
      final stop = about.of('spec.stop')!, answer = about.of('spec.answer')!;
      final both = await Future.wait([asked.ask(_spec3, stop, to: 'c1'), asked.ask(_spec3, stop, to: 'c1')]);
      expect(cloud.sent, hasLength(1));
      expect(both.last, isNull);
      await pumpEventQueue();
      about = app.read(orderAboutProvider(_spec3)).value!;
      expect(app.read(ordersAskedProvider).holds(_spec3, stop, about), isTrue);
      // While it is being stopped there is nothing else to ask of it.
      expect(app.read(ordersAskedProvider).holds(_spec3, answer, about), isTrue);
      cloud.moves('o1', {'state': 'refused', 'code': 'changed'});
      await pumpEventQueue();
      about = app.read(orderAboutProvider(_spec3)).value!;
      expect(app.read(ordersAskedProvider).holds(_spec3, stop, about), isFalse);
      // Never again by itself.
      expect(cloud.sent, hasLength(1));
    });

    test('one that is done holds its button until what it changed is here', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final about = await _about(app, _spec3), answer = about.of('spec.answer')!;
      await app.read(ordersAskedProvider.notifier).ask(_spec3, answer, to: 'c1', says: {'accept': true});
      cloud.moves('o1', {'state': 'done'});
      await pumpEventQueue();
      bool holds() => app.read(ordersAskedProvider).holds(_spec3, answer, app.read(orderAboutProvider(_spec3)).value!);
      List<String> told() => [for (final order in app.read(ordersAskedProvider).toTell(app.read(orderAboutProvider(_spec3)).value!.orders)) order.state];
      expect([holds(), told()], [true, ['done']]);
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-other'});
      await pumpEventQueue();
      expect(holds(), isTrue);
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await pumpEventQueue();
      expect([holds(), told()], [false, isEmpty]);
    });

    test('a message can follow another; its words are on the phone until its computer has them', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), store = (await PrefsCache.create()).beside('written:');
      final app = await _app(cloud, overrides: [draftStoreProvider.overrideWithValue(store)]);
      final about = await _about(app, _export), send = about.of('mission.send')!;
      await app.read(ordersAskedProvider.notifier).ask(_export, send, to: 'c1', says: {'text': 'Go on.'});
      expect(app.read(ordersAskedProvider).holds(_export, send, app.read(orderAboutProvider(_export)).value!), isFalse);
      expect(app.read(ordersAskedProvider).texts, {'o1': 'Go on.'});
      expect([for (final key in store.keys) store.read(key)], [contains('Go on.')]);
      cloud.moves('o1', {'state': 'done'});
      await pumpEventQueue();
      expect([app.read(ordersAskedProvider).texts, store.keys], [isEmpty, isEmpty]);
    });

    test('what became of the messages on their way, with the page closed or another source on the screen: none of their words is lost, and none goes twice', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), store = (await PrefsCache.create()).beside('written:');
      final app = await _app(cloud, overrides: [draftStoreProvider.overrideWithValue(store)]);
      final send = (await _about(app, _export)).of('mission.send')!;
      for (final text in ['Done.', 'Waits.', 'Refused.', 'Taken back.', 'Refused days ago.', 'Nobody knows.']) {
        await app.read(ordersAskedProvider.notifier).ask(_export, send, to: 'c1', says: {'text': text});
      }
      app.read(sourceChoiceProvider.notifier).choose(DataSource.desktop);
      app.dispose();
      for (final (id, how) in [('o1', {'state': 'done'}), ('o3', {'state': 'refused', 'code': 'limit'}), ('o4', {'state': 'cancelled'}), ('o5', {'state': 'expired', 'at': '2026-01-02T03:04:05.000Z'})]) {
        cloud.orders.firstWhere((order) => order['id'] == id).addAll(how);
      }
      cloud.orders.removeWhere((order) => order['id'] == 'o6');

      final again = await _app(cloud, overrides: [draftStoreProvider.overrideWithValue(store)]);
      await _about(again, _export);
      final asked = again.read(ordersAskedProvider);
      expect(asked.texts, {'o2': 'Waits.', 'o3': 'Refused.'});
      expect([for (final order in asked.toTell(again.read(orderAboutProvider(_export)).value!.orders)) order.id], ['o3', 'o2']);
      expect(again.read(draftsProvider).of('m-export').split('\n'), unorderedEquals(['Taken back.', 'Refused days ago.', 'Nobody knows.']));
      // Its note is closed: the person does not want them.
      again.read(ordersAskedProvider.notifier).putAway(again.read(orderAboutProvider(_export)).value!.orders.firstWhere((order) => order.id == 'o3'));
      expect(again.read(ordersAskedProvider).texts, {'o2': 'Waits.'});
      expect([for (final key in store.keys) store.read(key)].join(), isNot(contains('"Refused."')));
    });

    test('a list that cannot be read decides nothing of what is on its way', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), store = (await PrefsCache.create()).beside('written:');
      store.write('cloud asked o1', jsonEncode({'mission': 'm-export', 'text': 'Go on.'}));
      cloud.answer = (frame) => frame['path'] == '/v1/orders' ? (status: 500, json: {'error': 'internal'}) : null;
      final app = await _app(cloud, overrides: [draftStoreProvider.overrideWithValue(store)]);
      await app.read(mobileCapabilitiesProvider.future);
      await pumpEventQueue();
      expect([app.read(ordersAskedProvider).texts, app.read(draftsProvider).of('m-export')], [{'o1': 'Go on.'}, '']);
      cloud.push({'type': 'cloud.order', 'order': {'id': 'o1', 'to': {'id': 'c1', 'name': 'Studio'}, 'kind': 'mission.send', 'project': 'p-shop', 'item': 'mission/m-export', 'state': 'cancelled'}});
      await pumpEventQueue();
      expect([app.read(ordersAskedProvider).texts, app.read(draftsProvider).of('m-export')], [isEmpty, 'Go on.']);
    });

    test('a mission looks at work while its message is on its way, and not for long when its agent is not seen to begin', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final send = (await _about(app, _export)).of('mission.send')!, now = DateTime.now();
      bool asks([DateTime? at]) => app.read(ordersAskedProvider).asksItsAgent(_export, app.read(orderAboutProvider(_export)).value, at ?? now);
      bool waits(List<(String, bool)> said, [DateTime? at]) =>
          app.read(ordersAskedProvider).waitsForItsAgent(_export, [for (final (index, (text, mine)) in said.indexed) (id: '${index + 1}', text: text, mine: mine)], at ?? now);
      expect(asks(), isFalse);
      await app.read(ordersAskedProvider.notifier).ask(_export, send, to: 'c1', says: {'text': 'Go on.'});
      expect(asks(), isTrue);
      expect(asks(now.add(const Duration(hours: 1))), isFalse, reason: 'its computer has not been seen for an hour');
      expect(app.read(ordersAskedProvider).asksItsAgent((project: 'p-shop', item: 'mission/m-dark'), null, now), isFalse);
      cloud.moves('o1', {'state': 'done'});
      await app.read(orderAboutProvider(_export).notifier).again();
      expect(asks(), isFalse);
      const before = [('Hello.', true), ('Hello to you.', false), ('Yes.', true)];
      expect(waits(before), isTrue);
      expect(waits([...before, ('Go on.', true)]), isTrue);
      expect(waits([...before, ('Go on.', true), ('Done.', false)]), isFalse);
      expect(waits(before, now.add(const Duration(minutes: 3))), isFalse);
    });

    test('what can be asked is read again before the button is back, also with a reading under way', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final stop = (await _about(app, _spec3)).of('spec.stop')!, asked = app.read(ordersAskedProvider.notifier);
      // The reading that the news of it brings takes its time.
      final slow = Completer<void>();
      cloud.holdsBack = (frame) => '${frame['path']}'.startsWith('/v1/orders/about') ? slow.future : null;
      final first = asked.ask(_spec3, stop, to: 'c1');
      await pumpEventQueue();
      expect(app.read(ordersAskedProvider).isSending(_spec3, stop), isTrue);
      expect(await asked.ask(_spec3, stop, to: 'c1'), isNull);
      slow.complete();
      await first;
      expect(app.read(ordersAskedProvider).holds(_spec3, stop, app.read(orderAboutProvider(_spec3)).value!), isTrue);
      expect(cloud.sent, hasLength(1));
    });

    test('a reading that ends after signing out offers nothing', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      await _about(app, _spec3);
      // What is on screen is being read again for the new buttons.
      cloud.abouts['spec/3']!['can'] = [{'kind': 'spec.stop', 'seen': 'seen-later'}];
      final slow = Completer<void>();
      cloud.holdsBack = (frame) => frame['path'] == '/v1/mcp/specrails_specs' ? slow.future : null;
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await pumpEventQueue();
      cloud.say({'session': 'out'});
      await pumpEventQueue();
      slow.complete();
      await pumpEventQueue();
      expect(app.read(orderAboutProvider(_spec3)).value, isNull);
    });

    test('a message taken back returns to its box, from wherever it was taken back', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final send = (await _about(app, _export)).of('mission.send')!, asked = app.read(ordersAskedProvider.notifier);
      final drafts = app.read(draftsProvider);
      Future<CloudOrder> message(String text) async => (await asked.ask(_export, send, to: 'c1', says: {'text': text}))!.order!;
      await asked.cancel(await message('One.'));
      expect(drafts.of('m-export'), 'One.');
      // From another tab.
      await message('Two.');
      cloud.moves('o2', {'state': 'cancelled'});
      await pumpEventQueue();
      expect(app.read(ordersAskedProvider).texts, isEmpty);
      expect(drafts.of('m-export'), 'Two.\nOne.');
      drafts.to(cloudMissions).keep('m-export', '');
      // The news of it comes before the answer that says which one it is.
      cloud.answer = (frame) {
        if (frame['method'] != 'POST' || frame['path'] != '/v1/orders') return null;
        final order = {...cloud.orders.first, 'id': 'o3', 'state': 'waiting'};
        cloud.orders.insert(0, order);
        cloud.moves('o3', {'state': 'cancelled'});
        return (status: 200, json: {'order': {...order, 'state': 'waiting'}});
      };
      await message('Three.');
      expect(drafts.of('m-export'), 'Three.');
    });

    test('a delivered message is on its way until it is among what was said after it was written', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final send = (await _about(app, _export)).of('mission.send')!, asked = app.read(ordersAskedProvider.notifier);
      Future<void> deliver(String text) async {
        final order = (await asked.ask(_export, send, to: 'c1', says: {'text': text}))!.order!;
        cloud.moves(order.id, {'state': 'done'});
        await pumpEventQueue();
      }

      List<String> left(List<(String, String)> said, [OrderItem? item]) =>
          [for (final one in app.read(ordersAskedProvider).onTheirWay(item ?? _export, [for (final (id, text) in said) (id: id, text: text, mine: id != '3')])) one.text];
      await deliver('Yes.');
      await deliver('Yes.');
      await deliver('And\n this.');
      expect(send.seen, '3');
      // The same words from before say nothing of these, and neither does an agent that repeats them.
      expect(left([('1', 'Yes.'), ('3', 'What I had seen, of its agent.')]), ['Yes.', 'Yes.', 'And\n this.']);
      expect(left([('0', 'Seen.'), ('3', 'Yes.')]), ['Yes.', 'Yes.', 'And\n this.']);
      expect(left([('3', 'Yes.'), ('4', 'Yes.')]), ['Yes.', 'And\n this.']);
      expect(left([('4', 'Yes.'), ('5', 'And this.'), ('6', 'Yes.')]), isEmpty);
      expect(left([], _spec3), isEmpty);
      // They are told among the messages, and not as something that was asked.
      expect([app.read(ordersAskedProvider).arriving, app.read(ordersAskedProvider).texts], [isEmpty, isEmpty]);
      cloud.say({'session': 'out'});
      await pumpEventQueue();
      expect(app.read(ordersAskedProvider).sent, isEmpty);
    });

    test('a change of key keeps the messages that are waiting; another account does not see them', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final send = (await _about(app, _export)).of('mission.send')!, asked = app.read(ordersAskedProvider.notifier);
      await asked.ask(_export, send, to: 'c1', says: {'text': 'Mine.'});
      final drafts = app.read(draftsProvider)..to(cloudMissions).keep('m-export', 'Not sent.');
      cloud.say(FakeCloud.inside({'reading': 'preparing'}));
      await pumpEventQueue();
      expect(app.read(cloudOrdersProvider), isNull);
      cloud.say(FakeCloud.inside());
      await pumpEventQueue();
      await app.read(mobileCapabilitiesProvider.future);
      await pumpEventQueue();
      expect(app.read(cloudOrdersProvider), isNotNull);
      expect([app.read(ordersAskedProvider).texts, drafts.of('m-export')], [{'o1': 'Mine.'}, 'Not sent.']);
      // And what happens to them is still heard.
      cloud.moves('o1', {'state': 'done'});
      await pumpEventQueue();
      expect(app.read(ordersAskedProvider).texts, isEmpty);
      await asked.ask(_export, send, to: 'c1', says: {'text': 'Mine too.'});
      cloud.say({'session': 'out'});
      await pumpEventQueue();
      cloud.say(FakeCloud.inside());
      await pumpEventQueue();
      expect([app.read(ordersAskedProvider).texts, drafts.of('m-export')], [isEmpty, '']);
      // Out and in again as somebody else, from another page: this one only hears who is in.
      final other = drafts.to(cloudMissions)..keep('m-export', 'Not for the other one.');
      await asked.ask(_export, send, to: 'c1', says: {'text': 'Nor this.'});
      expect(app.read(ordersAskedProvider).texts, isNotEmpty);
      cloud.say(FakeCloud.inside({'account': {'name': 'somebody-else'}}));
      await pumpEventQueue();
      expect([app.read(ordersAskedProvider).texts, drafts.of('m-export')], [isEmpty, '']);
      other.keep('m-export', 'Of the other one.');
      expect(drafts.of('m-export'), 'Of the other one.');
    });

    test('what did not work is told until that very thing is asked for again; a message, while its words can be put back', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final asked = app.read(ordersAskedProvider.notifier);
      var about = await _about(app, _export);
      List<String> told(OrderItem item) => [for (final order in app.read(ordersAskedProvider).toTell(app.read(orderAboutProvider(item)).value!.orders)) order.id];
      await asked.ask(_export, about.of('mission.send')!, to: 'c1', says: {'text': 'One.'});
      cloud.moves('o1', {'state': 'refused', 'code': 'limit'});
      await asked.ask(_export, about.of('mission.send')!, to: 'c1', says: {'text': 'Two.'});
      await pumpEventQueue();
      expect(told(_export), ['o2', 'o1']);
      asked.putBack(app.read(orderAboutProvider(_export)).value!.orders.last);
      expect([app.read(draftsProvider).of('m-export'), told(_export)], ['One.', ['o2']]);

      // Two changes of one Spec: answering the second says nothing of the first.
      final change = Map<String, dynamic>.from((cloud.abouts['spec/3']!['can'] as List).firstWhere((can) => (can as Map)['kind'] == 'spec.answer') as Map);
      (cloud.abouts['spec/3']!['can'] as List).add({...change, 'seen': 'seen-A2', 'change': {...change['change'] as Map, 'id': 'A2'}});
      about = await _about(app, _spec3);
      await asked.ask(_spec3, about.answerTo('A1')!, to: 'c1', says: {'accept': true});
      cloud.moves('o3', {'state': 'refused', 'code': 'fetch'});
      await asked.ask(_spec3, about.answerTo('A2')!, to: 'c1', says: {'accept': true});
      await pumpEventQueue();
      expect(told(_spec3), ['o4', 'o3']);
      cloud.moves('o4', {'state': 'done'});
      await asked.ask(_spec3, about.answerTo('A1')!, to: 'c1', says: {'accept': true});
      await pumpEventQueue();
      expect(told(_spec3), isNot(contains('o3')));
    });

    test('one of days ago says nothing any more where it was asked: the list has it', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      Map<String, dynamic> refused(String id, Duration ago) => {
        'id': id, 'to': {'id': 'c1', 'name': 'Studio'}, 'kind': 'spec.stop', 'project': 'p-shop', 'item': 'spec/3', 'state': 'refused', 'code': 'changed', 'at': DateTime.now().toUtc().subtract(ago).toIso8601String(),
      };
      cloud.orders.add(refused('old', const Duration(days: 3)));
      List<String> told() => [for (final order in app.read(ordersAskedProvider).toTell(app.read(orderAboutProvider(_spec3)).value!.orders)) order.id];
      await _about(app, _spec3);
      expect(told(), isEmpty);
      expect((await app.read(cloudOrdersProvider)!.list()).single.id, 'old');
      cloud.orders.insert(0, refused('new', const Duration(hours: 9)));
      await app.read(orderAboutProvider(_spec3).notifier).again();
      expect(told(), ['new']);
    });

    test('taking one back, also when that computer had already begun', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final about = await _about(app, _spec3), asked = app.read(ordersAskedProvider.notifier);
      final first = (await asked.ask(_spec3, about.of('spec.stop')!, to: 'c1'))!.order!;
      expect((await asked.cancel(first)).order!.state, 'cancelled');
      cloud.becomes = {'state': 'running'};
      final second = (await asked.ask(_spec3, about.of('spec.stop')!, to: 'c1'))!.order!;
      expect((await asked.cancel(second)).order!.state, 'running');
      cloud.answer = (frame) => '${frame['path']}'.endsWith('/cancel') ? (status: 404, json: {'error': 'not_there'}) : null;
      expect((await asked.cancel(second)).order, isNull);
    });
  });

  group('what is on screen goes with what can be asked', () {
    test('new buttons wait until what they are about has been read again', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      const key = (pid: 'p-shop', id: 3);
      app.listen(specStandingProvider(key), (_, _) {});
      final before = await _about(app, _spec3);
      expect(before.of('spec.stop')!.seen, 'seen-build-3');
      // The Spec changes, and its reading takes its time.
      cloud.abouts['spec/3']!['can'] = [{'kind': 'spec.stop', 'seen': 'seen-later'}];
      final slow = <Map<String, dynamic>>[];
      cloud.answer = (frame) {
        if (cloud.asked.last != 'specrails_specs record state') return null;
        slow.add(frame);
        return (status: 0, json: null);
      };
      final seen = <String?>[];
      app.listen(orderAboutProvider(_spec3), (_, now) => seen.add(now.value?.of('spec.stop')?.seen));
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await pumpEventQueue();
      expect(slow, isNotEmpty);
      // It could not be read: what is offered is still what is on screen.
      expect(app.read(orderAboutProvider(_spec3)).value!.of('spec.stop')!.seen, 'seen-build-3');
      expect(seen, isNot(contains('seen-later')));
      cloud.answer = null;
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      // The reading that failed is tried again by itself.
      for (var i = 0; i < 40 && !seen.contains('seen-later'); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(app.read(orderAboutProvider(_spec3)).value!.of('spec.stop')!.seen, 'seen-later');
    });

    test('without connection the last that was read stays; without permission to read, nothing can be asked', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      await _about(app, _spec3);
      cloud.answer = (frame) => '${frame['path']}'.startsWith('/v1/orders/about') ? (status: 503, json: {'error': 'offline'}) : null;
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await pumpEventQueue();
      expect(app.read(orderAboutProvider(_spec3)).value!.can, isNotEmpty);
      cloud.answer = (frame) => '${frame['path']}'.startsWith('/v1/orders/about') ? (status: 404, json: {'error': 'not_there'}) : null;
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await pumpEventQueue();
      final about = app.read(orderAboutProvider(_spec3)).value!;
      expect([about.known, about.can], [false, isEmpty]);
    });
  });

  group('nothing is asked where it is not offered', () {
    test('a cloud that does not say that it carries orders, and a paired computer', () async {
      final cloud = FakeCloud(state: FakeCloud.inside()), app = await _app(cloud);
      await app.read(projectsProvider.future);
      app.listen(orderAboutProvider(_spec3), (_, _) {});
      app.listen(orderListProvider, (_, _) {});
      await pumpEventQueue();
      expect(app.read(cloudOrdersProvider), isNull);
      expect(app.read(orderAboutProvider(_spec3)).value, isNull);
      expect((await app.read(ordersAskedProvider.notifier).ask(_spec3, const OrderCan('spec.stop', seen: 's'), to: 'c1'))!.code, 'not_available');
      expect(cloud.asked.where((asked) => asked.startsWith('/v1/orders')), isEmpty);
      // The word of a computer connected directly is not that of the cloud.
      expect(MobileCapabilities.fromJson({'protocolVersion': 5, 'features': {'orders': ['spec.stop']}}).orders, isEmpty);
      expect(MobileCapabilities.fromJson({'protocolVersion': 5, 'features': {'source': 'cloud', 'orders': 'all'}}).orders, isEmpty);
    });

    test('a list that could not be read is read again when the cloud says something', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      cloud.orders.add({'id': 'o1', 'to': {'id': 'c1', 'name': 'Studio'}, 'kind': 'spec.stop', 'project': 'p-shop', 'item': 'spec/3', 'state': 'waiting'});
      cloud.answer = (frame) => '${frame['path']}' == '/v1/orders' ? (status: 500, json: {'error': 'internal'}) : null;
      await app.read(projectsProvider.future);
      app.listen(orderOpenProvider(_spec3), (_, _) {});
      await pumpEventQueue();
      expect(app.read(orderListProvider).hasError, isTrue);
      expect(app.read(orderOpenProvider(_spec3)), isNull);
      cloud.answer = null;
      cloud.say(FakeCloud.inside({'syncedAt': '2026-03-02T11:00:00Z'}));
      await pumpEventQueue();
      expect(app.read(orderOpenProvider(_spec3))?.id, 'o1');
    });

    test('signing out forgets what was asked', () async {
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true), app = await _app(cloud);
      final about = await _about(app, _export);
      await app.read(ordersAskedProvider.notifier).ask(_export, about.of('mission.send')!, to: 'c1', says: {'text': 'Mine.'});
      expect(app.read(ordersAskedProvider).texts, isNotEmpty);
      cloud.say({'session': 'out'});
      await pumpEventQueue();
      expect([app.read(cloudOrdersProvider), app.read(ordersAskedProvider).texts, app.read(ordersAskedProvider).things], [isNull, isEmpty, isEmpty]);
    });

    test('an order that moves raises no notification and asks for nothing', () async {
      final raised = <String>[];
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true);
      final app = await _app(cloud, overrides: [
        outcomeSinkProvider.overrideWithValue(({required title, required body, projectId}) => raised.add(title)),
        inboxAnnouncerProvider.overrideWithValue((item) => raised.add(item.title)),
      ]);
      app.listen(specNewsAnnouncerProvider, (_, _) {});
      app.listen(inboxProvider, (_, _) {});
      await pumpEventQueue();
      final asked = cloud.asked.length;
      cloud.push({'type': 'cloud.order', 'order': {'id': 'o9', 'kind': 'spec.stop', 'state': 'refused', 'project': 'p-shop', 'item': 'spec/3', 'code': 'agent', 'detail': 'https://example.com'}});
      cloud.push({'type': 'cloud.order', 'order': 'broken'});
      cloud.push({'type': 'cloud.order'});
      await pumpEventQueue();
      expect(raised, isEmpty);
      expect(cloud.sent, isEmpty);
      expect(cloud.asked.skip(asked).where((one) => one.startsWith('/v1/orders')), isEmpty);
    });
  });

  group('in words', () {
    test('every reason has its own sentence, with a way out, in the eight languages', () {
      expect(orderRefusals.keys.toSet(), _refusals.toSet());
      expect(orderRefusals.values.toSet(), hasLength(_refusals.length));
      const said = [
        'It was not done, for a reason this app does not know. Look at it on {computer}.',
        'Not sent yet: it goes out as soon as there is a connection.', 'Waiting for {computer}.', 'Waiting for {computer} since {since}, until {until}.', '{computer} is on it.', //
        'Done. The change is on its way.', 'Done.', 'Not done.', 'It failed on {computer}. Look at it there before asking again.', 'Cancelled. Nothing was done.',
        '{computer} was not there, so nothing was done. Ask again if you still want it.', '{computer} had already begun: it could not be cancelled.', 'There is no connection, so it could not be cancelled. Try again when there is.',
        'Too much has been asked of the cloud in a short time, so it could not be cancelled. Cancel it again in a moment.',
        'It could not be cancelled. Look at how it is going, and cancel it again if it is still waiting.', 'It can only be approved on {computer}. From here you can reject it.', 'It is not known how it ended on {computer}. Look at how it is before asking again.',
        'Build it', 'Stop building it', 'Answer to a change', 'Deliver it', 'Discard it', 'Launch the chain', 'Put the chain on hold', 'Message for its agent', 'Answer to its agent', 'Interrupt its agent', 'Something you asked for',
      ];
      expect(translations.keys, hasLength(8));
      for (final MapEntry(key: language, value: words) in translations.entries) {
        final sentences = {for (final key in [...orderRefusals.values, ...said]) key: words[key]};
        for (final MapEntry(:key, :value) in sentences.entries) {
          expect(value, isNotNull, reason: '$language: $key');
          if (language != 'en') expect(value, isNot(key), reason: '$language: $key');
          expect(value!.contains('{computer}'), key.contains('{computer}'), reason: '$language: $key');
        }
        expect({for (final key in orderRefusals.values) words[key]}, hasLength(_refusals.length), reason: language);
      }
    });

    testWidgets('a reason of another version says so, and never shows the word itself', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('es'),
        supportedLocales: languageNames.keys.map(Locale.new).toList(),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(builder: (inner) {
          context = inner;
          return const SizedBox();
        }),
      ));
      await tester.pump();
      expect(orderRefusalWords(context, 'solar_storm', 'Studio'), 'No se ha hecho, por un motivo que esta app no conoce. Míralo en Studio.');
      expect(orderRefusalWords(context, null, ''), isNot(contains('null')));
      // A name with the shape of a value is only a name.
      expect(orderRefusalWords(context, 'too_many', '{until}'), contains('{until}'));
      final order = CloudOrder.fromJson({'id': 'o', 'kind': 'spec.stop', 'to': {'id': 'c1', 'name': 'Studio'}, 'state': 'failed'})!;
      expect(orderStateWords(context, order), startsWith('Ha fallado en Studio.'));
      expect(orderStateWords(context, CloudOrder.fromJson({'id': 'o', 'kind': 'spec.stop', 'state': 'failed', 'code': 'not_sent'})!), startsWith('No se pudo enviar'));
      // How it ended is not known, also with a reason beside it: it is not told as not done.
      expect(orderStateWords(context, CloudOrder.fromJson({'id': 'o', 'kind': 'spec.stop', 'state': 'unknown', 'code': 'interrupted'})!), startsWith('No se sabe cómo terminó'));
    });
  });
}
