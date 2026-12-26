import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/clock.dart';
import 'follow_scroll.dart' show Arrivals;
import 'mission_feed.dart';
import 'reveal.dart';

/// Something the agent says, as much of it as is out. Whoever draws it listens
/// to it: a text that grows draws its own bubble again and nothing else.
class SaidText extends ChangeNotifier {
  SaidText._(this._text, this._ended, {required bool whole, double at = 0})
    : _reveal = whole ? Reveal.whole(_text.length) : null, _end = whole ? _text.length : 0, _beganAt = at, _saidAt = at, _cameAt = at;

  /// All of [text], as in a message that has been there for long.
  SaidText.whole(String text) : this._(text, true, whole: true);

  String _text;
  bool _ended;
  int _end;

  /// Null while it waits for what goes before it.
  Reveal? _reveal;

  /// When its first words came and when its last ones did. The last word of a
  /// piece may come after it, which says nothing of how fast it is written.
  final double _beganAt;
  double _saidAt;

  /// When its last piece came, and how far apart the last ones were, in ms.
  double _cameAt;
  var _gaps = const <double>[];

  /// A longer silence says nothing of when the next piece comes.
  static const _silenceMs = 1000.0;

  /// For how long what waits has to last, not to stop before the next piece.
  double _lastingMs(double now) {
    final gap = now - _cameAt;
    _cameAt = now;
    if (gap < _silenceMs) _gaps = [gap, ..._gaps.take(2)];
    return _gaps.fold(0.0, max) * 1.2;
  }

  /// All that has come of it was seen in its place.
  bool _hasPlace = false;

  /// It has come faster than it is written out here: all at once, or nearly.
  bool get hasComeWhole => cameWhole(_text.length, _saidAt - _beganAt);

  /// What is seen of it.
  String get seen => _end >= _text.length ? _text : _text.substring(0, _end);

  /// It is over and all of it is out: it will not change any more.
  bool get isWhole => _ended && isOut;
  bool get isOut => _end >= _text.length;

  void _arrive(String text, {required bool ended, required double at}) {
    if (text == _text && ended == _ended) return;
    final goesOn = text.length >= _end && text.startsWith(seen);
    if (text.length > _text.length) {
      _hasPlace = false;
      if (endsAWord(text.substring(_text.length))) _saidAt = at;
    }
    _text = text;
    _ended = ended;
    // Another text, or this one without what goes after it: it takes its place at once.
    if (!goesOn) return _showAll(changed: true);
    if (_reveal case final reveal?) {
      _reveal = reveal.length >= text.length ? Reveal(position: reveal.position, length: text.length, rate: reveal.rate) : reveal.arrived(text.length, lastingMs: _lastingMs(at));
    }
    if (isOut) notifyListeners();
  }

  void _showAll({bool changed = false}) {
    final before = _end;
    _reveal = Reveal.whole(_text.length);
    _end = _text.length;
    if (changed || _end != before) notifyListeners();
  }

  void _advance(double elapsedMs) {
    final reveal = _reveal = _reveal!.advanced(elapsedMs), before = _end;
    _end = visibleEnd(_text, reveal.position, _end);
    if (_end != before) notifyListeners();
  }
}

/// What has come while the end of the conversation was followed, until it is
/// all in its place.
class _Came implements Arrivals {
  final _texts = <String, SaidText>{};

  @override
  Iterable<String> get whole => [
    for (final MapEntry(:key, :value) in _texts.entries)
      if (value.hasComeWhole && !value._hasPlace) key,
  ];

  /// What is out was seen: only if more of it comes does it count again, and
  /// not because there is less room now, as with a keyboard.
  @override
  void settled() {
    _texts.removeWhere((_, text) => text.isWhole);
    for (final text in _texts.values) {
      if (text.isOut) text._hasPlace = true;
    }
  }

  @override
  void forget() => _texts.clear();
}

/// What is seen now of a conversation. Each thing the agent says comes out at
/// its own rhythm, and what comes after it in its turn waits until it is out:
/// first what it said, then the work that followed. Nothing waits more than a
/// second, and what is on the screen never leaves it.
class MissionStage {
  /// [now]: the time in ms, counted from any moment.
  MissionStage({this._now = _ms});
  static const _patienceMs = 1000.0;
  final double Function() _now;
  static double _ms() => timeNow().microsecondsSinceEpoch / 1000;

  List<FeedRow> _rows = const [], _shown = const [];
  final _said = <String, SaidText>{};
  final _onScreen = <String>{};
  bool _opened = false;

  /// The time that has gone by while something moved, and since when each one waits.
  double _clock = 0, _until = double.infinity;
  final _waitingSince = <String, double>{};

