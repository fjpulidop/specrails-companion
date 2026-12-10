import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/delivery_models.dart';
import 'package:specrails_companion/features/deliveries/deliveries_screen.dart';

Future<List<String?>> _read(WidgetTester tester, List<ReviewFact> facts, {String language = 'en'}) async {
  late List<String?> out;
  await tester.pumpWidget(MaterialApp(
    locale: Locale(language),
    supportedLocales: [Locale(language)],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Builder(builder: (context) {
      out = [for (final f in facts) reviewFactText(context, f)];
      return const SizedBox();
    }),
  ));
  return out;
}

void main() {
  testWidgets('the review checks read as sentences, host commands included', (tester) async {
    final facts = ReviewFact.list([
      {'code': 'filesChanged', 'values': {'files': 3, 'added': 16, 'removed': 2}},
      {'code': 'testFilesChanged', 'values': {'count': 1}},
      {'code': 'hostCommandPassed', 'values': {'label': 'npm test', 'exitCode': 0, 'seconds': 12}},
    ]);
    expect(await _read(tester, facts), [
      '3 files changed (+16 / −2 lines)',
      '1 test file was changed',
      'The runtime ran npm test itself: exit code 0 (12s)',
    ]);
    expect((await _read(tester, facts, language: 'es')).first, '3 archivos cambiados (+16 / −2 líneas)');
  });

  testWidgets('an older Desktop\'s codes read the same', (tester) async {
    final facts = ReviewFact.list(['filesChanged 3/16/2', 'noTestFilesChanged', 'verificationPassed 3', 'watch.verificationLeftToCi']);
    final text = await _read(tester, facts);
    expect(text.first, '3 files changed (+16 / −2 lines)');
    expect(text[1], 'No test files were changed.');
    expect(text[2], 'The AI reported its checks passed (3)');
    expect(text[3], startsWith('Not verified locally'));
  });

  testWidgets('an unknown code, or one without its values, is never shown raw', (tester) async {
    expect(await _read(tester, ReviewFact.list(['somethingNew 4', 'filesChanged', 'watch.reviewerFlag'])), [null, null, null]);
  });
}
