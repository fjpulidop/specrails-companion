import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/data/cloud/cloud_order_providers.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/providers.dart';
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

  /// What was done, as it was asked.
  final done = <Json>[];

  ({int status, Object? json})? _answer(Json frame) {
    if (frame['path'] == '/v1/capabilities') {
      final usual = cloud.usual(frame), json = Json.from(usual.json as Map), features = Json.from(json['features'] as Map);
      return (status: 200, json: {...json, 'features': {...features, if (acts) ...{'calls': true, 'mcp': {...features['mcp'] as Map, ..._hands}}}});
    }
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
