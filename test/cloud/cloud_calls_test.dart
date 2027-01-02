import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/data/cloud/cloud_order_providers.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';
import 'package:specrails_companion/features/specs/spec_chain.dart' show openChainScreen;
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/welcome/welcome_flow.dart';
import 'package:specrails_companion/main.dart';

import '../intent_test_support.dart' hide Json;
import 'fake_cloud.dart';

// Through the cloud the phone does what it does connected directly, when one of their computers does what is asked from here.

typedef Json = Map<String, dynamic>;
const _hands = {
  'specrails_specs': ['list', 'get', 'search', 'trash', 'record', 'create', 'update', 'delete', 'restore', 'attach'],
  'specrails_missions': ['list', 'get', 'search', 'create', 'send', 'update', 'archive', 'delete', 'branch', 'attach'],
  'specrails_providers': ['models'],
  'specrails_projects': ['profiles'],
};

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _wait(WidgetTester tester, [int times = 8]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The cloud with a computer behind it that does things ([acts]), and how the Intent #5 is there.
class _Behind {
  _Behind({this.acts = true}) {
    cloud.answer = _answer;
  }
  final cloud = FakeCloud(state: FakeCloud.inside(), carries: true);
  bool acts;
  final desk = IntentDesk([intentJson(over: {'id': 5, 'title': 'Dark theme for the invoices', 'conversationId': 'm-dark'})]);

  /// The computers where a mission can be.
  var places = <Json>[];
  bool asksFirst = false;

  /// What each computer says of its plans.
  var plans = <String, List<Json>>{};

  /// What was done, as it was asked.
  final done = <Json>[];

  ({int status, Object? json})? _answer(Json frame) {
    if (frame['path'] == '/v1/capabilities') {
      final usual = cloud.usual(frame), json = Json.from(usual.json as Map), features = Json.from(json['features'] as Map);
      return (status: 200, json: {...json, 'features': {...features, if (acts) ...{'calls': true, 'mcp': {...features['mcp'] as Map, ..._hands}}}});
    }
    if ('${frame['path']}'.startsWith('/v1/orders/places')) return (status: 200, json: {'places': places});
    final body = frame['body'];
    if (body is! Map || !acts) return null;
    ({int status, Object? json}) ok(Json data, [Json more = const {}]) => (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': data, ...more});
    final options = body['options'] is Map ? body['options'] as Map : const {}, op = options['op'];
    final isFive = '${body['ref']}'.endsWith('5');
    if (body['action'] == 'record' && op == 'state') {
      if (isFive) return ok(desk.standing(5));
      if ('${body['ref']}'.endsWith('3')) {
        final usual = Json.from(cloud.usual(Json.from(frame)).json as Map);
        return (status: 200, json: {...usual, 'state': {'status': 'building', 'hold': {'kind': 'elsewhere', 'reason': 'Studio builds it, alone on a rail.', 'acts': true}}});
      }
    }
    if (body['action'] == 'record' && const {'agree', 'start', 'rule'}.contains(op)) {
      done.add(Json.from(body));
      if (op == 'agree') desk.records[5]!.addAll({'state': 'building', 'mode': options['then'], 'agreed': '2030-01-01T10:00:00Z'});
      return ok(isFive ? desk.standing(5) : const {});
    }
    if (body['action'] == 'usage' && plans[body['on']] != null) return ok({'providers': plans[body['on']]});
    if (body['action'] == 'models') {
      done.add(Json.from(body));
      return ok({'models': [{'value': 'm-${body['on']}', 'label': 'Model of ${body['on']}'}], 'efforts': const []});
    }
    if (body['action'] == 'profiles') {
      done.add(Json.from(body));
      if (asksFirst && body['confirm'] == null) {
        return (status: 200, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'confirmation_required', 'message': 'Ask', 'confirmToken': 't1', 'preview': {'effect': 'Its agent stops there.'}, 'resend': {'tool': 'specrails_projects', 'args': {'action': 'profiles', 'ref': body['ref'], 'options': options}}}});
      }
      return ok(const {});
    }
    if (body['action'] == 'update') {
      done.add(Json.from(body));
      return ok(const {});
    }
    if (body['action'] == 'create' || body['action'] == 'send') {
      done.add(Json.from(body));
      return ok({if (body['action'] == 'create') 'ref': 'mission:m-export'});
    }
    return null;
  }
}

