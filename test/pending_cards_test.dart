import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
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
            if (!decided) {'id': 'm1:workspace-plan:0', 'kind': 'workspace-plan', 'decisions': ['approve', 'dismiss']},
            {'id': 'm3:options:0', 'kind': 'options', 'decisions': ['0', '1']},
          ],
        },
      });
    }
    if (tool == 'specrails_missions' && args['action'] == 'card_decide') {
      decided = true;
      return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'The workspace is ready.', 'data': {}});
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
    expect(mcp.calls.first['fields'], ['cards']);
    // Each decision is its own button in one slim row (no section titles).
    expect(find.byKey(const ValueKey('card-m1:workspace-plan:0-approve')), findsOneWidget);
    expect(find.text('Approve the plan'), findsOneWidget);
    expect(find.byKey(const ValueKey('card-m3:options:0-0')), findsNothing, reason: 'options are answered in the composer');
    await tester.tap(find.byKey(const ValueKey('card-m1:workspace-plan:0-approve')));
    await tester.pumpAndSettle();
    final decided = mcp.calls.where((c) => c['action'] == 'card_decide').single;
    expect((decided['cardId'], decided['decision']), ('m1:workspace-plan:0', 'approve'));
    // No toast with Desktop's summary: the change shows where it happens.
    expect(find.text('The workspace is ready.'), findsNothing);
    expect(find.byKey(const ValueKey('pending-cards')), findsNothing, reason: 'nothing left to decide');
  });
}