  /// What comes out now, the turns that are not all out, and those of them
  /// that have nothing more to say.
  var _comingOut = <SaidText>[];
  var _busy = <String>{}, _ending = <String>{};

  /// What the list draws.
  List<FeedRow> get shown => _shown;

  /// Something is still coming out, or waits to.
  bool get moving => _busy.isNotEmpty;

  /// Words are coming out.
  final writing = ValueNotifier(false);

  /// How many times some came and were seen at once: with less motion none come out little by little.
  final cameAtOnce = ValueNotifier(0);

  /// What comes, for whoever follows the end.
  Arrivals get arrivals => _came;
  final _came = _Came();

  SaidText said(FeedRow row) => _said[row.element]!;

  /// Everything of the turn of [row] is out, if the turn is over. A message
  /// without a turn is one by itself.
  bool isOut(FeedRow row) => !_busy.contains(_turnOf(row));

  void dispose() {
    writing.dispose();
    cameAtOnce.dispose();
  }

  static String _turnOf(FeedRow row) => row.message.turnId ?? row.element;

  /// Takes in what is known now. [whole]: it is all seen at once, because
  /// nobody saw it being written: the conversation is opened or comes back
  /// after a cut, its page is hidden, or the person asked for less motion.
  /// [follows]: the end is in view, and followed. Whether the list has to be
  /// drawn again.
  bool take(List<FeedRow> rows, {bool whole = false, bool follows = false}) {
    final sees = _opened, elements = <String>{}, now = _now();
    if (!follows) _came.forget();
    whole = whole || !_opened;
    _opened = true;
    var came = false;
    for (final row in rows) {
      elements.add(row.element);
      if (!row.isSaid) continue;
      final said = _said[row.element];
      if (sees && whole && row.open != null && row.text.length > (said?._text.length ?? 0)) came = true;
      if (said == null) {
        final one = _said[row.element] = SaidText._(row.text, row.open == null, whole: whole, at: now);
        if (sees && follows) _came._texts[row.element] = one;
      } else {
        said._arrive(row.text, ended: row.open == null, at: now);
        if (whole) said._showAll();
      }
    }
    if (_onScreen.length + _waitingSince.length > elements.length || _said.length > elements.length) {
      _said.removeWhere((element, _) => !elements.contains(element));
      _came._texts.removeWhere((element, _) => !elements.contains(element));
      _waitingSince.removeWhere((element, _) => !elements.contains(element));
      _onScreen.removeWhere((element) => !elements.contains(element));
    }
    if (came) cameAtOnce.value++;
    final other = !identical(rows, _rows);
    _rows = rows;
    return _settle() || other;
  }

  /// Time goes by. Whether the list has to be drawn again.
  bool advance(double elapsedMs) {
    if (!moving) return false;
    _clock += elapsedMs;
    var isOut = false;
    for (final said in _comingOut) {
      said._advance(elapsedMs);
      if (said.isOut) isOut = true;
    }
    return (isOut || _clock >= _until) && _settle();
  }

  /// What was coming out is seen whole: the person has something to say.
  bool showAll() {
    _came.forget();
    for (final said in _said.values) {
      said._showAll();
    }
    return _settle();
  }

  /// Which ones are seen: those that wait for nothing before them in their
  /// turn. The person's own words never wait.
  bool _settle() {
    final shown = <FeedRow>[], comingOut = <SaidText>[], busy = <String>{}, growing = <String>{};
    var isNew = false, until = double.infinity;
    for (final row in _rows) {
      final turn = _turnOf(row);
      if (busy.contains(turn) && row.message.role != 'user' && !_onScreen.contains(row.element)) {
        final patience = _waitingSince.putIfAbsent(row.element, () => _clock) + _patienceMs;
        if (_clock < patience) {
          if (patience < until) until = patience;
          continue;
        }
        // It has waited enough: what goes before it is seen whole.
        for (final before in _rows.takeWhile((other) => !identical(other, row))) {
          if (before.isSaid && _turnOf(before) == turn) said(before)._showAll();
        }
        _settle();
        return true;
      }
      _waitingSince.remove(row.element);
      shown.add(row);
      if (_onScreen.add(row.element)) isNew = true;
      if (!row.isSaid) continue;
      final text = said(row);
      text._reveal ??= Reveal.start.arrived(text._text.length);
      if (!text._ended) growing.add(turn);
      if (text.isOut) continue;
      busy.add(turn);
      comingOut.add(text);
    }
    // Between two pieces of a text that grows nothing of the list changes.
    final ending = busy.difference(growing), other = isNew || shown.length != _shown.length || !setEquals(ending, _ending);
    _shown = shown;
    _comingOut = comingOut;
    _busy = busy;
    _ending = ending;
    _until = until;
    writing.value = comingOut.isNotEmpty;
    return other;
  }
}
