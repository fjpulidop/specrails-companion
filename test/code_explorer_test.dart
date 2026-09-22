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
    if (uri.path.endsWith('/repositories')) {
      data = {
        'repositories': [
          {'id': 'r1', 'name': 'Repo'},
        ],
      };
    }
    if (uri.path.endsWith('/tree')) {
      data = {
        'entries': [
          {'relativePath': 'src/main.dart', 'kind': 'file'},
        ],
      };
    }
    if (uri.path.endsWith('/find')) {
      data = {
        'entries': [
          {'relativePath': 'src/main.dart', 'kind': 'file'},
        ],
      };
    }
    if (uri.path.endsWith('/file')) {
      final second = uri.queryParameters['startLine'] == '201';
      status = changed ? 409 : 200;
      data = changed
          ? {'error': 'file_changed'}
          : {
              'content': second
                  ? 'second page'
                  : 'const path = "/api/projects/list";',
              'fileHash': 'a' * 64,
              'startLine': second ? 201 : 1,
              'endLine': second ? 201 : 200,
              'totalLines': 201,
              'nextLine': second ? null : 201,
              'nextColumn': second ? null : 1,
            };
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
      await tester.tap(find.text('src'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('main.dart'));
      await tester.pumpAndSettle();
      expect(find.text('const path = "/api/projects/list";'), findsOneWidget);
      await tester.tap(find.byTooltip('Next'));
      await tester.pumpAndSettle();
      expect(find.text('second page'), findsOneWidget);
      final reads = transport.sent
          .where(
            (f) =>
                f['type'] == 'rpc' &&
                (f['path'] as String).contains('/code/file'),
          )
          .toList();
      expect(
        Uri.parse(reads.last['path'] as String).queryParameters['expectedHash'],
        'a' * 64,
      );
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
      expect(
        transport.sent
            .where((f) => f['type'] == 'rpc')
            .every((f) => f['method'] == 'GET'),
        isTrue,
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
