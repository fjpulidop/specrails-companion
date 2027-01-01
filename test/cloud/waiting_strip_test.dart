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
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/cloud/cloud_strip.dart';
import 'package:specrails_companion/data/inbox_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/inbox/inbox_screen.dart';
import 'package:specrails_companion/features/settings/settings_screen.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/welcome/welcome_flow.dart';
import 'package:specrails_companion/main.dart';

import 'fake_cloud.dart';

Finder _key(String key) => find.byKey(ValueKey(key));
final _strip = _key('waiting-strip');

Future<void> _wait(WidgetTester tester, [int times = 10]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<ProviderContainer> _start(WidgetTester tester, FakeCloud cloud, {DesktopConnection? desktop, Size size = const Size(390, 844), String language = 'en', double text = 1}) async {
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
      cloudAnswerProvider.overrideWithValue(''),
      initialLanguageProvider.overrideWithValue(language),
      reconnectControllerProvider.overrideWithValue(null),
    ],
    child: const CompanionApp(),
  ));
  await _wait(tester, 20);
  return ProviderScope.containerOf(tester.element(find.byType(SplashGate, skipOffstage: false)));
}

void _hide(WidgetTester tester) {
  for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void _show(WidgetTester tester) {
  for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

/// To a screen that does not say what waits, over the one there is.
Future<void> _goElsewhere(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(SplashGate))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Center(child: Text('Elsewhere')))));
  await _wait(tester);
}

/// The page is hidden, [meanwhile] happens, and it is seen again.
Future<void> _comeBack(WidgetTester tester, [void Function()? meanwhile]) async {
  _hide(tester);
  meanwhile?.call();
  _show(tester);
  await _wait(tester);
}

/// Opened with nothing waiting, on a screen that does not say what waits, and [title] began to wait meanwhile: the strip says it.
Future<(FakeCloud, ProviderContainer)> _told(WidgetTester tester, String title, {Size size = const Size(390, 844), String language = 'en', double text = 1}) async {
  final waiting = <String>{}, cloud = _cloud(waiting);
  final app = await _start(tester, cloud, size: size, language: language, text: text);
  await _goElsewhere(tester);
  await _comeBack(tester, () => waiting.add(title));
  expect(_strip, findsOneWidget);
  return (cloud, app);
}

