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

/// Desktop's offers for a failed run, as `specrails_inbox(open)` lists them.
class _Inbox extends McpClient {
  _Inbox() : super(RpcChannel((_) {}), language: () => 'en');
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    Map<String, dynamic> offer(String id, String label, String tool, Map<String, dynamic> a, {String tier = 'write', String? effect}) =>
        {'id': id, 'label': label, 'tier': tier, 'effect': ?effect, 'call': {'tool': tool, 'args': a}};
    return McpEnvelope.fromJson({
      'ok': true,
      'summary': 'The delivery waits for your decision.',
      'state': {
        'recommended': 'remedy.continue',
        'offers': [
          offer('decide.discard', 'Discard', 'specrails_deliveries', {'action': 'decide', 'decision': 'discard'}, tier: 'destructive', effect: 'Throws the delivery away; cannot be undone.'),
          offer('remedy.open-logs', 'Read the logs', 'specrails_runs', {'action': 'get', 'view': 'detail'}, tier: 'read'),
          offer('remedy.continue', 'Continue from the failed step', 'specrails_runs', {'action': 'remedy', 'choice': 'continue'}, effect: 'Retries the failed step and keeps what came before.'),
          offer('remedy.retry', 'Start over', 'specrails_runs', {'action': 'remedy', 'choice': 'start_over'}),
        ],
      },
    });
  }
}

void main() {
  testWidgets('inbox options: the recommended move first, reads after, what cannot be undone last; rows left-aligned', (tester) async {
    const caps = MobileCapabilities(mcp: {
      'specrails_inbox': {'open'},
      'specrails_runs': {'get', 'remedy'},
      'specrails_deliveries': {'decide'},
    });
    final item = InboxItem(id: 'p1:failed:r1', projectId: 'p1', projectName: 'Shop', kind: InboxKind.failed, title: 'Offer conflict recovery', at: DateTime(2026), version: 'v1');
    await tester.pumpWidget(ProviderScope(
      overrides: [mcpClientProvider.overrideWithValue(_Inbox())],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: Consumer(builder: (context, ref, _) => TextButton(onPressed: () => showInboxOptionsSheet(context, ref, item, caps), child: const Text('open')))),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    double top(String id) => tester.getTopLeft(find.byKey(ValueKey('inbox-offer-$id'))).dy;
    expect(top('remedy.continue'), lessThan(top('remedy.retry')), reason: 'Desktop recommends it');
    expect(top('remedy.retry'), lessThan(top('remedy.open-logs')), reason: 'moves before reads');
    expect(top('remedy.open-logs'), lessThan(top('decide.discard')), reason: 'what cannot be undone goes last');
    // Every label starts at the same x (the old buttons centred each one).
    final xs = {for (final l in ['Continue from the failed step', 'Start over', 'Read the logs', 'Discard']) tester.getTopLeft(find.text(l)).dx};
    expect(xs, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
