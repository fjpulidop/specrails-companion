import 'mission_content.dart' show optionsFenceAt, parseMissionOptions;
import 'mission_protocol.dart';

/// What can be shown of markdown that is still being written: a mark whose
/// meaning is not known yet is held back, and one that is open is closed. What
/// is painted never has to be taken back when the rest arrives. It is given the
/// last block of the text ([SaidReader]); the ones before it are finished. A
/// text that has ended is painted as it is. (The same as Desktop's, held by the
/// same cases.)
String paintable(String text) {
  final lines = text.split('\n'), last = lines.length - 1;
  final startOf = <int>[];
  var at = 0;
  for (final line in lines) {
    startOf.add(at);
    at += line.length + 1;
  }
  // `block`: the line where what is being written began. After the last line break there is no empty line yet.
  ({String mark, int size})? fence;
  var block = 0;
  for (var i = 0; i <= last; i++) {
    final line = lines[i], marks = _fence.firstMatch(line)?.group(1);
    if (fence != null) {
      if (marks != null && marks[0] == fence.mark && marks.length >= fence.size && line.trim() == marks) {
        fence = null;
        block = i + 1;
      }
    } else if (marks != null) {
      // The line that opens it is not whole: neither its frame nor its language is known.
      if (i == last) return text.substring(0, startOf[i]);
      fence = (mark: marks[0], size: marks.length);
    } else if (i < last && line.trim().isEmpty) {
      block = i + 1;
    }
  }
  if (fence case final open?) {
    final end = lines[last].trim();
    return end.isNotEmpty && end.split('').every((mark) => mark == open.mark) ? text.substring(0, startOf[last]) : text;
  }

  // A table is one when its second line is; from then on it grows row by row.
  for (var header = block; header <= last; header++) {
    if (!lines[header].trimLeft().startsWith('|')) continue;
    final isTable = header + 1 < last && _delimiterRow.hasMatch(lines[header + 1]);
    if (!isTable && header + 1 >= last) return text.substring(0, startOf[header]);
    if (isTable) return text.substring(0, startOf[last]);
    break;
  }
  if (lines[last].isNotEmpty && _onlyMarks.hasMatch(lines[last])) return text.substring(0, startOf[last]);

  var from = block;
  for (var i = last; i > block; i--) {
    if (_startsItem.hasMatch(lines[i])) {
      from = i;
      break;
    }
  }
  return _closeMarks(text, startOf[from]);
}

// They run each time that a little more of the text is out: no space may be read by two parts of the same expression.
final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');

/// A line that says nothing yet: a list, a heading, a quote, a rule, the underline that makes a title of the line above.
final _onlyMarks = RegExp(r'^[\s>]*(?![\s>])(?:[-+*]|\d{1,3}[.)]?)?(?:\s*\[[ xX]?\]?)?[\s#>*+\-_=~`|:]*$');
final _delimiterRow = RegExp(r'^\s*(?:\|\s*)?:?-+:?\s*(?:\|\s*:?-+:?\s*)*(?:\|\s*)?$');
final _startsItem = RegExp(r'^\s*(?:[-+*]\s|\d{1,9}[.)]\s|#{1,6}\s|>)');
final _blank = RegExp(r'\s'), _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
const _labelMax = 200;

