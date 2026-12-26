import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_repository.dart' show MissionRequestException;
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

  Future<void> show(WidgetTester tester, List<MissionAttachment> files, MissionImageLoader? load, {MissionImageLoader? whole, Widget child = const MissionImages(), String language = 'en'}) => tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    locale: Locale(language),
    supportedLocales: [for (final code in languageNames.keys) Locale(code)],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(
      body: MessageFiles(scope: 'p/c-${DateTime.now().microsecondsSinceEpoch}', files: files, load: load, loadWhole: whole, child: Align(alignment: Alignment.topLeft, child: child)),
    ),
  ));

  testWidgets('shows the image, retries a failed load and opens it full screen', (tester) async {
    var calls = 0;
    Future<Uint8List> load(String id) async {
      calls++;
      if (calls == 1) throw Exception('offline');
      return _png;
    }

    await show(tester, const [
      MissionAttachment(id: 'img', name: 'beach.png', mimeType: 'image/png', size: 70),
      MissionAttachment(id: 'doc', name: 'spec.pdf', mimeType: 'application/pdf', size: 245760),
    ], load);
    await tester.pumpAndSettle();
    expect(find.text('Image did not load. Retry'), findsOneWidget);
    expect(find.text('spec.pdf'), findsOneWidget);
    expect(find.text('240\u00a0KB'), findsOneWidget);

    await tester.tap(find.text('Image did not load. Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(calls, 2);

    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(calls, 2, reason: 'it is the same that was seen');
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('through the cloud the large one is asked for when it is opened, and the small one stays if it does not come', (tester) async {
    const file = MissionAttachment(id: 'img', name: 'beach.png', mimeType: 'image/png', size: 0);
    var isOn = false, small = 0, large = 0;
    await show(tester, const [file], (_) async { small++; return _png; }, whole: (_) async { large++; return isOn ? _png : throw MissionRequestException(409, 'computer_off'); });
    await tester.pumpAndSettle();
    expect((small, large), (1, 0));
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.text('It can be seen when its computer is on'), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(2), reason: 'the small one is seen meanwhile');
    isOn = true;
    await tester.tap(find.text('It can be seen when its computer is on'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect((small, large), (1, 2));
  });

  for (final (code, words) in const [('computer_off', 'Se podrá ver cuando su ordenador esté encendido'), ('not_there', 'Ya no está en su ordenador'), ('older', 'Actualiza Specrails en su ordenador para verla'), ('offline', 'La imagen no se cargó. Reintentar')]) {
    testWidgets('a picture that does not come says why: $code', (tester) async {
      await show(tester, const [MissionAttachment(id: 'img', name: 'beach.png', mimeType: 'image/png', size: 0)], (_) => Future.error(MissionRequestException(409, code)), language: 'es');
      await tester.pumpAndSettle();
      expect(find.text(words), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('nothing under a picture moves when it comes, nor when it does not', (tester) async {
    final picture = Completer<Uint8List>();
    const file = MissionAttachment(id: 'img', name: 'beach.png', mimeType: 'image/png', size: 70);
    double height() => tester.getSize(find.byType(MissionImages)).height;
    await show(tester, const [file], (_) => picture.future);
    await tester.pump();
    final before = height();
    await tester.runAsync(() async {
      picture.complete(_png);
      await tester.pump();
      await precacheImage(tester.widget<Image>(find.byType(Image)).image, tester.element(find.byType(Image)));
    });
    await tester.pump();
    expect(height(), before);
    expect(tester.getSize(find.byType(Image)), const Size(64, 64), reason: 'a small one is not made bigger');
    await show(tester, const [file], (_) => Future.error('offline'));
    await tester.pump();
    expect(find.text('Image did not load. Retry'), findsOneWidget);
    expect(height(), before);
  });

  testWidgets('what the text shows is not drawn again under it, and opens whole when it is pressed', (tester) async {
    const shown = MissionAttachment(id: 'img', name: 'a1b2.png', mimeType: 'image/png', size: 1572864, writtenAs: 'docs/sign-in.png');
    await show(tester, const [shown], (_) => Future.value(_png));
    expect(tester.getSize(find.byType(MissionImages)).height, 0);

    var calls = 0;
    Future<Uint8List> load(String id) async {
      calls++;
      return calls == 1 ? throw Exception('offline') : _png;
    }

    await show(tester, const [shown], load, child: const WrittenPicture(path: 'docs/sign-in.png', words: 'Sign in'), language: 'es');
    expect(find.text('Sign in · sign-in.png'), findsOneWidget);
    expect(find.text('1,5\u00a0MB'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(calls, 0, reason: 'nothing is asked for until then');
    await tester.tap(find.text('Sign in · sign-in.png'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
    await tester.tap(find.text('La imagen no se cargó. Reintentar'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('one that is not here, or too big for the phone, is its name and nothing to press', (tester) async {
    const big = MissionAttachment(id: 'img', name: 'raw.png', mimeType: 'image/png', size: 7 * 1024 * 1024, writtenAs: 'raw.png');
    for (final (path, size) in [('raw.png', '7\u00a0MB'), ('docs/other.png', null)]) {
      await show(tester, const [big], (_) => fail('nobody asked'), child: WrittenPicture(path: path, words: ''));
      expect(find.text(path.split('/').last), findsOneWidget);
      if (size != null) expect(find.text(size), findsOneWidget);
      await tester.tap(find.byType(FileName));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    }
  });

  testWidgets('its size is written as in each language', (tester) async {
    for (final (language, words) in [('en', '1.5 MB'), ('es', '1,5 MB'), ('fr', '1,5 Mo'), ('ja', '1.5 MB')]) {
      await show(tester, const [], null, child: const FileName(name: 'notes.pdf', size: 1572864), language: language);
      expect(find.text(words.replaceAll(' ', '\u00a0')), findsOneWidget);
    }
  });
}
