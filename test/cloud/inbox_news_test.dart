import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/inbox/inbox_screen.dart';
import 'package:specrails_companion/features/specs/spec_chain.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/main.dart';

import '../support/said_twice.dart';
import 'fake_cloud.dart';

// What happened, under what waits.

const _ready = 'Search by phone number', _answer = 'Orders for the weekend';
final _chain = FakeCloud.newsOf(_ready, {'key': 'chain/p-shop/K1#ready_chain', 'kind': 'ready_chain', 'place': 'chain', 'id': 'K1', 'title': 'Finding customers'});
final _ended = FakeCloud.newsOf(_ready, {'key': 'spec/p-shop/4#ended', 'kind': 'ended', 'id': '4', 'title': 'Remember the last filter'});
final _limit = FakeCloud.newsOf(_ready, {'key': 'spec/p-shop/5#ended', 'kind': 'ended_limit', 'id': '5', 'title': 'Print the labels again'});

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _row(Map<String, dynamic> one) => _key('inbox-row-${one['key']}');
Finder _mark(Map<String, dynamic> one) => _key('inbox-mark-${one['key']}');
Finder _in(Finder row, String words) => find.descendant(of: row, matching: find.textContaining(words, findRichText: true));

FakeCloud _cloud([List<Map<String, dynamic>>? news]) => FakeCloud(carries: true, opened: true, state: FakeCloud.inside({'news': news ?? FakeCloud.news()}));

/// None waits: what its list would say, and the cards that the app finds by itself.
FakeCloud _calm(List<Map<String, dynamic>> news) => FakeCloud(opened: true, state: FakeCloud.inside({'news': news}))..unlisted.add('p-shop:stopped:2');

