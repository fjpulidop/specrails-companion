import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/spec_models.dart' show ruleNames;

import 'support/dart_texts.dart';

/// Which arguments of each call are texts of the interface.
const _asks = {'tr': [0], 'trf': [0], 'AppText': [0], 'countWords': [2, 3]};
final _call = RegExp('\\b(${_asks.keys.join('|')})\\(');

/// A word for the code (`'amendment'`, `'to-decide'`), and not for whoever reads.
final _code = RegExp(r'^[a-z][\w.:-]*$');

/// The texts the app asks to translate, wherever they are in what it passes
/// (`tr(ready ? 'Save' : 'Saving…')`), and the file that says each one.
Iterable<({String? text, String file})> _asked() sync* {
  for (final file in appSources()) {
    final source = DartTexts(file.readAsStringSync()), code = source.code;
    for (final call in _call.allMatches(code)) {
      if (source.literals.any((one) => one.text != null && one.start < call.start && call.start < one.end)) continue;
      final given = source.argumentsAt(call.end - 1);
      for (final index in _asks[call[1]]!) {
        if (index >= given.length) continue;
        final (:start, :end) = given[index];
        final alone = code.substring(start, end).trim();
        for (final one in source.literals) {
          final text = one.text;
          if (one.start < start || one.end > end || text == '') continue;
          // What it is compared with is no text of the app.
          if (text != null && _code.hasMatch(text) && one.end - one.start != alone.length) continue;
          yield (text: text, file: file.path);
        }
      }
    }
  }
}

void main() {
  final english = translations['en']!;

  test('every text the app asks to translate has an entry, so no language shows it in English', () {
    final missing = {for (final (:text, :file) in _asked()) if (text != null && !english.containsKey(text)) text: file};
    expect(missing, isEmpty, reason: 'texts without a translation entry (text → first file)');
    expect([for (final name in ruleNames.values) if (!english.containsKey(name)) name], isEmpty, reason: 'names of rules without an entry');
  });

  test('no text the app asks to translate is put together from pieces, where nobody would see that its entry is missing', () {
    expect([for (final (:text, :file) in _asked()) if (text == null) file], isEmpty);
  });

  test('every entry is said by some screen, so nobody translates what nobody reads', () {
    final said = {for (final file in appSources()) for (final one in DartTexts(file.readAsStringSync()).literals) ?one.text};
    expect([for (final text in english.keys) if (!said.contains(text)) text], isEmpty);
  });

  test('a text is read from a source as whoever runs it reads it', () {
    const code = r'''
      // tr('In a comment')
      tr(ready ? 'Save' : 'It\'s on its way');
      trf('One, '
          'in two lines: {n}', {'n': tr("Inside")});
      '${tr('In another')} and $more';
    ''';
    final source = DartTexts(code);
    expect([for (final one in source.literals) one.text], ['Save', "It's on its way", 'One, in two lines: {n}', 'n', 'Inside', null, 'In another']);
    expect([for (final (:start, :end) in source.argumentsAt(code.indexOf('trf(') + 3)) code.substring(start, end).trim().split(' ').first], ["'One,", "{'n':"]);
  });
}
