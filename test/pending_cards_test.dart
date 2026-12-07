import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/inbox/inbox_options_sheet.dart';
import 'package:specrails_companion/features/missions/pending_cards.dart';

class _FakeMcp extends McpClient {
  _FakeMcp() : super(RpcChannel((_) {}), language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  bool decided = false;

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    if (tool == 'specrails_missions' && args['action'] == 'get') {
      return McpEnvelope.fromJson({
        'v': 2, 'ok': true, 'summary': '',
        'data': {
          'pendingCards': [
            if (!decided) {'id': 'm1:spec-draft:0', 'kind': 'spec-draft', 'decisions': ['create']},
            {'id': 'm2:rail-launch:0', 'kind': 'rail-launch', 'decisions': ['launch', 'dismiss']},
            {'id': 'm3:options:0', 'kind': 'options', 'decisions': ['0', '1']},
          ],
        },
      });
    }
    if (tool == 'specrails_missions' && args['action'] == 'card_decide') {
      decided = true;
      return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'Spec #9 created.', 'data': {}});
    }
    if (tool == 'specrails_inbox' && args['action'] == 'open') {
      return McpEnvelope.fromJson({
        'v': 2, 'ok': true, 'summary': 'A run waits for approval.',
        'data': {},
        'state': {
          'offers': [
            {'id': 'approve', 'label': 'Approve', 'call': {'tool': 'specrails_inbox', 'args': {'action': 'approve', 'ref': 'inbox:x'}}},
            {'id': 'settings', 'label': 'Raise the cap', 'call': {'tool': 'specrails_settings', 'args': {'action': 'set'}}},
          ],
        },
      });
    }
    return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'Approved.', 'data': {}});
  }
}

Widget _app(_FakeMcp mcp, Widget child) => ProviderScope(
  overrides: [mcpClientProvider.overrideWithValue(mcp)],
  child: MaterialApp(theme: buildAppTheme(), home: Scaffold(body: child)),
);

void main() {
  testWidgets('the panel offers the cards the phone decides and runs card_decide with the card id', (tester) async {
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(mcp, const PendingCardsPanel(missionId: 'c1', revision: 1)));
    await tester.pumpAndSettle();
    expect(mcp.calls.first, containsPair('ref', 'mission:c1'));
    // Each decision is its own button in one slim row (no section titles).
    expect(find.byKey(const ValueKey('card-m1:spec-draft:0-create')), findsOneWidget);
    expect(find.byKey(const ValueKey('card-m2:rail-launch:0-launch')), findsNothing, reason: 'rail launches keep their editor card');
    expect(find.byKey(const ValueKey('card-m3:options:0-0')), findsNothing, reason: 'options are answered in the composer');
    await tester.tap(find.byKey(const ValueKey('card-m1:spec-draft:0-create')));
    await tester.pumpAndSettle();
    expect(mcp.calls.where((c) => c['action'] == 'card_decide').single, containsPair('cardId', 'm1:spec-draft:0'));
    // No toast with Desktop's summary: the change shows where it happens.
    expect(find.text('Spec #9 created.'), findsNothing);
    expect(find.byKey(const ValueKey('pending-cards')), findsNothing, reason: 'nothing left to decide');
  });

  testWidgets('inbox options list only what the phone may run and count the rest', (tester) async {
    final mcp = _FakeMcp();
    const caps = MobileCapabilities(mcp: {'specrails_inbox': {'open', 'approve', 'reject'}});
    final item = InboxItem(id: 'p1:approval:r1', projectId: 'p1', projectName: 'Shop', kind: InboxKind.blocked, title: 'Deploy step needs approval', at: DateTime(2026), version: 'v1');
    await tester.pumpWidget(_app(
      mcp,
      Consumer(builder: (context, ref, _) => TextButton(onPressed: () => showInboxOptionsSheet(context, ref, item, caps), child: const Text('open'))),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(mcp.calls.first, containsPair('ref', 'inbox:p1:approval:r1'));
    expect(find.text('Approve'), findsOneWidget);
    expect(find.text('Raise the cap'), findsNothing);
    expect(find.text('1 more options on Desktop'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(mcp.calls.last, containsPair('action', 'approve'));
  });
}
