import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/notice_address.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/cloud/notice_opening.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/cloud/cloud_notices.dart';
import 'package:specrails_companion/features/inbox/inbox_screen.dart';
import 'package:specrails_companion/features/settings/settings_screen.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/welcome/welcome_flow.dart';
import 'package:specrails_companion/main.dart';

import 'fake_cloud.dart';

const _studio = DesktopConnection(token: 't', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd1');
const _gone = 'It is no longer there';

final _mission = 'mission/${FakeCloud.project}/${FakeCloud.mission}';
final _spec = 'spec/${FakeCloud.project}/12';
final _chain = 'chain/${FakeCloud.project}/K1';

FakeCloud _cloud([Map<String, dynamic>? state]) => FakeCloud(opened: true, carries: true, state: state ?? FakeCloud.inside({'notices': FakeCloud.notices()}));

Future<void> _wait(WidgetTester tester, [int times = 10]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<ProviderContainer> _start(WidgetTester tester, FakeCloud cloud, {DesktopConnection? desktop}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  FlutterSecureStorage.setMockInitialValues({if (desktop != null) 'specrails-companion.desktop': jsonEncode(desktop.toJson())});
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cloudHostProvider.overrideWithValue(cloud),
      cloudAnswerProvider.overrideWithValue(''),
      initialLanguageProvider.overrideWithValue('en'),
      reconnectControllerProvider.overrideWithValue(null),
    ],
    child: const CompanionApp(),
  ));
  await _wait(tester, 20);
  return ProviderScope.containerOf(tester.element(find.byType(SplashGate, skipOffstage: false)));
}

/// What was asked of the cloud that is not reading what the page holds: nothing an address opens may.
List<String> _did(FakeCloud cloud) => [
  ...cloud.calls.where((call) => call != 'open' && call != 'refresh'),
  for (final frame in cloud.frames)
    if ('${frame['path']}'.startsWith('/v1/orders') && frame['method'] != 'GET') '${frame['path']}',
  for (final body in [...cloud.sent, ...cloud.checks]) '$body',
  for (final asked in cloud.asked)
    if (!asked.startsWith('/') && !RegExp(r'^\w+ (list|get|search|spend|usage|quota|repositories|record (state|summaries|rails|chains))$').hasMatch(asked)) asked,
];

