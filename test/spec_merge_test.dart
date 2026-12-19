import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/features/specs/spec_merge.dart';

import 'spec_test_support.dart';

const _url = 'https://github.com/acme/app/pull/28';
Map<String, dynamic> _pr(String state) => {'url': _url, 'number': 28, 'state': state, 'draft': true, 'headSha': 'a' * 40, 'base': 'main'};

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('reads what Desktop says about merging, and only asks to merge as a change', () {
    final view = MergeView.fromJson({'state': 'waiting', 'reason': 'conflict', 'chain': 'K1', 'pullRequests': [_pr('conflict'), {..._pr('merged'), 'url': 'u2', 'number': 3}]});
    expect((view.state, view.reason, view.chain, view.ready, view.settled), ('waiting', 'conflict', 'K1', false, false));
    expect(view.names, '#28');
    expect(view.base, 'main');
    expect(MergeView.fromJson(const {}).settled, isTrue);
    expect(isMcpRead({'action': 'record', 'options': {'op': 'merge_state'}}), isTrue);
    expect(isMcpRead({'action': 'record', 'options': {'op': 'merge'}}), isFalse);
  });

  testWidgets('says why it cannot be merged yet, with the button off', (tester) async {
    final mcp = FakeSpecMcp((op, _) => op == 'merge_state' ? {'merge': {'state': 'waiting', 'reason': 'checks-pending', 'pullRequests': [_pr('checks-pending')]}} : {});
    await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(find.text('#28 cannot be merged yet'), findsOneWidget);
    expect(find.text('Its checks are still running.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.descendant(of: find.byKey(const ValueKey('spec-merge-action')), matching: find.byType(FilledButton))).onPressed, isNull);
    expect(mcp.changes, isEmpty);
  });

  testWidgets('merges after the person says yes to what Desktop will do, and says so', (tester) async {
    var merged = false;
    final mcp = FakeSpecMcp((op, args) {
      if (op == 'merge_state') return {'merge': merged ? {'state': 'merged', 'pullRequests': [_pr('merged')]} : {'state': 'ready', 'pullRequests': [_pr('ready')]}};
      if (op != 'merge') return {};
      if (args['confirm'] == null) {
        return {
          'error': {
            'code': 'confirmation_required',
            'message': 'Confirm',
            'confirmToken': 'tok-1',
            'preview': {'effect': 'Merges $_url into main for spec:proj/7, exactly as their checks passed.', 'class': 'irreversible', 'reversible': false},
            'resend': {'tool': 'specrails_specs', 'args': args},
          },
        };
      }
      merged = true;
      return {'ref': 'spec:proj/7', 'merged': [_url], 'queued': [], 'closed': [7], 'merge': {'state': 'merged', 'pullRequests': [_pr('merged')]}};
    });
    await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(find.text('#28 can be merged into main'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-merge-action')));
    await _settle(tester);
    // Desktop's own words for what it will do, and that it cannot be undone.
    expect(find.byKey(const ValueKey('mcp-confirm-sheet')), findsOneWidget);
    expect(find.text('Merge #28 into main?'), findsOneWidget);
    expect(find.textContaining('exactly as their checks passed'), findsOneWidget);
    expect(find.text('This cannot be undone.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
    await _settle(tester);
    expect(mcp.changes, [
      {'op': 'merge', 'ref': '7'},
      {'op': 'merge', 'ref': '7'},
    ]);
    // The second is the same call with the person's yes.
    expect([for (final c in mcp.calls) if ((c['options'] as Map?)?['op'] == 'merge') c['confirm']], [null, 'tok-1']);
    expect(find.text('#28 merged into main.'), findsOneWidget);
    // Merged: the row is gone.
    expect(find.byKey(const ValueKey('spec-merge-action')), findsNothing);
  });

  testWidgets('a chain is merged by its own id, and nothing shows while there is nothing to merge', (tester) async {
    final mcp = FakeSpecMcp((op, args) => op == 'merge_state' ? {'merge': (args['options'] as Map)['chain'] == 'K1' ? {'state': 'ready', 'chain': 'K1', 'pullRequests': [_pr('ready')]} : {'state': 'none', 'reason': 'in-chain', 'pullRequests': []}} : {});
    await tester.pumpWidget(specApp(mcp, const Column(children: [SpecMergeRow(projectId: 'p1', chainId: 'K1'), SpecMergeRow(projectId: 'p1', specId: 7)])));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-merge-ready')), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-merge-action')), findsOneWidget);
  });
}
