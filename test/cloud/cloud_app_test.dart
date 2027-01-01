import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/data/cloud/cloud_news.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/connection_manager.dart' show LinkState;
import 'package:specrails_companion/data/mission_providers.dart' show cloudMissesProvider;
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/board/specs_zone.dart';
import 'package:specrails_companion/features/cloud/cloud_settings.dart';
import 'package:specrails_companion/features/inbox/inbox_screen.dart';
import 'package:specrails_companion/features/missions/header_pill.dart';
import 'package:specrails_companion/features/pairing/pairing_screen.dart';
import 'package:specrails_companion/features/settings/settings_screen.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/welcome/welcome_flow.dart';
import 'package:specrails_companion/main.dart';
import 'package:specrails_companion/widgets/common.dart' show LinkHalo;

import 'fake_cloud.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _wait(WidgetTester tester, [int times = 8]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The app from its start, on a page of the cloud.
Future<ProviderContainer> _start(WidgetTester tester, FakeCloud cloud, {String answer = '', DesktopConnection? desktop, Size size = const Size(390, 844), String language = 'en', double text = 1, bool offered = true}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  FlutterSecureStorage.setMockInitialValues({if (desktop != null) 'specrails-companion.desktop': jsonEncode(desktop.toJson())});
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      cloudHostProvider.overrideWithValue(cloud),
      cloudAnswerProvider.overrideWithValue(answer),
      cloudOfferedProvider.overrideWithValue(offered),
      initialLanguageProvider.overrideWithValue(language),
      reconnectControllerProvider.overrideWithValue(null),
    ],
    child: const CompanionApp(),
  ));
  await _wait(tester, 14);
  return ProviderScope.containerOf(tester.element(find.byType(SplashGate)));
}

