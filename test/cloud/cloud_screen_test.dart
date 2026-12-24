import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/device_stub.dart' as browser;
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/core/cloud_address.dart';
import 'package:specrails_companion/features/cloud/cloud_screen.dart';

import 'fake_cloud.dart';

const _letters = '7KQM-2XHD-9FTW-B4RC';
Map<String, dynamic> _waiting([List<Map<String, dynamic>>? approvers]) => {
  'session': 'waiting',
  'account': {'name': 'sam'},
  'approvers': approvers ?? [{'id': 'c1', 'name': 'Studio', 'letters': _letters, 'confirmed': false}],
};

/// The way into the cloud, opened as the app opens it.
Future<ProviderContainer> _open(WidgetTester tester, FakeCloud cloud, {String answer = '', CloudPlace? place, String language = 'en', Size size = const Size(390, 844), double text = 1, TargetPlatform platform = TargetPlatform.android, bool dark = true}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final app = ProviderContainer(overrides: [
    cloudHostProvider.overrideWithValue(cloud),
    cloudAnswerProvider.overrideWithValue(answer),
    initialLanguageProvider.overrideWithValue(language),
    reconnectControllerProvider.overrideWithValue(null),
    if (place != null) cloudPlaceProvider.overrideWithValue(place),
  ]);
  addTearDown(app.dispose);
  await app.read(cloudProvider.notifier).start(answer);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: app,
    child: MaterialApp(
      locale: Locale(language),
      supportedLocales: languageNames.keys.map(Locale.new),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildAppTheme(platform: platform, brightness: dark ? Brightness.dark : Brightness.light),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
      home: const CloudScreen(),
    ),
  ));
  await tester.pump();
  return app;
}

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _step(String id) => _key('cloud-step-$id');

