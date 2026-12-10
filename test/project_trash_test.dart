import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/demo_mcp_client.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/features/project/project_trash_screen.dart';

/// Desktop's trash for one project: a mission and a spec.
class _Trash extends DemoMcpClient {
  _Trash() : super(language: () => 'en');
  final calls = <String>[];
  var missions = [
    {'ref': 'mission:m1', 'title': 'Try the new checkout', 'deleted': '2026-12-01T10:00Z', 'purgeAt': '2026-12-31T10:00Z'},
  ];
  var specs = [
    {'ref': 'spec:shop/4', 'title': 'Old banner', 'status': 'todo', 'deleted': '2026-12-02T10:00Z', 'purge': '2027-01-01T10:00Z'},
  ];
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    final action = args['action'];
    calls.add('$tool.$action ${args['ref'] ?? ''}'.trim());
    if (action == 'trash') return McpEnvelope.fromJson({'ok': true, 'data': {'items': tool == 'specrails_missions' ? missions : specs, 'retentionDays': 30}});
    if (action == 'restore') {
      if (tool == 'specrails_missions') missions = [];
      if (tool == 'specrails_specs') specs = [];
      return McpEnvelope.fromJson({'ok': true, 'summary': 'Restored.'});
    }
    if (action == 'unarchive') return McpEnvelope.fromJson({'ok': true, 'summary': 'Unarchived.'});
    return super.call(tool, args, timeout: timeout);
  }
}

void main() {
  testWidgets('a project\'s trash lists its deleted missions and specs; Restore brings each back', (tester) async {
    final client = _Trash();
    await tester.pumpWidget(ProviderScope(
      overrides: [mcpClientProvider.overrideWithValue(client)],
      child: MaterialApp(theme: buildAppTheme(), home: const ProjectTrashScreen(projectId: 'shop')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Try the new checkout'), findsOneWidget);
    expect(find.text('Old banner'), findsOneWidget);
    expect(find.textContaining('Deleted for good on'), findsNWidgets(2));
    // A mission comes back to the list: restore, then unarchive (Desktop keeps a restored mission archived).
    await tester.tap(find.byKey(const ValueKey('trash-restore-mission:m1')));
    await tester.pumpAndSettle();
    expect(client.calls, containsAllInOrder(['specrails_missions.restore mission:m1', 'specrails_missions.unarchive mission:m1']));
    expect(find.text('Try the new checkout'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('trash-restore-spec:shop/4')));
    await tester.pumpAndSettle();
    expect(client.calls, contains('specrails_specs.restore spec:shop/4'));
    expect(find.text('Nothing in the trash.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
