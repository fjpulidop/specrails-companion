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

  test('in Japanese a computer has one spelling', () {
    final short = RegExp('コンピュータ(?!ー)');
    expect(translations['ja']!.values.where(short.hasMatch), isEmpty);
  });

  test('in French no line begins with a mark of the one before', () {
    final loose = RegExp(' [:;?!»]|« ');
    expect(translations['fr']!.values.where(loose.hasMatch), isEmpty);
  });

  testWidgets('trf translates and fills placeholders in the app language', (
    tester,
  ) async {
    late String spent, age;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        supportedLocales: languageNames.keys.map(Locale.new).toList(),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) {
            spent = context.trf('{spent} spent of {limit}.', {
              'spent': r'$4',
              'limit': r'$20',
            });
            age = context.trf('{n} min ago', {'n': 3});
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(spent, r'$20 のうち $4 を使用。');
    expect(age, translations['ja']!['{n} min ago']!.replaceAll('{n}', '3'));
  });

  for (final language in languageNames.keys) {
    testWidgets('rail and limit copy renders in $language', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          supportedLocales: languageNames.keys.map(Locale.new).toList(),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Scaffold(
            body: Column(
              children: [
                AppText('Spend limits'),
                AppText('Paused: spend limit reached'),
                AppText('Waiting: a spend limit of the project or the app is used up.'),
              ],
            ),
          ),
        ),
      );
      for (final key in const [
        'Spend limits',
        'Paused: spend limit reached',
        'Waiting: a spend limit of the project or the app is used up.',
      ]) {
        expect(find.text(translations[language]![key]!), findsOneWidget);
      }
    });
  }
}