/// From [start] on it is one paragraph, one item or one title.
String _closeMarks(String text, int start) {
  bool isSpace(int at) => at < 0 || at >= text.length || _blank.hasMatch(text[at]);
  bool isWord(int at) => at >= 0 && at < text.length && _letter.hasMatch(text[at]);
  final open = <String>[];

  // The link that is being written, at the end.
  var words = '';
  var end = text.length, i = start;
  while (i < end) {
    final character = text[i];
    if (character == r'\') {
      if (i + 1 >= end) end = i;
      i += 2;
      continue;
    }
    if (character == '`') {
      final size = _runOf(text, i), close = _closing(text, i + size, size);
      if (close >= 0) {
        i = close + size;
        continue;
      }
      // Nothing written in it yet, or its end half written.
      var inside = text.length;
      while (inside > i + size && (text[inside - 1] == '`' || isSpace(inside - 1))) {
        inside--;
      }
      if (inside > i + size) {
        end = inside;
        open.add('`' * size);
      } else {
        end = i;
      }
      break;
    }
    if (character == '[' || (character == '!' && i + 1 < text.length && text[i + 1] == '[')) {
      final label = i + (character == '!' ? 1 : 0), labelEnd = _closingBracket(text, label);
      if (labelEnd < 0) {
        if (end - i <= _labelMax && !text.contains('\n', i)) {
          end = i;
          break;
        }
        i = label + 1;
        continue;
      }
      if (labelEnd + 1 >= end) {
        end = i;
        break;
      }
      final address = labelEnd + 2, close = text[labelEnd + 1] == '(' ? _addressEnd(text, address) : null;
      if (close == null) {
        i = label + 1;
        continue;
      }
      if (close >= 0) {
        // A whole link is painted as it is; what is open around it stays open.
        i = close + 1;
        continue;
      }
      // Until its address is whole it is a link without one, which is drawn as plain words. A picture waits.
      if (character == '[' && _showsItsWords(text.substring(address))) words = '${text.substring(i, labelEnd + 1)}()';
      end = i;
      break;
    }
    if (character == '*' || character == '_' || character == '~') {
      var size = _runOf(text, i);
      final before = i > start ? i - 1 : -1, after = i + size;
      final isLast = after >= end, top = open.lastOrNull;
      final canClose = !isSpace(before) && (character != '_' || !isWord(after));
      final canOpen = !isLast && !isSpace(after) && (character != '_' || !isWord(before));
      if (character == '~' && size < 2 && !isLast) {
        i += size;
        continue;
      }
      var used = 0;
      while (canClose && open.isNotEmpty && open.last[0] == character && size - used >= open.last.length) {
        used += open.removeLast().length;
      }
      size -= used;
      // It may still grow, or be the end of what is open.
      if (isLast && size > 0) {
        if (used > 0 || canClose && top?[0] == character || isSpace(before) || !isWord(before) || character != '_') end = i + used;
        break;
      }
      if (size > 0 && canOpen) open.add(character * (size < 3 ? size : 3));
      i += used + size;
      continue;
    }
    i++;
  }
  final written = text.substring(0, end) + words;
  if (open.isEmpty) return written;
  // What was opened and has nothing in it yet is not painted; a mark is not closed after a space.
  var body = written.trimRight(), rest = written.substring(body.length);
  while (open.isNotEmpty && body.endsWith(open.last) && !open.last.startsWith('`')) {
    final kept = body.substring(0, body.length - open.removeLast().length);
    body = kept.trimRight();
    rest = kept.substring(body.length) + rest;
  }
  return body + open.reversed.join() + rest;
}

int _runOf(String text, int at) {
  var end = at;
  while (end < text.length && text[end] == text[at]) {
    end++;
  }
  return end - at;
}

int _closing(String text, int from, int size) {
  for (var i = from; i < text.length; i++) {
    if (text[i] != '`') continue;
    final run = _runOf(text, i);
    if (run == size) return i;
    i += run - 1;
  }
  return -1;
}

/// Where the address of a link that begins at [at] is closed; -1 while it is
/// not, null if what is there is not one.
int? _addressEnd(String text, int at) {
  var depth = 0, quote = '';
  for (var i = at; i < text.length; i++) {
    final character = text[i];
    if (character == '\n') return null;
    if (character == r'\') {
      i++;
    } else if (quote.isNotEmpty) {
      if (character == quote) quote = '';
    } else if (i == at && character == '<') {
      quote = '>';
    } else if (i > at && _blank.hasMatch(text[i - 1])) {
      // After the address only its title can come.
      if (character == '"' || character == "'") {
        quote = character;
      } else if (character == '(') {
        quote = ')';
      } else if (character == ')') {
        return i;
      } else if (!_blank.hasMatch(character)) {
        return null;
      }
    } else if (character == '(') {
      depth++;
    } else if (character == ')' && depth-- == 0) {
      return i;
    }
  }
  return -1;
}

