import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:specrails_companion/core/markdown_syntax.dart';
import 'package:specrails_companion/features/missions/live_markdown.dart';

/// The same cases hold Desktop's.
final _cases = jsonDecode(File('test/chat/written-text-cases.json').readAsStringSync()) as Map<String, dynamic>;

const _long = 'The cancellation rules say twenty-four hours, the price list says nothing about them and the holidays page '
    'closes a day that the opening hours keep open, so each one has to be read beside the others before anything is '
    'written down about how a booking can be moved, changed or cancelled by the person who made it, and by whom else.';

/// What the renderer makes of it: what is seen, without how it was written.
String _drawn(String text) => md.markdownToHtml(text, extensionSet: markdownSyntax);

/// A text as it grows, a character at a time.
Iterable<String> _beginnings(String text) sync* {
  for (var end = 1; end <= text.length; end++) {
    yield text.substring(0, end);
  }
}

void main() {
  test('half-written markdown is painted as what it will be', () {
    for (final value in _cases['paintable'] as List) {
      expect(paintable(value['text'] as String), value['painted'], reason: jsonEncode(value['text']));
    }
  });

  test('no mark is seen raw at any moment of a text with everything in it', () {
    const text = 'Here is **what I found** in `prices.md`:\n\n'
        '1. The *late* cancellation, see [the rules](https://example.com/rules).\n'
        '2. A ~~wrong~~ price.\n\n'
        '| Service | Price |\n| --- | --- |\n| Cut | 20 |\n| Color | 45 |\n\n'
        '```sh\nnpm test\n```\n\nThat is **all of it**.\n';
    for (final beginning in _beginnings(text)) {
      final seen = _drawn(paintable(beginning)).replaceAll(RegExp(r'<pre>.*?</pre>', dotAll: true), '').replaceAll(RegExp(r'<[^>]*>'), '');
      expect(seen, isNot(matches(RegExp(r'\*|~~|`|\[|\]\(|\|'))), reason: jsonEncode(beginning));
    }
  });

  test('a text takes no longer because of how many spaces there are in it', () {
    final some = ' ' * 1500, many = ' ' * 40000;
    for (final text in ['${some}x', '> ${some}x', '- ${many}x', '`${many}x', '| a |\n${many}x\nx', '| a |\n-${many}x\nx']) {
      final watch = Stopwatch()..start();
      SaidReader().read('Before it.\n\n$text', whole: false);
      expect(watch.elapsedMilliseconds, lessThan(1000), reason: jsonEncode(text.replaceAll(RegExp(' {9,}'), ' … ')));
    }
  });

  group('the blocks that are finished', () {
    const text = '$_long\n\n$_long\n\n## What is wrong\n\n- $_long\n- $_long\n- $_long\n\n'
        '```dart\nvoid main() {\n\n  print("a blank line is not an end here");\n}\n```\n\n$_long\n\n$_long\n';

    test('stay as they were while the text grows, and together they are the text', () {
      List<int> endsOf(String text) {
        final ends = <int>[];
        for (int? end = finishedBlockEnd(text, 0); end != null; end = finishedBlockEnd(text, end)) {
          ends.add(end);
        }
        return ends;
      }

      final all = endsOf(text);
      expect(all.length, greaterThanOrEqualTo(3));
      var before = const <int>[];
      for (final beginning in _beginnings(text)) {
        final ends = endsOf(beginning);
        expect(ends.take(before.length), before, reason: 'a block that had ended moved at ${beginning.length}');
        expect(ends, all.take(ends.length));
        before = ends;
      }
    });

    test('a list and a block of code are drawn the same apart as together', () {
      String blocksOf(String text) => _drawn(text).replaceAll(RegExp(r'</?[uo]l[^>]*>|\s+'), ' ').trim().replaceAll(RegExp(r' +'), ' ');
      final parts = <String>[];
      var from = 0;
      for (int? end = finishedBlockEnd(text, 0); end != null; end = finishedBlockEnd(text, end)) {
        parts.add(text.substring(from, end));
        from = end;
      }
      parts.add(text.substring(from));
      // Between items with a blank line of difference the text is the same: the renderer spaces them alike.
      String words(String html) => html.replaceAll(RegExp(r'</?p>'), ' ').replaceAll(RegExp(r' +'), ' ').trim();
      expect(words(parts.map(blocksOf).join(' ')), words(blocksOf(text)));
    });

    test('a list that counts goes on counting', () {
      final list = [for (var i = 1; i <= 8; i++) '$i. $_long'].join('\n');
      var from = 0;
      final firsts = <String>[];
      for (int? end = finishedBlockEnd(list, 0); end != null; end = finishedBlockEnd(list, end)) {
        firsts.add(list.substring(end).split(' ').first);
        from = end;
      }
      expect(from, greaterThan(0));
      // Each part begins with its own number, which the renderer keeps.
      expect(firsts, [for (var i = 0; i < firsts.length; i++) '${(i + 1) * 2 + 1}.']);
    });

    test('nothing inside a block of code or an item is an end', () {
      expect(finishedBlockEnd('```\n$_long\n\n$_long\n\n$_long\n', 0), isNull);
      expect(finishedBlockEnd('- $_long $_long\n\n  $_long\n', 0), isNull);
      expect(finishedBlockEnd('- $_long $_long\n  - and one inside it\n', 0), isNull);
      expect(finishedBlockEnd('$_long\n\n$_long', 0), isNull, reason: 'what is being written has not ended');
    });
  });

  group('what is read of a text that is said', () {
    List<String> kinds(SaidReader reader) => [for (final part in reader.parts) part.kind];

    test('the parts that ended are the same objects to the end', () {
      const text = '$_long\n\n$_long\n\nThe last paragraph, **still being** written.\n';
      final reader = SaidReader();
      Object? first;
      for (final beginning in _beginnings(text)) {
        final parts = reader.read(beginning, whole: false);
        if (parts.length > 1) {
          first ??= parts.first;
          expect(parts.first, same(first));
        }
      }
      expect(first, isNotNull);
      expect(reader.read(text, whole: true).first, same(first));
      expect(reader.parts.map((part) => part.text).join(), text);
    });

    test('the replies it offers are never seen as text', () {
      for (final text in ['Which one?\n\n```options\n["The red one", "The blue one"]\n```\n', 'Which one?```options ["The red one", "The blue one"]']) {
        final reader = SaidReader();
        for (final beginning in _beginnings(text)) {
          final seen = reader.read(beginning, whole: false).map((part) => part.text).join();
          expect(seen, isNot(contains('options')), reason: jsonEncode(beginning));
          expect(seen, isNot(contains('red one')), reason: jsonEncode(beginning));
          expect(seen, isNot(contains('`')), reason: jsonEncode(beginning));
        }
        expect(reader.read(text, whole: true).map((part) => part.text).join().trim(), 'Which one?');
      }
    });

    test('a plan of the workspace is a card, and nothing of it is seen raw', () {
      const plan = '{"project":{"id":"shop"},"repositories":[{"path":"web"}]}';
      for (final tag in ['workspace-plan', 'json', '']) {
        final text = 'I would set it up like this:\n\n```$tag\n$plan\n```\n\nShall I?\n';
        final reader = SaidReader();
        for (final beginning in _beginnings(text)) {
          reader.read(beginning, whole: false);
          for (final part in reader.parts.where((part) => part.kind == 'markdown')) {
            expect(part.text, isNot(contains('{')), reason: jsonEncode(beginning));
            expect(part.text, isNot(contains('project')), reason: jsonEncode(beginning));
          }
        }
        reader.read(text, whole: true);
        expect(kinds(reader), ['markdown', 'workspace-plan', 'markdown']);
      }
    });

    test('other JSON is a block of code that grows', () {
      const text = 'It answers this:\n\n```json\n{"price": 20}\n```\n';
      final reader = SaidReader()..read(text.substring(0, text.length - 6), whole: false);
      expect(reader.parts.single.text, contains('"price"'));
      expect(reader.codeIsOpen, isTrue);
    });

    test('it says when a block of code is still open', () {
      final reader = SaidReader()..read('Run it:\n\n```sh\nnpm te', whole: false);
      expect(reader.codeIsOpen, isTrue);
      reader.read('Run it:\n\n```sh\nnpm test\n```\n', whole: false);
      expect(reader.codeIsOpen, isFalse);
    });

    test('a text that turns out to be another begins again', () {
      final reader = SaidReader()..read('$_long\n\n$_long\n\nAnd the end.', whole: false);
      expect(reader.parts.length, greaterThan(1));
      reader.read('Something else.', whole: true);
      expect(reader.parts.map((part) => part.text), ['Something else.']);
    });
  });
}
