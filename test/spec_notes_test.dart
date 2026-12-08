import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/demo_mcp_client.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/features/board/spec_notes.dart';

/// Desktop holding a spec's notes for its next launch.
class _Specs extends DemoMcpClient {
  _Specs() : super(language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  final notes = <Map<String, dynamic>>[
    {'ref': 'addendum:shop/7:a1', 'kind': 'change-request', 'status': 'open', 'body': 'Keep the old endpoint working'},
    {'ref': 'addendum:shop/7:a0', 'kind': 'change-request', 'status': 'applied', 'body': 'Use the new logger'},
  ];
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    if (tool != 'specrails_specs') return super.call(tool, args, timeout: timeout);
    calls.add(args);
    switch (args['action']) {
      case 'get':
        return McpEnvelope.fromJson({'ok': true, 'data': {'ref': 'spec:shop/7', 'addenda': notes}});
      case 'addendum_add':
        notes.insert(0, {'ref': 'addendum:shop/7:a2', 'status': 'open', 'body': args['body']});
        return McpEnvelope.fromJson({'ok': true, 'summary': 'Added.'});
      case 'addendum_dismiss':
        notes.firstWhere((n) => n['ref'] == args['ref'])['status'] = 'dismissed';
        return McpEnvelope.fromJson({'ok': true, 'summary': 'Dismissed.'});
    }
    return McpEnvelope.failure('invalid_input', 'unexpected');
  }
}

const _caps = MobileCapabilities(version: 2, missions: true, mcp: {
  'specrails_specs': {'get', 'addendum_add', 'addendum_dismiss', 'addendum_reopen'},
});

void main() {
  testWidgets('a spec\'s notes for its next launch: listed, added and set aside through Desktop', (tester) async {
    final client = _Specs();
    await tester.pumpWidget(ProviderScope(
      overrides: [mcpClientProvider.overrideWithValue(client), mobileCapabilitiesProvider.overrideWith((ref) async => _caps)],
      child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: SingleChildScrollView(child: SpecNotes(projectId: 'shop', specId: 7)))),
    ));
    await tester.pumpAndSettle();
    expect(client.calls.first, containsPair('fields', ['addenda']));
    expect(find.text('Keep the old endpoint working'), findsOneWidget);
    expect(find.text('Applied'), findsOneWidget, reason: 'an applied note stays, quieter, as history');
    // Add one: the words go to addendum_add on the spec.
    await tester.tap(find.byKey(const ValueKey('spec-note-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('spec-note-text')), 'Mention the migration in the PR');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('spec-note-save')));
    await tester.pumpAndSettle();
    expect(client.calls.where((c) => c['action'] == 'addendum_add').single, allOf(containsPair('ref', '7'), containsPair('project', 'shop'), containsPair('body', 'Mention the migration in the PR')));
    expect(find.text('Mention the migration in the PR'), findsOneWidget);
    // Set one aside: it stays listed as set aside, and can come back.
    await tester.tap(find.byKey(const ValueKey('spec-note-dismiss-addendum:shop/7:a1')));
    await tester.pumpAndSettle();
    expect(find.text('Set aside'), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-note-reopen-addendum:shop/7:a1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