/// What the app asked of the cloud that the cloud does not say it answers.
List<String> _beyond(FakeCloud cloud) {
  final served = (FakeCloud.fixture['capabilities'] as Map)['features']['mcp'] as Map;
  return [
    for (final asked in cloud.asked)
      if (!asked.startsWith('/v1/capabilities'))
        if (!(served[asked.split(' ').first] as List? ?? const []).contains(asked.split(' ')[1])) asked,
  ];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the first screen offers the cloud beside the code, and goes to it and back', (tester) async {
    await _start(tester, FakeCloud(), size: const Size(320, 568));
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.text('Connect to Desktop'), findsOneWidget);
    await tester.ensureVisible(_key('welcome-cloud'));
    await tester.pump();
    await tester.tap(_key('welcome-cloud'));
    await _wait(tester);
    expect(_key('cloud-step-sign-in'), findsOneWidget);
    await tester.tap(_key('cloud-back'));
    await _wait(tester);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a build with no cloud to sign in to does not speak of one', (tester) async {
    await _start(tester, FakeCloud(), offered: false);
    expect(find.text('Connect to Desktop'), findsOneWidget);
    expect(find.textContaining('no Companion account'), findsOneWidget);
    expect(find.textContaining('GitHub'), findsNothing);
    Navigator.of(tester.element(find.byType(WelcomeScreen))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _wait(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(_key('settings-cloud-sign-in'), findsNothing);
  });

  testWidgets('from the answer of the sign-in to the projects, without touching anything else', (tester) async {
    final cloud = FakeCloud();
    await _start(tester, cloud, answer: '#code=c&state=s');
    expect(cloud.calls.take(2), ['open', 'finish #code=c&state=s']);
    cloud.say({'session': 'waiting', 'approvers': [{'id': 'c1', 'name': 'Studio', 'letters': 'AAAA-BBBB-CCCC-DDDD'}]});
    await _wait(tester);
    expect(_key('cloud-step-compare'), findsOneWidget);
    cloud.say(FakeCloud.inside({'reading': 'preparing'}));
    await _wait(tester);
    expect(_key('cloud-step-preparing'), findsOneWidget);
    expect(cloud.frames, isEmpty);
    cloud.say(FakeCloud.inside());
    await _wait(tester);
    expect(_key('cloud-home'), findsOneWidget);
    expect(find.textContaining('Up to date'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what was kept here shows at once, and is only said to be up to date when the cloud has answered', (tester) async {
    final cloud = FakeCloud(opened: true, state: FakeCloud.inside({'reading': 'nothing', 'syncedAt': null}));
    await _start(tester, cloud);
    expect(_key('cloud-step-opening'), findsOneWidget);
    cloud.say(FakeCloud.inside({'syncedAt': null}));
    // While it leaves the screen, the step does not say something else.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_key('cloud-step-preparing'), findsNothing);
    await _wait(tester);
    expect(_key('cloud-home'), findsOneWidget);
    expect(find.textContaining('Looking for anything new…'), findsWidgets);
    expect(find.textContaining('Up to date'), findsNothing);
    cloud.say(FakeCloud.inside({'syncedAt': DateTime.now().toUtc().toIso8601String()}));
    await _wait(tester);
    expect(find.textContaining('Up to date'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a look at the cloud that brings nothing new draws nothing again', (tester) async {
    final cloud = FakeCloud(carries: true, opened: true, state: FakeCloud.inside({'news': FakeCloud.news()}));
    final container = await _start(tester, cloud);
    var heard = 0;
    container.listen(cloudNewsProvider, (_, _) => heard++);
    container.listen(cloudMissesProvider, (_, _) => heard++);
    await _wait(tester);
    heard = 0;
    Future<Set<String>> drawn(Map<String, dynamic> state) async {
      await _wait(tester, 30);
      final drawn = <String>{};
      debugOnRebuildDirtyWidget = (element, _) => drawn.add('${element.widget.runtimeType}');
      cloud.say({...state, 'syncedAt': DateTime.now().toUtc().toIso8601String()});
      await _wait(tester);
      debugOnRebuildDirtyWidget = null;
      // What a provider does in debug to be able to tell of its own changes.
      return drawn..removeWhere((widget) => widget.contains('ProviderScope'));
    }

    final same = jsonEncode(cloud.now);
    expect(await drawn(jsonDecode(same) as Map<String, dynamic>), isEmpty, reason: 'the first screen');
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(_key('menu-project-p-shop'));
    expect(await drawn(jsonDecode(same) as Map<String, dynamic>), isEmpty, reason: 'a project');
    await tester.tap(find.text('Export the customer list as CSV').hitTestable().first);
    expect(await drawn(jsonDecode(same) as Map<String, dynamic>), isEmpty, reason: 'a mission');
    final navigator = Navigator.of(tester.element(_key('open-menu')))..push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _wait(tester);
    await tester.scrollUntilVisible(_key('settings-cloud-sign-out'), 200, scrollable: find.byType(Scrollable).last);
    expect(await drawn(jsonDecode(same) as Map<String, dynamic>), isEmpty, reason: 'the settings');
    navigator.pop();
    await _wait(tester);
    expect(heard, 0);
    // The one that brings something is heard.
    final [first as Map<String, dynamic>, ...rest] = cloud.now['news'] as List;
    expect(await drawn({...cloud.now, 'news': [{...first, 'title': 'Export the orders'}, ...rest]}), isNot(contains('CloudFreshness')));
    expect(heard, 1);
    expect(await drawn({...cloud.now, 'offline': true}), contains('CloudFreshness'));
  });

  for (final (name, size) in [('phone', const Size(390, 844)), ('tablet', const Size(1100, 900)), ('wide', const Size(1366, 1024))]) {
    testWidgets('$name: projects by profile, a mission another computer has, a Spec: read, with nothing that would fail', (tester) async {
      final cloud = FakeCloud(state: FakeCloud.inside());
      await _start(tester, cloud, size: size);
      expect(_key('compose-field'), findsNothing);
      if (name != 'wide' && _key('open-menu').evaluate().isNotEmpty) {
        await tester.tap(_key('open-menu'));
        await _wait(tester);
      }
      // Two profiles: each project under its own.
      expect(_key('menu-profile-Personal'), findsOneWidget);
      expect(_key('menu-profile-Work'), findsOneWidget);
      expect(_key('new-mission'), findsNothing);
      await tester.tap(_key('menu-project-p-shop'));
      await _wait(tester);
      await tester.tap(find.text('Export the customer list as CSV').hitTestable().first);
      await _wait(tester);
      if (find.textContaining('The accountant asks for it').evaluate().isEmpty) {
        await tester.dragFrom(size.center(Offset.zero), const Offset(0, 900));
        await _wait(tester);
      }
      expect(find.textContaining('The accountant asks for it every month'), findsOneWidget);
      expect(find.textContaining('Working on Studio'), findsOneWidget);
      expect(_key('mission-composer'), findsNothing);
      expect(_key('cloud-reading-note'), findsOneWidget);
      expect(_beyond(cloud), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the Specs of a project: who builds each one, and no button that needs a computer', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside());
    await _start(tester, cloud);
    for (final (id, state) in [(3, 'building'), (4, 'saved'), (5, 'intent'), (2, 'stopped'), (1, 'delivered')]) {
      openSpecScreen(tester.element(_key('cloud-home')), projectId: 'p-shop', specId: id);
      await _wait(tester);
      expect(_key('spec-panel-$state'), findsOneWidget);
      if (id == 3) {
        expect(find.text('Studio builds it, alone on a rail. Here it is only read.'), findsOneWidget);
        // It cannot be written to from here.
        expect(find.textContaining('Write in the conversation to step in', skipOffstage: false), findsNothing);
      }
      // What only the computer that builds it knows is not told as if it had not happened.
      if (id < 4) {
        expect(find.text('Only the computer where it is built knows this.', skipOffstage: false), findsOneWidget, reason: state);
        expect(find.text('Nothing has been verified yet.', skipOffstage: false), findsNothing);
        expect(find.text('The current content has not been verified.', skipOffstage: false), findsNothing);
      }
      final screen = find.byType(SpecScreen);
      for (final kind in [FilledButton, OutlinedButton, TextButton, Switch, TextField]) {
        final found = find.descendant(of: screen, matching: find.byType(kind)).evaluate();
        // A link to its pull request is only a link.
        expect([for (final button in found) '${button.widget.key}'].where((key) => !key.contains('spec-pull-request')), isEmpty, reason: '$kind in $state');
      }
      expect(_key('spec-panel-more'), findsNothing);
      expect(_key('dock-edit'), findsNothing);
      expect(_key('cloud-reading-note'), findsOneWidget, reason: state);
      Navigator.of(tester.element(screen)).pop();
      await _wait(tester);
    }
    expect(_beyond(cloud), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('when the computer that builds a Spec was last seen is said in the time of the phone', (tester) async {
    final at = DateTime(2026, 3, 2, 9, 59), written = at.toUtc().toIso8601String().replaceFirst(':00.000Z', 'Z');
    final said = 'Laptop is building it. That computer was last seen at $written.';
    final cloud = FakeCloud(state: FakeCloud.inside());
    cloud.answer = (frame) {
      if (!cloud.asked.last.endsWith('record summaries')) return null;
      return (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'records': [{'id': 3, 'state': 'building', 'mode': 'alone', 'title': 'Export', 'criteria': {'total': 1, 'proven': 0}, 'hold': {'kind': 'elsewhere', 'reason': said}}]}});
    };
    await _start(tester, cloud);
    Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: SpecsZone(projectId: 'p-shop'))));
    await _wait(tester);
    expect(find.text('Laptop is building it. That computer was last seen at Mar 2, 9:59 AM.'), findsOneWidget);
    expect(find.textContaining(written), findsNothing);
  });

  testWidgets('what the cloud does not keep says so instead of failing', (tester) async {
    final kept = FakeCloud.fixture['capabilities'] as Map<String, dynamic>, features = kept['features'] as Map<String, dynamic>;
    final cloud = FakeCloud(state: FakeCloud.inside())
      ..answer = (frame) => frame['path'] == '/v1/capabilities'
          ? (status: 200, json: {...kept, 'features': {...features, 'mcp': {...features['mcp'] as Map}..remove('specrails_insights')}})
          : null;
    await _start(tester, cloud);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(_key('menu-project-p-shop'));
    await _wait(tester);
    // Nothing to list: no button for it.
    expect(_key('mission-actions'), findsNothing);
    await tester.tap(_key('section-analytics'));
    await _wait(tester);
    expect(find.textContaining('The cloud does not keep this'), findsOneWidget);
    await tester.tap(_key('section-board'));
    await _wait(tester);
    expect(find.textContaining('Export the customer list as CSV'), findsWidgets);
    expect(_beyond(cloud), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what the computers spent, and the rails with no number of places that nobody here knows', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside());
    await _start(tester, cloud);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(_key('menu-project-p-shop'));
    await _wait(tester);
    await tester.tap(_key('section-analytics'));
    await _wait(tester);
    expect(find.textContaining('3.94'), findsWidgets);
    await tester.tap(_key('section-board'));
    await _wait(tester);
    await tester.tap(find.text('Rails').first);
    await _wait(tester);
    expect(find.text('2 rails · 1 working'), findsOneWidget);
    expect(_beyond(cloud), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what all the computers did in a Spec is beside what the one that has it did', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside());
    await _start(tester, cloud);
    openSpecScreen(tester.element(_key('cloud-home')), projectId: 'p-shop', specId: 3);
    await _wait(tester);
    expect(find.text('12 min of 4 h', skipOffstage: false), findsOneWidget);
    // Against its limit goes only what counts for it; beside it, all of it, and that alone in the bar at the foot.
    final all = find.ancestor(of: find.text('On all your computers', skipOffstage: false), matching: find.byType(Row, skipOffstage: false)).first;
    expect(find.descendant(of: all, matching: find.text('32 min · \$2.09', skipOffstage: false), skipOffstage: false), findsOneWidget);
    expect(find.text('32 min · \$2.09', skipOffstage: false), findsNWidgets(2));
    expect(find.textContaining('12 min', skipOffstage: false), findsOneWidget);
  });

  testWidgets('what is put aside or decided in the inbox is not offered, and a row still opens its Spec', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside());
    await _start(tester, cloud);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(_key('menu-inbox'));
    await _wait(tester);
    expect(_key('inbox-row-p-shop:stopped:2'), findsOneWidget);
    expect(_key('inbox-more-p-shop:stopped:2'), findsNothing);
    expect(_key('inbox-options-p-shop:stopped:2'), findsNothing);
    expect(_key('inbox-desktop-only-p-shop:stopped:2'), findsOneWidget);
    await tester.tap(_key('inbox-open-p-shop:stopped:2'));
    await _wait(tester);
    expect(_key('spec-panel-stopped'), findsOneWidget);
    expect(_beyond(cloud), isEmpty);
  });

  testWidgets('read from the cloud, a row of what waits on the first screen opens its own thing; its title, the list', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside(), carries: true);
    await _start(tester, cloud);
    for (final (row, screen) in [('p-shop:delivery:8', find.byWidgetPredicate((one) => one is SpecScreen && one.specId == 8)), ('p-shop:stopped:2', find.byWidgetPredicate((one) => one is SpecScreen && one.specId == 2))]) {
      await tester.tap(_key('needs-you-$row'));
      await _wait(tester, 12);
      expect(screen, findsOneWidget, reason: row);
      expect(find.byType(InboxScreen, skipOffstage: false), findsNothing);
      Navigator.of(tester.element(find.byType(SpecScreen))).pop();
      await _wait(tester, 12);
    }
    await tester.tap(find.descendant(of: _key('needs-you'), matching: find.byType(InkWell)).first);
    await _wait(tester);
    expect(find.byType(InboxScreen), findsOneWidget);
    expect([...cloud.sent, ...cloud.checks], isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the first screen fits lying down with large letters and three things waiting: what does not is a scroll away', (tester) async {
    await _start(tester, FakeCloud(state: FakeCloud.inside(), carries: true), size: const Size(844, 390), text: 2);
    expect(find.descendant(of: _key('needs-you'), matching: find.byType(InkWell)), findsNWidgets(4));
    expect(tester.takeException(), isNull);
    await tester.drag(_key('home-scroll'), const Offset(0, -2000));
    await _wait(tester);
    expect(_key('cloud-home-connect').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('where there is room, what can be done from the first screen is in the middle of what is left', (tester) async {
    await _start(tester, FakeCloud(state: FakeCloud.inside(), carries: true), size: const Size(834, 1194));
    final card = tester.getRect(_key('needs-you')), home = tester.getRect(_key('cloud-home'));
    expect(home.top - card.bottom, moreOrLessEquals(1194 - home.bottom, epsilon: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a mission has the pill of a direct link: what it used, the plans of its computer and its light', (tester) async {
    final cloud = FakeCloud(opened: true, state: FakeCloud.inside());
    await _start(tester, cloud);
    Finder inPill(String key) => find.descendant(of: find.byType(MissionHeaderPill).last, matching: _key(key));
    LinkState? halo() => tester.widget<LinkHalo>(find.descendant(of: find.byType(MissionHeaderPill).last, matching: find.byType(LinkHalo))).state;
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    expect(_key('cloud-light'), findsOneWidget);
    await tester.tap(_key('menu-project-p-shop'));
    await _wait(tester);
    // A project has no computer of its own: the page picks one that has it open.
    expect(cloud.frames.where((frame) => frame['path'] == '/v1/mcp/specrails_insights').map((frame) => frame['body']), everyElement(allOf(containsPair('project', 'p-shop'), isNot(contains('on')))));
    expect(inPill('ai-quotas'), findsOneWidget);
    expect(inPill('usage-slot'), findsNothing);
    cloud.frames.clear();
    await tester.tap(find.text('Export the customer list as CSV').hitTestable().first);
    await _wait(tester);
    expect(cloud.frames.where((frame) => frame['path'] == '/v1/mcp/specrails_insights').map((frame) => frame['body']), allOf(isNotEmpty, contains(containsPair('on', 'c1'))));
    expect([inPill('usage-slot').evaluate().length, inPill('ai-quotas').evaluate().length], [1, 1]);
    expect(find.descendant(of: inPill('ai-quotas'), matching: find.text('63%')), findsOneWidget);
    expect(_key('cloud-light').hitTestable(), findsNothing);
    expect(halo(), LinkState.online);

    await tester.tap(inPill('usage-slot'));
    await _wait(tester);
    expect(find.text('Look for every use of the list'), findsOneWidget);
    Navigator.of(tester.element(find.text('Look for every use of the list'))).pop();
    await _wait(tester);
    await tester.tap(inPill('ai-quotas'));
    await _wait(tester);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.text('AI quotas')), findsOneWidget);
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await _wait(tester);

    // A drop is told once it lasts, and that it is lost when it goes on.
    cloud.say({...cloud.now, 'offline': true});
    await tester.pump(const Duration(seconds: 2));
    expect(halo(), LinkState.online);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(halo(), LinkState.reconnecting);
    await tester.pump(const Duration(seconds: 16));
    await tester.pump();
    expect(halo(), LinkState.offline);
    cloud.say({...cloud.now, 'offline': false});
    await _wait(tester);
    expect(halo(), LinkState.online);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the menu says whose cloud it is, and that it is the cloud when it does not know', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside({'account': {'name': 'sam-rivera'}}));
    await _start(tester, cloud, size: const Size(320, 568));
    final semantics = tester.ensureSemantics();
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    final name = find.text('sam-rivera').hitTestable();
    expect(name, findsOneWidget);
    expect(find.text('Cloud').hitTestable(), findsNothing);
    // Read aloud, it is said whose it is and that it is the cloud.
    expect(find.semantics.byLabel(RegExp(r'^sam-rivera\nCloud\. ')), findsOne);

    // As long as a name can be there: it is cut before the light.
    final long = 'a' * 39;
    cloud.say({...cloud.now, 'account': {'name': long}});
    await _wait(tester);
    expect(tester.getRect(find.text(long)).right, lessThanOrEqualTo(tester.getRect(_key('cloud-light')).left));
    cloud.say({...cloud.now, 'account': null});
    await _wait(tester);
    expect(find.text('Cloud').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('a computer that leaves no plans in the cloud has no empty place for them', (tester) async {
    final cloud = FakeCloud(opened: true, state: FakeCloud.inside())
      ..answer = (frame) => frame['path'] == '/v1/mcp/specrails_insights' ? (status: 409, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'not_available', 'message': '', 'retryable': false}}) : null;
    await _start(tester, cloud);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(_key('menu-project-p-shop'));
    await _wait(tester);
    await tester.tap(find.text('Export the customer list as CSV').hitTestable().first);
    await _wait(tester);
    expect(_key('ai-quotas'), findsNothing);
    expect(_key('usage-slot'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an account with nothing in the cloud says how to put something there', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside())
      ..answer = (frame) => frame['path'] == '/v1/mcp/specrails_projects' ? (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'items': <Object>[], 'total': 0}}) : null;
    await _start(tester, cloud, size: const Size(320, 568));
    expect(find.text('Nothing in the cloud yet'), findsOneWidget);
    expect(find.textContaining('put a project in a cloud profile'), findsOneWidget);
    expect(_key('cloud-home-menu'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('says which computer it has a direct line with, in the menu and in its mission, and only while it has one', (tester) async {
    Map<String, dynamic> now([Map<String, dynamic> more = const {}]) => FakeCloud.inside({'syncedAt': DateTime.now().toUtc().toIso8601String(), ...more});
    final studio = ((now()['computers'] as List).first as Map)['id'] as String;
    final cloud = FakeCloud(state: now({'live': [studio, 'one-that-nobody-knows']}));
    await _start(tester, cloud);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    expect(find.text('Live with Studio'), findsWidgets);
    expect(_key('cloud-light-live'), findsOneWidget);
    await tester.tap(_key('menu-project-p-shop'));
    await _wait(tester);
    await tester.tap(find.text('Export the customer list as CSV').hitTestable().first);
    await _wait(tester);
    expect(find.textContaining('Working on Studio'), findsOneWidget);
    expect(_key('mission-live'), findsOneWidget);
    expect(find.text('Live now'), findsOneWidget);
    // It is cut: nothing else changes.
    cloud.say(now());
    await _wait(tester);
    expect(_key('mission-live'), findsNothing);
    expect(find.textContaining('Working on Studio'), findsOneWidget);
    // With another computer, it says nothing of this mission; nor out of reach.
    for (final more in <Map<String, dynamic>>[{'live': ['one-that-nobody-knows']}, {'live': [studio], 'offline': true}]) {
      cloud.say(now(more));
      await _wait(tester);
      expect(_key('mission-live'), findsNothing);
      expect(find.textContaining('Live with'), findsNothing);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the server it shows the last copy and says from when', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside({'offline': true, 'syncedAt': DateTime.now().subtract(const Duration(minutes: 7)).toUtc().toIso8601String()}));
    await _start(tester, cloud);
    expect(find.text('No connection · copy from 7 min ago'), findsWidgets);
    expect(_key('cloud-light-offline'), findsNothing);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    // What the phone reads from is said in the menu, and nowhere else.
    expect(_key('cloud-light-offline'), findsOneWidget);
    await tester.tap(_key('cloud-light-offline'));
    expect(cloud.calls.last, 'refresh');
    expect(_key('menu-project-p-shop'), findsOneWidget);
    openSpecScreen(tester.element(_key('cloud-home')), projectId: 'p-shop', specId: 3);
    await _wait(tester);
    expect(find.descendant(of: find.byType(SpecScreen), matching: find.text('No connection · copy from 7 min ago')), findsOneWidget);
  });

  for (final (why, words) in [
    // The cloud does not say which of the two it was.
    ('signed_out', 'it may have been removed on one of your computers, or the account may have been deleted. Nothing from the cloud is left on it.'),
    ('not_invited', 'This GitHub account is not invited yet.'),
    ('blocked', 'This GitHub account cannot use Specrails Cloud.'),
  ]) {
    testWidgets('out of the cloud with a Spec open ($why): nothing of it stays on screen, and why is said', (tester) async {
      final cloud = FakeCloud(state: FakeCloud.inside());
      await _start(tester, cloud);
      openSpecScreen(tester.element(_key('cloud-home')), projectId: 'p-shop', specId: 3);
      await _wait(tester);
      expect(find.byType(SpecScreen), findsOneWidget);
      final asked = cloud.frames.length;
      cloud.say({'session': 'out', 'error': why});
      await _wait(tester);
      expect(find.byType(SpecScreen), findsNothing);
      expect(_key('cloud-step-sign-in'), findsOneWidget);
      expect(tester.widget<Text>(_key('cloud-trouble')).data, contains(words));
      expect(find.textContaining('Export'), findsNothing);
      expect(find.textContaining('sam'), findsNothing);
      // It asks for nothing more by itself, and signing in again is there.
      expect(cloud.frames, hasLength(asked));
      expect(tester.widget<FilledButton>(_key('cloud-sign-in')).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    });
  }

  group('why the phone was put out is said each time the app opens', () {
    /// Put out, and opened again: by then its script has nothing of whoever was in.
    Future<void> putOut(WidgetTester tester) async {
      final cloud = FakeCloud(state: FakeCloud.inside());
      await _start(tester, cloud);
      cloud.say({'session': 'out', 'error': 'blocked'});
      await _wait(tester);
      for (var i = 0; i < 2; i++) {
        await _start(tester, FakeCloud());
        expect(_key('cloud-step-sign-in'), findsOneWidget);
        expect(tester.widget<Text>(_key('cloud-trouble')).data, 'This GitHub account cannot use Specrails Cloud.');
      }
    }

    /// Opened again, it is as if nobody had ever been in.
    Future<void> isForgotten(WidgetTester tester) async {
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
      await _start(tester, FakeCloud());
      expect(find.byType(WelcomeScreen), findsOneWidget);
    }

    testWidgets('until one goes back from there', (tester) async {
      await putOut(tester);
      await tester.tap(_key('cloud-back'));
      await _wait(tester);
      expect(find.byType(WelcomeScreen), findsOneWidget);
      await tester.tap(_key('welcome-cloud'));
      await _wait(tester);
      expect(_key('cloud-trouble'), findsNothing);
      await isForgotten(tester);
    });

    testWidgets('or signs in again', (tester) async {
      await putOut(tester);
      // One that is given up changes nothing.
      await _start(tester, FakeCloud(state: {'session': 'out', 'error': 'access_denied'})..finished = 'failed', answer: '#error=access_denied&state=s');
      expect(tester.widget<Text>(_key('cloud-trouble')).data, startsWith('You did not give permission on GitHub.'));
      await _start(tester, FakeCloud());
      expect(tester.widget<Text>(_key('cloud-trouble')).data, 'This GitHub account cannot use Specrails Cloud.');
      final cloud = FakeCloud();
      await _start(tester, cloud, answer: '#code=c&state=s');
      cloud.say(FakeCloud.inside());
      await _wait(tester);
      expect(_key('cloud-home'), findsOneWidget);
      await isForgotten(tester);
    });

    testWidgets('and not over the computer that the phone is paired with', (tester) async {
      const paired = DesktopConnection(token: 't', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd1');
      final cloud = FakeCloud(state: FakeCloud.inside());
      await _start(tester, cloud, desktop: paired);
      cloud.say({'session': 'out', 'error': 'blocked'});
      await _wait(tester);
      final app = await _start(tester, FakeCloud(), desktop: paired);
      expect(app.read(sourceProvider), DataSource.desktop);
      // It is said where one would sign in.
      Navigator.of(tester.element(find.byType(SplashGate))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
      await _wait(tester);
      await tester.scrollUntilVisible(_key('settings-cloud-sign-in'), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(_key('settings-cloud-sign-in'));
      await _wait(tester);
      expect(tester.widget<Text>(_key('cloud-trouble')).data, 'This GitHub account cannot use Specrails Cloud.');
    });

    testWidgets('signing out is no reason', (tester) async {
      final cloud = FakeCloud(state: FakeCloud.inside());
      final app = await _start(tester, cloud);
      await app.read(cloudProvider.notifier).signOut();
      await _wait(tester);
      expect(find.byType(WelcomeScreen), findsOneWidget);
      await isForgotten(tester);
    });
  });

  testWidgets('the settings: the account, the computers, comparing the letters of one, and signing out', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside());
    await _start(tester, cloud);
    Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _wait(tester);
    // None is paired yet: there is no other one to pair.
    expect(find.descendant(of: _key('pair-another'), matching: find.text('Connect to Desktop')), findsOneWidget);
    // Nothing about a computer that is not paired.
    expect(find.text('Unpair this device'), findsNothing);
    expect(find.text('Device id'), findsNothing);
    await tester.scrollUntilVisible(_key('settings-cloud-sign-out'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('sam'), findsOneWidget);
    expect(find.textContaining('macOS · Seen'), findsOneWidget);
    expect(find.textContaining('Compare the letters'), findsOneWidget);
    await tester.tap(_key('settings-cloud-computer-c2'));
    await _wait(tester);
    await tester.tap(_key('cloud-same'));
    await tester.pump();
    expect(cloud.calls.last, 'confirm c2 7KQM-2XHD-9FTW-B4RC');
    cloud.say(FakeCloud.inside({'computers': [{'id': 'c2', 'name': 'Laptop', 'platform': 'win32', 'compared': true}]}));
    await _wait(tester);
    expect(_key('cloud-computer-done'), findsOneWidget);
    Navigator.of(tester.element(_key('cloud-computer-done'))).pop();
    await _wait(tester);
    await tester.tap(_key('settings-cloud-sign-out'));
    await _wait(tester);
    await tester.tap(_key('cloud-sign-out-yes'));
    await _wait(tester);
    expect(cloud.calls.last, 'sign out');
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the letters of a computer that was compared can be read again, for when it is still to compare them', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside())
      ..again = {'c1': '4TRC-9KJM-2XWP-6HDB'}
      ..spelling = Completer();
    await _start(tester, cloud);
    Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _wait(tester);
    await tester.scrollUntilVisible(_key('settings-cloud-computer-c1'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Letters checked'), findsOneWidget);
    await tester.tap(_key('settings-cloud-computer-c1'));
    await _wait(tester);
    // They take a while, and that is seen.
    expect(_key('cloud-computer-spelling'), findsOneWidget);
    expect(_key('cloud-computer-done'), findsNothing);
    cloud.spelling!.complete();
    await _wait(tester);
    expect(find.bySemanticsLabel(RegExp('Letters: 4, T, R, C, 9, K, J, M, 2, X, W, P, 6, H, D, B')), findsOneWidget);
    await tester.tap(_key('cloud-not-same'));
    await _wait(tester);
    expect(_key('cloud-differ'), findsOneWidget);
    await tester.tap(_key('cloud-look-again'));
    await _wait(tester);
    await tester.tap(_key('cloud-same'));
    await _wait(tester);
    expect(cloud.calls.last, 'confirm c1 4TRC-9KJM-2XWP-6HDB');
    expect(_key('cloud-computer-done'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a script from before the letters could be read again leaves that computer as it was', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside());
    await _start(tester, cloud);
    Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _wait(tester);
    await tester.scrollUntilVisible(_key('settings-cloud-computer-c1'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(_key('settings-cloud-computer-c1'));
    await _wait(tester);
    expect(find.byType(CloudComputerScreen), findsNothing);
    expect(cloud.calls.where((call) => call.startsWith('letters')), isEmpty);
  });

  testWidgets('signing out is out on screen before the cloud knows, and that it could not be told is said wherever one is', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside())..telling = Completer()..told = 'not_told';
    await _start(tester, cloud);
    Navigator.of(tester.element(_key('cloud-home'))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _wait(tester);
    await tester.scrollUntilVisible(_key('settings-cloud-sign-out'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(_key('settings-cloud-sign-out'));
    await _wait(tester);
    await tester.tap(_key('cloud-sign-out-yes'));
    await _wait(tester);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await _wait(tester, 100);
    cloud.telling!.complete();
    await _wait(tester);
    expect(find.descendant(of: find.byType(SnackBar), matching: find.textContaining('Specrails Cloud could not be told, so this phone may still appear in your account')), findsOneWidget);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('who signs out and in again has the projects once more', (tester) async {
    final cloud = FakeCloud(opened: true, carries: true, state: FakeCloud.inside());
    final app = await _start(tester, cloud);
    await app.read(cloudProvider.notifier).signOut();
    await _wait(tester);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    cloud.say(FakeCloud.inside());
    await _wait(tester);
    expect(_key('cloud-home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('in the settings, one of two computers is forgotten, and then the one in use is unpaired', (tester) async {
    const studio = DesktopConnection(token: 't', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd1');
    const laptop = DesktopConnection(token: 't', hubName: 'Laptop', hubInstanceId: 'h2', deviceId: 'd2');
    final app = await _start(tester, FakeCloud()), desktops = app.read(desktopProvider.notifier);
    await desktops.setConnection(studio);
    await desktops.setConnection(laptop);
    await _wait(tester);
    Navigator.of(tester.element(find.byType(SplashGate))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _wait(tester);
    expect(find.descendant(of: _key('paired-h2'), matching: find.text('In use')), findsOneWidget);
    await tester.tap(find.byTooltip('Forget this Desktop'));
    await _wait(tester);
    expect(_key('paired-h1'), findsNothing);
    expect(_key('paired-h2'), findsOneWidget);
    await desktops.unpair();
    await _wait(tester);
    expect(_key('paired-h2'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with a computer paired it comes first; the cloud is offered while it does not answer, and chosen in the settings', (tester) async {
    const paired = DesktopConnection(token: 't', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd1');
    final cloud = FakeCloud(state: FakeCloud.inside());
    final app = await _start(tester, cloud, desktop: paired);
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(_key('cloud-home'), findsNothing);
    expect(cloud.asked, isEmpty);
    await tester.tap(_key('cloud-offer'));
    await _wait(tester);
    expect(_key('cloud-home'), findsOneWidget);
    // Back to it, by name.
    await tester.tap(find.text('Use Studio'));
    await _wait(tester);
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(_key('cloud-home'), findsNothing);
    Navigator.of(tester.element(find.byType(SplashGate))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _wait(tester);
    await tester.scrollUntilVisible(_key('settings-cloud-use'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(_key('settings-cloud-use'));
    await _wait(tester);
    expect(app.read(sourceProvider), DataSource.cloud);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(_key('cloud-home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cloud that opens late does not close what somebody without a computer was doing', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside())..opening = Completer();
    final app = await _start(tester, cloud);
    await _wait(tester, 40);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    await tester.tap(find.text('Connect to Desktop'));
    await _wait(tester);
    expect(find.byType(PairingScreen), findsOneWidget);
    cloud.opening!.complete();
    await _wait(tester);
    expect(app.read(sourceProvider), DataSource.cloud);
    expect(find.byType(PairingScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(PairingScreen))).pop();
    await _wait(tester);
    expect(_key('cloud-home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page left behind while it can still be read says so, and can be loaded again', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside());
    await _start(tester, cloud);
    expect(find.text('This page is out of date'), findsNothing);
    cloud.say(FakeCloud.inside({'needsUpdate': true}));
    await _wait(tester);
    expect(find.text('This page is out of date'), findsOneWidget);
    await tester.ensureVisible(_key('cloud-reload'));
    await tester.tap(_key('cloud-reload'));
    expect(cloud.calls, contains('reload'));
  });

  testWidgets('a profile that is not here yet is said, with the letters that are missing to have it', (tester) async {
    const computer = {'id': 'c9', 'name': 'Workshop', 'platform': 'darwin', 'lastSeenAt': '2026-01-01T00:00:00.000Z', 'compared': false, 'letters': 'AAAA-BBBB'};
    var waits = true;
    final cloud = FakeCloud(state: FakeCloud.inside({'computers': [computer]}));
    cloud.answer = (frame) => waits && '${frame['path']}'.endsWith('specrails_projects')
        ? (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': (FakeCloud.fixture['answers'] as Map)['specrails_projects list'], 'warnings': ['partial: 1 profile is still being prepared']})
        : null;
    await _start(tester, cloud);
    expect(_key('cloud-missing'), findsOneWidget);
    await tester.ensureVisible(_key('cloud-compare-c9'));
    await tester.tap(_key('cloud-compare-c9'));
    await _wait(tester);
    expect(find.byType(CloudComputerScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(CloudComputerScreen))).pop();
    await _wait(tester);

    waits = false;
    cloud.push({'type': 'hub.projects'});
    await _wait(tester);
    expect(_key('cloud-missing'), findsNothing);

    // Nobody says that there is a new one: the next look finds it.
    waits = true;
    cloud.say({...cloud.now, 'syncedAt': DateTime.now().toUtc().toIso8601String()});
    await _wait(tester);
    expect(_key('cloud-missing'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed in and with no computer to let it in, it can still be connected directly to one', (tester) async {
    await _start(tester, FakeCloud(state: {'session': 'waiting', 'account': {'name': 'sam'}, 'approvers': <Object>[]}));
    expect(_key('cloud-step-no-computer'), findsOneWidget);
    await tester.ensureVisible(_key('cloud-connect'));
    await tester.tap(_key('cloud-connect'));
    await _wait(tester);
    expect(find.byType(PairingScreen), findsOneWidget);
  });
}
