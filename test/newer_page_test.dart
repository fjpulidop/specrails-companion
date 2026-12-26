import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/data/newer_page.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/welcome/welcome_flow.dart';
import 'package:specrails_companion/main.dart';

final _strip = find.byKey(const ValueKey('waiting-strip'));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> comeBack(WidgetTester tester) async {
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await wait(tester);
  }

  testWidgets('a page that stays open says, when the person comes back to it, that there is a newer one', (tester) async {
    String? there = '1a2b3c4d5e6f';
    var loads = 0, looks = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        initialLanguageProvider.overrideWithValue('en'),
        reconnectControllerProvider.overrideWithValue(null),
        newerPageProvider.overrideWith(() => NewerPage(
          commit: '1a2b3c4',
          served: () async {
            looks++;
            return there;
          },
          load: () => loads++,
        )),
      ],
      child: const CompanionApp(),
    ));
    await wait(tester);
    expect(looks, 0, reason: 'it has just been loaded');
    await comeBack(tester);
    expect(looks, 1);
    expect(_strip, findsNothing);

    there = '9f8e7d6c5b4a';
    expect(_strip, findsNothing);
    await comeBack(tester);
    expect(find.descendant(of: _strip, matching: find.text('There is a new version of Companion.')), findsOneWidget);
    expect(loads, 0, reason: 'the person may be in the middle of something');

    // On another screen it is not in the way, and it is said again the next time.
    Navigator.of(tester.element(find.byType(SplashGate))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await wait(tester);
    expect(_strip, findsNothing);
    await comeBack(tester);
    await tester.tap(find.descendant(of: _strip, matching: find.text('Reload')));
    expect(loads, 1);

    // Who does not want it now is not told of it again, but is of the next one.
    await tester.tap(find.byKey(const ValueKey('strip-close')));
    await comeBack(tester);
    expect(_strip, findsNothing);
    there = null;
    await comeBack(tester);
    expect(_strip, findsNothing, reason: 'without a network nothing is known');
    there = '0c1d2e3f4a5b';
    await comeBack(tester);
    expect(_strip, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('a build that does not know which one it is looks at nothing', () async {
    final container = ProviderContainer(overrides: [newerPageProvider.overrideWith(() => NewerPage(commit: '', served: () async => fail('looked')))]);
    addTearDown(container.dispose);
    await container.read(newerPageProvider.notifier).look();
    expect(container.read(newerPageProvider), isFalse);
  });
}