/// There is enough of an address to know that it is one, and that the link is
/// seen with the words it is written with. One to a pull request may not be: a
/// site waits until its host is known, and to its end if it is one of code.
bool _showsItsWords(String address) => _addressMark.hasMatch(address) && !_mayBeOtherWords.hasMatch(address);
final _addressMark = RegExp(r'[/.#:]'), _mayBeOtherWords = RegExp(r'^https?:/{0,2}[^/]*(?:$|git)', caseSensitive: false);

int _closingBracket(String text, int at) {
  var depth = 0;
  for (var i = at; i < text.length && i - at <= _labelMax && text[i] != '\n'; i++) {
    if (text[i] == r'\') {
      i++;
    } else if (text[i] == '[') {
      depth++;
    } else if (text[i] == ']' && --depth == 0) {
      return i;
    }
  }
  return -1;
}

/// Where the first block of [text] that will not change any more ends, looking
/// from [from]; null while there is none. It ends only where the next line
/// begins something of its own whatever follows: outside a fence, a paragraph
/// or a title after a blank line, or an item at the margin, which looks the
/// same drawn apart from its list. It depends on what is before it alone, so a
/// text that grows keeps the blocks it had.
int? finishedBlockEnd(String text, int from) {
  ({String mark, int size})? fence;

  // The list it is in and, when it counts, the number its last item is drawn with.
  var afterBlank = false, inList = false, start = from;
  int? number;
  while (start < text.length) {
    final newline = text.indexOf('\n', start), end = newline < 0 ? text.length : newline;
    final line = text.substring(start, end), marks = _fence.firstMatch(line)?.group(1);
    if (marks != null) {
      if (fence == null) {
        fence = (mark: marks[0], size: marks.length);
      } else if (marks[0] == fence.mark && marks.length >= fence.size && line.trim() == marks) {
        fence = null;
      }
      afterBlank = false;
    } else if (fence == null && line.trim().isEmpty) {
      afterBlank = true;
    } else if (fence == null) {
      final item = _item.firstMatch(line), counted = item == null ? null : int.tryParse(item[1]!);
      final goesOn = item != null && inList && (counted == null) == (number == null);
      // Only a bullet or a 1 begins a list right under a line of text.
      final begins = item == null
          ? afterBlank && (newline >= 0 ? !_goesOnWithTheBlockBefore.hasMatch(line) : _beginsABlock.hasMatch(line))
          : goesOn
          ? counted == null || counted == number! + 1
          : afterBlank || counted == null || counted == 1;
      if (begins && start - from >= _blockMin) return start;
      if (item == null) {
        if (begins) inList = false;
      } else if (begins || goesOn) {
        number = goesOn && number != null ? number + 1 : counted;
        inList = true;
      }
      afterBlank = false;
    }
    if (newline < 0) return null;
    start = newline + 1;
  }
  return null;
}

/// Short paragraphs go together: a block each would cost more than it saves.
const _blockMin = 400;

/// An item at the margin with something written in it, which a rule (`* * *`) has not.
final _item = RegExp(r'^([-*+]|\d{1,9}(?=[.)]))[.)]?\s+(?:[^\s\-*+_]|[*_]{1,2}[^\s*_])');
final _goesOnWithTheBlockBefore = RegExp(r'^(?:[-*+]\s|\d{1,9}[.)]\s|>|\||\s|[-*_]{3,}\s*$|\[[^\]]+\]:|<|:)');

/// What a line that is still being written is, known by how it begins.
final _beginsABlock = RegExp(r'^(?:#{1,6}\s+\S|[*_]{1,2}[^\s*_]|\d{1,9}[^\d.)]|[^\s\-*+_\d>|\[<:`~#])');

/// An address given apart from the words it is of (`[guide]: https://…`): it reaches the whole text.
final _definition = RegExp(r'^ {0,3}\[[^\]\n]+\]:', multiLine: true);

/// Reads a said text as it comes out, in parts to draw: those that will not
/// change any more, always the same objects, and the one being written.
class SaidReader {
  String _seen = '';
  int _from = 0;
  final _finished = <MissionPart>[];
  List<MissionPart> _parts = const [];

