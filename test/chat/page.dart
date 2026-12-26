import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';

/// Shows [child] as wide as a phone, in [language].
Future<void> showOnPhone(WidgetTester tester, Widget child, {String language = 'en', double width = 390, double scale = 1, bool still = false}) => tester.pumpWidget(
  MaterialApp(
    locale: Locale(language),
    supportedLocales: languageNames.keys.map(Locale.new).toList(),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: still),
        child: Scaffold(
          body: Align(alignment: Alignment.topLeft, child: SizedBox(width: width, child: child)),
        ),
      ),
    ),
  ),
);

/// All the words that are seen, as one reads them: a space that does not break is a space.
String wordsSeen(WidgetTester tester) => [
  for (final text in tester.widgetList<RichText>(find.byType(RichText))) text.text.toPlainText(),
].join(' ').replaceAll('\u00a0', ' ');
