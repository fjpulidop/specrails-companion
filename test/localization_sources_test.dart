import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/translations.dart';

/// The literal texts the app asks to translate (`tr('…')`, `trf('…')`,
/// `AppText('…')`), read from the sources, Dart escapes undone.
Map<String, String> _usedTexts() {
  final call = RegExp(r"""(?:\btr|\btrf|AppText)\(\s*'((?:[^'\\]|\\.)*)'""");
  final used = <String, String>{};
  for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    for (final match in call.allMatches(file.readAsStringSync())) {
      final literal = match.group(1)!;
      // A text built with interpolation is not a key.
      if (RegExp(r'(?<!\\)\$').hasMatch(literal)) continue;
      final text = literal.replaceAllMapped(RegExp(r'\\(.)'), (m) => switch (m.group(1)) { 'n' => '\n', 't' => '\t', final other => other! });
      used.putIfAbsent(text, () => file.path);
    }
  }
  return used;
}

void main() {
  test('every text the app asks to translate has an entry, so no language shows it in English', () {
    final english = translations['en']!;
    final missing = {for (final entry in _usedTexts().entries) if (!english.containsKey(entry.key)) entry.key: entry.value};
    expect(missing, isEmpty, reason: 'texts without a translation entry (text → first file)');
  });
}
