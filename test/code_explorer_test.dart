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

  /// Lists folder by folder, as a current Desktop: 'src' holds 150 files.
  bool byFolder = false;
  bool expired = false;
  Map<String, dynamic> _folder(Map<String, dynamic> body) {
    final dir = (body['options'] as Map)['dir'] == '.' ? '' : (body['options'] as Map)['dir'] as String;
    final all = dir == ''
        ? [{'path': 'src', 'kind': 'dir'}, {'path': 'README.md', 'kind': 'file'}]
        : [for (var i = 0; i < 150; i++) {'path': 'src/file-${'$i'.padLeft(3, '0')}.dart', 'kind': 'file'}];
    if (expired && body['cursor'] != null) {
      expired = false;
      return {'v': 2, 'ok': false, 'summary': 'expired', 'error': {'code': 'conflict', 'message': 'expired', 'http': {'status': 409}}};
    }
    final from = body['cursor'] == null ? 0 : int.parse(body['cursor'] as String), to = from + 100 < all.length ? from + 100 : all.length;
    return {'v': 2, 'ok': true, 'summary': 'tree', 'data': {'items': all.sublist(from, to), 'dir': dir, 'total': all.length}, 'page': {'cursor': to < all.length ? '$to' : null}};
  }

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
          if (byFolder) {
            data = _folder(body);
            break;
          }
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
          overrides: [connectionManagerProvider.overrideWithValue(session)],
          child: MaterialApp(
            theme: buildAppTheme(brightness: brightness),
            home: const CodeExplorerScreen(projectId: 'p1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // An older Desktop lists the whole tree as one: it is read to its end, and every folder laid out from it.
      List<Map> calls(String action) => [for (final f in transport.sent) if (f['type'] == 'rpc' && f['body'] is Map && (f['body'] as Map)['action'] == action) f['body'] as Map];
      expect(calls('code_tree').map((t) => t['cursor']), [null, 'c2']);
      expect(calls('code_tree').first['options'], {'filter': 'all', 'dir': '.'});
      await tester.tap(find.text('src'));
      await tester.pumpAndSettle();
      expect(find.text('util.dart'), findsOneWidget);
      expect(calls('code_tree'), hasLength(2), reason: 'a folder already laid out is not read again');
      await tester.tap(find.text('main.dart'));
      await tester.pumpAndSettle();
      // The file reads on by itself, from the version it started with.
      expect(find.text('const path = "/api/projects/list";'), findsOneWidget);
      expect(find.text('second page'), findsOneWidget);
      final reads = calls('code_read');
      expect(reads, hasLength(2));
      expect(reads.first['options'], {'startLine': 1, 'startColumn': 1});
      expect(reads.last['options'], {'startLine': 201, 'startColumn': 1, 'expectedHash': 'a' * 64});
      expect([reads.last['project'], reads.last['repository'], reads.last['path']], ['p1', 'r1', 'src/main.dart']);
      transport.changed = true;
      await tester.tap(find.byTooltip('Refresh'));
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
      // Searches as you type.
      await tester.enterText(find.byType(TextField), 'main');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('code-src/main.dart')), findsOneWidget);
      expect(find.text('passwd'), findsNothing, reason: 'only repository-relative paths are listed');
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
  testWidgets('each folder is read on its own, and reads on as it is scrolled', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final transport = CodeTransport()..byFolder = true;
    final session = ConnectionManager()..adopt(transport);
    addTearDown(session.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [connectionManagerProvider.overrideWithValue(session)],
      child: MaterialApp(theme: buildAppTheme(), home: const CodeExplorerScreen(projectId: 'p1')),
    ));
    await tester.pumpAndSettle();
    List<Object?> trees() => [for (final f in transport.sent) if (f['body'] is Map && (f['body'] as Map)['action'] == 'code_tree') ((f['body'] as Map)['options'] as Map)['dir']];
    expect(trees(), ['.']);
    // Folders first, then files.
    expect(tester.getTopLeft(find.text('src')).dy, lessThan(tester.getTopLeft(find.text('README.md')).dy));
    await tester.tap(find.text('src'));
    await tester.pumpAndSettle();
    expect(find.text('file-000.dart'), findsOneWidget);
    expect(trees(), ['.', 'src'], reason: 'only what is on screen is read');
    // Desktop forgets a listing after a while: scrolling on starts it over, with nothing to see.
    transport.expired = true;
    await tester.dragUntilVisible(find.text('file-149.dart'), find.byType(ListView).last, const Offset(0, -900), maxIteration: 60);
    await tester.pumpAndSettle();
    expect(find.text('file-149.dart'), findsOneWidget);
    expect(find.text('The file changed. Reload to continue.'), findsNothing);
    final read = trees().length;
    // Back up by the path, then down again: nothing is read twice.
    await tester.tap(find.byKey(const ValueKey('crumb-0')));
    await tester.pumpAndSettle();
    expect(find.text('README.md'), findsOneWidget);
    await tester.tap(find.text('src'));
    await tester.pumpAndSettle();
    expect(trees(), hasLength(read));
    expect(tester.takeException(), isNull);
  });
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