Future<void> _wait(WidgetTester tester, [int times = 15]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The page is opened, and in it Needs you.
Future<void> _open(WidgetTester tester, FakeCloud cloud, {Size size = const Size(390, 844), String language = 'en', double text = 1}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  FlutterSecureStorage.setMockInitialValues({});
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
  await _needsYou(tester);
}

Future<void> _needsYou(WidgetTester tester) async {
  if (_key('open-menu').evaluate().isNotEmpty && _key('menu-inbox').hitTestable().evaluate().isEmpty) await tester.tap(_key('open-menu'));
  await _wait(tester);
  await tester.tap(_key('menu-inbox'));
  await _wait(tester);
  expect(find.byType(InboxScreen), findsOneWidget);
}

Future<void> _down(WidgetTester tester) async {
  await tester.drag(find.byType(InboxScreen), const Offset(0, -3000));
  await _wait(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('what it was, in the words of its notice, to which, whose and when; the newest first, after what waits', (tester) async {
    await _open(tester, _cloud([_ended, _limit, _chain, ...FakeCloud.news()]));
    expect(_in(_key('inbox-happened'), 'What happened'), findsOneWidget);
    expect(_in(_key('inbox-happened'), '5'), findsOneWidget);
    expect(tester.getTopLeft(_key('inbox-happened')).dy, greaterThanOrEqualTo(tester.getBottomLeft(_key('inbox-row-p-shop:stopped:2')).dy));
    await _down(tester);
    final rows = [
      (_ended, ['A Spec ended without passing its checks · 50 min ago', 'Remember the last filter', 'Shop']),
      (_limit, ['A Spec reached its limit after delivering · 50 min ago', 'Print the labels again', 'Shop']),
      (_chain, ['A chain is ready · 50 min ago', 'Finding customers', 'Shop']),
      (FakeCloud.newsOf(_answer), ['Your agent has answered · 6 min ago', _answer, 'Bakery']),
      (FakeCloud.newsOf(_ready), ['A Spec is ready · 50 min ago', _ready, 'Shop']),
    ];
    for (final (row, words) in rows) {
      for (final word in words) {
        expect(_in(_row(row), word), findsOneWidget, reason: word);
      }
    }
    final tops = [for (final (row, _) in rows) tester.getTopLeft(_row(row)).dy];
    expect(tops, [...tops]..sort());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a row opens its own thing', (tester) async {
    for (final (row, screen) in [
      (FakeCloud.newsOf(_ready), () => find.byWidgetPredicate((one) => one is SpecScreen && one.specId == 1 && one.projectId == 'p-shop')),
      (_chain, () => find.byWidgetPredicate((one) => one is ChainScreen && one.chainId == 'K1' && one.projectId == 'p-shop')),
      (FakeCloud.newsOf(_answer), () => find.textContaining('I would print them as they come')),
    ]) {
      await _open(tester, _cloud([_chain, ...FakeCloud.news()]));
      await _down(tester);
      await tester.tap(_row(row));
      await _wait(tester);
      expect(screen(), findsWidgets, reason: '${row['title']}');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('with nothing waiting it says that nobody waits, and what happened; with neither, that there is nothing', (tester) async {
    await _open(tester, _calm([_ended]));
    expect(find.text('No agent is waiting for you'), findsOneWidget);
    expect(_row(_ended), findsOneWidget);
    expect(find.text('Nothing needs you'), findsNothing);
    await _open(tester, _calm(const []));
    expect(find.text('Nothing needs you'), findsOneWidget);
    expect(find.text('No agent is waiting for you'), findsNothing);
    expect(_key('inbox-happened'), findsNothing);
  });

  testWidgets('a script from before says nothing of it, and the list is the one of always', (tester) async {
    await _open(tester, FakeCloud(carries: true, opened: true, state: FakeCloud.inside()));
    expect(_key('inbox-row-p-shop:stopped:2'), findsOneWidget);
    await _down(tester);
    expect(_key('inbox-happened'), findsNothing);
  });

  testWidgets('the number on the way in counts only what waits', (tester) async {
    await _open(tester, _cloud([_ended, _chain, ...FakeCloud.news({_answer, _ready})]));
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    expect(find.descendant(of: _key('menu-inbox'), matching: find.text('3')), findsOneWidget);
  });

  testWidgets('what had not been seen has a mark, which stays while the person is there and is gone the next time', (tester) async {
    final ready = FakeCloud.newsOf(_ready), cloud = _calm([ready, {..._ended, 'seen': true}]);
    await _open(tester, cloud);
    expect([_mark(ready).evaluate().length, _mark(_ended).evaluate().length], [1, 0]);
    await _wait(tester, 30);
    expect(cloud.had, contains(_ready));
    expect(_mark(ready), findsOneWidget);
    // One more, while they look.
    cloud.hears([_chain]);
    await _wait(tester);
    expect(_mark(_chain), findsOneWidget);
    // The one that was opened has been seen for sure.
    await tester.tap(_row(ready));
    await _wait(tester);
    Navigator.of(tester.element(find.byType(SpecScreen))).pop();
    await _wait(tester);
    expect([_mark(ready).evaluate().length, _mark(_chain).evaluate().length], [0, 1]);
    // Another visit: the page was put away.
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await _wait(tester);
    expect(_row(_chain), findsOneWidget);
    expect(_mark(_chain), findsNothing);
  });

  testWidgets('what is further down has not been seen until the person gets there', (tester) async {
    final cloud = _cloud([_ended, ...FakeCloud.news()]);
    await _open(tester, cloud, size: const Size(390, 500));
    await _wait(tester, 30);
    expect(cloud.had, isNot(contains(_ended['title'])));
    await _down(tester);
    await _wait(tester);
    expect(cloud.had, contains(_ended['title']));
  });

  testWidgets('to somebody who listens: each thing once, and which ones they had not seen', (tester) async {
    final semantics = tester.ensureSemantics(), ready = FakeCloud.newsOf(_ready);
    await _open(tester, _cloud([ready, {..._ended, 'seen': true}]), size: const Size(390, 2400));
    expect(saidTwice, findsNothing);
    expect(tester.getSemantics(_key('inbox-open-${ready['key']}')).label, allOf(startsWith('A Spec is ready · 50 min ago'), contains(_ready), contains('Not seen yet')));
    expect(tester.getSemantics(_key('inbox-open-p-shop:stopped:2')).label, startsWith('Spec stopped · 3 h ago'));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    expect(saidTwice, findsNothing);
    semantics.dispose();
  });

  for (final language in languageNames.keys) {
    testWidgets('$language: it fits, with large text and lying down, and nothing is left in English', (tester) async {
      SharedPreferences.setMockInitialValues({languageKey: language});
      final words = translations[language]!;
      for (final (size, text) in [(const Size(320, 568), 1.8), (const Size(844, 390), 1.3), (const Size(1366, 1024), 1.0)]) {
        for (final (cloud, says) in [
          (_cloud([_ended, _chain, FakeCloud.newsOf(_answer), FakeCloud.newsOf(_ready, {'title': ''})]), 'What happened'),
          (_calm([_ended]), 'No agent is waiting for you'),
        ]) {
          await _open(tester, cloud, size: size, language: language, text: text);
          final seen = <String>{}, ended = words['A Spec ended without passing its checks']!;
          for (var i = 0; i < 12; i++) {
            for (final one in find.descendant(of: find.byType(InboxScreen), matching: find.byType(RichText)).evaluate()) {
              final said = (one.widget as RichText).text.toPlainText();
              seen.add(said);
              if (said.startsWith(ended)) expect((one.renderObject! as RenderParagraph).didExceedMaxLines, isFalse, reason: '$size $said');
            }
            await tester.drag(find.byType(InboxScreen), const Offset(0, -220));
            await tester.pump();
          }
          expect(tester.takeException(), isNull, reason: '$size $says');
          expect(seen, contains(words[says]));
          expect(seen.any((one) => one.startsWith(ended)), isTrue, reason: jsonEncode([...seen]));
        }
      }
    });
  }
}
