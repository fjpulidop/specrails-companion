import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/features/missions/mission_content.dart';
import 'package:specrails_companion/features/missions/mission_cards.dart';
import 'package:specrails_companion/features/missions/mission_protocol.dart';

const frame = {
  'restated': {
    'reading': 'Añadir feedback visual al completar líneas.',
    'touches': ['src/game/line-clear-animation.ts'],
  },
  'alternative': {
    'reading': 'Cambiar las reglas del juego y la puntuación.',
    'touches': ['game.js'],
  },
  'discriminator': '¿Quieres una mejora visual o cambiar las reglas?',
  'assumptions': ['Mantener las reglas actuales.'],
  'unknowns': ['Animación CSS o canvas.'],
};
const draft = {
  'title': 'Line-clear flash animation with Tetris banner',
  'description':
      '## Problem Statement\nCompletar una línea necesita una respuesta visual clara.\n\n**Propuesta:** iluminar las filas antes de retirarlas.',
  'labels': ['frontend', 'game'],
  'priority': 'medium',
  'acceptanceCriteria': [
    'Al completar entre una y tres líneas, las filas parpadean.',
    'Con cuatro líneas aparece el banner TETRIS!',
    'La animación respeta la preferencia de movimiento reducido.',
  ],
};
String fence(String tag, Object value) => '```$tag\n${jsonEncode(value)}\n```';
void main() {
  test('promotes the screenshot payloads and preserves surrounding prose', () {
    final parts = parseMissionProtocol(
      'Before\n${fence('json', frame)}\nBetween\n${fence('spec-draft', draft)}\nAfter',
    );
    expect(parts.map((p) => p.kind), [
      'markdown',
      'problem-frame',
      'markdown',
      'spec-draft',
      'markdown',
    ]);
    expect(parts.last.text, 'After');
    expect(parts[1].data['discriminator'], frame['discriminator']);
  });
  test('last snapshot wins but keeps all implementation proposals', () {
    final launch = {
      'ticketIds': [12],
      'mode': 'implement',
    };
    final parts = parseMissionProtocol(
      '${fence('problem-frame', frame)}\n${fence('problem-frame', frame)}\n${fence('rail-launch', launch)}\n${fence('rail-launch', launch)}',
    );
    expect(parts.where((p) => p.kind == 'problem-frame').length, 1);
    expect(parts.where((p) => p.kind == 'rail-launch').length, 2);
  });
  test(
    'does not expose partial protocol JSON or turn code examples into cards',
    () {
      for (final tag in ['problem-frame', 'spec-draft', 'json']) {
        final result = parseMissionProtocol(
          'Hello\n```$tag\n{"restated":',
          live: true,
        );
        expect(result.map((p) => p.kind), ['markdown', 'pending']);
      }
      expect(
        parseMissionProtocol(
          '````markdown\n${fence('problem-frame', frame)}\n````',
        ).single.kind,
        'markdown',
      );
      expect(
        parseMissionProtocol(fence('json', {'hello': 'world'})).single.kind,
        'markdown',
      );
      expect(
        parseMissionProtocol('```rail-launch\n{bad}\n```').single.kind,
        'invalid',
      );
      expect(
        parseMissionProtocol(
          fence('rail-launch', {
            'ticketIds': [1],
            'version': 99,
          }),
        ).single.kind,
        'invalid',
      );
    },
  );
  testWidgets(
    'framing choices only prepare a reply and are disabled for live cards',
    (tester) async {
      String? choice;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MissionContent(
                text: fence('problem-frame', frame),
                onChoose: (v) => choice = v,
              ),
            ),
          ),
        ),
      );
      final button = find
          .widgetWithText(OutlinedButton, 'Reply with this')
          .first;
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await tester.tap(button);
      expect(choice, (frame['restated'] as Map)['reading']);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MissionContent(
                text: fence('problem-frame', frame),
                live: true,
                onChoose: (v) => choice = v,
              ),
            ),
          ),
        ),
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Reply with this').first,
            )
            .onPressed,
        isNull,
      );
    },
  );
  for (final brightness in Brightness.values) {
    testWidgets('mobile cards wrap at 320px with large text in $brightness', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final cards = [
        MissionPart('problem-frame', data: frame),
        MissionPart('spec-draft', data: draft),
        const MissionPart(
          'rail-launch',
          data: {
            'ticketIds': [1, 2, 3],
            'railIndex': 0,
            'aiEngine': 'claude',
            'model': 'sonnet',
            'rationale': 'Implementar las mejoras de animación.',
          },
        ),
        const MissionPart(
          'delivery',
          data: {
            'decision': 'implementation_failed',
            'ticketIds': [12],
            'repositoryDeliveries': [
              {
                'repositoryName': 'long-repository-name-with-many-words',
                'decision': 'implementation_failed',
              },
            ],
          },
        ),
      ];
      for (final part in cards) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(brightness: brightness),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: MissionCard(part: part),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: part.kind);
      }
    });
  }
}
