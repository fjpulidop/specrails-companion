import 'package:flutter/widgets.dart';
import 'package:markdown/markdown.dart' as md;
import '../../core/localization.dart';
import '../../core/markdown_syntax.dart';
import 'mission_content.dart' show parseMissionOptions;
import 'mission_feed.dart';
import 'mission_protocol.dart';
import 'reveal.dart';
import 'turn_lines.dart' show turnEndWords;

/// What a screen reader hears of a conversation as it goes on: that the agent
/// works, each thing it says once it has said it, and how its turn ended. Not
/// what is still growing, nor the clock, nor each call.
class TurnReader {
  /// All there is in [feed] was there before.
  TurnReader(MissionFeed feed) : _heard = {for (final row in feed.rows) if (row.open == null) row.element}, _works = feed.working;

  final Set<String> _heard;
  bool _works, _stops = false, _away = false;

  /// Its turn ended, and how is not known until the conversation is read again.
  bool _ended = false;

  /// What there is to say since the last time. [settled]: the conversation has just been read.
  List<String> says(BuildContext context, MissionFeed feed, {bool stopping = false, bool away = false, bool settled = false}) {
    final says = <String>[], works = feed.working;
    if (works && !_works) says.add(context.tr('Agent is working…'));
    if (_works && !works) _ended = true;
    if (works) _ended = false;
    String? ending;
    for (final row in feed.rows) {
      if (row.open != null || !_heard.add(row.element)) continue;
      if (row.message.end case final end?) ending = turnEndWords(context, end);
      if (row.isSaid) says.add(spokenWords(row.text));
    }
    if (_ended && (settled || ending != null)) {
      says.add(ending ?? context.tr('Agent replied'));
      _ended = false;
    }
    if (stopping && !_stops) says.add(context.tr('Stopping…'));
    if (works && away && !_away) says.add(context.tr('Connection lost. Trying again…'));
    _works = works;
    _stops = stopping;
    _away = away;
    return [for (final one in says) if (one.isNotEmpty) one];
  }
}

const _spokenMax = 600;

/// The words of something the agent said, and no more than one listens to.
String spokenWords(String text) {
  final words = _words(text);
  if (words.length <= _spokenMax) return words;
  return '${words.substring(0, visibleEnd(words, _spokenMax.toDouble())).trimRight()}…';
}

/// What is asked at the end of [text]: its last question, or its last line
/// when it asks without one ("Choose a plan:").
String askedIn(String text) {
  final line = _words(text).split('\n').last, end = line.lastIndexOf(RegExp('[?？]'));
  if (end < 0) return line;
  // It begins where the sentence before it ends: a dot inside a word ends none.
  final begins = line.substring(0, end).lastIndexOf(RegExp(r'[.!?…]\s|[。！？]')) + 1;
  return line.substring(begins, end + 1).trim();
}

/// Without its marks, its cards nor the answers it offers, which are buttons.
String _words(String text) => [
  for (final part in parseMissionProtocol(parseMissionOptions(text).body))
    if (part.kind == 'markdown')
      for (final node in md.Document(extensionSet: markdownSyntax, encodeHtml: false).parse(part.text)) _wordsOf(node),
].where((one) => one.isNotEmpty).join('\n');

const _holders = {'ul', 'ol', 'li', 'table', 'thead', 'tbody', 'blockquote'};
const _blocks = {..._holders, 'tr', 'p', 'pre', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};

/// Of a list or a table, each of its lines apart: joined, two words would be one.
String _wordsOf(md.Node node) {
  if (node is! md.Element) return node.textContent.trim();
  final children = node.children ?? const <md.Node>[];
  if (node.tag == 'tr') return _joined([for (final cell in children) cell.textContent], ', ');
  if (!_holders.contains(node.tag)) return node.textContent.trim();
  final lines = [''];
  for (final child in children) {
    // The words of one line come in several pieces (a strong one, a link).
    if (child is md.Element && _blocks.contains(child.tag)) {
      lines.addAll([_wordsOf(child), '']);
    } else {
      lines.last += child.textContent;
    }
  }
  return _joined(lines, '\n');
}

String _joined(List<String> parts, String by) => [for (final one in parts) if (one.trim().isNotEmpty) one.trim()].join(by);
