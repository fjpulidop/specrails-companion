import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/features/deliveries/decision_flow.dart';
import 'package:specrails_companion/features/missions/mission_cards.dart';
import 'package:specrails_companion/features/missions/mission_content.dart';
import 'package:specrails_companion/features/missions/mission_protocol.dart';

Map<String, dynamic> intent({bool ready = false}) => {
  'title': 'Web de demo muy sencilla',
  'problem': 'El proyecto no tiene ninguna web que enseñar.',
  'outcome': 'Hay una web pequeña que se abre en el navegador.',
  'successSignals': ['Se abre sin configuración'],
  'affects': ['Quien vea la demo'],
  'constraints': ['Muy pequeña'],
  'openQuestions': ['Qué contenido debe mostrar', {'question': 'Para quién', 'answer': 'Para clientes'}],
  'readings': {'restated': 'Una página genérica.', 'alternative': 'Una demo de un producto concreto.', 'discriminator': '¿Cualquier contenido o algo concreto?'},
  'ready': ready,
};

void main() {
  test('an MCP failure reads as plain text, without the tool call prefix', () {
    expect(mcpPersonText('specrails_missions(card_decide): Intent needs Core agent sessions.'), 'Intent needs Core agent sessions.');
    expect(mcpPersonText('Plain text stays.'), 'Plain text stays.');
  });

  test('an intent-draft block becomes the Intent card, never raw JSON; generic json too', () {
    for (final fence in ['intent-draft', 'json', '']) {
      final parts = parseMissionProtocol('Esto entendí:\n\n```$fence\n${jsonEncode(intent())}\n```\n\n¿Cuál?');
      expect(parts.map((p) => p.kind), ['markdown', 'intent-draft', 'markdown'], reason: fence);
      expect(parts.any((p) => p.text.contains('"problem"')), isFalse);
    }
    // Readings that are the same reading are not a choice: shown as unreadable, not as a card.
    final same = intent()..['readings'] = {'restated': 'A', 'alternative': 'A', 'discriminator': '?'};
    expect(parseMissionProtocol('```intent-draft\n${jsonEncode(same)}\n```').single.kind, 'invalid');
    // Streaming: the half-written block waits as a placeholder.
    expect(parseMissionProtocol('```intent-draft\n{"title": "x", "readings"', live: true).single.kind, 'pending');
  });

  test('flow offers and workspace plans are cards too', () {
    expect(parseMissionProtocol('```flow-offer\n{"idea":"A web","reason":"Small"}\n```').single.kind, 'flow-offer');
    expect(parseMissionProtocol('```json\n{"project":{"name":"Demo"},"repositories":[{"name":"web"}]}\n```').single.kind, 'workspace-plan');
  });

  testWidgets('the Intent card reads like Desktop and carries its own decisions', (tester) async {
    String? tapped;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: MissionCard(
            part: MissionPart('intent-draft', data: intent()),
            actions: [CardAction('Go with the restated intent', () => tapped = 'restated', primary: true), CardAction('Go with the alternative', () => tapped = 'alternative')],
          ),
        ),
      ),
    ));
    for (final text in ['Intent', 'Web de demo muy sencilla', 'Problem', 'Outcome sought', 'Una página genérica.', 'Una demo de un producto concreto.', 'Which is it?', 'Qué contenido debe mostrar', '→ Para clientes']) {
      expect(find.textContaining(text), findsWidgets, reason: text);
    }
    await tester.ensureVisible(find.text('Go with the alternative'));
    await tester.tap(find.text('Go with the alternative'));
    expect(tapped, 'alternative');

    // Settled: the confirmed reading only, no choice between readings.
    await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: Scaffold(body: SingleChildScrollView(child: MissionCard(part: MissionPart('intent-draft', data: intent(ready: true)))))));
    expect(find.text('What I understood'), findsNothing);
    expect(find.textContaining('Una página genérica.'), findsOneWidget);
  });

  testWidgets('reply options show once, on the newest reply, and answer at a tap', (tester) async {
    String? sent;
    Widget content({required bool newest}) => MaterialApp(
      home: Scaffold(
        body: MissionContent(
          text: '¿Cuál prefieres?\n```options\n["Explorar","Delegar"]\n```',
          showOptions: newest,
          onChoose: newest ? (v) => sent = v : null,
        ),
      ),
    );
    await tester.pumpWidget(content(newest: false));
    expect(find.text('Explorar'), findsNothing);
    await tester.pumpWidget(content(newest: true));
    expect(find.text('Explorar'), findsOneWidget);
    await tester.tap(find.text('Delegar'));
    expect(sent, 'Delegar');
  });
}
