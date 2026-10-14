import 'dart:math' as math;
import 'dart:ui';

/// The Desktop page viewport the phone asks for: its own logical size, so
/// responsive layouts render as on a phone. Desktop rounds CSS pixels and caps
/// the scale at 2 (sharper text costs bandwidth beyond that).
({double width, double height, double deviceScaleFactor}) previewViewportFor(
  Size view,
  double devicePixelRatio,
) => (
  width: math.max(1, view.width.roundToDouble()),
  height: math.max(1, view.height.roundToDouble()),
  deviceScaleFactor: devicePixelRatio.isFinite
      ? devicePixelRatio.clamp(1.0, 2.0).toDouble()
      : 1.0,
);

/// Where a [page] of CSS pixels is drawn inside [view] with contain-fit
/// letterboxing (the frame keeps its aspect ratio).
Rect previewFitRect(Size view, Size page) {
  if (page.isEmpty || view.isEmpty) return Offset.zero & view;
  final scale = math.min(view.width / page.width, view.height / page.height);
  final size = Size(page.width * scale, page.height * scale);
  return Offset(
        (view.width - size.width) / 2,
        (view.height - size.height) / 2,
      ) &
      size;
}

/// Local zoom applied on the phone only (pinch): never sent to the page.
class PreviewZoom {
  final double scale;
  final Offset offset;
  const PreviewZoom({this.scale = 1, this.offset = Offset.zero});
  static const none = PreviewZoom();
  static const maxScale = 4.0;

  /// Undo the zoom transform for a point in viewer coordinates.
  Offset unapply(Offset local) => (local - offset) / scale;

  /// Zoom by [factor] around [focal], clamped so the content still covers
  /// the viewer.
  PreviewZoom zoomed(double factor, Offset focal, Size view) {
    final next = (scale * factor).clamp(1.0, maxScale).toDouble();
    final content = (focal - offset) / scale;
    return PreviewZoom(
      scale: next,
      offset: focal - content * next,
    ).clamped(view);
  }

  PreviewZoom panned(Offset delta, Size view) =>
      PreviewZoom(scale: scale, offset: offset + delta).clamped(view);

  PreviewZoom clamped(Size view) {
    if (scale <= 1) return none;
    final minX = view.width - view.width * scale;
    final minY = view.height - view.height * scale;
    return PreviewZoom(
      scale: scale,
      offset: Offset(
        offset.dx.clamp(minX, 0).toDouble(),
        offset.dy.clamp(minY, 0).toDouble(),
      ),
    );
  }
}

/// Map a point in viewer coordinates to page CSS pixels, or null when it
/// falls on the letterbox around the page.
Offset? previewToPage(
  Offset local,
  Size view,
  Size page, {
  PreviewZoom zoom = PreviewZoom.none,
}) {
  if (page.isEmpty) return null;
  final point = zoom.unapply(local);
  final rect = previewFitRect(view, page);
  if (!rect.contains(point)) return null;
  final scale = page.width / rect.width;
  return Offset(
    ((point.dx - rect.left) * scale).clamp(0, page.width - 1).toDouble(),
    ((point.dy - rect.top) * scale).clamp(0, page.height - 1).toDouble(),
  );
}

/// Viewer-space drag delta → page wheel delta (dragging content up scrolls
/// down, like a touch scroll).
Offset previewWheelDelta(
  Offset dragDelta,
  Size view,
  Size page,
  PreviewZoom zoom,
) {
  final rect = previewFitRect(view, page);
  if (rect.width == 0) return Offset.zero;
  final scale = page.width / rect.width / zoom.scale;
  return Offset(-dragDelta.dx * scale, -dragDelta.dy * scale);
}

/// Browser input events for a tap at a page point.
List<Map<String, Object>> previewClick(Offset page, {bool secondary = false}) {
  final button = secondary ? 'right' : 'left';
  return [
    {'type': 'mouse', 'action': 'move', 'x': page.dx, 'y': page.dy},
    {
      'type': 'mouse',
      'action': 'down',
      'x': page.dx,
      'y': page.dy,
      'button': button,
      'clickCount': 1,
    },
    {
      'type': 'mouse',
      'action': 'up',
      'x': page.dx,
      'y': page.dy,
      'button': button,
      'clickCount': 1,
    },
  ];
}

const _namedKeys = {'\n': ('Enter', 'Enter', '\r'), '\t': ('Tab', 'Tab', null)};

/// Key events typing [text] (one down/up pair per character).
List<Map<String, Object>> previewTypeText(String text) {
  final events = <Map<String, Object>>[];
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    final named = _namedKeys[char];
    final key = named?.$1 ?? char;
    final code = named?.$2;
    final typed = named == null ? char : named.$3;
    events.add({
      'type': 'key',
      'action': 'down',
      'key': key,
      'code': ?code,
      'text': ?typed,
    });
    events.add({'type': 'key', 'action': 'up', 'key': key, 'code': ?code});
  }
  return events;
}

/// Key events for one press of a named key (`Backspace`, `Enter`, …).
List<Map<String, Object>> previewPressKey(String key) => [
  {
    'type': 'key',
    'action': 'down',
    'key': key,
    'code': key,
    if (key == 'Enter') 'text': '\r',
  },
  {'type': 'key', 'action': 'up', 'key': key, 'code': key},
];

/// The comparable origin (`scheme://host:port`) of [url], or null.
String? previewOriginOf(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
  final host = _isLoopback(uri.host) ? 'localhost' : uri.host.toLowerCase();
  final port = uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);
  return '${uri.scheme}://$host:$port';
}

bool _isLoopback(String host) {
  final h = host.toLowerCase();
  return h == 'localhost' ||
      h == '::1' ||
      h == '0.0.0.0' ||
      RegExp(r'^127(\.\d{1,3}){3}$').hasMatch(h);
}

/// Build a manual navigation URL from an announced [originUrl] and what the
/// user typed: a path (`/admin`) or a full URL. Returns null unless the result
/// stays on that origin (the phone never navigates Desktop elsewhere).
String? previewUrlOnOrigin(String originUrl, String typed) {
  final base = Uri.tryParse(originUrl);
  if (base == null) return null;
  final trimmed = typed.trim();
  final absolute = Uri.tryParse(trimmed);
  final Uri resolved;
  if (absolute != null && absolute.hasScheme && absolute.host.isNotEmpty) {
    resolved = absolute;
  } else {
    resolved = base.resolve(
      trimmed.isEmpty ? '/' : (trimmed.startsWith('/') ? trimmed : '/$trimmed'),
    );
  }
  return previewOriginOf(resolved.toString()) == previewOriginOf(originUrl)
      ? resolved.toString()
      : null;
}
