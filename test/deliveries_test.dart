import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/deliveries/deliveries_screen.dart';

const _ref = 'delivery:shop/d1';

Map<String, dynamic> _offer(String decision, String label, {String tier = 'destructive'}) => {
  'id': 'decide.$decision',
  'label': label,
  'tier': tier,
  'needsConfirm': true,
  'effect': 'Effect of $decision',
  'call': {
    'tool': 'specrails_deliveries',
    'args': {'action': 'decide', 'ref': _ref, 'decision': decision},
  },
};

/// Desktop's MCP surface, scripted: records every call.
class _FakeMcp extends McpClient {
  _FakeMcp() : super(RpcChannel((_) {}), language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  bool tierOff = false, merged = false;
  int files = 2;

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    final action = args['action'];
    if (action == 'list') {
      return McpEnvelope.fromJson({
        'v': 2, 'ok': true, 'summary': '1 delivery',
        'data': {'items': [{'ref': _ref, 'title': '#7 Checkout totals', 'label': 'Ready for review', 'status': 'ready_for_review', 'needsYou': true}]},
      });
    }
    if (action == 'decide') {
      if (tierOff) {
        return McpEnvelope.fromJson({'v': 2, 'ok': false, 'summary': 'refused', 'error': {'code': 'unauthorized', 'message': 'tier off'}});
      }
      if (args['confirm'] == null) {
        return McpEnvelope.fromJson({
          'v': 2, 'ok': false, 'summary': 'held',
          'error': {
            'code': 'confirmation_required',
            'message': 'ask',
            'preview': {'effect': 'Merges the delivered work into main. Cannot be undone.', 'class': 'irreversible', 'reversible': false},
            'confirmToken': 'ct-1',
            'resend': {'tool': 'specrails_deliveries', 'args': {...args, 'confirm': 'ct-1'}},
          },
        });
      }
      merged = true;
      return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'Merged #7.', 'data': {}, 'state': {'label': 'Integrated', 'offers': []}});
    }
    final fields = args['fields'] is List ? args['fields'] as List : const [];
    return McpEnvelope.fromJson({
      'v': 2, 'ok': true, 'summary': '#7',
      'data': {
        'ref': _ref, 'title': '#7 Checkout totals', 'base': 'main', 'branch': 'specrails/rail-1',
        'review': {'variant': 'success', 'counts': {'succeeded': 1, 'total': 1}, 'verification': ['noTestFilesChanged'], 'whatChanged': [{'text': 'Adds tax to totals.'}]},
        'mergePreview': {'status': 'clean'},
        if (fields.contains('changes'))
          'changes': {
            'totals': {'files': files, 'additions': 3, 'deletions': 1},
            'files': [
              if (!merged) ...[
                {'path': 'src/totals.ts', 'status': 'modified', 'add': 2, 'del': 1},
                {'path': 'src/tax.ts', 'status': 'added', 'add': 1, 'del': 0},
              ],
            ],
          },
        if (fields.contains('ci')) 'ci': {'fixAvailable': true, 'prs': [{'prNumber': 4, 'state': 'red', 'failing': ['unit-tests'], 'total': 3}]},
        if (fields.contains('file_diff'))
          'file_diff': {'path': args['path'], 'hunks': [{'header': '@@ -1 +1 @@', 'text': '-old line\n+new line'}]},
      },
      'state': {
        'label': 'Ready for review',
        'offers': [_offer('merge_local', 'Merge locally'), _offer('request_changes', 'Request changes', tier: 'ai-spawn')],
        'version': 'v1',
      },
    });
  }
}

Widget _app(_FakeMcp mcp, Widget home) => ProviderScope(
  overrides: [mcpClientProvider.overrideWithValue(mcp)],
  child: MaterialApp(theme: buildAppTheme(), home: home),
);

Future<void> _size(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('the project list shows deliveries and opens one with its summary, files and CI', (tester) async {
    await _size(tester, const Size(420, 900));
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(mcp, const DeliveriesScreen(projectId: 'p1', projectName: 'Shop')));
    await tester.pumpAndSettle();
    expect(mcp.calls.first, containsPair('project', 'p1'));
    await tester.tap(find.text('#7 Checkout totals'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('delivery-label')), findsOneWidget);
    expect(find.text('Adds tax to totals.'), findsOneWidget);
    expect(find.textContaining('No test files were changed'), findsOneWidget);
    expect(find.text('Merges cleanly into the base'), findsOneWidget);
    expect(find.textContaining('PR #4'), findsOneWidget);
    expect(find.textContaining('unit-tests'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('file-src/totals.ts')), 200);
    await tester.tap(find.byKey(const ValueKey('file-src/totals.ts')));
    await tester.pumpAndSettle();
    expect(find.text('+new line'), findsOneWidget);
    expect(mcp.calls.last, containsPair('path', 'src/totals.ts'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a held decision shows Desktop\'s preview and runs only after Yes', (tester) async {
    await _size(tester, const Size(420, 900));
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(mcp, const DeliveryScreen(deliveryRef: _ref, projectId: 'p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('offer-decide.merge_local')));
    await tester.pumpAndSettle();
    expect(find.text('Merges the delivered work into main. Cannot be undone.'), findsOneWidget);
    expect(find.text('This cannot be undone.'), findsOneWidget);
    // Backing out sends nothing more.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(mcp.calls.where((c) => c['confirm'] != null), isEmpty);
    await tester.tap(find.byKey(const ValueKey('offer-decide.merge_local')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
    await tester.pumpAndSettle();
    expect(mcp.calls.where((c) => c['confirm'] == 'ct-1'), hasLength(1));
    // Told on the screen (no toast), with the way back to the mission.
    expect(find.byKey(const ValueKey('delivery-done')), findsOneWidget);
    expect(find.text('Back to the mission'), findsOneWidget);
  });

  testWidgets('request changes asks for a note and sends it with the decision', (tester) async {
    await _size(tester, const Size(420, 900));
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(mcp, const DeliveryScreen(deliveryRef: _ref, projectId: 'p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('offer-decide.request_changes')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('mcp-note')), 'Round on the total, not per line');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mcp-note-send')));
    await tester.pumpAndSettle();
    expect(mcp.calls.firstWhere((c) => c['action'] == 'decide'), containsPair('note', 'Round on the total, not per line'));
  });

  testWidgets('an MCP tier turned off on Desktop reads as the Settings ▸ MCP hint', (tester) async {
    await _size(tester, const Size(420, 900));
    final mcp = _FakeMcp()..tierOff = true;
    await tester.pumpWidget(_app(mcp, const DeliveryScreen(deliveryRef: _ref, projectId: 'p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('offer-decide.merge_local')));
    await tester.pumpAndSettle();
    expect(find.text(tierDisabledMessage), findsOneWidget);
  });

  testWidgets('a wide tablet shows the files next to the open diff', (tester) async {
    await _size(tester, const Size(1280, 900));
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(mcp, const DeliveryScreen(deliveryRef: _ref, projectId: 'p1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('file-diff')), findsOneWidget, reason: 'first file opens beside the list');
    expect(find.text('+new line'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('file-src/tax.ts')));
    await tester.pumpAndSettle();
    expect(mcp.calls.last, containsPair('path', 'src/tax.ts'));
    // Once decided, the delivery changes nothing any more: no stale diff stays open.
    await tester.tap(find.byKey(const ValueKey('offer-decide.merge_local')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('file-diff')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
