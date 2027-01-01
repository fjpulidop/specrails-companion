import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
// The picker itself is not a dependency of the app: only the tests take its place.
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/data/cloud/cloud_order_providers.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/board/specs_zone.dart';
import 'package:specrails_companion/features/cloud/cloud_settings.dart';
import 'package:specrails_companion/features/cloud/order_status.dart';
import 'package:specrails_companion/features/inbox/inbox_screen.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';
import 'package:specrails_companion/features/settings/settings_screen.dart';
import 'package:specrails_companion/features/specs/spec_chain.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/specs/spec_ui.dart';
import 'package:specrails_companion/features/welcome/welcome_flow.dart';
import 'package:specrails_companion/main.dart';
import 'package:specrails_companion/widgets/action_dock.dart';

import '../support/said_twice.dart';
import 'fake_cloud.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _wait(WidgetTester tester, [int times = 8]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

FakeCloud _cloud([Map<String, dynamic> state = const {}]) => FakeCloud(state: FakeCloud.inside(state), carries: true);

Future<ProviderContainer> _start(WidgetTester tester, FakeCloud cloud, {String answer = '', DesktopConnection? desktop, Size size = const Size(390, 844), String language = 'en', Brightness brightness = Brightness.light}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  FlutterSecureStorage.setMockInitialValues({if (desktop != null) 'specrails-companion.desktop': jsonEncode(desktop.toJson())});
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cloudHostProvider.overrideWithValue(cloud),
      cloudAnswerProvider.overrideWithValue(answer),
      cloudOfferedProvider.overrideWithValue(true),
      initialLanguageProvider.overrideWithValue(language),
      reconnectControllerProvider.overrideWithValue(null),
    ],
    child: const CompanionApp(),
  ));
  await _wait(tester, 14);
  return ProviderScope.containerOf(tester.element(find.byType(SplashGate)));
}

Future<void> _spec(WidgetTester tester, int id) async {
  openSpecScreen(tester.element(_key('cloud-home')), projectId: 'p-shop', specId: id);
  await _wait(tester);
}

/// [fromList]: over the list of the project, which opens it by itself on a phone.
Future<void> _mission(WidgetTester tester, String id, {bool fromList = false}) async {
  final screen = MissionsScreen(projectId: 'p-shop', projectName: 'Shop', initialMissionId: id, detailOnly: !fromList, asPage: !fromList);
  Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => fromList ? Scaffold(body: screen) : screen));
  await _wait(tester, 12);
}

Future<void> _chain(WidgetTester tester) async {
  openChainScreen(tester.element(_key('cloud-home')), projectId: 'p-shop', chainId: 'K1');
  await _wait(tester);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await _wait(tester);
}

/// Says yes in the dialog that asks.
Future<void> _yes(WidgetTester tester) => _tap(tester, find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));

bool _on(WidgetTester tester, String key) => tester.widget<SpecButton>(_key(key)).onPressed != null;

const _photo = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

class _Photos extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) async =>
      XFile.fromData(base64Decode(_photo), name: 'shop.png', path: 'shop.png');
}

