import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:specrails_companion/core/markdown_syntax.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/features/board/specs_zone.dart';
import 'package:specrails_companion/features/missions/mission_content.dart';
import 'package:specrails_companion/features/missions/turn_reader.dart';

const _columns = 9;

String _row(String Function(int column) cell) => '|${[for (var column = 1; column <= _columns; column++) ' ${cell(column).padLeft(9)} |'].join()}';

/// Its numbers to the right, and a row in which only the last cell has one.
final _table = [_row((column) => 'Month $column'), _row((_) => '--------:'), _row((column) => '$column'), _row((column) => column == _columns ? '7' : '-')].join('\n');

void main() {
  test('it reads the same as the library', () {
    final cases = jsonDecode(File('test/chat/written-text-cases.json').readAsStringSync()) as Map<String, dynamic>;
    for (final text in [
      for (final value in cases['paintable'] as List) ...[value['text'] as String, value['painted'] as String],
      '| a | b |\n| --- | --- |\n| 1 | 2 |\n| - | 3 |\n\nAfter it.',
      'a | b\n--- | :-:\n1 | 2',
      'a | b\n:-|-:|\n1 | 2 | 3\n4',
      '| a |\n|---|\n| 1 |',
      '   |\ta\t|\tb\t|\n   |\t:--\t|\t--:\t|\n|1|2|',
      '| a | b |\n    | --- | --- |\n| 1 | 2 |',
      '| a | b |\n| --- | -x- |\n| 1 | 2 |',
      '| a | b |\n| --- |\n| 1 | 2 |',
      'Some words\n| a | b |\n| - | - |\n| 1 | 2 |\n> quoted',
      '- one\n\n  | a | b |\n  | - | - |\n  | 1 | 2 |\n- two',
      'a\n---',
      '---\n---',
      '|\n|-|',
    ]) {
      expect(md.markdownToHtml(text, extensionSet: markdownSyntax), md.markdownToHtml(text, extensionSet: md.ExtensionSet.gitHubFlavored), reason: jsonEncode(text));
    }
  });

  testWidgets('a table with a row of empty cells does not hold the page', (tester) async {
    final watch = Stopwatch()..start();
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(children: [
              MissionMarkdown(text: _table),
              SpecBodyView(projectId: 'shop', ticket: Ticket(id: 1, title: 'Sales', description: _table, status: 'todo', labels: const [])),
            ]),
          ),
        ),
      ),
    ));
    expect(askedIn('$_table\n\nIs July right?'), 'Is July right?');
    expect(watch.elapsedMilliseconds, lessThan(5000));
    expect(find.byType(Table), findsNWidgets(2));
    expect(find.text('Month 9'), findsNWidgets(2));
  });
}
