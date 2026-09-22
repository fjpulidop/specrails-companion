import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/core/signaling.dart';

void main() {
  test('supported languages match Desktop and website', () {
    expect(languageNames.keys, [
      'en',
      'es',
      'fr',
      'de',
      'pt',
      'it',
      'zh',
      'ja',
    ]);
    for (final copy in translations.values) {
      expect(copy.keys.toSet(), translations['en']!.keys.toSet());
      expect(copy.values.every((s) => s.isNotEmpty), true);
    }
    expect(resolveLanguage('es', [const Locale('ja')]), 'es');
    expect(resolveLanguage('unknown', [const Locale('fr', 'CA')]), 'fr');
    expect(resolveLanguage(null, [const Locale('xx')]), 'en');
  });
  test('pairing carries optional language without breaking older offers', () {
    for (final language in [null, 'es', 'ja']) {
      final offer = OfferPayload(
        hubInstanceId: 'desktop',
        hubName: 'Mac',
        sdp: 'sdp',
        secret: 'secret',
        language: language,
      );
      expect(OfferPayload.tryParse(offer.encode())!.language, language);
    }
  });
  test(
    'unsupported paired language cannot overwrite the saved choice',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [initialLanguageProvider.overrideWithValue('es')],
      );
      addTearDown(container.dispose);
      await container.read(languageProvider.notifier).set('invalid');
      expect(container.read(languageProvider), 'es');
      await container.read(languageProvider.notifier).set('ja');
      expect(
        (await SharedPreferences.getInstance()).getString(languageKey),
        'ja',
      );
    },
  );
  for (final language in languageNames.keys) {
    testWidgets('localized interface renders in $language', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          supportedLocales: languageNames.keys.map(Locale.new).toList(),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Scaffold(body: AppText('Connect to Desktop')),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(translations[language]!['Connect to Desktop']!),
        findsOneWidget,
      );
    });
  }
}