/// What each form opens, found on screen.
final _screens = {
  _mission: () => find.textContaining('I would print them as they come'),
  _spec: () => find.byType(SpecScreen),
  _chain: () => find.textContaining('Tell the customer when it is ready', findRichText: true),
  'inbox': () => find.byType(InboxScreen),
  'notices': () => find.byType(CloudNoticesScreen),
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the address', () {
    final list = jsonDecode(File('test/cloud/notice-addresses.json').readAsStringSync()) as Map<String, dynamic>;

    test('each good one is taken apart', () {
      for (final good in (list['good'] as List).cast<String>()) {
        final at = noticeAddressOf(good)!;
        expect([at.place.name, if (at.project.isNotEmpty) at.project, if (at.id.isNotEmpty) at.id].join('/'), good);
      }
    });

    test('anything else is of nothing', () {
      for (final bad in (list['bad'] as List).cast<String>()) {
        expect(noticeAddressOf(bad), isNull, reason: bad);
      }
    });
  });

  for (final MapEntry(key: address, value: screen) in _screens.entries) {
    final form = address.split('/').first;

    testWidgets('$form: opened by a notice, the page starts there, and nothing is asked of a computer', (tester) async {
      final cloud = _cloud()..brought = address;
      final app = await _start(tester, cloud);
      expect(screen(), findsWidgets);
      expect(find.text(_gone), findsNothing);
      expect(app.read(sourceProvider), DataSource.cloud);
      expect(cloud.brought, isEmpty);
      expect(_did(cloud), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$form: tapped with the page open, it opens over whatever there was', (tester) async {
      final cloud = _cloud();
      await _start(tester, cloud);
      expect(screen(), findsNothing);
      Navigator.of(tester.element(find.byType(SplashGate))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Something else'))));
      await _wait(tester);
      cloud.tap!(address);
      await _wait(tester);
      expect(screen(), findsWidgets);
      expect(find.text('Something else'), findsNothing);
      expect(_did(cloud), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$form: signed out it is forgotten, and the page opens as it would have', (tester) async {
      final cloud = _cloud({'session': 'out'})..brought = address;
      final app = await _start(tester, cloud);
      expect(find.byType(WelcomeScreen), findsOneWidget);
      // Nor is it kept for when somebody signs in.
      cloud.say(FakeCloud.inside({'notices': FakeCloud.notices()}));
      await _wait(tester);
      expect(screen(), findsNothing);
      expect(app.read(noticeOpeningProvider), isNull);
      cloud.say({'session': 'waiting', 'approvers': const []});
      await _wait(tester);
      cloud.tap!(address);
      await _wait(tester);
      expect(screen(), findsNothing);
      expect(_did(cloud), isEmpty);
    });

    testWidgets('$form: nor in the demo', (tester) async {
      final cloud = _cloud();
      final app = await _start(tester, cloud);
      app.read(demoModeProvider.notifier).set(true);
      await _wait(tester);
      final before = cloud.frames.length;
      cloud.tap!(address);
      await _wait(tester);
      expect(app.read(demoModeProvider), isTrue);
      expect(app.read(sourceChoiceProvider), isNull);
      expect(screen(), findsNothing);
      expect(cloud.frames, hasLength(before));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  }

  testWidgets('with a computer paired, what is found is read from the cloud; what is not gives the computer back', (tester) async {
    final cloud = _cloud();
    final app = await _start(tester, cloud, desktop: _studio);
    expect(app.read(sourceProvider), DataSource.desktop);
    for (final address in ['spec/${FakeCloud.project}/99', 'spec/11111111-1111-4111-8111-111111111111/12', 'mission/${FakeCloud.project}/11111111-1111-4111-8111-111111111111', 'chain/${FakeCloud.project}/K7']) {
      cloud.tap!(address);
      await _wait(tester);
      expect(app.read(sourceChoiceProvider), isNull, reason: address);
      expect(app.read(sourceProvider), DataSource.desktop, reason: address);
      expect(find.byType(InboxScreen), findsOneWidget, reason: address);
      expect(find.text(_gone), findsOneWidget, reason: address);
      ScaffoldMessenger.of(tester.element(find.byType(InboxScreen))).clearSnackBars();
      await _wait(tester);
    }
    cloud.tap!('notices');
    await _wait(tester);
    expect(find.byType(CloudNoticesScreen), findsOneWidget);
    expect(app.read(sourceProvider), DataSource.desktop);
    cloud.tap!(_spec);
    await _wait(tester);
    expect(find.byType(SpecScreen), findsOneWidget);
    expect(app.read(sourceProvider), DataSource.cloud);
    expect(_did(cloud), isEmpty);
  });

  testWidgets('a Spec that is in the trash is not there any more, though what was done of it is still told', (tester) async {
    final cloud = _cloud()..brought = _spec;
    cloud.answer = (frame) => '${frame['path']}'.endsWith('specrails_specs') && (frame['body'] as Map)['action'] == 'get'
        ? (status: 404, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'not_found', 'message': 'no'}})
        : null;
    await _start(tester, cloud);
    expect(find.byType(SpecScreen), findsNothing);
    expect(find.byType(InboxScreen), findsOneWidget);
    expect(find.text(_gone), findsOneWidget);
    expect(_did(cloud), isEmpty);
  });

  testWidgets('a choice made before is the one that comes back', (tester) async {
    final cloud = _cloud();
    final app = await _start(tester, cloud, desktop: _studio);
    app.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    await _wait(tester);
    cloud.tap!('spec/${FakeCloud.project}/99');
    await _wait(tester);
    expect(app.read(sourceChoiceProvider), DataSource.cloud);
    expect(find.text(_gone), findsOneWidget);
  });

  testWidgets('an invented address does nothing at all', (tester) async {
    final cloud = _cloud();
    final app = await _start(tester, cloud, desktop: _studio);
    final before = cloud.frames.length, calls = [...cloud.calls];
    for (final invented in ['spec/shop/12', '$_spec/deliver', 'settings', '', 'https://evil.test/']) {
      cloud.tap!(invented);
      await _wait(tester, 3);
    }
    expect(cloud.frames, hasLength(before));
    expect(cloud.calls, calls);
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(find.byType(SettingsScreen), findsNothing);
  });

  testWidgets('without all of it read, what is missing is not said to be gone', (tester) async {
    for (final (state, warning) in [
      (FakeCloud.inside({'offline': true}), null),
      (FakeCloud.inside(), 'One of your profiles is still being prepared.'),
    ]) {
      final cloud = _cloud(state)..brought = 'spec/${FakeCloud.project}/99';
      cloud.answer = (frame) => warning == null || !'${frame['path']}'.endsWith('specrails_projects') ? null : (status: 200, json: {...cloud.usual(frame).json as Map, 'warnings': [warning]});
      await _start(tester, cloud);
      expect(find.byType(InboxScreen), findsOneWidget);
      expect(find.text(_gone), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('what this copy does not have yet is looked for again after a look at the cloud', (tester) async {
    final cloud = _cloud()..brought = _spec;
    cloud.answer = (frame) => cloud.calls.contains('refresh') || !'${(frame['body'] as Map?)?['ref']}'.endsWith('12')
        ? null
        : (status: 404, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'not_found', 'message': 'no'}});
    await _start(tester, cloud);
    expect(find.byType(SpecScreen), findsOneWidget);
    expect(find.text(_gone), findsNothing);
  });

  testWidgets('it waits for the projects, and opens it when they come', (tester) async {
    final cloud = _cloud(FakeCloud.inside({'reading': 'preparing'}))..brought = _spec;
    final app = await _start(tester, cloud, desktop: _studio);
    await _wait(tester, 100);
    expect(find.byType(SpecScreen), findsNothing);
    expect(app.read(sourceProvider), DataSource.cloud);
    cloud.say(FakeCloud.inside());
    await _wait(tester);
    expect(find.byType(SpecScreen), findsOneWidget);
  });

  testWidgets('for thirty seconds: then Needs you and the computer of before, and later nothing comes over', (tester) async {
    final cloud = _cloud(FakeCloud.inside({'reading': 'preparing'}))..brought = _spec;
    final app = await _start(tester, cloud, desktop: _studio);
    await tester.pump(const Duration(seconds: 27));
    expect(app.read(sourceProvider), DataSource.cloud);
    await tester.pump(const Duration(seconds: 3));
    await _wait(tester);
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(find.byType(InboxScreen), findsOneWidget);
    expect(find.text(_gone), findsNothing);
    cloud.say(FakeCloud.inside());
    await _wait(tester);
    expect(find.byType(SpecScreen), findsNothing);
    expect(app.read(sourceProvider), DataSource.desktop);
  });

  group('with no connection, and no computer to go back to', () {
    const goesOn = 'This phone cannot reach the cloud. This page goes on by itself as soon as it can.';
    final out = FakeCloud.inside({'reading': 'nothing', 'profiles': const [], 'offline': true});

    testWidgets('it goes on as the page says that it does, however long that takes', (tester) async {
      final cloud = _cloud(out)..brought = _spec, held = Completer<void>();
      cloud.holdsBack = (frame) => '${(frame['body'] as Map?)?['ref']}'.endsWith('12') ? held.future : null;
      await _start(tester, cloud);
      await tester.pump(const Duration(seconds: 176));
      expect(find.text(goesOn), findsOneWidget);
      cloud.say(FakeCloud.inside());
      // There is as long as ever to find it.
      await _wait(tester, 100);
      expect([find.byType(SpecScreen).evaluate(), find.byType(InboxScreen).evaluate()], [isEmpty, isEmpty]);
      held.complete();
      await _wait(tester);
      expect(find.byType(SpecScreen), findsOneWidget);
    });

    testWidgets('it is forgotten if the person goes to another screen, or signs out', (tester) async {
      for (final leaves in [false, true]) {
        final cloud = _cloud(out)..brought = _spec, app = await _start(tester, cloud);
        await tester.pump(const Duration(minutes: 1));
        if (leaves) {
          cloud.say({'session': 'out'});
          await _wait(tester);
        } else {
          Navigator.of(tester.element(find.byType(SplashGate))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
          await _wait(tester);
        }
        cloud.say(FakeCloud.inside());
        await _wait(tester);
        expect(find.byType(SpecScreen, skipOffstage: false), findsNothing);
        expect(app.read(noticeOpeningProvider), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('put out of the cloud while it waits, it is forgotten and the computer comes back', (tester) async {
    final cloud = _cloud(FakeCloud.inside({'reading': 'preparing'}))..brought = _spec;
    final app = await _start(tester, cloud, desktop: _studio);
    cloud.say({'session': 'out'});
    await _wait(tester);
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(find.byType(InboxScreen), findsNothing);
    expect(app.read(noticeOpeningProvider), isNull);
  });

  testWidgets('another one takes the place of the one before', (tester) async {
    final cloud = _cloud(FakeCloud.inside({'reading': 'preparing'}))..brought = _spec;
    final app = await _start(tester, cloud, desktop: _studio);
    cloud.tap!('spec/${FakeCloud.project}/99');
    await _wait(tester);
    cloud.say(FakeCloud.inside());
    await _wait(tester);
    expect(find.byType(SpecScreen), findsNothing);
    expect(find.text(_gone), findsOneWidget);
    // What comes back is what there was before the first.
    expect(app.read(sourceProvider), DataSource.desktop);
  });

  for (final reading in ['preparing', 'ready']) {
    testWidgets('the notices, asked for while another thing is looked for ($reading), stay open when the computer of before comes back', (tester) async {
      final cloud = _cloud(FakeCloud.inside({'reading': reading, 'notices': FakeCloud.notices()})), held = Completer<void>();
      cloud.holdsBack = (frame) => '${(frame['body'] as Map?)?['ref']}'.endsWith('12') ? held.future : null;
      final app = await _start(tester, cloud, desktop: _studio);
      cloud.tap!(_spec);
      await _wait(tester);
      expect(app.read(sourceProvider), DataSource.cloud);
      unawaited(showDialog<void>(context: tester.element(find.byType(SplashGate)), builder: (_) => const AlertDialog(title: Text('A question'))));
      await _wait(tester);
      cloud.tap!('notices');
      await _wait(tester);
      held.complete();
      await _wait(tester);
      expect(app.read(sourceProvider), DataSource.desktop);
      expect(find.text('A question'), findsNothing);
      expect(find.byType(CloudNoticesScreen), findsOneWidget);
      // The strip goes on waiting for something to read.
      await tester.pump(cloudPatience);
    });
  }

  testWidgets('if the person goes to another screen meanwhile, it does not come over it', (tester) async {
    final cloud = _cloud(), held = Completer<void>();
    final app = await _start(tester, cloud);
    cloud.holdsBack = (frame) => '${(frame['body'] as Map?)?['ref']}'.endsWith('12') ? held.future : null;
    cloud.tap!(_spec);
    await _wait(tester);
    Navigator.of(tester.element(find.byType(SplashGate))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _wait(tester);
    held.complete();
    await _wait(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byType(SpecScreen, skipOffstage: false), findsNothing);
    expect(app.read(noticeOpeningProvider), isNull);
    await tester.pump(cloudPatience);
    await _wait(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('nothing waits: a notice that led to Needs you opens it, and the computer is back', (tester) async {
    final cloud = FakeCloud(opened: true, state: FakeCloud.inside());
    cloud.answer = (frame) => switch ('${frame['path']}'.split('/').last) {
      'specrails_inbox' => (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'items': const []}}),
      _ => null,
    };
    final app = await _start(tester, cloud, desktop: _studio);
    cloud.tap!('inbox');
    await _wait(tester);
    expect(find.byType(InboxScreen), findsOneWidget);
    expect(find.text(_gone), findsNothing);
    expect(app.read(sourceProvider), DataSource.desktop);
  });
}
