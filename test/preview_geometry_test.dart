import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/preview/preview_geometry.dart';

void main() {
  test('asks Desktop for the phone-sized viewport with a capped scale', () {
    expect(previewViewportFor(const Size(390.4, 700.6), 3), (
      width: 390.0,
      height: 701.0,
      deviceScaleFactor: 2.0,
    ));
    expect(previewViewportFor(const Size(0, 0), 0.5), (
      width: 1.0,
      height: 1.0,
      deviceScaleFactor: 1.0,
    ));
  });

  test('maps viewer points through letterboxing to page pixels', () {
    const view = Size(400, 800), page = Size(800, 800);
    expect(previewFitRect(view, page), const Rect.fromLTWH(0, 200, 400, 400));
    expect(
      previewToPage(const Offset(200, 400), view, page),
      const Offset(400, 400),
    );
    expect(
      previewToPage(const Offset(200, 100), view, page),
      isNull,
      reason: 'letterbox',
    );
    expect(previewToPage(const Offset(10, 10), view, Size.zero), isNull);
  });

  test('accounts for the local pinch zoom', () {
    const view = Size(400, 400), page = Size(400, 400);
    final zoom = PreviewZoom.none.zoomed(2, const Offset(200, 200), view);
    expect(zoom.scale, 2);
    expect(
      previewToPage(const Offset(200, 200), view, page, zoom: zoom),
      const Offset(200, 200),
    );
    expect(
      previewToPage(Offset.zero, view, page, zoom: zoom),
      const Offset(100, 100),
    );
    expect(PreviewZoom.none.zoomed(0.5, Offset.zero, view), PreviewZoom.none);
    final panned = zoom.panned(const Offset(1000, 1000), view);
    expect(
      panned.offset,
      Offset.zero,
      reason: 'clamped to keep content covering the view',
    );
  });

  test('drag up scrolls the page down, scaled to page pixels', () {
    const view = Size(200, 200), page = Size(400, 400);
    expect(
      previewWheelDelta(const Offset(0, -10), view, page, PreviewZoom.none),
      const Offset(-0.0, 20),
    );
  });

  test('builds click and keyboard events', () {
    final click = previewClick(const Offset(5, 6), secondary: true);
    expect(click.map((e) => e['action']), ['move', 'down', 'up']);
    expect(click[1], containsPair('button', 'right'));
    expect(previewTypeText('a\n'), [
      {'type': 'key', 'action': 'down', 'key': 'a', 'text': 'a'},
      {'type': 'key', 'action': 'up', 'key': 'a'},
      {
        'type': 'key',
        'action': 'down',
        'key': 'Enter',
        'code': 'Enter',
        'text': '\r',
      },
      {'type': 'key', 'action': 'up', 'key': 'Enter', 'code': 'Enter'},
    ]);
    expect(previewPressKey('Backspace').first, {
      'type': 'key',
      'action': 'down',
      'key': 'Backspace',
      'code': 'Backspace',
    });
  });

  test('manual addresses stay on the announced origin', () {
    expect(previewOriginOf('http://127.0.0.1:5173/x'), 'http://localhost:5173');
    expect(
      previewUrlOnOrigin('http://localhost:5173/', 'admin?tab=1'),
      'http://localhost:5173/admin?tab=1',
    );
    expect(
      previewUrlOnOrigin('http://localhost:5173/', ''),
      'http://localhost:5173/',
    );
    expect(
      previewUrlOnOrigin('http://localhost:5173/', '//evil.example.com/x'),
      isNull,
    );
    expect(
      previewUrlOnOrigin('http://localhost:5173/', 'https://example.com'),
      isNull,
    );
    expect(
      previewUrlOnOrigin(
        'http://localhost:5173/',
        'http://localhost:5173/settings',
      ),
      'http://localhost:5173/settings',
    );
    expect(
      previewUrlOnOrigin('http://localhost:5173/', 'http://localhost:4200/'),
      isNull,
    );
  });
}
