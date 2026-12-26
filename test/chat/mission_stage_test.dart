import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/mission_feed.dart';
import 'package:specrails_companion/features/missions/mission_stage.dart';

import 'mission_feed_test.dart' show recordedTurns, view;

FeedRow said(String id, String text, {String? turn = 'turn-1', bool open = false}) => FeedRow(
  MissionMessage(id: id, role: 'assistant', content: open ? '' : text, turnId: turn),
  element: id,
  open: open ? OpenPiece(id: id, text: text) : null,
);
FeedRow work(String id, {String turn = 'turn-1'}) => FeedRow(MissionMessage(id: id, role: 'system', content: '', turnId: turn, work: const TurnWork(calls: 1, did: [(kind: 'read', n: 1, added: 0, removed: 0)])), element: id);
FeedRow mine(String id, {String? turn}) => FeedRow(MissionMessage(id: id, role: 'user', content: 'And the prices?', turnId: turn), element: id);

const _frame = 1000 / 60;

/// A conversation that is already open, empty.
MissionStage opened() => MissionStage()..take(const []);

void pass(MissionStage stage, int ms) {
  for (var t = 0.0; t < ms; t += _frame) {
    stage.advance(_frame);
  }
}

final _words = List.filled(400, 'word ').join();

void main() {
  test('what was there when it is opened is seen whole, also what is being said', () {
    final stage = MissionStage();
    expect(stage.take([said('a', 'All of it.'), said('b', 'And this half', open: true)]), isTrue);
    expect([for (final row in stage.shown) stage.said(row).seen], ['All of it.', 'And this half']);
    expect(stage.moving, isFalse);
  });

  test('two thousand characters given at once are written in a second, a few words a frame', () {
    final stage = opened()..take([said('a', _words)]);
    final text = stage.said(stage.shown.single);
    var before = 0, largest = 0;
    for (var frame = 0; frame < 60; frame++) {
      stage.advance(_frame);
      if (frame == 30) expect(text.seen.length, closeTo(1000, 50));
      largest = [largest, text.seen.length - before].reduce((a, b) => a > b ? a : b);
      before = text.seen.length;
    }
    expect(largest, lessThanOrEqualTo(40));
    stage.advance(_frame);
    expect(text.isWhole, isTrue);
    expect(stage.moving, isFalse, reason: 'nothing ticks when nothing waits');
  });

  test('pieces that come further apart than usual do not make it stop between them', () {
    /// The longest it stands still, from the third piece on, with one of eight words every [apart] ms.
    double longestStop({required int apart, bool known = true}) {
      var now = 0.0, moved = 0.0, stop = 0.0;
      final stage = MissionStage(now: known ? () => now : () => 0)..take(const []);
      for (var pieces = 0; now < 12 * apart; now += _frame) {
        if (now >= pieces * apart) stage.take([said('a', 'word ' * 8 * ++pieces, open: true)]);
        final text = stage.said(stage.shown.single), before = text.seen.length;
        stage.advance(_frame);
        if (text.seen.length > before || now < 2 * apart) moved = now;
        stop = max(stop, now - moved);
      }
      return stop;
    }

    expect(longestStop(apart: 120), lessThan(50));
    expect(longestStop(apart: 400, known: false), greaterThan(180));
    expect(longestStop(apart: 400), lessThan(100), reason: 'a word every 50 ms');
  });

  test('what it says next, and its work, wait until what it said is out', () {
    final stage = opened()..take([said('a', 'I look at the notes first, and then at the prices.'), work('b'), said('c', 'They say 24 hours.')]);
    expect([for (final row in stage.shown) row.element], ['a']);
    pass(stage, 100);
    expect(stage.said(stage.shown.single).isOut, isFalse);
    pass(stage, 150);
    // Its work is seen as soon as what it said is out, and what follows begins then.
    expect([for (final row in stage.shown) row.element], ['a', 'b', 'c']);
    expect(stage.said(stage.shown.last).seen.length, lessThan(12));
    pass(stage, 250);
    expect(stage.moving, isFalse);
  });

  test('nothing waits more than a second', () {
    final long = _words.substring(0, 800), stage = opened()..take([said('a', long), said('b', long), said('c', long), said('d', 'The end.')]);
    pass(stage, 990);
    expect([for (final row in stage.shown) row.element], ['a', 'b']);
    pass(stage, 40);
    expect([for (final row in stage.shown) row.element], ['a', 'b', 'c', 'd']);
    expect(stage.said(stage.shown[2]).isOut, isTrue);
    pass(stage, 250);
    expect(stage.moving, isFalse);
  });

  test('the end changes nothing: what is left goes on coming out as it was', () {
    final stage = opened()..take([said('a', _words, open: true)]);
    pass(stage, 200);
    final text = stage.said(stage.shown.single), seen = text.seen;
    expect(text.isOut, isFalse);
    stage.take([said('a', _words.trimRight())]);
    expect(text.seen, seen);
    expect(identical(stage.said(stage.shown.single), text), isTrue);
    stage.advance(_frame);
    expect(text.seen.length - seen.length, inInclusiveRange(1, 40));
    pass(stage, 820);
    expect(text.isWhole, isTrue);
  });

  test('while it goes on writing the list is not drawn again, only what says that it writes', () {
    final stage = opened()..take([said('a', 'I look at the notes', open: true)]);
    final told = <bool>[];
    stage.writing.addListener(() => told.add(stage.writing.value));
    final rows = [said('a', 'I look at the notes', open: true)];
    stage.take(rows);
    for (var frame = 0; frame < 20; frame++) {
      expect(stage.advance(_frame), isFalse);
    }
    expect([stage.moving, ...told], [false, false]);
    rows.single.open!.text += ' first, and then at the prices.';
    expect(stage.take(rows), isFalse);
    expect(told, [false, true]);
  });

  test('a turn is all out when everything of it is', () {
    final stage = opened()..take([said('a', 'I look at the notes first.'), work('b')]);
    expect(stage.isOut(stage.shown.single), isFalse);
    var drawn = 0;
    for (var frame = 0; frame < 20; frame++) {
      if (stage.advance(_frame)) drawn++;
    }
    expect(stage.isOut(stage.shown.first), isTrue);
    expect(drawn, 1, reason: 'the list is drawn again when its work comes, and not in each frame');
  });

  test('the message of the person is never held, and what was coming out is seen whole when they send', () {
    final stage = opened()..take([said('a', _words), mine('b')]);
    expect([for (final row in stage.shown) row.element], ['a', 'b']);
    // Also one said in the middle of the turn that is coming out.
    stage.take([said('a', _words), mine('b'), mine('c', turn: 'turn-1')]);
    expect(stage.shown.last.element, 'c');
    expect(stage.said(stage.shown.first).isOut, isFalse);
    stage.showAll();
    expect(stage.said(stage.shown.first).isWhole, isTrue);
    expect(stage.moving, isFalse);
  });

  test('two turns at once do not wait for each other', () {
    final stage = opened()..take([said('a', _words), said('b', 'The helper finished.', turn: 'turn-2')]);
    expect(stage.shown, hasLength(2));
    pass(stage, 220);
    expect(stage.isOut(stage.shown.last), isTrue);
    expect(stage.isOut(stage.shown.first), isFalse);
  });

  test('what is on the screen stays, even if something before it grows', () {
    final stage = opened()..take([said('a', 'First.'), work('b')]);
    pass(stage, 300);
    expect(stage.shown, hasLength(2));
    stage.take([said('a', 'First. And a good deal more of what it said.'), work('b')]);
    expect(stage.shown, hasLength(2));
    expect(stage.said(stage.shown.first).seen, 'First.');
  });

  group('what comes while the end is followed', () {
    late double now;
    late MissionStage stage;
    setUp(() {
      now = 1000;
      stage = MissionStage(now: () => now)..take([said('old', _words)]);
    });
    void take(List<FeedRow> rows, {bool follows = true}) => stage.take([said('old', _words), ...rows], follows: follows);

    test('an answer that is given whole is known as one, and one that flows is not', () {
      take([said('a', _words)]);
      expect(stage.arrivals.whole, ['a']);
      for (var words = 8; words < 80; words += 8) {
        now += 120;
        take([said('a', _words), said('b', 'word ' * words, open: true)]);
      }
      expect(stage.arrivals.whole, ['a']);
    });

    test('the last word of an answer may come after it', () {
      take([said('a', 'It is ${'right ' * 200}and that is a', open: true)]);
      now += 4000;
      take([said('a', 'It is ${'right ' * 200}and that is all.')]);
      expect(stage.arrivals.whole, ['a'], reason: 'it came whole but for its last word');
      now += 4000;
      take([said('b', 'It is ${'right ' * 200}and', open: true)]);
      now += 4000;
      take([said('b', 'It is ${'right ' * 200}and there is a good deal more', open: true)]);
      expect(stage.arrivals.whole, isEmpty, reason: 'it goes on');
    });

    test('nothing counts of what was there, of what comes while one reads further up, and of what is passed', () {
      expect(stage.arrivals.whole, isEmpty);
      take([said('a', _words)], follows: false);
      take([said('a', _words)]);
      expect(stage.arrivals.whole, isEmpty);
      take([said('a', _words), said('b', _words, turn: 'turn-2')]);
      expect(stage.arrivals.whole, ['b']);
      take([said('a', _words), said('b', _words, turn: 'turn-2')], follows: false);
      expect(stage.arrivals.whole, isEmpty, reason: 'its end is not followed any more');
      take([said('a', _words), said('b', _words, turn: 'turn-2'), said('c', _words, turn: 'turn-3')]);
      expect(stage.arrivals.whole, ['c']);
      stage.showAll();
      expect(stage.arrivals.whole, isEmpty, reason: 'the person writes: it goes to the end');
    });

    test('one that is all out has its place, and the next one is looked at', () {
      take([said('a', 'It is right.'), said('b', _words, turn: 'turn-2')]);
      stage.arrivals.settled();
      expect(stage.arrivals.whole, ['a', 'b'], reason: 'it is still coming out');
      pass(stage, 300);
      stage.arrivals.settled();
      expect(stage.arrivals.whole, ['b']);
    });

    test('nor is one that has its place looked at again for having less room, until more of it comes', () {
      take([said('a', 'It is right. ', open: true)]);
      expect(stage.arrivals.whole, ['a']);
      pass(stage, 300);
      stage.arrivals.settled();
      expect(stage.arrivals.whole, isEmpty);
      take([said('a', 'It is right. $_words', open: true)]);
      expect(stage.arrivals.whole, ['a']);
      take([said('a', 'It is right. $_words')]);
      pass(stage, 3000);
      stage.arrivals.settled();
      expect(stage.arrivals.whole, isEmpty);
    });
  });

  test('another text takes its place at once', () {
    final stage = opened()..take([said('a', 'The key is one-two-three', open: true)]);
    pass(stage, 300);
    stage.take([said('a', 'The key is [hidden]', open: true)]);
    expect(stage.said(stage.shown.single).seen, 'The key is [hidden]');
  });

  test('a page nobody sees, or less motion: all of it as it arrives', () {
    final stage = opened()..take([said('a', _words), work('b'), said('c', 'The end.')], whole: true);
    expect(stage.shown, hasLength(3));
    expect(stage.moving, isFalse);
    expect(stage.said(stage.shown.last).isWhole, isTrue);
  });

  for (final turn in recordedTurns) {
    test('${turn.name}: everything comes out in order, nothing in a lump, and all of it soon after its end', () {
      final feed = MissionFeed(view({
        'messages': const <Object>[],
        'live': const {'isStreaming': true, 'streamingText': '', 'turn': {'id': 'turn-1', 'origin': 'user', 'startedAt': null, 'piece': null}},
      }));
      final stage = MissionStage()..take(feed.rows);
      final frames = [...turn.frames], last = frames.last.t;
      final lump = frames.map((f) => '${f.frame['delta'] ?? ''}'.length).reduce(max);
      final before = <String, int>{};
      var outAt = -1, largest = 0;
      for (var t = 0.0; t < last + 3000; t += _frame) {
        while (frames.isNotEmpty && frames.first.t <= t) {
          feed.hear(frames.removeAt(0).frame);
        }
        stage
          ..take(feed.rows)
          ..advance(_frame);
        var writing = 0;
        for (final row in stage.shown.where((row) => row.isSaid)) {
          final text = stage.said(row), now = text.seen.length;
          final more = now - (before[row.element] ?? 0);
          expect(more, greaterThanOrEqualTo(0));
          if (more > largest) largest = more;
          if (!text.isOut) writing++;
          before[row.element] = now;
        }
        expect(writing, lessThanOrEqualTo(1), reason: 'one thing at a time');
        if (outAt < 0 && t >= last && !stage.moving) outAt = (t - last).round();
      }
      // A second is 60 frames, and each is cut after a whole word.
      expect(largest, lessThanOrEqualTo(max(40, lump ~/ 60 + 16)));
      expect(outAt, lessThanOrEqualTo(1200));
      expect([for (final row in stage.shown) row.message.id], [for (final row in MissionFeed(view(turn.end)).rows) row.message.id]);
      expect(stage.shown.where((row) => row.isSaid).every((row) => stage.said(row).isWhole), isTrue);
    });
  }
}
