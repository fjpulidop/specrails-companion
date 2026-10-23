import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/translations.dart';

final _placeholder = RegExp(r'\{\w+\}');

Set<String> _placeholders(String s) =>
    _placeholder.allMatches(s).map((m) => m.group(0)!).toSet();

void main() {
  test('every locale defines exactly the English keys', () {
    final english = translations['en']!.keys.toSet();
    for (final language in languageNames.keys) {
      final keys = translations[language]!.keys.toSet();
      expect(
        english.difference(keys),
        isEmpty,
        reason: '$language is missing keys',
      );
      expect(
        keys.difference(english),
        isEmpty,
        reason: '$language has keys English lacks',
      );
    }
  });

  test('translations keep every {placeholder} of their key', () {
    for (final language in languageNames.keys) {
      translations[language]!.forEach((key, value) {
        expect(
          _placeholders(value),
          _placeholders(key),
          reason: '$language: "$key"',
        );
      });
    }
  });

  testWidgets('trf translates and fills placeholders in the app language', (
    tester,
  ) async {
    late String moved, iteration;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        supportedLocales: languageNames.keys.map(Locale.new).toList(),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) {
            moved = context.trf('Moved #{id} to {rail}', {
              'id': 7,
              'rail': 'Rail 2',
            });
            iteration = context.trf('Loop running · iteration {n}', {'n': 3});
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(moved, '#7 を Rail 2 に移動しました');
    expect(iteration, 'ループ実行中 · 反復 3');
  });

  for (final language in languageNames.keys) {
    testWidgets('rail and spec copy renders in $language', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          supportedLocales: languageNames.keys.map(Locale.new).toList(),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Scaffold(
            body: Column(
              children: [
                AppText('Rename rail'),
                AppText(
                  'No specs on this rail yet. Open a spec → Move to Rail.',
                ),
                AppText('Execution history'),
              ],
            ),
          ),
        ),
      );
      for (final key in const [
        'Rename rail',
        'No specs on this rail yet. Open a spec → Move to Rail.',
        'Execution history',
      ]) {
        expect(find.text(translations[language]![key]!), findsOneWidget);
      }
    });
  }
}
