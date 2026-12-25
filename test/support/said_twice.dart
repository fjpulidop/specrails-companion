import 'package:flutter_test/flutter_test.dart';

/// What is said twice to whoever listens to the screen in a browser: it writes the name that a thing shows when it is pointed at, and then its label.
SemanticsFinder get saidTwice => find.semantics.byPredicate((node) {
  final said = node.getSemanticsData();
  return said.tooltip.isNotEmpty && said.label.split('\n').contains(said.tooltip);
});
