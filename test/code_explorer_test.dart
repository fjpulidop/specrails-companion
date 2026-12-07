import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/code/code_explorer_screen.dart';
import 'package:specrails_companion/features/project/right_panel_drawer.dart';
import 'connection_manager_test.dart' show FakeTransport;

class CodeTransport extends FakeTransport {
  bool changed = false;
  @override
  void send(Map<String, dynamic> frame) {
    super.send(frame);
    if (frame['type'] != 'rpc') return;
    final uri = Uri.parse(frame['path'] as String);
    Object data = {};
    var status = 200;
    if (uri.path == '/v1/capabilities') {
      data = {
        'features': {'codeExplorer': true},
      };
    }
    // The project's repositories come from specrails_projects(repositories).
    if (uri.path == '/v1/mcp/specrails_projects') {
      data = {
        'v': 2,
        'ok': true,
        'summary': 'repositories',
        'data': {
          'items': [
            {'ref': 'repository:p/r1', 'id': 'r1', 'name': 'Repo', 'primary': true},
          ],
        },
      };
    }
    // The explorer reads code through Desktop's MCP (specrails_integrations).
    if (uri.path == '/v1/mcp/specrails_integrations') {
      final body = Map<String, dynamic>.from(frame['body'] as Map);
      final options = body['options'] is Map ? body['options'] as Map : const {};
      switch (body['action']) {
        case 'code_tree':
          final second = body['cursor'] == 'c2';
          data = {
            'v': 2,
            'ok': true,
            'summary': 'tree',
            'data': {
              'items': [
                second ? {'path': 'src/util.dart', 'kind': 'file'} : {'path': 'src/main.dart', 'kind': 'file'},
              ],
            },
            'page': {'cursor': second ? null : 'c2', 'truncated': !second},
          };
        case 'code_find':
          data = {
            'v': 2,
            'ok': true,
            'summary': 'find',
            'data': {
              'items': [
                {'path': 'src/main.dart', 'kind': 'file'},
                {'path': '/etc/passwd', 'kind': 'file'},
              ],
              'truncated': false,
            },
          };
        case 'code_read':
          final second = options['startLine'] == 201;
          data = changed
              ? {
                  'v': 2,
                  'ok': false,
                  'summary': 'specrails_integrations(code_read): The file changed since the previous page/search.',
                  'error': {'code': 'conflict', 'message': 'The file changed.', 'retryable': false, 'backendCode': 'file_changed', 'http': {'method': 'GET', 'status': 409}},
                }
              : {
                  'v': 2,
                  'ok': true,
                  'summary': 'read',
                  'data': {
                    'path': body['path'],
                    'content': second ? 'second page' : 'const path = "/api/projects/list";',
                    'fileHash': 'a' * 64,
                    'startLine': second ? 201 : 1,
                    'startColumn': 1,
                    'endLine': second ? 201 : 200,
                    'totalLines': 201,
                    'nextLine': second ? null : 201,
                    'nextColumn': second ? null : 1,
                  },
                };
      }
    }
    scheduleMicrotask(
      () => emit({
        'type': 'rpc_result',
        'id': frame['id'],
        'status': status,
        'json': data,
      }),
    );
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('mobile code folders, paging and search work in $brightness', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final transport = CodeTransport();
      final session = ConnectionManager()..adopt(transport);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [desktopSessionProvider.overrideWithValue(session)],
          child: MaterialApp(
            theme: buildAppTheme(brightness: brightness),
            home: const CodeExplorerScreen(projectId: 'p1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Two pages of Desktop's tree make one load (200 rows, as before).
      final trees = transport.sent.where((f) => f['type'] == 'rpc' && f['body'] is Map && (f['body'] as Map)['action'] == 'code_tree').map((f) => f['body'] as Map).toList();
      expect(trees.map((t) => t['cursor']), [null, 'c2']);
      expect(trees.first['options'], {'filter': 'all'});
      expect(find.text('Load more'), findsNothing);
      await tester.tap(find.text('src'));
      await tester.pumpAndSettle();
      expect(find.text('util.dart'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.tap(find.text('main.dart'));
      await tester.pumpAndSettle();
      expect(find.text('const path = "/api/projects/list";'), findsOneWidget);
      await tester.tap(find.byTooltip('Next'));
      await tester.pumpAndSettle();
      expect(find.text('second page'), findsOneWidget);
      final reads = transport.sent
          .where((f) => f['type'] == 'rpc' && f['body'] is Map && (f['body'] as Map)['action'] == 'code_read')
          .map((f) => f['body'] as Map)
          .toList();
      expect(reads.first['options'], {'startLine': 1, 'startColumn': 1});
      expect(reads.last['options'], {'startLine': 201, 'startColumn': 1, 'expectedHash': 'a' * 64});
      expect([reads.last['project'], reads.last['repository'], reads.last['path']], ['p1', 'r1', 'src/main.dart']);
      await tester.tap(find.byTooltip('Previous'));
      await tester.pumpAndSettle();
      expect(find.text('const path = "/api/projects/list";'), findsOneWidget);
      transport.changed = true;
      await tester.tap(find.byTooltip('Next'));
      await tester.pumpAndSettle();
      expect(
        find.text('The file changed. Reload to continue.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'main');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(find.text('src/main.dart'), findsOneWidget);
      expect(find.text('/etc/passwd'), findsNothing, reason: 'only repository-relative paths are listed');
      // Reads only: the explorer never calls anything but the repositories and the code reads.
      expect(
        transport.sent
            .where((f) => f['type'] == 'rpc' && f['method'] == 'POST')
            .map((f) => (f['body'] as Map)['action'])
            .toSet(),
        {'repositories', 'code_tree', 'code_read', 'code_find'},
      );
    });
  }
  testWidgets(
    'sidebar offers code without unavailable Agents and Integrations rows',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(brightness: Brightness.dark),
            home: const Scaffold(
              body: RightPanelDrawer(
                projectId: 'p1',
                projectName: 'Project',
                isTablet: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Code'), findsOneWidget);
      expect(find.text('Agents'), findsNothing);
      expect(find.text('Integrations'), findsNothing);
      expect(find.text('Not on mobile yet'), findsNothing);
    },
  );
}
