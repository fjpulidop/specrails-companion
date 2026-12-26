import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/missions/reveal.dart';

/// The same cases hold Desktop's.
final _cases = jsonDecode(File('test/chat/written-text-cases.json').readAsStringSync()) as Map<String, dynamic>;

void main() {
  test('a text comes whole when it comes faster than it is written out', () {
    final cases = jsonDecode(File('test/chat/followed-cases.json').readAsStringSync()) as Map;
    for (final Map one in cases['cameWhole'] as List) {
      expect(cameWhole(one['length'] as int, (one['tookMs'] as num).toDouble()), one['is'], reason: one['of'] as String);
    }
  });

  test('a piece with a word that ends in it says how fast it is written, and what is left of one does not', () {
    expect([for (final piece in [' and it is right', 'free.\n', '予約は']) endsAWord(piece)], everyElement(isTrue));
    expect([for (final piece in ['free.', ')', 'ings']) endsAWord(piece)], everyElement(isFalse));
  });

  test('what arrives is spread over a short time, longer when it is a lot', () {
    for (final value in _cases['windowMs'] as List) {
      expect(revealWindowMs((value['waiting'] as num).toDouble()).round(), value['ms'], reason: '$value');
    }
  });

  test('the text is cut after a whole word, and never before what is seen', () {
    for (final value in _cases['visibleEnd'] as List) {
      final text = value['text'] as String;
      expect(visibleEnd(text, (value['position'] as num).toDouble(), value['from'] as int), value['end'], reason: '$value');
    }
  });

  for (final value in _cases['timeline'] as List) {
    test('${value['name']}: it comes out evenly', () {
      final arrivals = [for (final arrival in value['arrivals'] as List) (at: arrival[0] as int, length: arrival[1] as int)];
      var reveal = Reveal.start;
      final seen = <List<int>>[];
      for (var t = 0; t <= 1200; t += 10) {
        if (t > 0) reveal = reveal.advanced(10);
        while (arrivals.isNotEmpty && arrivals.first.at <= t) {
          reveal = reveal.arrived(arrivals.removeAt(0).length);
        }
        if (t % 100 == 0) seen.add([t, reveal.position.round()]);
      }
      expect(seen, value['positionAt']);
    });
  }

  test('a slow frame is made up for by the next one', () {
    final smooth = [for (var i = 0; i < 12; i++) 16.0].fold(Reveal.start.arrived(400), (Reveal r, ms) => r.advanced(ms));
    final slow = Reveal.start.arrived(400).advanced(192);
    expect(slow.position, closeTo(smooth.position, 0.001));
  });

  test('what is seen whole has nothing left to come out, and a shorter text changes nothing', () {
    expect(Reveal.whole(30).isOut, isTrue);
    final going = Reveal.start.arrived(50).advanced(20);
    expect(going.arrived(40).position, going.position);
    expect(going.arrived(40).length, 50);
  });
}
