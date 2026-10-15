import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/preview_repository.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/preview/preview_screen.dart';

import 'preview_channel_test.dart' show FakePipe, PreviewTransport, encode;
import 'preview_session_test.dart' show FakeDesktop;

// A 1×1 PNG: Image.memory decodes it in tests (a fake JPEG would not).
final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets('opens the preview, shows frames and sends taps as page clicks', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final desktop = FakeDesktop();
    final manager = ConnectionManager();
    final transport = PreviewTransport();
    manager.adopt(transport);
    addTearDown(manager.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectionManagerProvider.overrideWithValue(manager),
          previewRepositoryProvider.overrideWithValue(
            PreviewRepository(desktop.rpc),
          ),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const PreviewScreen(
            projectId: 'p1',
            missionId: 'c1',
            processId: 'vite',
            urls: ['http://localhost:5173/'],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Opening preview…'), findsOneWidget);

    final pipe = FakePipe('preview:s1');
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      transport.open(pipe);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    expect(desktop.calls.first, 'POST /v1/projects/p1/preview-sessions');
    final resize = jsonDecode(pipe.sent.first) as Map<String, dynamic>;
    expect(resize['event']['type'], 'resize');
    final page = Size(
      (resize['event']['width'] as num).toDouble(),
      (resize['event']['height'] as num).toDouble(),
    );

    pipe.emit(
      jsonEncode({
        'type': 'ready',
        'viewport': {'width': page.width, 'height': page.height},
        'url': 'http://localhost:5173/',
        'title': 'Storefront',
      }),
    );
    pipe.emit(encode(0, _pixel).single);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Opening preview…'), findsNothing);
    expect(find.text('Storefront'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    pipe.sent.clear();
    final viewer = tester.getRect(find.byType(Image));
    await tester.tapAt(viewer.center);
    await tester.pump(const Duration(milliseconds: 400));
    final events = pipe.sent
        .map((s) => jsonDecode(s) as Map<String, dynamic>)
        .toList();
    final down = events.firstWhere((e) => e['event']?['action'] == 'down');
    expect(down['event']['button'], 'left');
    expect(
      (down['event']['x'] as num).toDouble(),
      closeTo(page.width / 2, 1.5),
    );
    expect(
      (down['event']['y'] as num).toDouble(),
      closeTo(page.height / 2, 1.5),
    );

    pipe.emit(jsonEncode({'type': 'closed', 'reason': 'session_closed'}));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('The preview session ended.'), findsOneWidget);
    expect(find.text('Open again'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  });
}