void main() {
  // What fits is measured with letters as wide as a phone's, and not with the square ones of the tests.
  setUpAll(() => (FontLoader('Roboto')..addFont(rootBundle.load('assets/fonts/inter/Inter-Regular.ttf'))).load());

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('a Spec another computer builds', () {
    testWidgets('a proposed change is answered there, once, and says where it goes and how it went', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 3);
      expect(_key('spec-task-A1'), findsOneWidget);
      expect(find.textContaining('Ten thousand rows'), findsOneWidget);
      expect(find.descendant(of: _key('spec-task-A1'), matching: find.text('It goes to Studio.')), findsOneWidget);
      expect(_key('cloud-reading-note'), findsNothing);
      // It is not only read here any more.
      expect(find.descendant(of: _key('spec-elsewhere'), matching: find.text('It is on Studio.')), findsOneWidget);
      expect(cloud.sent, isEmpty);
      await tester.ensureVisible(_key('spec-amendment-accept-A1'));
      await tester.tap(_key('spec-amendment-accept-A1'));
      await tester.tap(_key('spec-amendment-accept-A1'), warnIfMissed: false);
      await _wait(tester);
      expect(cloud.sent.single, {'to': 'c1', 'project': 'p-shop', 'kind': 'spec.answer', 'item': 'spec/3', 'seen': 'seen-A1', 'change': 'A1', 'accept': true});
      // Under way: it is said, and there is no second button for it nor another place to go.
      expect(_key('order-state-waiting'), findsOneWidget);
      expect(find.textContaining('Waiting for Studio since'), findsOneWidget);
      expect(_key('spec-amendment-accept-A1'), findsNothing);
      expect(_key('spec-task-desktop-only'), findsNothing);
      expect(_key('order-note'), findsNothing);
      cloud.moves('o1', {'state': 'running'});
      await _wait(tester);
      expect(find.text('Studio is on it.'), findsOneWidget);
      expect(_key('order-cancel-o1'), findsNothing);
      cloud.moves('o1', {'state': 'done'});
      await _wait(tester);
      expect(find.text('Done. The change is on its way.'), findsOneWidget);
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await _wait(tester);
      expect(_key('order-rows'), findsNothing);
      expect(cloud.sent, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('stopping it asks once and names the computer; no is no', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 3);
      await _tap(tester, _key('order-stop'));
      expect(find.text('Stop building it on Studio?'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Cancel')));
      await _wait(tester);
      expect(cloud.sent, isEmpty);
      await _tap(tester, _key('order-stop'));
      await _yes(tester);
      expect(cloud.sent.single['kind'], 'spec.stop');
      expect(_key('order-stop'), findsNothing);
      expect(_key('order-state-waiting'), findsOneWidget);
    });

    testWidgets('discarding says what it does and where it goes', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 3);
      await _tap(tester, _key('spec-panel-more'));
      await _tap(tester, _key('spec-more-discard'));
      expect(find.textContaining('you can restore it. It goes to Studio.'), findsOneWidget);
      expect(cloud.sent, isEmpty);
      await _yes(tester);
      expect(cloud.sent.single, {'to': 'c1', 'project': 'p-shop', 'kind': 'spec.discard', 'item': 'spec/3', 'seen': 'seen-3'});
    });

    testWidgets('delivering with findings names each one, and lets through those and no other', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 8);
      expect(find.textContaining('rounded before the taxes'), findsOneWidget);
      await _tap(tester, _key('spec-deliver-findings'));
      final dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: find.textContaining('F1')), findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.textContaining('a customer has no address')), findsOneWidget);
      expect(cloud.sent, isEmpty);
      await _yes(tester);
      expect(cloud.sent.single, {'to': 'c1', 'project': 'p-shop', 'kind': 'spec.deliver', 'item': 'spec/8', 'seen': 'seen-8-deliver', 'acceptFindings': ['F1', 'F2']});
    });

    testWidgets('a delivery that only waits for a word goes with no findings', (tester) async {
      final cloud = _cloud();
      cloud.abouts['spec/8']!['can'] = [{'kind': 'spec.deliver', 'seen': 's', 'waits': 'word', 'findings': <Object>[]}];
      await _start(tester, cloud);
      await _spec(tester, 8);
      await _tap(tester, _key('spec-deliver'));
      expect(cloud.sent.single['acceptFindings'], isEmpty);
    });

    testWidgets('what it refuses is said in words, with the words of that computer apart and as plain text', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud, size: const Size(320, 568));
      await _spec(tester, 3);
      await _tap(tester, _key('spec-amendment-reject-A1'));
      final long = 'https://example.com/${'a' * 900} \u202Etxt';
      cloud.moves('o1', {'state': 'refused', 'code': 'solar_storm', 'detail': long});
      await _wait(tester);
      expect(find.text('It was not done, for a reason this app does not know. Look at it on Studio.'), findsOneWidget);
      expect(find.textContaining('solar_storm'), findsNothing);
      expect(_key('order-detail'), findsOneWidget);
      expect(find.text('What Studio said'), findsOneWidget);
      expect(find.descendant(of: _key('order-detail'), matching: find.byType(InkWell)), findsNothing);
      expect(find.descendant(of: _key('order-detail'), matching: find.byType(SelectableText)), findsNothing);
      // It can be asked again, by the person; and what happened, put away.
      expect(_key('spec-amendment-reject-A1'), findsOneWidget);
      expect(cloud.sent, hasLength(1));
      await _tap(tester, _key('order-away-o1'));
      expect(_key('order-o1'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('what could not be asked is told also when its screen was left', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 3);
      final leaves = Completer<void>();
      cloud.holdsBack = (frame) => frame['method'] == 'POST' ? leaves.future : null;
      cloud.answer = (frame) => frame['method'] == 'POST' && frame['path'] == '/v1/orders' ? (status: 409, json: {'error': 'changed'}) : null;
      await _tap(tester, _key('spec-amendment-accept-A1'));
      Navigator.of(tester.element(find.byType(SpecScreen))).pop();
      await _wait(tester);
      leaves.complete();
      await _wait(tester);
      expect(tester.widget<Text>(_key('order-refusal')).data, startsWith('It is no longer as you saw it'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('what could not be asked is told, the thing is read again, and nothing goes by itself', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 3);
      // It changed there a moment before the tap.
      cloud.abouts['spec/3']!['can'] = [{'kind': 'spec.answer', 'seen': 'seen-new', 'change': {'id': 'A1', 'what': 'change', 'criterion': 'C3', 'after': 'Twenty thousand rows.', 'reason': 'Bigger.'}}];
      await _tap(tester, _key('spec-amendment-accept-A1'));
      expect(cloud.sent, isEmpty);
      expect(tester.widget<Text>(_key('order-refusal')).data, 'It is no longer as you saw it, so nothing was done. Look at it again, and ask again if you still want it.');
      expect(find.textContaining('Twenty thousand rows.'), findsOneWidget);
      await _wait(tester, 40);
      expect(cloud.sent, isEmpty);
      expect(cloud.frames.where((frame) => frame['method'] == 'POST' && frame['path'] == '/v1/orders'), hasLength(1));
      await _tap(tester, find.descendant(of: find.byType(SnackBar), matching: find.byIcon(Icons.close)));
      // Without connection nothing is kept for later.
      cloud.now = FakeCloud.inside({'offline': true});
      await _tap(tester, _key('spec-amendment-accept-A1'));
      expect(tester.widget<Text>(_key('order-refusal')).data, startsWith('There is no connection, so nothing was asked.'));
      cloud.say(FakeCloud.inside());
      await _wait(tester, 40);
      expect(cloud.sent, isEmpty);
    });

    testWidgets('one that waits can be cancelled, and one that had begun says so', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 3);
      await _tap(tester, _key('spec-amendment-accept-A1'));
      cloud.orders.first['state'] = 'running';
      await _tap(tester, _key('order-cancel-o1'));
      expect(find.text('Studio had already begun: it could not be cancelled.'), findsOneWidget);
      await _tap(tester, find.descendant(of: find.byType(SnackBar), matching: find.byIcon(Icons.close)));
      cloud.moves('o1', {'state': 'waiting'});
      await _wait(tester);
      await _tap(tester, _key('order-cancel-o1'));
      expect(cloud.orders.first['state'], 'cancelled');
      expect(_key('order-o1'), findsNothing);
      expect(_key('spec-amendment-accept-A1'), findsOneWidget);
    });
  });

  group('exactly what is offered', () {
    testWidgets('nothing offered is no button, and says why', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      cloud.abouts['spec/7']!['at'] = cloud.abouts['spec/5']!['at'];
      for (final (id, note) in [(5, 'order-note-unagreed'), (6, 'order-note'), (7, 'order-note-not_compared')]) {
        await _spec(tester, id);
        expect(_key(note), findsOneWidget, reason: '$id');
        for (final key in ['order-start', 'order-stop', 'order-discard', 'spec-panel-more', 'dock-edit']) {
          expect(_key(key), findsNothing, reason: '$id $key');
        }
        Navigator.of(tester.element(find.byType(SpecScreen))).pop();
        await _wait(tester);
      }
    });

    testWidgets('what can be pressed of a Spec is at the foot of its screen, with how it goes, and so is why an Intent is only read', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud, size: const Size(390, 640));
      // In sight without going down, there once, and with a third of the screen at least for the Spec.
      void isAtTheFoot(String key) {
        expect([_key(key).evaluate().length, tester.getRect(_key(key)).bottom <= 640, find.descendant(of: find.byType(ListView), matching: _key(key)).evaluate()], [1, true, isEmpty], reason: key);
        expect(tester.getSize(_key('spec-screen')).height, greaterThan(640 / 3), reason: key);
      }

      await _spec(tester, 5);
      isAtTheFoot('order-note-unagreed');
      Navigator.of(tester.element(find.byType(SpecScreen))).pop();
      await _wait(tester);
      await _spec(tester, 4);
      isAtTheFoot('order-start');
      await _tap(tester, _key('order-start'));
      await _tap(tester, _key('order-place-c6'));
      await _tap(tester, _key('order-launch-confirm'));
      expect(_key('order-start'), findsNothing);
      isAtTheFoot('order-rows');
      expect(find.text('One of your computers can build it alone. You choose which.'), findsNothing);
      // What came of it stays there, and it can be asked again.
      cloud.moves(cloud.orders.firstWhere((order) => order['kind'] == 'spec.start')['id'] as String, {'state': 'refused', 'code': 'fetch'});
      await _wait(tester);
      isAtTheFoot('order-rows');
      isAtTheFoot('order-start');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plan that nobody has agreed to says where that is done', (tester) async {
      final cloud = _cloud()..abouts['chain/K1']!['can'] = <Object>[];
      cloud.answer = (frame) {
        final told = jsonEncode(cloud.usual(frame).json);
        return told.contains('"standing":"ready"') ? (status: 200, json: jsonDecode(told.replaceAll('"standing":"ready"', '"standing":"plan"').replaceFirst('"state":"saved"', '"state":"intent"'))) : null;
      };
      await _start(tester, cloud);
      await _chain(tester);
      expect(_key('order-note-unagreed'), findsOneWidget);
      expect(_key('order-note'), findsNothing);
      expect(find.descendant(of: _key('chain-screen'), matching: _key('order-note-unagreed')), findsNothing);
    });

    testWidgets('what was delivered says at the foot of its screen where it is merged', (tester) async {
      final cloud = _cloud()..abouts['chain/K1']!['can'] = <Object>[];
      await _start(tester, cloud, size: const Size(390, 640));
      const says = 'To merge it, use the computer that delivered it or connect this phone directly to it.';
      void isAtTheFoot() {
        expect([find.text(says).evaluate().length, tester.getRect(_key('order-note-merge')).bottom <= 640, find.descendant(of: find.byType(ListView), matching: _key('order-note-merge')).evaluate(), _key('order-note').evaluate()], [1, true, isEmpty, isEmpty]);
        expect(tester.getSize(_key('order-note-merge')).height, lessThan(140));
      }

      await _spec(tester, 1);
      isAtTheFoot();
      expect(_key('spec-pull-request-0'), findsOneWidget);
      Navigator.of(tester.element(find.byType(SpecScreen))).pop();
      await _wait(tester);
      // One of a chain at work goes in with it, and the chain once all of it is done.
      var chain = '"standing":"working"';
      cloud.answer = (frame) {
        final told = jsonEncode(cloud.usual(frame).json);
        return told.contains('"standing":"ready"') ? (status: 200, json: jsonDecode(told.replaceAll('"state":"draft","standing":"ready"', '"state":"running",$chain').replaceFirst('"id":6,', '"id":1,').replaceAll('"state":"saved"', '"state":"delivered"'))) : null;
      };
      cloud.push({'type': 'spec_chain_updated', 'projectId': 'p-shop'});
      await _wait(tester);
      await _spec(tester, 1);
      expect(_key('spec-merge-with-chain'), findsOneWidget);
      expect(_key('order-note-merge'), findsNothing);
      Navigator.of(tester.element(find.byType(SpecScreen))).pop();
      await _wait(tester);
      await _chain(tester);
      expect(_key('order-note-merge'), findsNothing);
      chain = '"standing":"done"';
      cloud.push({'type': 'spec_chain_updated', 'projectId': 'p-shop'});
      await _wait(tester);
      isAtTheFoot();
    });

    testWidgets('a kind of a later version draws nothing', (tester) async {
      final cloud = _cloud();
      cloud.abouts['spec/3']!['can'] = [{'kind': 'spec.rewrite', 'seen': 's'}];
      await _start(tester, cloud);
      await _spec(tester, 3);
      expect(_key('order-stop'), findsNothing);
      expect(find.descendant(of: find.byType(SpecScreen), matching: find.byType(FilledButton)), findsNothing);
      // The change is still told, without buttons.
      expect(_key('spec-task-A1'), findsOneWidget);
      expect(_key('spec-task-desktop-only'), findsOneWidget);
    });

    testWidgets('what cannot be read offers nothing, and can be read again', (tester) async {
      final cloud = _cloud()..answer = (frame) => '${frame['path']}'.startsWith('/v1/orders/about') ? (status: 500, json: null) : null;
      await _start(tester, cloud);
      await _spec(tester, 3);
      expect(_key('order-note-unread'), findsOneWidget);
      expect(_key('order-stop'), findsNothing);
      cloud.answer = null;
      await _tap(tester, _key('order-note-again'));
      expect(_key('order-stop'), findsOneWidget);
    });

    testWidgets('letters that were not compared here are offered to be, right there', (tester) async {
      final cloud = _cloud();
      cloud.abouts['spec/6']!['at'] = cloud.abouts['spec/5']!['at'];
      await _start(tester, cloud);
      await _spec(tester, 6);
      expect(find.textContaining('Laptop: Its letters have not been compared on this phone yet.'), findsOneWidget);
      await _tap(tester, _key('order-compare-c2'));
      expect(find.byType(CloudComputerScreen), findsOneWidget);
      expect(_key('cloud-letters'), findsOneWidget);
    });

    testWidgets('a paired computer is asked directly: nothing of the orders, not even a question', (tester) async {
      final cloud = _cloud();
      final app = await _start(tester, cloud, desktop: const DesktopConnection(token: 't', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd1'));
      expect(app.read(sourceProvider), DataSource.desktop);
      expect(app.read(cloudOrdersProvider), isNull);
      openSpecScreen(tester.element(find.byType(SplashGate)), projectId: 'p-shop', specId: 3);
      await _wait(tester);
      expect(_key('order-stop'), findsNothing);
      expect(cloud.asked.where((asked) => asked.startsWith('/v1/orders')), isEmpty);
    });
  });

  group('launching', () {
    testWidgets('each computer says what it is and why it cannot; nothing is asked until one is chosen, nothing launched until "Launch"', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      expect(_key('order-launch-sheet'), findsOneWidget);
      expect(find.text('Time: 4 h'), findsOneWidget);
      expect(find.text('Spend: No limit'), findsOneWidget);
      expect([...cloud.checks, ...cloud.sent], isEmpty);
      expect(find.descendant(of: _key('order-place-c1'), matching: find.text('On now')), findsOneWidget);
      expect(find.descendant(of: _key('order-place-c6'), matching: find.text('Seen 3 h ago')), findsOneWidget);
      expect(tester.widget<Text>(_key('order-place-why-c5')).data, 'This project is not open there. Open it on that computer.');
      expect(tester.widget<Text>(_key('order-place-why-c3')).data, contains('Settings > Profiles: “Accept orders from”'));
      expect(tester.widget<Text>(_key('order-place-why-c4')).data, contains('Update Specrails there.'));
      expect(tester.widget<Text>(_key('order-place-why-c2')).data, contains('letters'));
      expect(_key('order-compare-c2'), findsOneWidget);
      expect(_on(tester, 'order-launch-confirm'), isFalse);
      // One that cannot is not chosen.
      await _tap(tester, _key('order-place-c3'));
      expect(cloud.checks, isEmpty);

      await _tap(tester, _key('order-place-c1'));
      expect(cloud.checks.single, {'to': 'c1', 'project': 'p-shop', 'kind': 'check', 'item': 'spec/4'});
      expect(_key('order-check-asking'), findsOneWidget);
      expect(_on(tester, 'order-launch-confirm'), isFalse);
      cloud.moves('o1', {'state': 'done', 'check': (FakeCloud.fixture['orders'] as Map)['check']});
      await _wait(tester);
      expect(find.textContaining('Missing there: Node 24 (too old), MAIL_KEY.'), findsOneWidget);
      expect(find.text('Specs it builds with nobody present: 1 of 3.'), findsOneWidget);
      expect(_on(tester, 'order-launch-confirm'), isTrue);
      expect(cloud.sent, isEmpty);

      await tester.ensureVisible(_key('order-launch-confirm'));
      await tester.tap(_key('order-launch-confirm'));
      await tester.tap(_key('order-launch-confirm'), warnIfMissed: false);
      await _wait(tester);
      // The agent was left alone: that computer uses its own.
      expect(cloud.sent.single, {'to': 'c1', 'project': 'p-shop', 'kind': 'spec.start', 'item': 'spec/4', 'seen': 'seen-4'});
      expect(_key('order-launch-sheet'), findsNothing);
      expect(find.text('Build it'), findsOneWidget);
      expect(_key('order-start'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the only computer that can have it is chosen already, and asked what it has', (tester) async {
      final cloud = _cloud()..becomes = {'state': 'done', 'check': (FakeCloud.fixture['orders'] as Map)['check']};
      (cloud.abouts['spec/4']!['places'] as List).removeWhere((place) => (place as Map)['id'] == 'c6');
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      expect(cloud.checks.single, {'to': 'c1', 'project': 'p-shop', 'kind': 'check', 'item': 'spec/4'});
      expect([cloud.sent.length, _on(tester, 'order-launch-confirm')], [0, true]);
      await _tap(tester, _key('order-launch-confirm'));
      expect(cloud.sent.single['to'], 'c1');
    });

    testWidgets('with another agent, only what was chosen goes', (tester) async {
      final cloud = _cloud()..becomes = {'state': 'done', 'check': (FakeCloud.fixture['orders'] as Map)['check']};
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      await _tap(tester, _key('order-place-c1'));
      await _tap(tester, _key('order-model'));
      await tester.tap(_key('order-model-sonnet').last);
      await _wait(tester);
      await _tap(tester, _key('order-launch-confirm'));
      expect(cloud.sent.single['engine'], {'provider': 'claude', 'model': 'sonnet'});
    });

    testWidgets('a computer with no agent, or without the Spec yet, does not launch; it can be asked again', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      for (final (over, words) in [({'agents': <Object>[]}, 'No agent can work there now.'), ({'item': 'missing'}, 'It has not reached that computer yet.')]) {
        cloud.becomes = {'state': 'done', 'check': {...(FakeCloud.fixture['orders'] as Map)['check'] as Map, ...over}};
        await _tap(tester, _key(cloud.checks.isEmpty ? 'order-place-c1' : 'order-check-again'));
        expect(find.textContaining(words), findsOneWidget);
        expect(_on(tester, 'order-launch-confirm'), isFalse);
      }
      cloud.becomes = {'state': 'refused', 'code': 'project_closed'};
      await _tap(tester, _key('order-check-again'));
      expect(find.textContaining('This project is not open on Studio.'), findsOneWidget);
      expect(_on(tester, 'order-launch-confirm'), isFalse);
      expect(cloud.sent, isEmpty);
    });

    testWidgets('the agent on screen is the one that goes when that computer cannot use its own', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      await _tap(tester, _key('order-place-c1'));
      cloud.moves('o1', {'state': 'done', 'check': {'item': 'free', 'missing': <String, Object>{}, 'agents': [{'id': 'codex', 'name': 'Codex', 'usual': false}, {'id': 'claude', 'name': 'Claude Code', 'usual': false}], 'places': {'total': 2, 'taken': 0}}});
      await _wait(tester);
      expect(find.descendant(of: _key('order-agent'), matching: find.text('Codex')), findsOneWidget);
      await _tap(tester, _key('order-launch-confirm'));
      expect(cloud.sent.single['engine'], {'provider': 'codex'});
    });

    testWidgets('one that is not there can still be asked, knowing what happens; another choice takes the question back', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 2);
      await _tap(tester, _key('order-start'));
      expect(find.text(r'Spend: $5.00'), findsOneWidget);
      await _tap(tester, _key('order-place-c6'));
      expect(_key('order-check-silent'), findsOneWidget);
      expect(find.textContaining('it starts when that computer is back, if that is within the next hour'), findsOneWidget);
      // Studio had it: what happens to what it did is said.
      expect(tester.widget<Text>(_key('order-takes-over')).data, startsWith('Studio stops building it'));
      expect(_on(tester, 'order-launch-confirm'), isTrue);
      await _tap(tester, _key('order-place-c1'));
      expect(cloud.orders.where((order) => (order['to'] as Map)['id'] == 'c6').single['state'], 'cancelled');
      expect(_key('order-takes-over'), findsNothing);
      expect(_on(tester, 'order-launch-confirm'), isFalse);
      await _tap(tester, _key('order-place-c6'));
      await _tap(tester, _key('order-launch-confirm'));
      expect(cloud.sent.single, {'to': 'c6', 'project': 'p-shop', 'kind': 'spec.start', 'item': 'spec/2', 'seen': 'seen-2', 'from': 'c1'});
    });

    testWidgets('one that is there and does not answer: it is said, and asked about once', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      await _tap(tester, _key('order-place-c1'));
      await _wait(tester, 460);
      expect(cloud.asked.where((asked) => asked == '/v1/orders/o1'), hasLength(1));
      expect(_key('order-check-silent'), findsOneWidget);
      expect(_key('order-check-again'), findsOneWidget);
      expect(_on(tester, 'order-launch-confirm'), isTrue);
    });

    testWidgets('closing it takes its question back and launches nothing', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      await _tap(tester, _key('order-place-c1'));
      Navigator.of(tester.element(_key('order-launch-sheet'))).pop();
      await _wait(tester);
      expect(cloud.orders.single['state'], 'cancelled');
      expect(cloud.sent, isEmpty);
      // It is not one of the things the person asked for.
      expect(_key('order-rows'), findsNothing);
    });

    testWidgets('what changes behind the sheet has to be looked at again', (tester) async {
      final cloud = _cloud()..becomes = {'state': 'done', 'check': (FakeCloud.fixture['orders'] as Map)['check']};
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      await _tap(tester, _key('order-place-c1'));
      expect(_on(tester, 'order-launch-confirm'), isTrue);
      cloud.abouts['spec/4']!['can'] = [{'kind': 'spec.start', 'seen': 'seen-new', 'rules': <String, Object>{}}];
      cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop'});
      await _wait(tester);
      expect(_key('order-launch-moved'), findsOneWidget);
      expect(_on(tester, 'order-launch-confirm'), isFalse);
      expect(cloud.sent, isEmpty);
    });

    testWidgets('a refusal of the launch stays in the sheet, which stays open', (tester) async {
      final cloud = _cloud()..becomes = {'state': 'done', 'check': (FakeCloud.fixture['orders'] as Map)['check']};
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      await _tap(tester, _key('order-place-c1'));
      cloud.answer = (frame) => frame['path'] == '/v1/orders' && frame['method'] == 'POST' ? (status: 429, json: {'error': 'too_many_orders'}) : null;
      await _tap(tester, _key('order-launch-confirm'));
      expect(tester.widget<Text>(_key('order-launch-failure')).data, startsWith('Too many things are waiting for your computers.'));
      expect(_on(tester, 'order-launch-confirm'), isTrue);
    });

    testWidgets('a cloud that asks to be left alone: what a computer has is asked again by the person, and launched then', (tester) async {
      final cloud = _cloud()..becomes = {'state': 'done', 'check': (FakeCloud.fixture['orders'] as Map)['check']};
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      cloud.answer = (frame) => frame['path'] == '/v1/orders' && frame['method'] == 'POST' ? (status: 429, json: {'error': 'slow_down'}) : null;
      await _tap(tester, _key('order-place-c1'));
      expect(tester.widget<Text>(_key('order-check-refused')).data, 'Too much has been asked of the cloud in a short time, so this was not sent. Ask again in a moment.');
      expect(_on(tester, 'order-launch-confirm'), isFalse);
      cloud.answer = null;
      await _tap(tester, _key('order-check-again'));
      expect(_on(tester, 'order-launch-confirm'), isTrue);
      expect(cloud.sent, isEmpty);
    });

    testWidgets('a chain: the same sheet, and holding it asks nothing else', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _chain(tester);
      await _tap(tester, _key('order-chain-launch-K1'));
      expect(_key('order-limits'), findsNothing);
      await _tap(tester, _key('order-place-c6'));
      await _tap(tester, _key('order-launch-confirm'));
      expect(cloud.sent.single, {'to': 'c6', 'project': 'p-shop', 'kind': 'chain.launch', 'item': 'chain/K1', 'seen': 'seen-K1'});
      expect(_key('order-state-waiting'), findsOneWidget);
      expect(_key('order-chain-launch-K1'), findsNothing);
      cloud.abouts['chain/K1']!
        ..['at'] = cloud.abouts['spec/3']!['at']
        ..['can'] = [{'kind': 'chain.hold', 'seen': 'seen-running'}];
      cloud.moves('o2', {'state': 'done'});
      cloud.push({'type': 'spec_chain_updated', 'projectId': 'p-shop'});
      await _wait(tester);
      expect(find.text('It goes to Studio.'), findsOneWidget);
      await _tap(tester, _key('order-chain-hold-K1'));
      expect(cloud.sent.last, {'to': 'c1', 'project': 'p-shop', 'kind': 'chain.hold', 'item': 'chain/K1', 'seen': 'seen-running'});
      expect(tester.takeException(), isNull);
    });

    testWidgets('a computer that takes the whole chain says which Specs come', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _spec(tester, 4);
      await _tap(tester, _key('order-start'));
      await _tap(tester, _key('order-place-c6'));
      await _tap(tester, _key('order-launch-confirm'));
      cloud.moves('o2', {'state': 'refused', 'code': 'more_comes', 'comes': [{'spec': 6, 'title': 'Filter customers by city'}, {'spec': 7, 'title': 'Filter customers by last order'}]});
      await _wait(tester);
      expect(find.textContaining('It goes with its whole chain.'), findsOneWidget);
      expect(find.text('#6 · Filter customers by city'), findsOneWidget);
    });
  });

  group('a mission another computer has', () {
    testWidgets('a message goes to its agent once, stays until it left, and its box names the computer', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      expect(find.text('Message for its agent on Studio'), findsOneWidget);
      expect(_key('cloud-reading-note'), findsNothing);
      await tester.enterText(_key('mission-composer'), '  Also the phone, please.  ');
      await tester.pump();
      cloud.answer = (frame) => frame['method'] == 'POST' && frame['path'] == '/v1/orders' ? (status: 503, json: {'error': 'offline'}) : null;
      await _tap(tester, _key('mission-send'));
      expect(tester.widget<Text>(_key('order-refusal')).data, startsWith('There is no connection'));
      expect(tester.widget<TextField>(_key('mission-composer')).controller!.text, '  Also the phone, please.  ');
      cloud.answer = null;
      await _wait(tester, 30);
      expect(cloud.sent, isEmpty);
      await tester.tap(_key('mission-send'));
      await tester.tap(_key('mission-send'), warnIfMissed: false);
      await _wait(tester);
      expect(cloud.sent.single, {'to': 'c1', 'project': 'p-shop', 'kind': 'mission.send', 'item': 'mission/m-export', 'seen': '3', 'text': 'Also the phone, please.'});
      expect(tester.widget<TextField>(_key('mission-composer')).controller!.text, isEmpty);
      expect(find.text('“Also the phone, please.”'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pictures go with a message, as many as its computer takes, and only with words', (tester) async {
      final picker = ImagePickerPlatform.instance;
      addTearDown(() => ImagePickerPlatform.instance = picker);
      ImagePickerPlatform.instance = _Photos();
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      Future<void> attach() async {
        await _tap(tester, _key('mission-attach'));
        expect(_key('attach-file'), findsNothing);
        await _tap(tester, _key('attach-photos'));
        await _wait(tester);
      }

      await attach();
      await attach();
      expect(_key('remove-attachment-cloud:1'), findsOneWidget);
      await _tap(tester, _key('mission-attach'));
      expect(_key('attach-photos'), findsNothing, reason: 'no more than two');
      await _tap(tester, _key('mission-send'));
      expect(cloud.sent, isEmpty);
      await _tap(tester, _key('remove-attachment-cloud:1'));
      await tester.enterText(_key('mission-composer'), 'Like this.');
      await tester.pump();
      await _tap(tester, _key('mission-send'));
      expect(cloud.sent.single['text'], 'Like this.');
      expect(cloud.sent.single['pictures'], [{'name': 'shop.png', 'base64': _photo}]);
      expect(_key('pending-attachments'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a message that did not arrive goes back to its box: refused, or taken back', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      String box() => tester.widget<TextField>(_key('mission-composer')).controller!.text;
      Future<void> write(String text) async {
        await tester.enterText(_key('mission-composer'), text);
        await tester.pump();
        await _tap(tester, _key('mission-send'));
        expect(box(), isEmpty);
      }

      await write('First.');
      cloud.moves('o1', {'state': 'expired'});
      await _wait(tester);
      expect(find.textContaining('Studio was not there, so nothing was done.'), findsOneWidget);
      await tester.enterText(_key('mission-composer'), 'Something else.');
      await tester.pump();
      await _tap(tester, _key('order-write-again-o1'));
      // What was being written is not lost either.
      expect(box(), 'First.\nSomething else.');
      expect(_key('order-o1'), findsNothing);
      await write('Second.');
      await _tap(tester, _key('order-cancel-o2'));
      expect(box(), 'Second.');
      expect(cloud.sent, hasLength(2));
    });

    testWidgets('a message that was delivered stays on screen until the conversation has it', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      await tester.enterText(_key('mission-composer'), 'Also the phone.');
      await tester.pump();
      await _tap(tester, _key('mission-send'));
      cloud.moves('o1', {'state': 'done'});
      await _wait(tester);
      expect(_key('order-o1'), findsNothing);
      expect(_key('sent-o1'), findsOneWidget);
      // Its agent began to work, and has not read it yet.
      cloud.push({'type': 'mission.updated', 'projectId': 'p-shop', 'conversationId': 'm-export', 'event': 'message'});
      await _wait(tester);
      expect(_key('sent-o1'), findsOneWidget);
      expect(find.text('Also the phone.'), findsOneWidget);
      cloud.answer = (frame) {
        final usual = cloud.usual(frame);
        if (usual.json case {'data': {'messages': final List messages}}) {
          final json = usual.json as Map;
          return (status: 200, json: {...json, 'data': {...json['data'] as Map, 'messages': [...messages, {'id': '4', 'role': 'user', 'content': 'Also the phone.', 'created_at': DateTime.now().toUtc().toIso8601String()}]}});
        }
        return null;
      };
      cloud.push({'type': 'mission.updated', 'projectId': 'p-shop', 'conversationId': 'm-export', 'event': 'message'});
      await _wait(tester);
      expect(_key('sent-o1'), findsNothing);
      expect(find.text('Also the phone.'), findsOneWidget);
    });

    /// The mission as its computer says it now: whether its agent works, and what was said since.
    void there(FakeCloud cloud, {bool works = false, List<(String, String)> said = const []}) {
      cloud.answer = (frame) {
        // Asking the fake twice for an order would make two.
        if ('${frame['path']}'.startsWith('/v1/orders')) return null;
        final usual = cloud.usual(frame);
        if (usual.json case {'data': {'conversation': {'id': 'm-export', 'elsewhere': final Map elsewhere}, 'messages': final List messages}}) {
          final json = usual.json as Map, data = json['data'] as Map, at = DateTime.now().toUtc().toIso8601String();
          return (
            status: 200,
            json: {
              ...json,
              'data': {
                ...data,
                'conversation': {...data['conversation'] as Map, 'elsewhere': {'name': elsewhere['name'], if (works) 'workingSince': at}},
                'messages': [...messages, for (final (index, (role, text)) in said.indexed) {'id': '${100 + index}', 'role': role, 'content': text, 'created_at': at}],
              },
            },
          );
        }
        return null;
      };
      if (cloud.options != null) cloud.push({'type': 'mission.updated', 'projectId': 'p-shop', 'conversationId': 'm-export', 'event': 'message'});
    }

    final halo = _key('composer-halo');

    testWidgets('the light goes round the message box while its agent works there, and goes when it ends', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      expect(find.textContaining('Working on Studio'), findsOneWidget);
      expect(halo, findsOneWidget);
      // Without a connection it is not known whether it still does.
      cloud.say(FakeCloud.inside({'offline': true}));
      await _wait(tester, 12);
      expect(halo, findsNothing);
      cloud.say(FakeCloud.inside());
      await _wait(tester, 12);
      expect(halo, findsOneWidget);
      there(cloud, said: [('assistant', 'It is ready.')]);
      await _wait(tester, 14);
      expect(find.text('It is ready.'), findsOneWidget);
      expect(halo, findsNothing);
      expect(cloud.sent, isEmpty);
    });

    testWidgets('asking whether to interrupt its agent goes when it ends by itself', (tester) async {
      final cloud = _cloud(), question = find.text('Interrupt its agent on Studio?');
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      await _tap(tester, _key('mission-stop'));
      there(cloud, works: true, said: [('assistant', 'I look at the list.')]);
      await _wait(tester, 14);
      expect(question, findsOneWidget);
      there(cloud, said: [('assistant', 'It is ready.')]);
      await _wait(tester, 14);
      expect(question, findsNothing);
      expect(find.text('It is ready.'), findsOneWidget);
      expect(cloud.sent, isEmpty);
    });

    testWidgets('it goes round from the moment a message is sent until its agent has answered', (tester) async {
      final cloud = _cloud();
      there(cloud);
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      expect(halo, findsNothing);
      final leaves = Completer<void>();
      cloud.holdsBack = (frame) => frame['method'] == 'POST' && frame['path'] == '/v1/orders' ? leaves.future : null;
      await tester.enterText(_key('mission-composer'), 'Also the phone.');
      await tester.pump();
      await _tap(tester, _key('mission-send'));
      expect(halo, findsOneWidget, reason: 'it is leaving');
      leaves.complete();
      await _wait(tester);
      expect(_key('order-state-waiting'), findsOneWidget);
      expect(halo, findsOneWidget);
      cloud.moves('o1', {'state': 'running'});
      await _wait(tester);
      expect(halo, findsOneWidget);
      cloud.moves('o1', {'state': 'done'});
      await _wait(tester, 14);
      expect(_key('sent-o1'), findsOneWidget);
      expect(halo, findsOneWidget, reason: 'it was delivered, and its agent has not been seen at work yet');
      // The words are here before it is known that its agent began.
      there(cloud, said: [('user', 'Also the phone.')]);
      await _wait(tester, 14);
      expect(_key('sent-o1'), findsNothing);
      expect(halo, findsOneWidget);
      there(cloud, works: true, said: [('user', 'Also the phone.')]);
      await _wait(tester, 14);
      expect(halo, findsOneWidget);
      there(cloud, said: [('user', 'Also the phone.'), ('assistant', 'It has the phone too.')]);
      await _wait(tester, 14);
      expect(find.text('It has the phone too.'), findsOneWidget);
      expect(halo, findsNothing);
      expect(cloud.sent, hasLength(1));
    });

    for (final (state, code) in [('refused', 'not_accepted'), ('failed', null), ('expired', null), ('unknown', null), ('cancelled', null)]) {
      testWidgets('it does not go on when the message ended up $state', (tester) async {
        final cloud = _cloud();
        there(cloud);
        await _start(tester, cloud);
        await _mission(tester, 'm-export');
        await tester.enterText(_key('mission-composer'), 'Also the phone.');
        await tester.pump();
        await _tap(tester, _key('mission-send'));
        expect(halo, findsOneWidget);
        cloud.moves('o1', {'state': state, 'code': ?code});
        await _wait(tester, 14);
        expect(halo, findsNothing);
      });
    }

    testWidgets('nor while the message waits for a computer that is not there', (tester) async {
      final cloud = _cloud();
      final about = cloud.abouts['mission/m-export']!;
      about['at'] = {...about['at'] as Map, 'lastSeenAt': DateTime.now().toUtc().subtract(const Duration(hours: 1)).toIso8601String()};
      there(cloud);
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      await tester.enterText(_key('mission-composer'), 'Also the phone.');
      await tester.pump();
      await _tap(tester, _key('mission-send'));
      expect(_key('order-state-waiting'), findsOneWidget);
      expect(halo, findsNothing);
    });

    testWidgets('a card that is answered sets it going too', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-prices');
      expect(halo, findsNothing);
      await _tap(tester, _key('order-answer-0'));
      expect(cloud.sent.single['kind'], 'mission.card');
      expect(halo, findsOneWidget);
      cloud.moves('o1', {'state': 'refused', 'code': 'changed'});
      await _wait(tester, 14);
      expect(halo, findsNothing);
    });

    testWidgets('what is written while a message leaves stays, without what already went', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      final leaves = Completer<void>();
      cloud.holdsBack = (frame) => frame['method'] == 'POST' && frame['path'] == '/v1/orders' ? leaves.future : null;
      await tester.enterText(_key('mission-composer'), 'First.');
      await tester.pump();
      await _tap(tester, _key('mission-send'));
      await tester.enterText(_key('mission-composer'), 'First. And second.');
      leaves.complete();
      await _wait(tester);
      expect(cloud.sent.single['text'], 'First.');
      expect(tester.widget<TextField>(_key('mission-composer')).controller!.text, 'And second.');
    });

    testWidgets('one taken back from the settings is in the box of its mission', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      await tester.enterText(_key('mission-composer'), 'Not yet.');
      await tester.pump();
      await _tap(tester, _key('mission-send'));
      Navigator.of(tester.element(find.byType(MissionsScreen))).pop();
      await _wait(tester);
      Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const OrdersScreen()));
      await _wait(tester);
      // It can be told that it did not work, in the words of what was tried.
      cloud.answer = (frame) => '${frame['path']}'.endsWith('/cancel') ? (status: 408, json: null) : null;
      await _tap(tester, _key('order-cancel-o1'));
      expect(find.textContaining('It could not be cancelled.'), findsOneWidget);
      cloud.answer = (frame) => '${frame['path']}'.endsWith('/cancel') ? (status: 503, json: {'error': 'offline'}) : null;
      await _tap(tester, _key('order-cancel-o1'));
      expect(find.textContaining('There is no connection, so it could not be cancelled.'), findsOneWidget);
      cloud.answer = (frame) => '${frame['path']}'.endsWith('/cancel') ? (status: 429, json: {'error': 'slow_down'}) : null;
      await _tap(tester, _key('order-cancel-o1'));
      expect(find.textContaining('so it could not be cancelled. Cancel it again in a moment.'), findsOneWidget);
      cloud.answer = null;
      await _tap(tester, _key('order-cancel-o1'));
      expect(_key('order-state-cancelled'), findsOneWidget);
      Navigator.of(tester.element(find.byType(OrdersScreen))).pop();
      await _wait(tester);
      await _mission(tester, 'm-export');
      expect(tester.widget<TextField>(_key('mission-composer')).controller!.text, 'Not yet.');
      expect(cloud.sent, hasLength(1));
    });

    testWidgets('why it was not asked is told in its own mission, also after looking at another one', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud, size: const Size(1100, 844));
      await _mission(tester, 'm-export', fromList: true);
      final leaves = Completer<void>();
      cloud.holdsBack = (frame) => frame['method'] == 'POST' && frame['path'] == '/v1/orders' ? leaves.future : null;
      cloud.answer = (frame) => frame['method'] == 'POST' && frame['path'] == '/v1/orders' ? (status: 429, json: {'error': 'too_many_orders'}) : null;
      await tester.enterText(_key('mission-composer'), 'Hello.');
      await tester.pump();
      await _tap(tester, _key('mission-send'));
      await _tap(tester, find.text('Prices in several currencies').first);
      leaves.complete();
      await _wait(tester);
      expect(_key('order-refusal'), findsNothing);
      await _tap(tester, find.text('Export the customer list as CSV').first);
      expect(tester.widget<Text>(_key('order-refusal')).data, startsWith('Too many things are waiting'));
      expect(tester.widget<TextField>(_key('mission-composer')).controller!.text, 'Hello.');
    });

    testWidgets('a plan that reaches outside is named, and from here it can only be turned down', (tester) async {
      final cloud = _cloud();
      cloud.abouts['mission/m-prices']!['can'] = [{'kind': 'mission.card', 'seen': 'seen-plan', 'card': '2:workspace-plan:0', 'message': '2', 'options': <String>[], 'dismiss': true}];
      await _start(tester, cloud);
      await _mission(tester, 'm-prices');
      expect(find.text('It can only be approved on Studio. From here you can reject it.'), findsOneWidget);
      expect(find.text('None of these'), findsNothing);
      await _tap(tester, _key('order-answer-dismiss'));
      expect(cloud.sent.single['answer'], 'dismiss');
    });

    testWidgets('a message that fails after its screen was closed is there on coming back, and is not sent by coming back', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      await tester.enterText(_key('mission-composer'), 'Wait for me.');
      await tester.pump();
      cloud.silent = true;
      await tester.tap(_key('mission-send'));
      await tester.pump();
      Navigator.of(tester.element(find.byType(MissionsScreen))).pop();
      cloud.silent = false;
      await _wait(tester, 470);
      final posts = cloud.frames.where((frame) => frame['method'] == 'POST' && frame['path'] == '/v1/orders').length;
      await _mission(tester, 'm-export', fromList: true);
      expect(tester.widget<TextField>(_key('mission-composer')).controller!.text, 'Wait for me.');
      expect(cloud.frames.where((frame) => frame['method'] == 'POST' && frame['path'] == '/v1/orders').length, posts);
      expect(cloud.sent, isEmpty);
    });

    testWidgets('one that is too long is said and does not go, whole', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      await tester.enterText(_key('mission-composer'), 'x' * 20001);
      await tester.pump();
      expect(tester.widget<TextField>(_key('mission-composer')).controller!.text, hasLength(20001));
      expect(_key('order-too-long'), findsOneWidget);
      await _tap(tester, _key('mission-send'));
      expect(cloud.sent, isEmpty);
      await tester.enterText(_key('mission-composer'), 'x' * 20000);
      await tester.pump();
      expect(_key('order-too-long'), findsNothing);
      await _tap(tester, _key('mission-send'));
      expect(cloud.sent, hasLength(1));
    });

    testWidgets('its agent is interrupted after asking once', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      await _tap(tester, _key('mission-stop'));
      expect(find.text('Interrupt its agent on Studio?'), findsOneWidget);
      expect(cloud.sent, isEmpty);
      await _yes(tester);
      expect(cloud.sent.single, {'to': 'c1', 'project': 'p-shop', 'kind': 'mission.stop', 'item': 'mission/m-export'});
      expect(_key('mission-stop'), findsNothing);
    });

    testWidgets('a question is answered with one of its options, or with none', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-prices');
      expect(find.text('The one of the customer'), findsOneWidget);
      await _tap(tester, _key('order-answer-1'));
      expect(cloud.sent.single, {'to': 'c1', 'project': 'p-shop', 'kind': 'mission.card', 'item': 'mission/m-prices', 'seen': 'seen-card', 'card': '2:0', 'answer': 1});
      expect(_key('order-answer-0'), findsNothing);
      cloud.moves('o1', {'state': 'refused', 'code': 'only_there'});
      await _wait(tester);
      expect(find.textContaining('it can only be answered on Studio'), findsOneWidget);
      await _tap(tester, _key('order-answer-dismiss'));
      expect(cloud.sent.last['answer'], 'dismiss');
    });

    testWidgets('its three answers are whole under who gets them, in the order and the place that they have there', (tester) async {
      final cloud = _cloud();
      (cloud.abouts['mission/m-prices']!['can'] as List).cast<Map>().firstWhere((one) => one['kind'] == 'mission.card')
        ..['options'] = ['1. The price of the shop', '2. The price of the customer', '3. The lowest of both']
        ..['dismiss'] = false;
      await _start(tester, cloud);
      await _mission(tester, 'm-prices');
      final end = tester.getRect(_key('dock-summary')).top, who = tester.getRect(_key('order-goes-to'));
      final answers = [for (var i = 0; i < 3; i++) tester.getRect(_key('order-answer-$i'))];
      expect(answers.last.bottom, lessThanOrEqualTo(end));
      expect({for (final one in answers) one.left}, hasLength(1));
      expect(who.bottom, lessThan(answers.first.top));
    });

    for (final isThere in [true, false]) {
      testWidgets('on its side, who gets them is said over the conversation ${isThere ? 'and nowhere else' : 'and, away, over them that they wait'}', (tester) async {
        final cloud = _cloud(), about = cloud.abouts['mission/m-prices']!;
        if (!isThere) (about['at'] as Map)['lastSeenAt'] = DateTime.now().subtract(const Duration(minutes: 40)).toUtc().toIso8601String();
        await _start(tester, cloud, size: const Size(844, 390));
        await _mission(tester, 'm-prices');
        final strip = find.textContaining('Studio').first, dock = find.byType(ActionDock);
        expect(tester.getRect(strip).bottom, lessThan(tester.getRect(dock).top));
        expect(find.descendant(of: dock, matching: find.textContaining('Studio')), isThere ? findsNothing : findsOneWidget);
        expect(tester.getRect(_key('order-answer-0')).bottom, lessThanOrEqualTo(tester.getRect(_key('dock-summary')).top));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('one on a computer that cannot be asked has no box, and says why', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-dark');
      expect(_key('mission-composer'), findsNothing);
      expect(_key('order-note-not_compared'), findsOneWidget);
      expect(_key('order-compare-c2'), findsOneWidget);
    });

    group('the options of what its agent asks', () {
      const shop = 'The one of the shop', customer = 'The one of the customer';

      /// As an agent gives them: after what it says.
      FakeCloud asking(FakeCloud cloud) {
        final fence = jsonEncode('\n```options\n${jsonEncode([shop, customer])}\n```');
        return cloud
          ..answer = (frame) {
            final reply = cloud.usual(frame);
            return (status: reply.status, json: jsonDecode(jsonEncode(reply.json).replaceAllMapped(RegExp(r'when they differ\.|one question is open\.'), (said) => '${said[0]}${fence.substring(1, fence.length - 1)}')));
          };
      }

      List<int> seen() => [for (final option in [shop, customer]) find.text(option).evaluate().length];
      final buttons = find.byWidgetPredicate((widget) => widget is ButtonStyleButton && widget.child is Text && [shop, customer].contains((widget.child! as Text).data));

      testWidgets('are buttons where it can be answered, once, and are not said again while the answer is on its way', (tester) async {
        final cloud = asking(_cloud());
        await _start(tester, cloud);
        await _mission(tester, 'm-prices');
        expect([seen(), buttons.evaluate().length], [[1, 1], 2]);
        await _tap(tester, _key('order-answer-1'));
        expect(cloud.sent, hasLength(1));
        expect(seen(), [0, 0]);
      });

      testWidgets('are read under it where it cannot, beside the line that says why', (tester) async {
        final cloud = asking(_cloud()), read = Completer<void>();
        cloud.holdsBack = (frame) => '${frame['path']}'.startsWith('/v1/orders/about') ? read.future : null;
        await _start(tester, cloud);
        await _mission(tester, 'm-dark');
        // Not known yet whether it can be answered.
        expect([seen(), _key('order-note-not_compared').evaluate()], [[0, 0], isEmpty]);
        read.complete();
        await _wait(tester);
        expect([seen(), buttons.evaluate(), _key('order-note-not_compared').evaluate()], [[1, 1], isEmpty, hasLength(1)]);
        expect(tester.getBottomLeft(find.text(customer)).dy, lessThan(tester.getTopLeft(_key('order-note-not_compared')).dy));
        expect(tester.takeException(), isNull);
      });

      testWidgets('are read too with a cloud that carries no orders, and not once somebody answered', (tester) async {
        final cloud = asking(FakeCloud(state: FakeCloud.inside()));
        await _start(tester, cloud);
        await _mission(tester, 'm-dark');
        expect([seen(), buttons.evaluate(), _key('cloud-reading-note').evaluate()], [[1, 1], isEmpty, hasLength(1)]);
        final asks = cloud.answer!;
        cloud.answer = (frame) {
          final reply = asks(frame)!, json = reply.json;
          if (json case {'data': {'messages': final List<dynamic> messages}}) messages.add({'id': '3', 'role': 'user', 'content': 'The first one.', 'created_at': DateTime.now().toUtc().toIso8601String(), 'delivery_receipt': 'read'});
          return reply;
        };
        cloud.push({'type': 'mission.updated', 'projectId': 'p-shop', 'conversationId': 'm-dark', 'event': 'message'});
        await _wait(tester);
        expect(find.text('The first one.', findRichText: true), findsOneWidget);
        expect(seen(), [0, 0]);
      });
    });

    testWidgets('new messages are on screen before anything can be asked over them', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      await _mission(tester, 'm-export');
      final read = Completer<void>();
      cloud.abouts['mission/m-export']!['can'] = [{'kind': 'mission.send', 'seen': '4'}];
      final before = cloud.frames.length;
      cloud.answer = (frame) => '${frame['path']}'.endsWith('specrails_missions') && !read.isCompleted ? (status: 503, json: null) : null;
      cloud.push({'type': 'mission.updated', 'projectId': 'p-shop', 'conversationId': 'm-export', 'event': 'message'});
      await _wait(tester);
      expect(cloud.frames.length, greaterThan(before));
      await tester.enterText(_key('mission-composer'), 'Over what I see.');
      await tester.pump();
      await _tap(tester, _key('mission-send'));
      // It goes with what was on screen, and the cloud says that it is another thing now.
      expect(cloud.sent, isEmpty);
      final asked = cloud.frames.lastWhere((frame) => frame['path'] == '/v1/orders')['body'] as Map;
      expect(asked['seen'], '3');
      expect(tester.widget<TextField>(_key('mission-composer')).controller!.text, 'Over what I see.');
    });
  });

  group('what was asked', () {
    testWidgets('the last ones are in the settings, each with what it was about and how it went', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
      await _wait(tester);
      await tester.scrollUntilVisible(_key('settings-cloud-orders'), 200, scrollable: find.byType(Scrollable).first);
      await _tap(tester, _key('settings-cloud-orders'));
      expect(find.text('Nothing has been asked from this phone yet.'), findsOneWidget);
      final at = DateTime.now().toUtc();
      for (final (index, (kind, state)) in [('spec.start', 'expired'), ('mission.send', 'waiting'), ('check', 'done'), ('spec.fly', 'unknown'), ('chain.hold', 'done')].indexed) {
        cloud.orders.add({'id': 'h$index', 'to': {'id': 'c1', 'name': 'Studio'}, 'kind': kind, 'project': 'p-shop', 'item': kind == 'spec.start' ? 'spec/4' : 'mission/m-export', 'title': kind == 'spec.start' ? 'Remember the last filter' : '', 'at': at.toIso8601String(), 'expiresAt': at.toIso8601String(), 'state': state});
      }
      cloud.moves('h1', {'state': 'waiting'});
      await _wait(tester);
      expect(find.text('Spec #4 · Remember the last filter'), findsOneWidget);
      expect(find.text('Something you asked for'), findsOneWidget);
      expect(_key('order-h2'), findsNothing);
      expect(find.text('Done.'), findsOneWidget);
      await _tap(tester, _key('order-cancel-h1'));
      expect(_key('order-state-cancelled'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the tray says which computer has a Spec, and that it can only be read only where that is so', (tester) async {
      final cloud = _cloud();
      Map<String, dynamic> stopped(int id, String computer) => {
        'ref': 'inbox:s$id', 'id': 's$id', 'kind': 'stopped', 'project': 'p-shop', 'projectId': 'p-shop', 'projectName': 'Shop', 'title': 'Spec $id', 'at': '2026-12-23T10:00:00Z', 'subject': 'spec:shop/$id', //
        'state': {'version': '1', 'hold': {'kind': 'elsewhere', 'reason': '$computer, another computer, is building it: here it can only be read.'}},
      };
      cloud.answer = (frame) => '${frame['path']}'.endsWith('specrails_inbox') ? (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'items': [stopped(3, 'Studio'), stopped(9, 'Attic')], 'total': 2}}) : null;
      await _start(tester, cloud);
      Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: InboxScreen())));
      await _wait(tester);
      expect(tester.widget<Text>(_key('inbox-headline-s3')).data, 'It is on Studio.');
      expect(tester.widget<Text>(_key('inbox-headline-s9')).data, startsWith('Attic, another computer, is building it'));
      expect(tester.widget<Text>(_key('inbox-headline-p-shop:delivery:8')).data, 'It is on Studio.');
      for (final id in ['s3', 's9', 'p-shop:delivery:8']) {
        expect(find.descendant(of: _key('inbox-open-$id'), matching: find.text('Open Spec')), findsOneWidget, reason: id);
      }
      expect(find.text('Decide on Desktop'), findsNothing);
      await _tap(tester, _key('inbox-open-s3'));
      expect(_key('spec-elsewhere'), findsOneWidget);
    });

    testWidgets('an Intent of the tray says where it is answered in few words, and its screen how', (tester) async {
      final cloud = _cloud();
      cloud.answer = (frame) => '${frame['path']}'.endsWith('specrails_inbox') ? (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'items': [
        {'ref': 'inbox:i5', 'id': 'i5', 'kind': 'intent', 'project': 'p-shop', 'projectId': 'p-shop', 'projectName': 'Shop', 'title': 'Remember the last search', 'at': '2026-12-23T10:00:00Z', 'subject': 'spec:shop/5'},
      ], 'total': 1}}) : null;
      await _start(tester, cloud);
      Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: InboxScreen())));
      await _wait(tester);
      expect(tester.widget<Text>(_key('inbox-desktop-only-i5')).data, 'It is answered on a computer');
      expect(find.descendant(of: _key('inbox-open-i5'), matching: find.byType(FilledButton)), findsNothing);
      await _tap(tester, _key('inbox-open-i5'));
      expect(_key('order-note-unagreed'), findsOneWidget);
    });

    testWidgets('an engine to be signed in names the computer where it is, known or as the cloud says it, and offers nothing', (tester) async {
      final cloud = _cloud();
      Map<String, dynamic> asks(String of, String title, int spec, String computer, {String why = 'signin'}) => {
        'ref': 'inbox:$of', 'id': of, 'kind': 'engine', 'project': 'p-shop', 'projectId': 'p-shop', 'projectName': 'Shop', 'title': title, 'detail': 'API Error: 401.', 'at': '2026-12-23T10:00:00Z', 'subject': 'spec:shop/$spec', //
        'engine': {'of': of, 'why': why},
        'state': {'version': '1', 'hold': {'kind': 'elsewhere', 'reason': '$computer, another computer, is building it: here it can only be read.'}},
      };
      cloud.answer = (frame) => '${frame['path']}'.endsWith('specrails_inbox') ? (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'items': [asks('claude', 'Claude Code', 3, 'Studio'), asks('codex', 'Codex CLI', 9, 'Attic'), asks('git', 'Git', 3, 'Studio')], 'total': 3}}) : null;
      await _start(tester, cloud);
      Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: InboxScreen())));
      await _wait(tester);
      expect(tester.widget<Text>(_key('inbox-headline-claude')).data, 'Sign in to Claude on Studio. The Specs that wait for it go on by themselves.');
      expect(tester.widget<Text>(_key('inbox-headline-codex')).data, startsWith('API Error: 401. Attic, another computer, is building it'));
      expect(tester.widget<Text>(_key('inbox-headline-git')).data, 'API Error: 401. It is on Studio.');
      for (final id in ['claude', 'codex', 'git']) {
        expect(find.descendant(of: _key('inbox-row-$id'), matching: find.byType(ButtonStyleButton)), findsNothing);
        expect(find.descendant(of: _key('inbox-row-$id'), matching: find.text('Open it to see what you can do')), findsNothing);
      }
      await _tap(tester, _key('inbox-open-claude'));
      expect(_key('spec-elsewhere'), findsOneWidget);
    });

    testWidgets('a chain of the tray opens its own screen, where it can be asked for, and not what Desktop would offer', (tester) async {
      final cloud = _cloud();
      cloud.answer = (frame) => '${frame['path']}'.endsWith('specrails_inbox') ? (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'items': [
        {
          'ref': 'inbox:k1', 'id': 'k1', 'kind': 'chain', 'project': 'p-shop', 'projectId': 'p-shop', 'projectName': 'Shop', 'title': 'Finding customers', 'at': '2026-12-23T10:00:00Z', 'subject': 'chain:shop/K1', 'mission': 'mission:m-export', //
          'state': {'version': '1', 'hold': {'kind': 'elsewhere', 'reason': 'Studio, another computer, has the whole chain K1: here it can only be read.'}},
        },
      ], 'total': 1}}) : null;
      await _start(tester, cloud);
      Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: InboxScreen())));
      await _wait(tester);
      await _tap(tester, _key('inbox-open-k1'));
      expect(find.byWidgetPredicate((one) => one is ChainScreen && one.chainId == 'K1' && one.projectId == 'p-shop'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a small sign on the Spec and on the mission while it goes on', (tester) async {
      final cloud = _cloud();
      final app = await _start(tester, cloud);
      cloud.orders.addAll([
        {'id': 'a', 'to': {'id': 'c1', 'name': 'Studio'}, 'kind': 'spec.stop', 'project': 'p-shop', 'item': 'spec/3', 'state': 'waiting'},
        {'id': 'b', 'to': {'id': 'c1', 'name': 'Studio'}, 'kind': 'mission.send', 'project': 'p-shop', 'item': 'mission/m-export', 'state': 'running'},
        {'id': 'c', 'to': {'id': 'c1', 'name': 'Studio'}, 'kind': 'spec.discard', 'project': 'p-shop', 'item': 'spec/2', 'state': 'done'},
      ]);
      final navigator = Navigator.of(tester.element(_key('cloud-home')));
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: SpecsZone(projectId: 'p-shop'))));
      await _wait(tester);
      app.invalidate(orderListProvider);
      await _wait(tester);
      expect(_key('order-sign-spec/3'), findsOneWidget);
      expect(_key('order-sign-spec/2'), findsNothing);
      expect(saidTwice, findsNothing);
      cloud.moves('a', {'state': 'refused', 'code': 'changed'});
      await _wait(tester);
      expect(_key('order-sign-spec/3'), findsNothing);
      navigator.pop();
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: MissionsScreen(projectId: 'p-shop', projectName: 'Shop'))));
      await _wait(tester, 12);
      expect(_key('order-sign-mission/m-export'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opening the page with an address, coming back to it or signing out asks for nothing', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud, answer: '#project=p-shop&item=spec/3&kind=spec.stop&seen=seen-build-3');
      await _spec(tester, 3);
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
      }
      cloud.push({'type': 'cloud.order', 'order': {'id': 'x', 'kind': 'spec.stop', 'state': 'failed', 'code': 'not_sent', 'project': 'p-shop', 'item': 'spec/3'}});
      await _wait(tester, 20);
      cloud.say({'session': 'out'});
      await _wait(tester);
      expect(cloud.frames.where((frame) => frame['method'] == 'POST' && '${frame['path']}'.startsWith('/v1/orders')), isEmpty);
    });
  });

  group('every state fits', () {
    for (final (language, size, brightness) in [('de', const Size(320, 568), Brightness.light), ('fr', const Size(320, 640), Brightness.dark), ('ja', const Size(390, 844), Brightness.light), ('zh', const Size(820, 1180), Brightness.dark), ('pt', const Size(1100, 900), Brightness.light)]) {
      testWidgets('$language at ${size.width.toInt()}', (tester) async {
        final cloud = _cloud()..becomes = {'state': 'done', 'check': (FakeCloud.fixture['orders'] as Map)['check']};
        final name = 'A computer with quite a long name that somebody gave it ${'and more ' * 6}';
        for (final about in cloud.abouts.values) {
          (about['at'] as Map?)?['name'] = name;
          for (final place in about['places'] as List? ?? const []) {
            (place as Map)['name'] = name;
          }
        }
        await _start(tester, cloud, size: size, language: language, brightness: brightness);
        await _spec(tester, 4);
        await _tap(tester, _key('order-start'));
        await _tap(tester, _key('order-place-c1'));
        await tester.ensureVisible(_key('order-launch-confirm'));
        await tester.pump();
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(_key('order-launch-sheet'))).pop();
        await _wait(tester);
        Navigator.of(tester.element(find.byType(SpecScreen))).pop();
        await _wait(tester);
        await _spec(tester, 3);
        cloud.becomes = {'state': 'waiting'};
        await _tap(tester, _key('spec-amendment-accept-A1'));
        for (final (state, code) in [('waiting', null), ('sending', null), ('running', null), ('refused', 'commands'), ('failed', null), ('unknown', null), ('expired', null), ('failed', 'not_sent'), ('done', null)]) {
          cloud.moves('o2', {'state': state, 'code': code, 'detail': state == 'refused' ? 'x' * 500 : null});
          await _wait(tester, 3);
          expect(_key('order-state-$state'), findsOneWidget, reason: '$language $state');
          expect(tester.takeException(), isNull, reason: '$language $state');
        }
        Navigator.of(tester.element(find.byType(SpecScreen))).pop();
        await _wait(tester);
        await _mission(tester, 'm-prices');
        expect(_key('order-answer-0'), findsOneWidget);
        // What the box says is whole, also where the name of the computer has no room.
        Navigator.of(tester.element(find.byType(MissionsScreen))).pop();
        await _wait(tester);
        await _mission(tester, 'm-export');
        final hint = find.descendant(of: _key('mission-composer'), matching: find.byWidgetPredicate((widget) => widget is Text && widget.data == tester.widget<TextField>(_key('mission-composer')).decoration!.hintText));
        expect(tester.renderObject<RenderParagraph>(find.descendant(of: hint, matching: find.byType(RichText))).didExceedMaxLines, isFalse);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
