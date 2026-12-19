import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/features/inbox/inbox_options_sheet.dart';

import 'inbox_test_support.dart';

Widget _app(FakeInboxMcp mcp, InboxItem item, MobileCapabilities caps, {InboxDestinations go = const InboxDestinations()}) => ProviderScope(
      overrides: [mcpClientProvider.overrideWithValue(mcp)],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: Consumer(builder: (context, ref, _) => TextButton(onPressed: () => showInboxOptionsSheet(context, ref, item, caps, go: go), child: const Text('open')))),
      ),
    );

void main() {
  testWidgets('inbox options: the recommended move first, reads after, what drops something last; rows left-aligned', (tester) async {
    final mcp = FakeInboxMcp();
    final item = inboxItem('p1:chain:K1', kind: InboxKind.chain, subject: 'chain:one/K1', offers: const []);
    mcp.opened['inbox:p1:chain:K1'] = McpEnvelope(ok: true, summary: 'Specrails held the chain: the checks failed.', recommended: 'chain.launch', offers: [
      offerOf('chain.dissolve', 'Dissolve the chain', 'specrails_specs', {'action': 'record', 'project': 'one', 'options': {'op': 'dissolve_chain', 'chain': 'K1'}}),
      offerOf('open', 'Open the Spec', 'specrails_specs', {'action': 'record', 'ref': 'spec:one/12'}, tier: 'read'),
      offerOf('chain.launch', 'Launch it again', 'specrails_specs', {'action': 'record', 'project': 'one', 'options': {'op': 'launch_chain', 'chain': 'K1'}}, tier: 'ai-spawn'),
      offerOf('build.live', 'Build it with me', 'specrails_specs', {'action': 'record', 'ref': 'spec:one/12', 'options': {'op': 'start', 'mode': 'live'}}),
    ]);
    await tester.pumpWidget(_app(mcp, item, phoneCaps));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Specrails held the chain: the checks failed.'), findsOneWidget);
    double top(String id) => tester.getTopLeft(find.byKey(ValueKey('inbox-offer-$id'))).dy;
    expect(top('chain.launch'), lessThan(top('build.live')), reason: 'Desktop recommends it');
    expect(top('build.live'), lessThan(top('open')), reason: 'moves before reads');
    expect(top('open'), lessThan(top('chain.dissolve')), reason: 'what drops something goes last');
    final xs = {for (final l in ['Launch it again', 'Build it with me', 'Open the Spec', 'Dissolve the chain']) tester.getTopLeft(find.text(l)).dx};
    expect(xs, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('only what the phone may do is listed, the rest is counted; a read opens what it reads', (tester) async {
    final mcp = FakeInboxMcp();
    int? spec;
    final item = inboxItem('p1:stopped:12');
    mcp.opened['inbox:p1:stopped:12'] = McpEnvelope(ok: true, summary: 'Stopped.', offers: [
      offerOf('limit.raise', 'Give it more room', 'specrails_specs', {'action': 'record', 'ref': 'spec:one/12', 'options': {'op': 'rule', 'rule': 'budget'}}, needs: ['options.value']),
      offerOf('jira.outbox', 'See the Jira writes', 'specrails_integrations', {'action': 'jira_outbox'}),
      offerOf('open', 'Open the Spec', 'specrails_specs', {'action': 'record', 'ref': 'spec:one/12'}, tier: 'read'),
    ]);
    await tester.pumpWidget(_app(mcp, item, phoneCaps, go: InboxDestinations(spec: (id) => spec = id)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Give it more room'), findsNothing, reason: 'it needs a value the phone does not ask for');
    expect(find.text('See the Jira writes'), findsNothing, reason: 'Jira stays on Desktop');
    expect(find.text('2 more options on Desktop'), findsOneWidget);
    await tester.tap(find.text('Open the Spec'));
    await tester.pumpAndSettle();
    expect(spec, 12);
    expect(mcp.ran, isEmpty, reason: 'a read opens; it runs nothing');
  });

  testWidgets('a reached spend limit is raised from the phone: it asks the new amount, then runs limits_set with it', (tester) async {
    final mcp = FakeInboxMcp();
    const limit = InboxLimit(scope: 'project', period: 'day', limitUsd: 20, spentUsd: 21);
    final item = inboxItem('p1:limit:project-day', kind: InboxKind.limit, subject: null, limit: limit, offers: const []);
    mcp.opened['inbox:p1:limit:project-day'] = McpEnvelope(ok: true, summary: 'The daily limit is reached.', offers: [
      offerOf('limit.raise', 'Raise the limit', 'specrails_insights', {'action': 'limits_set', 'scope': 'project', 'project': 'one'}, needs: ['options.limits']),
    ]);
    await tester.pumpWidget(_app(mcp, item, phoneCaps));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox-limit-line')), findsOneWidget);
    await tester.tap(find.text('Raise the limit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('limit-amount')), '30');
    await tester.tap(find.byKey(const ValueKey('limit-amount-save')));
    await tester.pumpAndSettle();
    expect(mcp.ran.single.$1, 'specrails_insights');
    expect(mcp.ran.single.$2, {'action': 'limits_set', 'scope': 'project', 'project': 'one', 'options': {'limits': {'day': 30.0}}});
  });
}