Future<ProviderContainer> _start(WidgetTester tester, FakeCloud cloud) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  FlutterSecureStorage.setMockInitialValues(<String, String>{});
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cloudHostProvider.overrideWithValue(cloud),
      cloudAnswerProvider.overrideWithValue(''),
      cloudOfferedProvider.overrideWithValue(true),
      initialLanguageProvider.overrideWithValue('en'),
      reconnectControllerProvider.overrideWithValue(null),
    ],
    child: const CompanionApp(),
  ));
  await _wait(tester, 14);
  return ProviderScope.containerOf(tester.element(find.byType(SplashGate)));
}

Future<void> _spec(WidgetTester tester, int id) async {
  openSpecScreen(tester.element(find.byType(Navigator).last), projectId: 'p-shop', specId: id, onOpenMission: (_) {});
  await _wait(tester, 12);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('what the cloud says it does: all of a Spec with a computer that does it, and only what it names without', () {
    MobileCapabilities said(Json features) => MobileCapabilities.fromJson({'features': {'source': 'cloud', 'missionControl': false, ...features}});
    expect((said({}).canSpec('agree'), said({'calls': true}).canSpec('agree'), said({'specOps': ['save']}).canSpec('agree')), (false, true, false));
    expect(MobileCapabilities.fromJson({'features': {'calls': true, 'missionControl': true}}).calls, isFalse);
  });

  testWidgets('an Intent is agreed to and built, live or alone, and nothing says that it is only read', (tester) async {
    final behind = _Behind();
    await _start(tester, behind.cloud);
    await _spec(tester, 5);
    expect(_key('order-note-unagreed'), findsNothing);
    expect(_key('intent-agree-live'), findsOneWidget);
    expect(_key('intent-agree-alone'), findsOneWidget);
    await tester.tap(_key('intent-agree-live'));
    await _wait(tester, 40);
    expect([for (final one in behind.done) (one['project'], one['ref'], (one['options'] as Map)['op'], (one['options'] as Map)['then'])], [('p-shop', '5', 'agree', 'live')]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with a computer from before it is only read, and it is said where it is done', (tester) async {
    final behind = _Behind(acts: false);
    await _start(tester, behind.cloud);
    await _spec(tester, 5);
    expect(_key('order-note-unagreed'), findsOneWidget);
    expect(_key('intent-agree-live'), findsNothing);
  });

  testWidgets('a chain that another computer finished is merged from here, asked and confirmed there', (tester) async {
    final behind = _Behind(), asked = <Json>[];
    var isRead = false;
    final usual = behind.cloud.answer!;
    behind.cloud.answer = (frame) {
      final body = frame['body'], options = body is Map && body['options'] is Map ? body['options'] as Map : const {};
      ({int status, Object? json}) ok(Json data) => (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': data});
      if (options['op'] == 'chains') {
        return (status: 200, json: jsonDecode(jsonEncode(behind.cloud.usual(frame).json).replaceAll('"state":"draft","standing":"ready"', '${isRead ? '"hold":{"kind":"elsewhere","reason":"Studio has it."},' : ''}"state":"done","standing":"done"').replaceAll('"state":"saved"', '"state":"delivered"')));
      }
      if (options['op'] == 'merge_state') return ok({'merge': {'state': 'ready', 'chain': 'K1', 'pullRequests': [{'url': 'https://github.com/acme/app/pull/28', 'number': 28, 'state': 'ready', 'base': 'main'}]}});
      if (options['op'] == 'merge') {
        asked.add(Json.from(body as Map));
        if (body['confirm'] == null) {
          return (status: 200, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'confirmation_required', 'message': 'Ask', 'confirmToken': 't1', 'preview': {'effect': 'It goes in.'}, 'resend': {'tool': 'specrails_specs', 'args': {...body, 'confirm': 't1'}}}});
        }
        return ok({'merged': ['https://github.com/acme/app/pull/28'], 'queued': <Object>[], 'closed': [6, 7]});
      }
      return usual(frame);
    };
    await _start(tester, behind.cloud);
    openChainScreen(tester.element(find.byType(Navigator).last), projectId: 'p-shop', chainId: 'K1', onOpenMission: (_) {});
    var isAsking = false;
    for (var i = 0; i < 12; i++) {
      await _wait(tester, 1);
      isAsking = isAsking || _key('spec-merge-asking').evaluate().isNotEmpty;
    }
    expect(isAsking, isTrue);
    expect(_key('spec-merge-asking'), findsNothing);
    expect(_key('order-note-merge'), findsNothing);
    expect(find.text('#28 can be merged into main'), findsOneWidget);
    await tester.tap(_key('spec-merge-action'));
    await _wait(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Merge').last);
    await _wait(tester);
    expect([for (final one in asked) ((one['options'] as Map)['chain'], one['confirm'])], [('K1', null), ('K1', 't1')]);
    // The one that has it does not do what is asked from here, though another does: where it is merged is said.
    Navigator.of(tester.element(_key('chain-screen'))).pop();
    behind.cloud.abouts['chain/K1']!['can'] = <Object>[];
    isRead = true;
    behind.cloud.push({'type': 'spec_chain_updated', 'projectId': 'p-shop'});
    await _wait(tester);
    openChainScreen(tester.element(find.byType(Navigator).last), projectId: 'p-shop', chainId: 'K1', onOpenMission: (_) {});
    await _wait(tester, 12);
    expect(_key('order-note-merge'), findsOneWidget);
    expect(_key('spec-merge-action'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what can be done follows the computers: one that does it appears while the app is open', (tester) async {
    final behind = _Behind(acts: false), app = await _start(tester, behind.cloud);
    expect((app.read(specsOnlyReadProvider), app.read(startsMissionsProvider)), (true, false));
    behind.acts = true;
    behind.cloud.push({'type': 'cloud.capabilities'});
    await _wait(tester);
    expect((app.read(onlyReadsProvider), app.read(specsOnlyReadProvider), app.read(startsMissionsProvider), app.read(organizesMissionsProvider)), (true, false, true, true));
  });

  testWidgets('a saved Spec is built live with its agent, or alone on the computer that they choose', (tester) async {
    final behind = _Behind();
    await _start(tester, behind.cloud);
    await _spec(tester, 4);
    expect(_key('spec-build-live'), findsOneWidget);
    await tester.tap(_key('spec-build-alone'));
    await _wait(tester);
    // The sheet that says which computer, and not the one of a computer at hand.
    expect(find.textContaining('Studio'), findsWidgets);
    Navigator.of(tester.element(find.textContaining('Studio').first)).pop();
    await _wait(tester);
    await tester.tap(_key('spec-build-live'));
    await _wait(tester, 12);
    expect(behind.done.map((one) => (one['options'] as Map?)?['op']), contains('start'));
    expect((behind.done.last['options'] as Map)['mode'], 'live');
  });

  testWidgets('what another computer builds says where it is, and is not only read', (tester) async {
    final behind = _Behind();
    await _start(tester, behind.cloud);
    await _spec(tester, 3);
    expect(_key('spec-elsewhere'), findsOneWidget);
    expect(_key('spec-go-live'), findsOneWidget);
    // Once each: what is asked in an order is not beside its twin.
    expect(find.text('Stop building it').evaluate().length, lessThan(2));
  });

  Json place(String id, String name, {bool accepts = true, List<String>? engines}) => {'engines': ?engines, 'id': id, 'name': name, 'platform': 'win32', 'lastSeenAt': DateTime.now().toUtc().toIso8601String(), 'accepts': accepts, 'compared': true, 'project': true, 'app': '5.4.0'};

  testWidgets('a mission begins on the computer that they choose, which is remembered', (tester) async {
    final behind = _Behind()..places = [place('c1', 'Studio'), place('c2', 'Tower'), place('c3', 'Shed', accepts: false)];
    await _start(tester, behind.cloud);
    // To the left of the project.
    expect(find.descendant(of: _key('compose-computer'), matching: find.text('Studio')), findsOneWidget);
    expect(tester.getTopLeft(_key('compose-computer')).dx, lessThan(tester.getTopLeft(_key('compose-project')).dx));
    await tester.tap(_key('compose-computer'));
    await _wait(tester);
    await tester.tap(_key('compose-computer-c3'));
    await _wait(tester);
    expect(_key('compose-computer-c3'), findsOneWidget);
    await tester.tap(_key('compose-computer-c2'));
    await _wait(tester);
    expect(find.descendant(of: _key('compose-computer'), matching: find.text('Tower')), findsOneWidget);
    await tester.tap(_key('compose-model'));
    await _wait(tester);
    expect(behind.done.last['on'], 'c2');
    await tester.tap(_key('model-done'));
    await _wait(tester);
    await tester.enterText(find.byType(TextField).last, 'Try it on Windows');
    await _wait(tester, 2);
    await tester.tap(_key('compose-send'));
    await _wait(tester, 12);
    expect([for (final one in behind.done.where((one) => one['action'] != 'models')) (one['action'], one['on'])], [('create', 'c2'), ('send', 'c2')]);
    expect((await SharedPreferences.getInstance()).getString('cloud_mission_computer'), 'c2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a mission begins with the agents of the computer that they choose, whoever worked in the project', (tester) async {
    final behind = _Behind()..places = [place('c1', 'Studio', engines: ['codex']), place('c2', 'Tower', engines: ['gemini', 'codex', 'claude'])];
    await _start(tester, behind.cloud);
    Finder chip(String agent) => find.descendant(of: _key('compose-model'), matching: find.text(agent));
    expect(chip('Codex'), findsOneWidget, reason: 'Studio has no other one');
    await tester.tap(_key('compose-model'));
    await _wait(tester);
    expect(_key('model-provider'), findsNothing);
    await tester.tap(_key('model-done'));
    await _wait(tester);
    await tester.tap(_key('compose-computer'));
    await _wait(tester);
    await tester.tap(_key('compose-computer-c2'));
    await _wait(tester);
    await tester.tap(_key('compose-model'));
    await _wait(tester);
    Finder agent(String name) => find.descendant(of: _key('model-provider'), matching: find.text(name));
    expect([agent('Claude').evaluate().length, agent('Codex').evaluate().length, agent('Gemini').evaluate().length], [1, 1, 0]);
    await tester.tap(agent('Claude'));
    await _wait(tester);
    await tester.tap(_key('model-done'));
    await _wait(tester);
    expect(chip('Claude'), findsOneWidget);
    // Back to the one that does not have it.
    await tester.tap(_key('compose-computer'));
    await _wait(tester);
    await tester.tap(_key('compose-computer-c1'));
    await _wait(tester);
    expect(chip('Codex'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Try it there');
    await _wait(tester, 2);
    await tester.tap(_key('compose-send'));
    await _wait(tester, 12);
    final created = behind.done.firstWhere((one) => one['action'] == 'create');
    expect((created['on'], created['provider']), ('c1', 'codex'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the plans of a project are the ones of the computer where a mission would begin, which is said', (tester) async {
    final behind = _Behind()
      ..places = [place('c1', 'Studio'), place('c2', 'Tower')]
      ..plans = {
        'c1': [{'provider': 'claude', 'availability': 'available', 'freshness': 'fresh', 'windows': [{'id': 'seven_day', 'label': 'weekly', 'usedPct': 12}]}],
        'c2': [
          {'provider': 'claude', 'availability': 'signed-out', 'freshness': 'unknown', 'windows': const [], 'issue': {'code': 'signed-out', 'retryable': false}},
          {'provider': 'codex', 'availability': 'available', 'freshness': 'fresh', 'windows': [{'id': 'codex:secondary', 'label': 'weekly', 'usedPct': 34}]},
        ],
      };
    SharedPreferences.setMockInitialValues({'cloud_mission_computer': 'c2'});
    await _start(tester, behind.cloud);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(_key('menu-project-p-shop'));
    await _wait(tester);
    final asked = behind.cloud.frames.where((frame) => frame['path'] == '/v1/mcp/specrails_insights').map((frame) => ((frame['body'] as Map)['action'], (frame['body'] as Map)['on'])).where((one) => one.$1 != 'spend');
    expect(asked, [('usage', 'c2'), ('quota', 'c2')]);
    await tester.tap(_key('ai-quotas').hitTestable().first);
    await _wait(tester);
    Finder inSheet(String text) => find.descendant(of: find.byType(BottomSheet), matching: find.text(text));
    expect(find.descendant(of: _key('ai-quotas-computer'), matching: find.text('Tower')), findsOneWidget);
    expect(inSheet('34%'), findsOneWidget);
    expect(inSheet('Not signed in on that computer, or the session has expired.'), findsOneWidget);
    expect(inSheet('No data'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a computer that has gone silent says so by its plans, unless the phone knows better', (tester) async {
    String ago(Duration time) => DateTime.now().subtract(time).toUtc().toIso8601String();
    const silence = Duration(hours: 50);
    final behind = _Behind()
      ..places = [{...place('c1', 'Studio'), 'lastSeenAt': ago(silence)}]
      ..plans = {
        'c1': [{'provider': 'claude', 'availability': 'available', 'freshness': 'stale', 'observedAt': ago(silence), 'windows': [{'id': 'seven_day', 'label': 'weekly', 'usedPct': 12}]}],
      };
    final app = await _start(tester, behind.cloud);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(_key('menu-project-p-shop'));
    await _wait(tester);
    await tester.tap(_key('ai-quotas').hitTestable().first);
    await _wait(tester);
    Finder computer(String text) => find.descendant(of: _key('ai-quotas-computer'), matching: find.text(text));
    expect(computer('Studio · Not answering'), findsOneWidget);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.textContaining('Data from ')), findsOneWidget);
    expect(find.text('Out of date'), findsNothing);
    // On a direct line with it, it answers whatever the cloud last heard.
    behind.cloud.say(FakeCloud.inside({'live': ['c1']}));
    await _wait(tester);
    expect(computer('Studio'), findsOneWidget);
    // Without the cloud it is the phone that hears nothing.
    behind.cloud.say(FakeCloud.inside({'offline': true}));
    await _wait(tester);
    expect(computer('Studio'), findsOneWidget);
    behind.cloud.say(FakeCloud.inside());
    await _wait(tester);
    expect(computer('Studio · Not answering'), findsOneWidget);
    // It is back: a reading of the places tells it.
    behind.places = [place('c1', 'Studio')];
    app.invalidate(missionPlacesProvider);
    await _wait(tester);
    expect(computer('Studio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a computer whose letters are not compared says it, and they are compared from there', (tester) async {
    final behind = _Behind()..places = [place('c1', 'Studio'), {...place('c2', 'Laptop'), 'compared': false}];
    await _start(tester, behind.cloud);
    await tester.tap(_key('compose-computer'));
    await _wait(tester);
    await tester.tap(_key('compose-computer-c2'));
    await _wait(tester);
    expect(_key('order-compare-c2'), findsOneWidget, reason: 'it cannot be chosen yet');
    // It is compared: the same sheet lets them choose it.
    behind.places = [place('c1', 'Studio'), place('c2', 'Laptop')];
    ProviderScope.containerOf(tester.element(_key('order-compare-c2'))).invalidate(missionPlacesProvider);
    await _wait(tester);
    expect(_key('order-compare-c2'), findsNothing);
    await tester.tap(_key('compose-computer-c2'));
    await _wait(tester);
    expect(find.descendant(of: _key('compose-computer'), matching: find.text('Laptop')), findsOneWidget);
  });

  Future<void> mission(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(Navigator).last)).push(MaterialPageRoute<void>(builder: (_) => const MissionsScreen(projectId: 'p-shop', projectName: 'Shop', initialMissionId: 'm-export', detailOnly: true, asPage: true)));
    await _wait(tester, 14);
    await tester.tap(find.text('Export the customer list as CSV').first);
    await _wait(tester);
    await tester.tap(_key('info-computer'));
    await _wait(tester);
  }

  Future<void> choose(WidgetTester tester, String id) async {
    await tester.tap(_key('computer-select'));
    await _wait(tester);
    await tester.tap(_key('computer-option-$id'));
    await _wait(tester);
  }

  testWidgets('from the title of a mission its computer and its model are chosen, and it goes on there', (tester) async {
    final behind = _Behind()..places = [place('c1', 'Studio'), place('c2', 'Tower')];
    await _start(tester, behind.cloud);
    await mission(tester);
    expect((_key('computer-select').evaluate().length, _key('model-select').evaluate().length), (1, 1));
    await choose(tester, 'c2');
    expect(behind.done.last['on'], 'c2', reason: 'the models are the ones of the computer that is chosen');
    await tester.tap(_key('model-done'));
    await _wait(tester, 12);
    final moved = behind.done.firstWhere((one) => one['action'] == 'profiles');
    expect((moved['ref'], moved['on'], (moved['options'] as Map)['op']), ('mission:m-export', 'c2', 'continue_mission'));
    expect(behind.done.where((one) => one['action'] == 'update').map((one) => one['on']), everyElement('c2'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a mission that goes to a computer without its agent goes on with one that it has', (tester) async {
    final behind = _Behind()..places = [place('c1', 'Studio', engines: ['claude', 'codex']), place('c2', 'Tower', engines: ['codex'])];
    await _start(tester, behind.cloud);
    await mission(tester);
    expect(_key('model-provider'), findsOneWidget);
    await choose(tester, 'c2');
    expect(_key('model-provider'), findsNothing);
    expect((behind.done.last['on'], behind.done.last['provider']), ('c2', 'codex'));
    await tester.tap(_key('model-done'));
    await _wait(tester, 12);
    final changed = behind.done.lastWhere((one) => one['action'] == 'update');
    expect((changed['on'], changed['provider'], changed['model']), ('c2', 'codex', 'default'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('it asks only what that computer asks, and the yes goes to it', (tester) async {
    final behind = _Behind()..places = [place('c1', 'Studio'), place('c2', 'Tower')]..asksFirst = true;
    await _start(tester, behind.cloud);
    await mission(tester);
    await choose(tester, 'c2');
    await tester.tap(_key('model-done'));
    await _wait(tester, 12);
    expect(find.textContaining('Its agent stops there.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Continue').evaluate().isEmpty ? find.byType(FilledButton).last : find.widgetWithText(FilledButton, 'Continue'));
    await _wait(tester, 12);
    expect([for (final one in behind.done.where((one) => one['action'] == 'profiles')) (one['on'], one['confirm'])], [('c2', null), ('c2', 't1')]);
  });

  testWidgets('a mission begins from the first screen with its first message', (tester) async {
    final behind = _Behind();
    await _start(tester, behind.cloud);
    expect(_key('cloud-home'), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'A list of what is missing');
    await _wait(tester, 2);
    await tester.tap(_key('compose-send'));
    await _wait(tester, 12);
    expect([for (final one in behind.done) (one['action'], one['project'] ?? one['ref'], one['message'])], [('create', 'p-shop', null), ('send', 'mission:m-export', 'A list of what is missing')]);
  });
}
