import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/notifications.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/cloud/cloud_senders.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/cloud/cloud_notices.dart';
import 'package:specrails_companion/features/cloud/cloud_settings.dart';

import 'fake_cloud.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Map<String, dynamic> _computer(String stands, {String id = 'c1', String name = 'Studio', bool wanted = true, bool accepts = true, Map<String, dynamic>? last}) =>
    {'id': id, 'name': name, 'wanted': wanted, 'stands': stands, 'accepts': accepts, 'last': ?last};

Map<String, dynamic> _inside([Map<String, dynamic> notices = const {}]) => FakeCloud.inside({'notices': FakeCloud.notices(notices)});

/// The day that it was in UTC some days ago, as the computers write it.
String _dayAgo(int days) => DateTime.now().toUtc().subtract(Duration(days: days)).toIso8601String().substring(0, 10);

/// What is said of the inside of a browser, or of a phone as a thing without a name, in any of the languages.
final _notForPeople = RegExp(r'service.?worker|\bpush\b|subscri|suscri|abonn|iscrizion|subscriç|device|dispositiv|appareil|gerät|设备|订阅|デバイス|端末|サブスク', caseSensitive: false);

/// How everything can be, for what has to hold in all of it.
final _states = [
  for (final can in ['yes', 'install', 'blocked', 'unsupported', 'server']) _inside({'can': can}),
  _inside({'computers': const []}),
  for (final problem in ['permission', 'not_told', 'failed']) _inside({'on': true, 'problem': problem}),
  _inside({'problem': 'failed'}),
  _inside({
    'on': true, 'names': true, 'until': '2026-02-03T10:00:00Z', //
    'computers': [
      for (final (at, stands) in ['ready', 'waiting', 'old', 'not_compared', 'off'].indexed) _computer(stands, id: 's$at', accepts: false),
      for (final (at, how) in ['taken', 'gone', 'refused', 'unreachable', 'no_pass'].indexed) _computer('ready', id: 'l$at', last: {'day': '2026-01-20', 'how': how, 'test': false}),
      _computer('ready', id: 't', last: {'day': '2026-01-20', 'how': 'taken', 'test': true}),
      for (final ago in [0, 1]) _computer('ready', id: 'd$ago', last: {'day': _dayAgo(ago), 'how': 'taken', 'test': false}),
      _computer('ready', id: 'n', wanted: false),
    ],
  }),
  FakeCloud.inside(),
  {'session': 'out', 'error': 'signed_out'},
];

