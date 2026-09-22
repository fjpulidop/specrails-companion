import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/missions/mission_content.dart';

void main() {
  test('accepts Desktop option fences including incomplete closing fence', () {
    for (final content in [
      'Choose```options["A","B"]',
      'Choose\n```options\n["A","B"]\n```',
    ]) {
      final result = parseMissionOptions(content);
      expect(result.body, 'Choose');
      expect(result.options, ['A', 'B']);
    }
  });
  test('malformed or quoted protocols stay readable', () {
    for (final content in [
      '```options["A"]',
      '```options["A",1]',
      '```options["A","B"] more',
      '````options["A","B"]',
    ]) {
      final result = parseMissionOptions(content);
      expect(result.body, content);
      expect(result.options, isEmpty);
    }
  });
  testWidgets('options are touch targets and only respond when enabled', (
    tester,
  ) async {
    String? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MissionContent(
            text: 'Choose\n```options\n["First","Second"]\n```',
            onChoose: (v) => choice = v,
          ),
        ),
      ),
    );
    final button = find.widgetWithText(OutlinedButton, 'First');
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    await tester.tap(button);
    expect(choice, 'First');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MissionContent(
            text: '```options["First","Second"]',
            live: true,
          ),
        ),
      ),
    );
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'First'))
          .onPressed,
      isNull,
    );
  });
}