  /// Whether the last markdown part ends inside a block of code that is still open.
  bool codeIsOpen = false;

  /// [whole]: it has ended and all of it is out, so it is painted as it is.
  List<MissionPart> read(String text, {required bool whole}) {
    final body = whole ? parseMissionOptions(text).body : _withoutOptions(text);
    final together = whole && _definition.hasMatch(body);
    if (_from > 0 && (together || !body.startsWith(_seen.substring(0, _from)))) {
      _from = 0;
      _finished.clear();
    }
    _seen = body;
    for (var end = together ? null : finishedBlockEnd(body, _from); end != null; end = finishedBlockEnd(body, _from)) {
      _finished.addAll(parseMissionProtocol(body.substring(_from, end)));
      _from = end;
    }
    final tail = body.substring(_from), writing = whole ? parseMissionProtocol(tail) : _writing(tail);
    codeIsOpen = !whole && writing.lastOrNull?.kind == 'markdown' && _openFence(writing.last.text) != null;
    return _parts = numbered(_lastPlanOnly([..._finished, ...writing]));
  }

  /// The parts as they were last read.
  List<MissionPart> get parts => _parts;

  List<MissionPart> _writing(String tail) {
    // A block that may still turn out to be a plan is not drawn as code first.
    final fence = _openFence(tail);
    if (fence != null && const ['', 'json', 'jsonc', 'JSON'].contains(fence.language) && _mayBePlan(fence.body)) tail = tail.substring(0, fence.at);
    final parts = parseMissionProtocol(tail, live: true);
    if (parts.lastOrNull?.kind == 'markdown') {
      final text = paintable(parts.removeLast().text);
      if (text.trim().isNotEmpty) parts.add(MissionPart('markdown', text: text));
    }
    return parts;
  }

  /// A plan is a snapshot of itself: the last one counts, wherever it is.
  static List<MissionPart> _lastPlanOnly(List<MissionPart> parts) {
    final last = parts.lastIndexWhere((part) => part.kind == 'workspace-plan');
    return last < 0 ? parts : [for (final (i, part) in parts.indexed) if (part.kind != 'workspace-plan' || i == last) part];
  }

  /// The replies that are offered are not read as text while they are written.
  static String _withoutOptions(String text) {
    final options = parseMissionOptions(text);
    if (options.options.isNotEmpty) return options.body;
    final at = optionsFenceAt(text);
    if (at >= 0) return text.indexOf('\n```', at + 3) >= 0 ? text : text.substring(0, at);
    // They may come right after the words, without a line of their own.
    final begins = _lastFence.firstMatch(text)?.group(1);
    return begins != null && '```options'.startsWith(begins) ? text.substring(0, text.length - begins.length) : text;
  }

  static bool _mayBePlan(String body) {
    final text = body.trim();
    if (text.isEmpty || text == '{') return true;
    final key = _firstKey.firstMatch(text), name = key?.group(1) ?? '';
    return key != null && ['project', 'repositories', 'specs'].any((one) => key[2] == null ? one.startsWith(name) : one == name);
  }
}

final _lastFence = RegExp(r'(?:^|[^`])(```[a-z]*)$'), _firstKey = RegExp(r'^\{\s*"([a-z]*)(")?$');

/// The block of code [text] ends in: where it begins, its language and what is written in it.
({int at, String language, String body})? _openFence(String text) {
  ({int at, String mark, int size, String language, int body})? open;
  var start = 0;
  while (start <= text.length) {
    final newline = text.indexOf('\n', start), end = newline < 0 ? text.length : newline;
    final line = text.substring(start, end), marks = _fence.firstMatch(line)?.group(1);
    if (marks != null) {
      if (open == null) {
        open = (at: start, mark: marks[0], size: marks.length, language: line.trim().substring(marks.length).trim(), body: newline < 0 ? text.length : newline + 1);
      } else if (marks[0] == open.mark && marks.length >= open.size && line.trim() == marks) {
        open = null;
      }
    }
    if (newline < 0) break;
    start = newline + 1;
  }
  return open == null ? null : (at: open.at, language: open.language, body: text.substring(open.body));
}