Future<ProviderContainer> _open(
  WidgetTester tester,
  FakeCloud cloud, {
  Widget home = const CloudNoticesScreen(),
  String language = 'en',
  Size size = const Size(390, 844),
  double text = 1,
  TargetPlatform platform = TargetPlatform.iOS,
  bool dark = false,
  bool tab = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final app = ProviderContainer(overrides: [
    cloudHostProvider.overrideWithValue(cloud),
    initialLanguageProvider.overrideWithValue(language),
    reconnectControllerProvider.overrideWithValue(null),
    inAndroidTabProvider.overrideWithValue(tab),
  ]);
  addTearDown(app.dispose);
  // As the app does.
  app.listen(removedSenderProvider, (_, _) {});
  await app.read(cloudProvider.notifier).start();
  await tester.pumpWidget(UncontrolledProviderScope(
    container: app,
    child: MaterialApp(
      locale: Locale(language),
      supportedLocales: languageNames.keys.map(Locale.new),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildAppTheme(platform: platform, brightness: dark ? Brightness.dark : Brightness.light),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
      home: home,
    ),
  ));
  await tester.pump();
  return app;
}

Future<void> _say(WidgetTester tester, FakeCloud cloud, Map<String, dynamic> state) async {
  cloud.say(state);
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.scrollUntilVisible(_key(key), 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(_key(key));
  await tester.pump();
  await tester.tap(_key(key));
  await tester.pump();
}

/// Everything the screen says, scrolling through it.
Future<Set<String>> _words(WidgetTester tester) async {
  final words = <String>{}, scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
  for (var at = 0.0; ; at += 300) {
    scroll.jumpTo(at.clamp(0, scroll.maxScrollExtent));
    await tester.pump();
    words.addAll([for (final text in find.byType(Text).evaluate()) (text.widget as Text).data ?? (text.widget as Text).textSpan!.toPlainText()]);
    if (at >= scroll.maxScrollExtent) break;
  }
  scroll.jumpTo(0);
  await tester.pump();
  return words;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the settings have them only where the cloud says something of them, and say how they are', (tester) async {
    final cloud = FakeCloud(state: FakeCloud.inside());
    await _open(tester, cloud, home: const Scaffold(body: SingleChildScrollView(child: CloudSettingsSection())));
    expect(_key('settings-cloud-notices'), findsNothing);
    for (final (state, words) in [
      (const <String, dynamic>{}, 'Off'),
      ({'on': true}, 'On'),
      ({'on': true, 'problem': 'permission'}, 'They need your permission again'),
    ]) {
      await _say(tester, cloud, _inside(state));
      expect(find.descendant(of: _key('settings-cloud-notices'), matching: find.text(words)), findsOneWidget);
    }
    await tester.ensureVisible(_key('settings-cloud-notices'));
    await tester.tap(_key('settings-cloud-notices'));
    await tester.pumpAndSettle();
    expect(find.byType(CloudNoticesScreen), findsOneWidget);
  });

  testWidgets('first what they are and one button; what can be decided comes after', (tester) async {
    final cloud = FakeCloud(state: _inside());
    await _open(tester, cloud);
    expect(find.text('Know when an agent needs you'), findsOneWidget);
    expect(find.text('An agent is waiting for you'), findsOneWidget);
    expect(_key('notices-on'), findsOneWidget);
    for (final later in ['notices-names', 'notices-off', 'notices-computer-c1']) {
      expect(_key(later), findsNothing);
    }
    await _tap(tester, 'notices-on');
    await tester.pump();
    expect(_key('notices-on'), findsNothing);
    expect(await _words(tester), containsAll(['Without names', 'With names', 'An agent wants to change a criterion', 'Studio', 'Workshop', 'Turn off notices']));
  });

  testWidgets('the browser is asked inside the tap: the script is called before anything is waited for', (tester) async {
    final cloud = FakeCloud(state: _inside())..deciding = Completer();
    await _open(tester, cloud);
    final finger = await tester.startGesture(tester.getCenter(_key('notices-on')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(cloud.calls, ['open']);
    // Letting go is one call into the app. When it returns, nothing that waits has run yet.
    final up = finger.up(), called = [...cloud.calls];
    await up;
    expect(called, ['open', 'notices {"on":true}']);
    await tester.pump();
    // Once, however much it is tapped meanwhile.
    expect(tester.widget<FilledButton>(_key('notices-on')).onPressed, isNull);
    await tester.tap(_key('notices-on'), warnIfMissed: false);
    expect(cloud.calls, hasLength(2));
    cloud.deciding!.complete();
    await tester.pump();
    await tester.pump();
    expect(_key('notices-on'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('why there can be none, and what to do; then there is nothing to turn on', (tester) async {
    final cloud = FakeCloud(state: _inside());
    await _open(tester, cloud);
    for (final (can, words) in [
      ('install', 'Open Specrails from there.'),
      ('blocked', 'Allow them in its settings'),
      ('unsupported', 'use Chrome or Firefox'),
      ('server', 'You do not have to do anything'),
    ]) {
      await _say(tester, cloud, _inside({'can': can}));
      expect(find.descendant(of: _key('notices-$can'), matching: find.textContaining(words)), findsOneWidget);
      expect(_key('notices-on'), findsNothing);
    }
  });

  testWidgets('with no computer compared, the way to compare one instead of a button that would do nothing', (tester) async {
    final cloud = FakeCloud(state: _inside({'computers': const []}));
    final app = await _open(tester, cloud);
    expect(_key('notices-on'), findsNothing);
    final first = app.read(cloudProvider).state.toCompare.first;
    await _tap(tester, 'notices-compare-${first.id}');
    await tester.pumpAndSettle();
    expect(find.byType(CloudComputerScreen), findsOneWidget);
  });

  testWidgets('no answer to the phone, and what did not work, are said; it can be tapped again', (tester) async {
    final cloud = FakeCloud(state: _inside());
    await _open(tester, cloud);
    for (final (how, words) in [('dismissed', 'Your phone asked and got no answer.'), ('failed', 'It did not work.')]) {
      cloud.changed = how;
      await _tap(tester, 'notices-on');
      await tester.pump();
      expect(find.descendant(of: _key('notices-went'), matching: find.textContaining(words)), findsOneWidget);
      expect(tester.widget<FilledButton>(_key('notices-on')).onPressed, isNotNull);
    }
    cloud.changed = 'done';
    await _tap(tester, 'notices-on');
    await tester.pump();
    expect(_key('notices-went'), findsNothing);
    // On, it is said beside what was tapped, and not at the top of a long page.
    cloud.changed = 'failed';
    for (final (key, went) in [('notices-names', 'notices-went'), ('notices-wanted-c1', 'notices-came-c1'), ('notices-wanted-c3', 'notices-came-c3'), ('notices-off', 'notices-went')]) {
      await _tap(tester, key);
      await tester.pump();
      expect(_key(went).hitTestable(), findsOneWidget, reason: key);
      expect(tester.getTopLeft(_key(went)).dy - tester.getBottomLeft(_key(key)).dy, inInclusiveRange(0, 260), reason: key);
      expect(find.textContaining('It did not work.'), findsOneWidget, reason: key);
    }
  });

  testWidgets('what went wrong on this phone is put right with one tap', (tester) async {
    final cloud = FakeCloud(state: _inside());
    await _open(tester, cloud);
    for (final (state, key, change) in [
      ({'on': true, 'problem': 'permission'}, 'notices-permission-again', '{"on":true}'),
      ({'on': true, 'problem': 'failed'}, 'notices-failed-again', '{"on":true}'),
      ({'on': false, 'problem': 'failed'}, 'notices-failed-again', '{"on":false}'),
    ]) {
      await _say(tester, cloud, _inside(state));
      await tester.tap(_key(key));
      expect(cloud.calls.last, 'notices $change');
      await tester.pump();
    }
    // This one is not the person's to solve.
    await _say(tester, cloud, _inside({'on': true, 'problem': 'not_told'}));
    expect(find.descendant(of: _key('notices-not-told'), matching: find.byType(TextButton)), findsNothing);
    expect(_key('notices-not-told'), findsOneWidget);
  });

  testWidgets('names, which computers and turning them off: each one asks only for its own', (tester) async {
    final cloud = FakeCloud(state: _inside({'on': true}));
    await _open(tester, cloud);
    await _tap(tester, 'notices-plain');
    expect(cloud.calls, ['open'], reason: 'it is already so');
    await _tap(tester, 'notices-names');
    await tester.pump();
    await _tap(tester, 'notices-wanted-c3');
    await tester.pump();
    expect(await _words(tester), contains('It sends nothing to this phone.'));
    await _tap(tester, 'notices-off');
    await tester.pump();
    expect(cloud.calls.skip(1), ['notices {"names":true}', 'notices {"computers":{"c3":false}}', 'notices {"on":false}']);
    expect(find.text('Know when an agent needs you'), findsOneWidget);
  });

  testWidgets('each computer: how it stands and what to do about it; a test only from one that would send it', (tester) async {
    final cloud = FakeCloud(state: _inside({'on': true}));
    await _open(tester, cloud);
    for (final (stands, words) in [
      ('ready', 'It is ready to send you notices.'),
      ('waiting', 'It gets it as soon as Specrails is open there.'),
      ('old', 'Update it there.'),
      ('not_compared', 'in Settings > Profiles.'),
      ('off', 'They are turned off there'),
      ('something new', 'Studio'),
    ]) {
      await _say(tester, cloud, _inside({'on': true, 'computers': [_computer(stands)]}));
      expect(find.descendant(of: _key('notices-computer-c1'), matching: find.textContaining(words)), findsOneWidget, reason: stands);
      expect(_key('notices-test-c1'), stands == 'ready' || stands == 'waiting' ? findsOneWidget : findsNothing, reason: stands);
    }
    await _say(tester, cloud, _inside({'on': true, 'computers': [_computer('ready', accepts: false)]}));
    expect(find.textContaining('It does not accept orders from this phone.'), findsOneWidget);
  });

  testWidgets('one that was removed is not in the list any more, and under it what that means', (tester) async {
    final cloud = FakeCloud(state: _inside({'on': true, 'computers': [_computer('ready'), _computer('ready', id: 'c3', name: 'Workshop')]}));
    await _open(tester, cloud);
    expect(await _words(tester), contains('Workshop'));
    await _say(tester, cloud, _inside({'on': true, 'computers': [_computer('ready')]}));
    final words = await _words(tester);
    expect(words, isNot(contains('Workshop')));
    expect(words, contains(endsWith('When one is removed, it leaves this list and can send nothing more to this phone. If it stays, turn off its notices here.')));
  });

  group('a computer that could tell this phone something was removed', () {
    final both = _inside({'on': true, 'computers': [_computer('ready'), _computer('ready', id: 'c3', name: 'Workshop')]}), one = _inside({'on': true, 'computers': [_computer('ready')]});
    const done = 'Done: the computer that was removed can no longer tell this phone anything.';

    testWidgets('with the page closed: the screen that its notice opens says so at the top, once', (tester) async {
      await _open(tester, FakeCloud(state: both));
      await tester.pumpWidget(const SizedBox());
      final cloud = FakeCloud(state: _inside({'on': true, 'problem': 'not_told', 'computers': [_computer('ready')]}));
      await _open(tester, cloud);
      await tester.pump();
      // Until the cloud has that, it may still be able to.
      expect(find.text(done), findsNothing);
      await _say(tester, cloud, one);
      await tester.pump();
      expect(find.text(done).hitTestable(), findsOneWidget);
      expect(tester.getSemantics(find.text(done)), isSemantics(isLiveRegion: true));
      expect(tester.getTopLeft(find.text(done)).dy, lessThan(tester.getTopLeft(_key('notices-plain')).dy));
      // For as long as they are there, whatever is said meanwhile.
      await _say(tester, cloud, one);
      await tester.pump();
      expect(find.text(done), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await tester.pumpWidget(const SizedBox());
        await _open(tester, FakeCloud(state: one));
        await tester.pump();
        expect(find.text(done), findsNothing);
      }
    });

    testWidgets('and what this phone keeps to know it is which ones could, and no longer than the notices are on', (tester) async {
      final cloud = FakeCloud(state: _inside({'on': true, 'computers': [_computer('ready'), _computer('ready', id: 'c3', name: 'Workshop'), _computer('ready', id: 'c4', name: 'Attic', wanted: false)]}));
      await _open(tester, cloud);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(RemovedSender.prefsKey), ['c1', 'c3']);
      for (final (how, state) in [('turned off', _inside({'on': false})), ('signed out', {'session': 'out'})]) {
        await _say(tester, cloud, both);
        await tester.pump();
        expect(prefs.getStringList(RemovedSender.prefsKey), hasLength(2));
        await _say(tester, cloud, state);
        await tester.pump();
        expect(prefs.getStringList(RemovedSender.prefsKey), isNull, reason: how);
        await _say(tester, cloud, one);
        await tester.pump();
        expect(find.text(done), findsNothing, reason: how);
      }
    });

    testWidgets('one that the person told not to is no news', (tester) async {
      final cloud = FakeCloud(state: both);
      await _open(tester, cloud);
      await _say(tester, cloud, _inside({'on': true, 'computers': [_computer('ready'), _computer('ready', id: 'c3', name: 'Workshop', wanted: false)]}));
      await tester.pump();
      await _say(tester, cloud, one);
      await tester.pump();
      expect(find.text(done), findsNothing);
    });
  });

  testWidgets('one whose letters are still to be compared is there too, says that it sends nothing, and leads to them', (tester) async {
    await _open(tester, FakeCloud(state: _inside({'on': true})));
    final row = _key('notices-compare-c2');
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    for (final words in ['Laptop', 'It sends nothing until you compare the letters.']) {
      expect(find.descendant(of: row, matching: find.text(words)), findsOneWidget);
    }
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(tester.widget<CloudComputerScreen>(find.byType(CloudComputerScreen)).id, 'c2');
  });

  testWidgets('out of the account it says so: there is nothing to come by looking again', (tester) async {
    await _open(tester, FakeCloud(state: {'session': 'out', 'error': 'signed_out'}));
    expect(find.textContaining('This phone is no longer signed in'), findsOneWidget);
    expect(find.textContaining('Look again in a moment'), findsNothing);
    await _open(tester, FakeCloud(state: FakeCloud.inside()));
    expect(find.textContaining('Look again in a moment'), findsOneWidget);
  });

  testWidgets('how the last one went, in words; a test that arrived says what to look at', (tester) async {
    final cloud = FakeCloud(state: _inside({'on': true}));
    await _open(tester, cloud);
    final said = <String>{};
    for (final how in ['taken', 'gone', 'refused', 'unreachable', 'no_pass']) {
      await _say(tester, cloud, _inside({'on': true, 'computers': [_computer('ready', last: {'day': '2026-01-20', 'how': how, 'test': false})]}));
      final line = find.descendant(of: _key('notices-computer-c1'), matching: find.textContaining('Jan 20')).evaluate().single.widget as Text;
      expect(line.data, isNot(contains(how)));
      said.add(line.data!);
    }
    // The two that make the phone subscribe again are one for the person.
    expect(said, hasLength(4));
    cloud.deciding = Completer();
    await _tap(tester, 'notices-test-c1');
    expect(cloud.calls.last, 'test c1');
    cloud.deciding!.complete();
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Requested. It comes in about a minute'), findsOneWidget);
    // Until that computer takes it, that is all there is to say.
    await _say(tester, cloud, _inside({'on': true, 'computers': [_computer('waiting')]}));
    expect(find.textContaining('Requested.'), findsOneWidget);
    expect(find.textContaining('your last change'), findsNothing);
    await _say(tester, cloud, _inside({'on': true, 'computers': [_computer('ready', last: {'day': '2026-01-20', 'how': 'taken', 'test': true})]}));
    expect(find.textContaining('Requested.'), findsNothing);
    expect(find.textContaining('Your test was sent.'), findsOneWidget);
  });

  testWidgets('a test that arrived is not asked for again once it is no longer news', (tester) async {
    final cloud = FakeCloud(state: _inside({'on': true}));
    await _open(tester, cloud);
    await _tap(tester, 'notices-test-c1');
    await tester.pump();
    expect(find.textContaining('Requested.'), findsOneWidget);
    final last = {'day': _dayAgo(0), 'how': 'taken', 'test': true};
    await _say(tester, cloud, _inside({'on': true, 'computers': [_computer('ready', last: last)]}));
    expect(find.textContaining('Your test was sent.'), findsOneWidget);
    // Twenty minutes later its script says of it what it says of any other.
    await _say(tester, cloud, _inside({'on': true, 'computers': [_computer('ready', last: {...last, 'test': false})]}));
    expect([find.textContaining('Requested.').evaluate(), find.textContaining('Your test').evaluate()], everyElement(isEmpty));
    expect(find.text('It is ready to send you notices.'), findsOneWidget);
  });

  testWidgets('the day of the last one is said as it was here, today, yesterday or its date, and as in UTC of a computer that says no more than its day', (tester) async {
    final cloud = FakeCloud(state: _inside({'on': true})), now = DateTime.now(), dawn = DateTime(now.year, now.month, now.day);
    await _open(tester, cloud);
    Map<String, Object> sentAt(DateTime at) => {'day': '2026-01-01', 'at': at.toUtc().toIso8601String()};
    for (final (last, words) in [
      (sentAt(dawn), 'today'),
      (sentAt(dawn.subtract(const Duration(minutes: 1))), 'yesterday'),
      (sentAt(DateTime(2026, 1, 20, 0, 5)), 'Tue, Jan 20'),
      (sentAt(DateTime(2026, 1, 20, 23, 55)), 'Tue, Jan 20'),
      ({'day': _dayAgo(0)}, 'today'),
      ({'day': _dayAgo(1)}, 'yesterday'),
      ({'day': '2026-01-20'}, 'Tue, Jan 20'),
      ({'day': '2026-01-20', 'at': 'soon'}, 'Tue, Jan 20'),
    ]) {
      await _say(tester, cloud, _inside({'on': true, 'computers': [_computer('ready', last: {...last, 'how': 'taken', 'test': false})]}));
      expect(find.text('The last one was sent: $words.'), findsOneWidget, reason: '$last');
    }
  });

  for (final dark in [false, true]) {
    testWidgets('asking for a test looks like what else can be done in a card (${dark ? 'dark' : 'light'}), and a finger does not miss it', (tester) async {
      final semantics = tester.ensureSemantics(), cloud = FakeCloud(state: _inside({'on': true}));
      await _open(tester, cloud, dark: dark, language: 'es');
      await tester.ensureVisible(_key('notices-test-c1'));
      await tester.pump();
      final button = tester.widget<OutlinedButton>(find.descendant(of: _key('notices-test-c1'), matching: find.byType(OutlinedButton)));
      expect(button.style!.side!.resolve({})!.color, AppPalette(!dark).border);
      expect(tester.getSize(_key('notices-test-c1')).height, greaterThanOrEqualTo(44));
      expect(tester.getSemantics(find.text('Enviarme una prueba')), isSemantics(isButton: true, hasTapAction: true));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      // While it is being asked for it cannot be asked for again.
      cloud.deciding = Completer();
      await _tap(tester, 'notices-test-c1');
      expect(find.descendant(of: _key('notices-test-c1'), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      await tester.tap(_key('notices-test-c1'));
      expect(cloud.calls.where((call) => call == 'test c1'), hasLength(1));
      cloud.deciding!.complete();
      await tester.pump();
      semantics.dispose();
    });
  }

  testWidgets('a test that cannot be asked for says why', (tester) async {
    final cloud = FakeCloud(state: _inside({'on': true}));
    await _open(tester, cloud);
    for (final (how, words) in [('not_told', 'could not be reached'), ('off', 'would not send it'), ('failed', 'It did not work.')]) {
      cloud.tested = how;
      await _tap(tester, 'notices-test-c1');
      await tester.pump();
      expect(find.textContaining(words), findsOneWidget, reason: how);
    }
  });

  testWidgets('in a tab on Android it says that installing is better, and does not stop anybody', (tester) async {
    final cloud = FakeCloud(state: _inside());
    await _open(tester, cloud, tab: true, platform: TargetPlatform.android);
    expect(_key('notices-android'), findsOneWidget);
    expect(_key('notices-on'), findsOneWidget);
    await _open(tester, FakeCloud(state: _inside()), platform: TargetPlatform.android);
    expect(_key('notices-android'), findsNothing);
  });

  testWidgets('what never rings, and who sees what, without promising more than is so', (tester) async {
    await _open(tester, FakeCloud(state: _inside({'on': true, 'until': '2026-02-03T12:00:00Z'})));
    final words = (await _words(tester)).join('\n');
    expect(words, allOf([
      contains('off, asleep or without Specrails open'), contains('cannot reach Specrails Cloud, until it can again'), contains('only on a computer, in Local'), //
      contains('where you have muted its notifications'), contains('in its own words'), contains('before Tue, Feb 3'), //
      contains('sees that they come from Specrails, the internet address of your computer, when it sends, to which phone'), contains('Whoever holds this phone can read them'),
    ]));
  });

  testWidgets('to somebody who listens: the chosen one, each switch with its computer, and the answers', (tester) async {
    final semantics = tester.ensureSemantics();
    final cloud = FakeCloud(state: _inside({'on': true}));
    await _open(tester, cloud);
    expect(tester.getSemantics(_key('notices-plain')), isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true, hasTapAction: false));
    expect(tester.getSemantics(_key('notices-names')), isSemantics(isChecked: false, isInMutuallyExclusiveGroup: true, hasTapAction: true));
    await tester.ensureVisible(_key('notices-wanted-c1'));
    await tester.pump();
    final row = tester.getSemantics(_key('notices-wanted-c1'));
    expect(row, isSemantics(isToggled: true, hasTapAction: true));
    expect(row.label, contains('Studio'));
    await _tap(tester, 'notices-test-c1');
    await tester.pump();
    expect(tester.getSemantics(find.textContaining('Requested.')), isSemantics(isLiveRegion: true));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });

  for (final language in languageNames.keys) {
    testWidgets('$language: every state fits, also small with large text and lying down, with nothing left in English nor any word of the inside', (tester) async {
      final english = translations['en']!.values.toSet();
      for (final (at, size, text) in [(0, const Size(320, 568), 1.8), (1, const Size(844, 390), 1.3), (2, const Size(390, 844), 1.0)]) {
        SharedPreferences.setMockInitialValues({RemovedSender.prefsKey: ['c1', 'c9']});
        final cloud = FakeCloud(state: _inside({'on': true}));
        await _open(tester, cloud, language: language, size: size, text: text, dark: at == 0, tab: at == 1, platform: at.isEven ? TargetPlatform.iOS : TargetPlatform.android);
        await tester.pump();
        expect(_key('notices-removed'), findsOneWidget);
        for (final state in _states) {
          await _say(tester, cloud, state);
          final words = await _words(tester);
          expect(tester.takeException(), isNull, reason: '$size $state');
          // What a notice says comes from the script, in the language it was opened with.
          final own = [for (final notice in (FakeCloud.notices()['examples'] as Map).values) ...(notice as Map).values];
          expect(words.where(_notForPeople.hasMatch), isEmpty);
          expect(words.where((word) => word.contains('..')), isEmpty);
          if (language != 'en') expect(words.where((word) => word.length > 12 && english.contains(word) && !own.contains(word)), isEmpty, reason: '$state');
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('on the web the notifications of the phone are never started, nor shown', (tester) async {
    final asked = <String>[];
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call.method);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    Future<void> tell() async {
      await NotificationService.instance.specOutcome(title: 'Delivered', body: 'Export');
      await NotificationService.instance.inboxItem(itemId: 'i', title: 'Spec stopped', body: 'Export');
    }

    await NotificationService.instance.init(web: true);
    await tell();
    expect(asked, isEmpty);
    // Anywhere else they are: it is the web that stops them, and not that they cannot be had here.
    await NotificationService.instance.init(web: false);
    await tell();
    expect(asked, contains('initialize'));
    expect(asked.where((call) => call == 'show'), hasLength(2));
  });
}
