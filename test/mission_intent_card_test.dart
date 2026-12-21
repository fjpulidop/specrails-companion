import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/widgets/decision_flow.dart';
import 'package:specrails_companion/features/missions/mission_cards.dart';
import 'package:specrails_companion/features/missions/mission_content.dart';
import 'package:specrails_companion/features/missions/mission_protocol.dart';

const plan = {
  'project': {'name': 'Demo shop', 'slug': 'demo-shop'},
  'repositories': [
    {'name': 'web', 'url': 'https://example.com/web.git'},
    {'url': 'https://example.com/api.git'},
  ],
};

void main() {
  test('an MCP failure reads as plain text, without the tool call prefix', () {
    expect(mcpPersonText('specrails_missions(card_decide): The plan changed.'), 'The plan changed.');
    expect(mcpPersonText('Plain text stays.'), 'Plain text stays.');
  });

  test('a workspace plan becomes its card, tagged or as generic json, never raw JSON', () {
    for (final fence in ['workspace-plan', 'json', '']) {
      final parts = parseMissionProtocol('Esto propongo:\n\n```$fence\n${jsonEncode(plan)}\n```\n\n¿Sigo?');
      expect(parts.map((p) => p.kind), ['markdown', 'workspace-plan', 'markdown'], reason: fence);
      expect(parts.any((p) => p.text.contains('"repositories"')), isFalse);
    }
    // A plan without its repositories is not a plan: shown as unreadable, not as a card.
    expect(parseMissionProtocol('```workspace-plan\n{"project":{"name":"x"}}\n```').single.kind, 'invalid');
    // Streaming: the half-written block waits as a placeholder.
    expect(parseMissionProtocol('```workspace-plan\n{"project": {"name": "x"}, "repositories"', live: true).single.kind, 'pending');
  });

  test('the cards of before (an Intent draft, a rail launch) are no longer cards', () {
    const intent = {'problem': 'p', 'outcome': 'o', 'readings': {'restated': 'a', 'alternative': 'b', 'discriminator': '?'}};
    expect(parseMissionProtocol('```json\n${jsonEncode(intent)}\n```').single.kind, 'markdown');
    expect(parseMissionProtocol('```rail-launch\n{"ticketIds":[1],"mode":"implement"}\n```').single.kind, 'markdown');
  });

  testWidgets('the workspace plan card names the project and its repositories, and carries its own decisions', (tester) async {
    String? tapped;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: MissionCard(
            part: const MissionPart('workspace-plan', data: plan),
            actions: [CardAction('Approve the plan', () => tapped = 'approve', primary: true), CardAction('Dismiss', () => tapped = 'dismiss', quiet: true)],
          ),
        ),
      ),
    ));
    for (final text in ['Workspace plan', 'Demo shop', 'web', 'https://example.com/api.git']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tester.tap(find.text('Dismiss'));
    expect(tapped, 'dismiss');
    await tester.tap(find.text('Approve the plan'));
    expect(tapped, 'approve');

    // Decided: what became of it shows under its body.
    await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: SingleChildScrollView(child: MissionCard(part: MissionPart('workspace-plan', data: plan), outcome: 'Approved')))));
    expect(find.byKey(const ValueKey('card-outcome')), findsOneWidget);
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
