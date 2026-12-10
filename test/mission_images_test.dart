import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/mission_images.dart';

// A 1×1 transparent PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

void main() {
  test('a message lists its attachments; only small known images load inline', () {
    final m = MissionMessage.fromJson({
      'id': 'm1',
      'role': 'assistant',
      'content': 'Here',
      'attachments': [
        {'id': 'img', 'name': 'beach.png', 'mimeType': 'image/png', 'size': 3013763},
        {'id': 'doc', 'name': 'spec.pdf', 'mimeType': 'application/pdf', 'size': 10},
        {'id': 'huge', 'name': 'raw.png', 'mimeType': 'image/png', 'size': 7 * 1024 * 1024},
        {'name': 'no id'},
      ],
    });
    expect(m.attachments.map((a) => a.id), ['img', 'doc', 'huge']);
    expect(m.attachments.map((a) => a.isImage), [true, false, false]);
    expect(MissionMessage.fromJson({'id': 'm2'}).attachments, isEmpty);
  });

  testWidgets('shows the image, retries a failed load and opens it full screen', (tester) async {
    var calls = 0;
    Future<Uint8List> load(String id) async {
      calls++;
      if (calls == 1) throw Exception('offline');
      return _png;
    }

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: MissionImages(
          cacheScope: 'p/c-${DateTime.now().microsecondsSinceEpoch}',
          attachments: const [
            MissionAttachment(id: 'img', name: 'beach.png', mimeType: 'image/png', size: 70),
            MissionAttachment(id: 'doc', name: 'spec.pdf', mimeType: 'application/pdf', size: 10),
          ],
          load: load,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Image did not load. Retry'), findsOneWidget);
    expect(find.text('spec.pdf'), findsOneWidget);

    await tester.tap(find.text('Image did not load. Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(calls, 2);

    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });
}
