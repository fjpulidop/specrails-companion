import 'package:flutter_test/flutter_test.dart';

/// What is said twice to whoever listens to the screen in a browser. It writes the name that a thing shows when it is
/// pointed at, and then its label; and a label has a line for each text in it, one of which may begin as another
/// one is ("Cloud", "Cloud. Up to date").
SemanticsFinder get saidTwice => find.semantics.byPredicate((node) {
  final said = node.getSemanticsData(), lines = [for (final line in [said.tooltip, ...said.label.split('\n')]) if (line.trim().isNotEmpty) line.trim()];
  bool repeats(String line, String other) => other.startsWith(line) && !RegExp(r'^[\p{L}\p{N}]', unicode: true).hasMatch(other.substring(line.length));
  return lines.indexed.any((one) => lines.indexed.any((other) => one.$1 != other.$1 && repeats(one.$2, other.$2)));
});