/// A cloud where only the ones of [waiting] wait, by the title of each.
FakeCloud _cloud(Set<String> waiting, {Map<String, dynamic>? state}) {
  final cloud = FakeCloud(carries: true, state: state ?? FakeCloud.inside());
  cloud.answer = (frame) {
    final reply = cloud.usual(frame), json = reply.json;
    if (json is! Map || json['data'] is! Map) return reply;
    bool stays(Object? row) => row is! Map || !const {'Taxes on the invoice', 'Prices in several currencies', 'Send the receipt by email'}.contains(row['title']) || waiting.contains(row['title']);
    return (status: reply.status, json: {...json, 'data': {for (final MapEntry(:key, :value) in (json['data'] as Map).entries) key: value is List ? value.where(stays).toList() : value}});
  };
  return cloud;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('it says the newest thing that waits; the cross puts it away', (tester) async {
    final waiting = <String>{};
    await _start(tester, _cloud(waiting));
    await _goElsewhere(tester);
    await _comeBack(tester, () => waiting.addAll({'Taxes on the invoice', 'Send the receipt by email'}));
    expect(find.descendant(of: _strip, matching: find.text('Waiting for you: Taxes on the invoice')), findsOneWidget);
    await tester.tap(_key('strip-close'));
    await _wait(tester);
    expect(_strip, findsNothing);
    // Coming back to the same does not bring it again.
    await _comeBack(tester);
    expect(_strip, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shown again, only what began to wait meanwhile', (tester) async {
    final waiting = {'Send the receipt by email'};
    final app = await _start(tester, _cloud(waiting));
    await _goElsewhere(tester);
    await _comeBack(tester);
    expect(_strip, findsNothing);
    await _comeBack(tester, () => waiting.add('Prices in several currencies'));
    expect(find.descendant(of: _strip, matching: find.text('Waiting for you: Prices in several currencies')), findsOneWidget);
    // The person sees it, decides it somewhere else, and it goes by itself.
    waiting.remove('Prices in several currencies');
    await app.read(inboxProvider.notifier).refresh();
    await _wait(tester);
    expect(_strip, findsNothing);
  });

  testWidgets('of an engine it says what it needs and which one it is, and of git what it needs', (tester) async {
    final cloud = _cloud({}), asks = <(String, String)>[];
    final others = cloud.answer!;
    cloud.answer = (frame) => !'${frame['path']}'.endsWith('specrails_inbox') ? others(frame) : (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'total': asks.length, 'items': [
      for (final (of, title) in asks)
        {'ref': 'inbox:p-shop:engine:$of', 'id': 'p-shop:engine:$of', 'kind': 'engine', 'project': 'p-shop', 'projectId': 'p-shop', 'projectName': 'Shop', 'title': title, 'detail': 'API Error: 401.', 'at': '2026-12-23T10:00:00Z', 'subject': 'spec:shop/3', 'engine': {'of': of, 'why': 'signin'}, 'state': {'version': of}},
    ]}});
    await _start(tester, cloud);
    await _goElsewhere(tester);
    await _comeBack(tester, () => asks.add(('claude', 'Claude Code')));
    expect(find.descendant(of: _strip, matching: find.text('Waiting for you: Sign-in needed · Claude')), findsOneWidget);
    await _comeBack(tester, () => asks..clear()..add(('git', 'Git')));
    expect(find.descendant(of: _strip, matching: find.text('Waiting for you: Git needs you')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('seen again without a connection yet, what is new is said', () {
    final out = FakeCloud.inside({'offline': true});
    void isSaid(String title) => expect(find.descendant(of: _strip, matching: find.text('Waiting for you: $title')), findsOneWidget);

    testWidgets('as soon as the cloud answers', (tester) async {
      final waiting = {'Send the receipt by email'}, cloud = _cloud(waiting);
      await _start(tester, cloud);
      await _goElsewhere(tester);
      await _comeBack(tester, () => cloud.say(out));
      await tester.pump(const Duration(minutes: 1));
      expect(_strip, findsNothing);
      waiting.add('Taxes on the invoice');
      cloud.say(FakeCloud.inside());
      await _wait(tester);
      isSaid('Taxes on the invoice');
      // Once said, the connection coming and going does not bring it again.
      await tester.tap(_key('strip-close'));
      await _wait(tester);
      cloud.say(out);
      await _wait(tester);
      cloud.say(FakeCloud.inside());
      await _wait(tester);
      expect(_strip, findsNothing);
    });

    testWidgets('also when the page is hidden again before that', (tester) async {
      final waiting = {'Send the receipt by email'}, cloud = _cloud(waiting);
      final app = await _start(tester, cloud);
      await _goElsewhere(tester);
      await _comeBack(tester, () => cloud.say(out));
      // Needs you knows it before the strip does.
      waiting.add('Taxes on the invoice');
      await app.read(inboxProvider.notifier).refresh();
      await _comeBack(tester, () => cloud.say(FakeCloud.inside()));
      isSaid('Taxes on the invoice');
    });

    testWidgets('but not over what a notice opens meanwhile', (tester) async {
      final waiting = {'Send the receipt by email'}, cloud = _cloud(waiting);
      final app = await _start(tester, cloud);
      await _comeBack(tester, () => cloud.say(out));
      cloud.tap!('inbox');
      await _wait(tester);
      waiting.add('Taxes on the invoice');
      cloud.say(FakeCloud.inside());
      await _wait(tester);
      expect([app.read(waitingStripProvider), _strip.evaluate()], [isNull, isEmpty]);
    });
  });

  testWidgets('Open leads to it, and asks for nothing', (tester) async {
    final (cloud, _) = await _told(tester, 'Taxes on the invoice');
    await tester.tap(_key('strip-open'));
    await _wait(tester);
    expect(_strip, findsNothing);
    expect(find.byType(SpecScreen), findsOneWidget);
    expect(tester.widget<SpecScreen>(find.byType(SpecScreen)).specId, 8);
    expect([...cloud.sent, ...cloud.checks], isEmpty);
    expect(cloud.calls.where((call) => call != 'open' && call != 'refresh'), isEmpty);
  });

  group('where a list says it already', () {
    testWidgets('the home, with the card in view: neither when it opens nor when it is seen again', (tester) async {
      for (final size in [const Size(390, 844), const Size(1366, 1024)]) {
        final waiting = {'Send the receipt by email'}, app = await _start(tester, _cloud(waiting), size: size);
        expect(_key('needs-you'), findsOneWidget);
        // There is something to say, and the card says it.
        expect(app.read(waitingStripProvider)?.title, 'Send the receipt by email');
        expect(_strip, findsNothing, reason: '$size');
        await _comeBack(tester, () => waiting.add('Taxes on the invoice'));
        expect(_key('needs-you-p-shop:delivery:8'), findsOneWidget);
        expect(app.read(waitingStripProvider)?.title, 'Taxes on the invoice');
        expect(_strip, findsNothing, reason: '$size');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the home, with the card scrolled out of view: it is there, and goes when the card comes back', (tester) async {
      await _start(tester, _cloud({'Taxes on the invoice', 'Prices in several currencies', 'Send the receipt by email'}), size: const Size(844, 390), text: 2);
      expect(_strip, findsNothing);
      final home = _key('home-scroll');
      await tester.drag(home, const Offset(0, -500));
      await _wait(tester);
      expect(find.descendant(of: _strip, matching: find.text('Waiting for you: Taxes on the invoice')), findsOneWidget);
      // A finger under it: on it, the page does not move.
      await tester.dragFrom(const Offset(422, 360), const Offset(0, 900));
      await _wait(tester);
      expect(_strip, findsNothing);
    });

    testWidgets('the home, under the menu: the card is out of view', (tester) async {
      final waiting = {'Send the receipt by email'};
      await _start(tester, _cloud(waiting));
      await tester.tap(_key('open-menu'));
      await _wait(tester);
      await _comeBack(tester, () => waiting.add('Taxes on the invoice'));
      expect(_strip, findsOneWidget);
    });

    testWidgets('the home, once nothing waits there: neither of the two', (tester) async {
      final waiting = {'Taxes on the invoice'}, app = await _start(tester, _cloud(waiting));
      waiting.clear();
      await app.read(inboxProvider.notifier).refresh();
      await _wait(tester);
      expect([_key('needs-you').evaluate(), _strip.evaluate(), app.read(waitingStripProvider)], [isEmpty, isEmpty, isNull]);
    });

    testWidgets('Needs you, whatever part of it is on screen; over it, another screen does not say it', (tester) async {
      final waiting = {'Send the receipt by email'}, app = await _start(tester, _cloud(waiting));
      await tester.tap(_key('open-menu'));
      await _wait(tester);
      await tester.tap(_key('menu-inbox'));
      await _wait(tester);
      await _comeBack(tester, () => waiting.add('Taxes on the invoice'));
      expect(_key('inbox-row-p-shop:delivery:8'), findsOneWidget);
      expect(app.read(waitingStripProvider)?.title, 'Taxes on the invoice');
      expect(_strip, findsNothing);
      await _goElsewhere(tester);
      await _comeBack(tester, () => waiting.add('Prices in several currencies'));
      expect(_strip, findsOneWidget);
    });

    testWidgets('its own screen: what waits is there, and another thing is said over it', (tester) async {
      final waiting = {'Taxes on the invoice'}, app = await _start(tester, _cloud(waiting));
      await tester.tap(_key('needs-you-p-shop:delivery:8'));
      await _wait(tester);
      expect(tester.widget<SpecScreen>(find.byType(SpecScreen)).specId, 8);
      waiting.clear();
      await app.read(inboxProvider.notifier).refresh();
      await _comeBack(tester, () => waiting.add('Taxes on the invoice'));
      expect(app.read(waitingStripProvider)?.title, 'Taxes on the invoice');
      expect(_strip, findsNothing);
      await _comeBack(tester, () => waiting.add('Prices in several currencies'));
      expect(find.descendant(of: _strip, matching: find.text('Waiting for you: Prices in several currencies')), findsOneWidget);
    });
  });

  testWidgets('it comes over the page: nothing moves, and a finger on its way touches what it was going to touch', (tester) async {
    final waiting = <String>{}, cloud = _cloud(waiting);
    final app = await _start(tester, cloud);
    expect(_strip, findsNothing);
    // Over everything, also over another screen.
    var taps = 0;
    Navigator.of(tester.element(find.byType(SplashGate))).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(body: Align(alignment: Alignment.topCenter, child: SizedBox(height: 200, width: 390, child: TextButton(key: const ValueKey('below'), onPressed: () => taps++, child: const Text('Below'))))),
    ));
    await _wait(tester);
    final before = tester.getRect(_key('below'));
    _hide(tester);
    waiting.add('Taxes on the invoice');
    _show(tester);
    for (var i = 0; i < 60 && _strip.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(_strip, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    final over = tester.getCenter(_key('strip-open'));
    expect(before.contains(over), isTrue);
    await tester.tapAt(over);
    expect(taps, 1);
    expect(tester.getRect(_key('below')), before);
    await _wait(tester);
    expect(tester.getRect(_key('below')), before);
    await tester.tapAt(over);
    await _wait(tester);
    expect(taps, 1);
    expect(_strip, findsNothing);
    expect(app.read(waitingStripProvider), isNull);
    expect(find.byType(SpecScreen), findsOneWidget);
  });

  testWidgets('a notice that opens the page, or is tapped with it open, says it already', (tester) async {
    final cloud = _cloud({'Taxes on the invoice'})..brought = 'inbox';
    final app = await _start(tester, cloud);
    expect([app.read(waitingStripProvider), _strip.evaluate()], [isNull, isEmpty]);
    final (open, other) = await _told(tester, 'Taxes on the invoice');
    open.tap!('inbox');
    await _wait(tester);
    expect([other.read(waitingStripProvider), _strip.evaluate()], [isNull, isEmpty]);
  });

  testWidgets('it does not follow the person to another screen', (tester) async {
    await _told(tester, 'Taxes on the invoice');
    Navigator.of(tester.element(find.text('Elsewhere'))).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _wait(tester);
    expect(_strip, findsNothing);
    // Nor from the home, where the card said it.
    final app = await _start(tester, _cloud({'Taxes on the invoice'}));
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    expect([app.read(waitingStripProvider), _strip.evaluate()], [isNull, isEmpty]);
  });

  testWidgets('not of a computer connected directly, which tells its own', (tester) async {
    final cloud = _cloud({'Taxes on the invoice'});
    final app = await _start(tester, cloud, desktop: const DesktopConnection(token: 't', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd1'));
    _hide(tester);
    _show(tester);
    await _wait(tester);
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(_strip, findsNothing);
  });

  testWidgets('hidden again while it is still looking, what is new is said on the next return', (tester) async {
    final waiting = {'Send the receipt by email'}, cloud = _cloud(waiting);
    final app = await _start(tester, cloud);
    await _goElsewhere(tester);
    _hide(tester);
    waiting.add('Taxes on the invoice');
    cloud.looking = Completer();
    _show(tester);
    // Needs you knows it before the strip had time to say it.
    await app.read(inboxProvider.notifier).refresh();
    await _wait(tester, 2);
    expect(_strip, findsNothing);
    _hide(tester);
    await _wait(tester, 2);
    _show(tester);
    cloud.looking!.complete();
    await _wait(tester);
    expect(find.descendant(of: _strip, matching: find.textContaining('Taxes on the invoice')), findsOneWidget);
  });

  testWidgets('tapped with the page hidden, the notice opens before the page is seen: the strip does not come after it', (tester) async {
    final waiting = {'Send the receipt by email'}, cloud = _cloud(waiting);
    final app = await _start(tester, cloud);
    _hide(tester);
    waiting.add('Taxes on the invoice');
    cloud.looking = Completer();
    cloud.tap!('inbox');
    _show(tester);
    await _wait(tester);
    expect(find.byType(InboxScreen), findsOneWidget);
    cloud.looking!.complete();
    await _wait(tester);
    expect([app.read(waitingStripProvider), _strip.evaluate()], [isNull, isEmpty]);
  });

  for (final language in languageNames.keys) {
    testWidgets('$language: it fits, with large text and lying down, and what it does is said', (tester) async {
      final semantics = tester.ensureSemantics();
      // Seen again, it looks at the language that was chosen.
      SharedPreferences.setMockInitialValues({languageKey: language});
      for (final (size, text) in [(const Size(320, 568), 1.8), (const Size(844, 390), 1.3), (const Size(1366, 1024), 1.0)]) {
        await _told(tester, 'Taxes on the invoice', language: language, size: size, text: text);
        expect(tester.takeException(), isNull, reason: '$size');
        final at = tester.getRect(_strip);
        expect(at.left >= 0 && at.right <= size.width && at.height < size.height * .4, isTrue, reason: '$size $at');
        expect(find.descendant(of: _strip, matching: find.text(translations[language]!['Open']!)), findsOneWidget);
        expect(tester.getSemantics(_key('strip-close')), isSemantics(label: translations[language]!['Dismiss'], isButton: true, hasTapAction: true));
        expect(tester.getSize(_key('strip-close')).shortestSide, greaterThanOrEqualTo(44));
      }
      semantics.dispose();
    });
  }
}
