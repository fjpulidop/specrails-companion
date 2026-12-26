// The texts written in a Dart source, as whoever runs it reads them: escapes
// undone, the ones side by side joined, and the ones inside an interpolation
// of another text told apart from it.
import 'dart:io';

/// A literal of a source, and where it is. [text] is null when something is put in it.
typedef Literal = ({String? text, int start, int end});

final _escape = RegExp(r'\\(?:u\{([0-9a-fA-F]+)\}|u([0-9a-fA-F]{4})|(.))', dotAll: true);

String _undone(String body) => body.replaceAllMapped(_escape, (found) {
  if (found[1] ?? found[2] case final code?) return String.fromCharCode(int.parse(code, radix: 16));
  return switch (found[3]!) { 'n' => '\n', 't' => '\t', final other => other };
});

/// Reads code from [at] until the brace that closes an interpolation, or until the end.
int _scan(String code, int at, List<Literal> found, {bool inside = false}) {
  var depth = 0;
  while (at < code.length) {
    if (code.startsWith('//', at)) {
      final end = code.indexOf('\n', at);
      if (end < 0) return code.length;
      at = end;
      continue;
    }
    if (code.startsWith('/*', at)) {
      at = code.indexOf('*/', at) + 2;
      continue;
    }
    final letter = code[at];
    if (letter == "'" || letter == '"') {
      final raw = at > 0 && code[at - 1] == 'r' && (at < 2 || !RegExp(r'[\w$]').hasMatch(code[at - 2]));
      final start = at, quote = code.startsWith(letter * 3, at) ? letter * 3 : letter, text = StringBuffer();
      var whole = true;
      at += quote.length;
      while (!code.startsWith(quote, at)) {
        if (!raw && code[at] == r'\') {
          text.write(code.substring(at, at + 2));
          at += 2;
        } else if (!raw && code[at] == r'$') {
          whole = false;
          at = code[at + 1] == '{' ? _scan(code, at + 2, found, inside: true) : at + 1;
        } else {
          text.write(code[at++]);
        }
      }
      at += quote.length;
      found.add((text: whole ? (raw ? '$text' : _undone('$text')) : null, start: start, end: at));
      continue;
    }
    if (letter == '{') depth++;
    if (letter == '}' && depth-- == 0 && inside) return at + 1;
    at++;
  }
  return at;
}

/// A source, and the texts written in it.
class DartTexts {
  final String code;

  /// Its literals in order, with the ones side by side as one.
  final literals = <Literal>[];
  final _from = <int, Literal>{};

  DartTexts(this.code) {
    final found = <Literal>[];
    _scan(code, 0, found);
    found.sort((a, b) => a.start.compareTo(b.start));
    for (final one in found) {
      if (literals.lastOrNull case (:final text?, :final start, :final end) when one.text != null && end <= one.start && code.substring(end, one.start).trim().isEmpty) {
        literals.last = (text: '$text${one.text}', start: start, end: one.end);
      } else {
        literals.add(one);
      }
    }
    for (final one in literals) {
      _from[one.start] = one;
    }
  }

  /// The arguments of the call whose parenthesis opens at [open], each from where to where.
  List<({int start, int end})> argumentsAt(int open) {
    final parts = <({int start, int end})>[];
    var depth = 0, start = open + 1, at = open + 1;
    while (at < code.length) {
      if (_from[at] case final literal?) {
        at = literal.end;
        continue;
      }
      final letter = code[at];
      if ('([{'.contains(letter)) depth++;
      if (')]}'.contains(letter) && depth-- == 0) break;
      if (letter == ',' && depth == 0) {
        parts.add((start: start, end: at));
        start = at + 1;
      }
      at++;
    }
    if (code.substring(start, at).trim().isNotEmpty) parts.add((start: start, end: at));
    return parts;
  }
}

/// The sources of the app, but for the table of its texts.
Iterable<File> appSources() => Directory('lib').listSync(recursive: true).whereType<File>().where((file) => file.path.endsWith('.dart') && !file.path.endsWith('core/translations.dart'));
