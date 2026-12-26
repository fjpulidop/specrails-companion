import 'package:markdown/markdown.dart' as md;

/// How the app reads what agents and people write: markdown as GitHub does, with its tables found at once.
final markdownSyntax = md.ExtensionSet(
  [for (final syntax in md.ExtensionSet.gitHubFlavored.blockSyntaxes) syntax is md.TableSyntax ? const _TableSyntax() : syntax],
  md.ExtensionSet.gitHubFlavored.inlineSyntaxes,
);

/// The library looks for the second line of a table in each of its rows, and
/// tries every way to share out the spaces between two cells: a row that begins
/// with eight padded `-` holds the page for seconds, and each one more, ten
/// times longer. This finds the same tables, and each space has one place.
class _TableSyntax extends md.TableSyntax {
  const _TableSyntax();

  static final _secondLine = RegExp(r'^ {0,3}\|?[ \t]*(?::?-+:?[ \t]*\|[ \t]*)+(?::?-+:?[ \t]*)?$');

  @override
  bool canParse(md.BlockParser parser) => parser.matchesNext(_secondLine);
}
