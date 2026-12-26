import 'dart:math';

/// How the text of a message that is being written comes out: evenly, whatever
/// the size of the pieces it arrives in. What waits when something arrives is
/// spread over a short window. An answer that is given whole, as some models do
/// after a tool, is written too: a thousand characters a second, and in one
/// second when it is longer. It is counted in time, not in frames, so a slow or
/// a paused frame is made up for by the next one. (The same as Desktop's, held
/// by the same cases; only the phone gets its pieces over a network, some
/// further apart than that window.)
class Reveal {
  /// How far it is, in UTF-16 units; it has decimals.
  final double position;

  /// The length of the text that has arrived.
  final int length;

  /// Units per millisecond.
  final double rate;
  const Reveal({required this.position, required this.length, required this.rate});

  /// Nothing has come out yet.
  static const start = Reveal(position: 0, length: 0, rate: 0);

  /// All of it is seen at once: what was already there when the conversation
  /// was opened, a page nobody sees, less motion.
  Reveal.whole(this.length) : position = length.toDouble(), rate = 0;

  /// More text has arrived, and what waits has to last [lastingMs] at least. A
  /// text that ends changes nothing: what waits goes on coming out as it was.
  Reveal arrived(int length, {double lastingMs = 0}) {
    if (length <= this.length) return this;
    final waiting = length - position, rate = waiting / max(revealWindowMs(waiting), min(lastingMs, _lastingMaxMs));
    return Reveal(position: position, length: length, rate: rate > _slowest ? rate : _slowest);
  }

  Reveal advanced(double elapsedMs) {
    final next = position + rate * (elapsedMs > 0 ? elapsedMs : 0);
    return Reveal(position: next < length ? next : length.toDouble(), length: length, rate: rate);
  }

  bool get isOut => position >= length;
}

/// [_lastingMaxMs]: a piece that is later than this is waited for with nothing left to come out.
const _leastMs = 200.0, _mostMs = 1000.0, _lastingMaxMs = 600.0;
const _unitsPerMs = 1.0, _slowest = 0.045;

double revealWindowMs(double waiting) => (waiting / _unitsPerMs).clamp(_leastMs, _mostMs);

/// Faster than it is written out here. [tookMs]: from its first words to its
/// last ones, as they arrived.
bool cameWhole(int length, double tookMs) => length >= tookMs * _unitsPerMs;

/// Whether [piece] has a word that ends in it, and not only what is left of one.
bool endsAWord(String piece) => _space.hasMatch(piece) || piece.codeUnits.any(_isIdeograph);

const _longestWord = 24;
final _space = RegExp(r'\s');

/// Chinese and Japanese are written without spaces: any two of their characters can be told apart.
bool _isIdeograph(int unit) => unit >= 0x3000 && unit <= 0x30ff || unit >= 0x3400 && unit <= 0x9fff || unit >= 0xf900 && unit <= 0xfaff || unit >= 0xff00 && unit <= 0xffef;

/// The second half of a pair, a joiner, a variation or a mark that sits on the one before.
bool _joinsThePrevious(int unit) =>
    unit >= 0xdc00 && unit <= 0xdfff ||
    unit == _joiner ||
    unit >= 0xfe00 && unit <= 0xfe0f ||
    unit >= 0x0300 && unit <= 0x036f ||
    unit >= 0x1ab0 && unit <= 0x1aff ||
    unit >= 0x20d0 && unit <= 0x20ff ||
    unit == 0x3099 ||
    unit == 0x309a;
const _joiner = 0x200d;

/// Where the visible text ends: after a whole word, and where a word is too
/// long to wait for (a path, an address) after a whole character. Never before
/// [from], what is seen already.
int visibleEnd(String text, double position, [int from = 0]) {
  final at = position.floor();
  if (at >= text.length) return text.length;
  for (var end = at; end > from && end > at - _longestWord; end--) {
    final before = text.codeUnitAt(end - 1), after = text.codeUnitAt(end);
    if (_joinsThePrevious(after)) continue;
    if (_space.hasMatch(text[end - 1]) || _space.hasMatch(text[end]) || _isIdeograph(before) || _isIdeograph(after)) return end;
  }
  if (at - from < _longestWord) return from;
  var end = at;
  while (end > from && (_joinsThePrevious(text.codeUnitAt(end)) || text.codeUnitAt(end - 1) == _joiner)) {
    end--;
  }
  return end;
}