/// What the screen says, in order.
List<String> _words() => [
  for (final text in find.byType(Text).evaluate()) (text.widget as Text).data ?? (text.widget as Text).textSpan!.toPlainText(),
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('signing in says what the cloud and a lost phone can do, and goes to the cloud', (tester) async {
    final cloud = FakeCloud();
    await _open(tester, cloud);
    expect(_step('sign-in'), findsOneWidget);
    expect(_words().join(' '), allOf(contains('encrypted'), contains('Whoever has this phone unlocked'), contains('in Settings > Profiles, and on each one it is paired with, in Settings > Mobile.')));
    await tester.ensureVisible(_key('cloud-sign-in'));
    await tester.tap(_key('cloud-sign-in'));
    await tester.pump();
    expect(cloud.went, [cloud.signInAddress]);
    expect(_step('busy'), findsOneWidget);
  });

  testWidgets('each reason for not signing in is said in words, and it can be tried again', (tester) async {
    final cloud = FakeCloud(), said = <String>{};
    await _open(tester, cloud);
    for (final error in ['access_denied', 'not_invited', 'no_room', 'blocked', 'slow_down', 'github_unavailable', 'too_many_phones', 'failed', 'signed_out', 'something new']) {
      cloud.say({'session': 'out', 'error': error});
      await tester.pump();
      final text = tester.widget<Text>(_key('cloud-trouble')).data!;
      expect(text, isNot(contains(error)));
      said.add(text);
      expect(tester.widget<FilledButton>(_key('cloud-sign-in')).onPressed, isNotNull);
    }
    expect(said, hasLength(9));
  });

  testWidgets('a cloud that is full, and an account that cannot use it, are told as what they are', (tester) async {
    final cloud = FakeCloud();
    await _open(tester, cloud, answer: '#error=no_room&state=s');
    for (final (error, words) in [
      ('no_room', 'Specrails Cloud is full for now. You can go on using Specrails on your computer, and try again later.'),
      ('blocked', 'This GitHub account cannot use Specrails Cloud.'),
    ]) {
      cloud.say({'session': 'out', 'error': error});
      await tester.pump();
      expect(_step('sign-in'), findsOneWidget);
      expect(tester.widget<Text>(_key('cloud-trouble')).data, words);
    }
  });

  testWidgets('what the cloud keeps can be read before signing in: a quiet link under the button', (tester) async {
    final cloud = FakeCloud();
    browser.openedUrl = null;
    await _open(tester, cloud);
    expect(find.descendant(of: _key('cloud-privacy'), matching: find.text('Privacy notice')), findsOneWidget);
    expect(tester.getTopLeft(_key('cloud-privacy')).dy, greaterThan(tester.getBottomLeft(_key('cloud-sign-in')).dy));
    await tester.ensureVisible(_key('cloud-privacy'));
    await tester.tap(_key('cloud-privacy'));
    await tester.pump();
    expect(browser.openedUrl, 'https://specrails.dev/privacy');
    // The page stays as it was, and nobody was taken to sign in.
    expect(_step('sign-in'), findsOneWidget);
    expect(cloud.went, isEmpty);
    // It is for whoever has not signed in yet.
    cloud.say(_waiting());
    await tester.pump();
    expect(_key('cloud-privacy'), findsNothing);
  });

  testWidgets('a page where the cloud does not open says that, not that signing in failed, and can be loaded again', (tester) async {
    for (final cloud in [FakeCloud(ready: false), FakeCloud()..opens = false]) {
      await _open(tester, cloud);
      expect(find.text('The cloud could not be opened on this page. Reload it.'), findsOneWidget);
      expect(_key('cloud-sign-in'), findsNothing);
      await tester.ensureVisible(_key('cloud-reload'));
      await tester.tap(_key('cloud-reload'));
      expect(cloud.calls.last, 'reload');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the letters are big, one by one, and read aloud one by one', (tester) async {
    final semantics = tester.ensureSemantics();
    final cloud = FakeCloud();
    await _open(tester, cloud);
    cloud.say(_waiting());
    await tester.pump();
    expect(_step('compare'), findsOneWidget);
    final signs = [for (final text in find.descendant(of: _key('cloud-letters'), matching: find.byType(Text)).evaluate()) (text.widget as Text)];
    expect(signs.map((sign) => sign.data).join(), _letters.replaceAll('-', ''));
    expect(signs.every((sign) => sign.style!.fontSize! >= 28), isTrue);
    expect(find.bySemanticsLabel('Letters: 7, K, Q, M, 2, X, H, D, 9, F, T, W, B, 4, R, C'), findsOneWidget);
    expect(find.textContaining('On Studio, open Specrails in Settings > Profiles'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the same letters are confirmed for that computer, and then it waits for it', (tester) async {
    final cloud = FakeCloud();
    await _open(tester, cloud);
    cloud.say(_waiting());
    await tester.pump();
    await tester.tap(_key('cloud-same'));
    await tester.pump();
    expect(cloud.calls.last, 'confirm c1 $_letters');
    cloud.say(_waiting([{'id': 'c1', 'name': 'Studio', 'letters': _letters, 'confirmed': true}]));
    await tester.pump();
    expect(_step('accept'), findsOneWidget);
    expect(find.textContaining('On Studio, say that the letters are the same'), findsOneWidget);
  });

  testWidgets('different letters stop here: update first, and nothing is confirmed', (tester) async {
    final cloud = FakeCloud();
    await _open(tester, cloud);
    cloud.say(_waiting());
    await tester.pump();
    await tester.tap(_key('cloud-not-same'));
    await tester.pump();
    expect(tester.widget<Text>(_key('cloud-differ')).data, contains('Update Specrails on Studio first'));
    expect(_key('cloud-same'), findsNothing);
    expect(cloud.calls.where((call) => call.startsWith('confirm')), isEmpty);
    // Other letters are another comparison.
    cloud.say(_waiting([{'id': 'c1', 'name': 'Studio', 'letters': 'AAAA-BBBB-CCCC-DDDD', 'confirmed': false}]));
    await tester.pump();
    expect(_key('cloud-differ'), findsNothing);
    // They changed under the finger: said, and not taken as good.
    cloud.confirmed = 'letters_differ';
    await tester.tap(_key('cloud-same'));
    await tester.pump();
    expect(tester.widget<Text>(_key('cloud-compare-trouble')).data, contains('The letters changed'));
  });

  testWidgets('with several computers each one shows its own letters', (tester) async {
    final cloud = FakeCloud();
    await _open(tester, cloud);
    cloud.say(_waiting([
      {'id': 'c1', 'name': 'Studio', 'letters': _letters, 'confirmed': false},
      {'id': 'c2', 'name': 'Laptop', 'letters': 'AAAA-BBBB-CCCC-DDDD', 'confirmed': false},
      {'id': 'c3', 'name': 'Broken', 'letters': '<b>', 'confirmed': false},
    ]));
    await tester.pump();
    await tester.ensureVisible(_key('cloud-other-computer'));
    await tester.tap(_key('cloud-other-computer'));
    await tester.pump();
    expect(find.textContaining('On Laptop'), findsOneWidget);
    await tester.ensureVisible(_key('cloud-same'));
    await tester.tap(_key('cloud-same'));
    await tester.pump();
    expect(cloud.calls.last, 'confirm c2 AAAA-BBBB-CCCC-DDDD');
    // What has no letters is not a computer to compare with.
    expect(find.textContaining('Broken'), findsNothing);
  });

  testWidgets('waiting without a computer, preparing, the first time and an old page', (tester) async {
    final cloud = FakeCloud();
    await _open(tester, cloud);
    cloud.say(_waiting([]));
    await tester.pump();
    expect(_step('no-computer'), findsOneWidget);
    cloud.say(FakeCloud.inside({'reading': 'preparing'}));
    await tester.pump();
    expect(_step('preparing'), findsOneWidget);
    // Keys only come from a computer checked here: the one that is not can be compared meanwhile.
    expect(find.textContaining('On Laptop'), findsOneWidget);
    cloud.say(FakeCloud.inside({'reading': 'first'}));
    await tester.pump();
    expect(_step('first'), findsOneWidget);
    cloud.say(FakeCloud.inside({'reading': 'preparing', 'needsUpdate': true}));
    await tester.pump();
    await tester.tap(_key('cloud-reload'));
    expect(cloud.calls.last, 'reload');
  });

  testWidgets('just opened, with or without a connection: it does not say that a computer is preparing anything', (tester) async {
    final cloud = FakeCloud();
    await _open(tester, cloud);
    cloud.say(FakeCloud.inside({'reading': 'nothing', 'syncedAt': null}));
    await tester.pump();
    expect(_step('opening'), findsOneWidget);
    cloud.say(FakeCloud.inside({'reading': 'nothing', 'syncedAt': null, 'offline': true}));
    await tester.pump();
    expect(_step('offline'), findsOneWidget);
    await tester.tap(_key('cloud-try-again'));
    expect(cloud.calls.last, 'refresh');
    // Still a way out with no connection.
    expect(_key('cloud-sign-out'), findsOneWidget);
    cloud.say({..._waiting([]), 'offline': true});
    await tester.pump();
    expect(_step('offline'), findsOneWidget);
    // Somebody comparing letters is not interrupted.
    cloud.say({..._waiting(), 'offline': true});
    await tester.pump();
    expect(_step('compare'), findsOneWidget);
  });

  testWidgets('signing out asks first, and what it could not do is said', (tester) async {
    final cloud = FakeCloud()..signsOut = false;
    await _open(tester, cloud);
    cloud.say(_waiting([]));
    await tester.pump();
    // Nowhere to go back to: the way out is signing out.
    expect(_key('cloud-back'), findsNothing);
    await tester.tap(_key('cloud-sign-out'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(cloud.calls, isNot(contains('sign out')));
    await tester.tap(_key('cloud-sign-out-yes'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(cloud.calls.last, 'sign out');
    expect(find.textContaining('Signing out did not finish'), findsWidgets);
  });

  testWidgets('a cloud that could not be told of it is said where one signs in, until it is not true any more', (tester) async {
    final cloud = FakeCloud()..told = 'not_told';
    final app = await _open(tester, cloud);
    cloud.say(_waiting([]));
    await app.read(cloudProvider.notifier).signOut();
    await tester.pump();
    expect(_step('sign-in'), findsOneWidget);
    expect(tester.widget<Text>(_key('cloud-trouble')).data, allOf(contains('signed out on this phone'), contains('could not be told'), contains('in Settings > Profiles')));
    // In again, from another tab.
    cloud.say(_waiting([]));
    await tester.pump();
    expect(_step('no-computer'), findsOneWidget);
    expect(_key('cloud-trouble'), findsNothing);
  });

  testWidgets('at another address it says which one and opens it; native, that it is on the web', (tester) async {
    await _open(tester, FakeCloud(page: 'https://specrails.dev/companion/'));
    expect(_step('elsewhere'), findsOneWidget);
    expect(find.text('companion.specrails.dev'), findsOneWidget);
    expect(_key('cloud-open-address'), findsOneWidget);
    expect(_key('cloud-sign-in'), findsNothing);
    await _open(tester, FakeCloud(), place: CloudPlace.webOnly);
    expect(_step('web-only'), findsOneWidget);
    expect(_key('cloud-sign-in'), findsNothing);
  });

  testWidgets('in a tab of an iPhone it explains how to install it, also if the sign-in came back there', (tester) async {
    await _open(tester, FakeCloud(), place: CloudPlace.installFirst, platform: TargetPlatform.iOS);
    expect(_step('install-first'), findsOneWidget);
    expect(find.textContaining('Tap Share'), findsOneWidget);
    expect(_key('cloud-sign-in'), findsNothing);
    final back = FakeCloud();
    await _open(tester, back, place: CloudPlace.installFirst, answer: '#code=c&state=s', platform: TargetPlatform.iOS);
    expect(find.textContaining('came back to the browser'), findsOneWidget);
    expect(back.calls, isEmpty);
  });

  for (final language in languageNames.keys) {
    testWidgets('$language: every step fits a small phone with large text, and nothing is left in English', (tester) async {
      final english = translations['en']!.values.toSet();
      final cloud = FakeCloud();
      for (final state in [
        for (final error in ['too_many_phones', 'no_room', 'blocked', 'slow_down', 'signed_out']) {'session': 'out', 'error': error},
        _waiting(),
        _waiting([]),
        FakeCloud.inside({'reading': 'preparing'}),
        FakeCloud.inside({'reading': 'first'}),
        FakeCloud.inside({'reading': 'nothing', 'offline': true}),
        FakeCloud.inside({'needsUpdate': true, 'reading': 'preparing'}),
      ]) {
        await _open(tester, cloud, language: language, size: const Size(320, 568), text: 1.8);
        cloud.say(state);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$state');
        if (language != 'en') expect(_words().where((word) => word.length > 12 && english.contains(word)), isEmpty, reason: '$state');
      }
      final app = await _open(tester, cloud..told = 'not_told', language: language, size: const Size(320, 568), text: 1.8);
      await app.read(cloudProvider.notifier).signOut();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.widget<Text>(_key('cloud-trouble')).data, contains('Specrails Cloud'));
      if (language != 'en') expect(_words().where((word) => word.length > 12 && english.contains(word)), isEmpty);
      for (final place in [CloudPlace.elsewhere, CloudPlace.webOnly, CloudPlace.installFirst]) {
        await _open(tester, FakeCloud(), place: place, language: language, size: const Size(320, 568), text: 1.8, platform: TargetPlatform.iOS);
        expect(tester.takeException(), isNull, reason: '$place');
        if (language != 'en') expect(_words().where((word) => word.length > 12 && english.contains(word)), isEmpty, reason: '$place');
      }
    });
  }

  test('every text of these screens is in the eight languages', () {
    // Several travel through variables, which the general check of the sources does not see.
    final keys = translations['en']!.keys.toSet();
    final missing = <String>[];
    for (final file in Directory('lib/features/cloud').listSync().whereType<File>()) {
      final source = file.readAsLinesSync().where((line) => !RegExp(r'^\s*(//|import |export )').hasMatch(line)).join('\n');
      for (final match in RegExp(r"'((?:[^'\\\n]|\\.)*)'").allMatches(source)) {
        final text = match.group(1)!;
        if (RegExp(r'^[A-Z].* ').hasMatch(text) && !text.contains(r'$') && !keys.contains(text)) missing.add(text);
      }
    }
    expect(missing, isEmpty);
  });
}
