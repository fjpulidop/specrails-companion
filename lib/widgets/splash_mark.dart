import 'package:flutter/material.dart';
import '../core/theme.dart';

/// The animated Specrails mark: the flat white pill with its negative-space
/// chevron cut, a real hole that shows what is behind (brand/specrails-mark.svg). The cut shoots off to
/// the right, re-enters from the left and settles back at ~2/3 of the pill, in 3.4s
/// — the same motion as the animated app tile (specrails-icon-animated.svg). It does so a few
/// times and rests: a page that nobody touches draws nothing. It moves again when it is
/// touched, or when somebody comes back to it.
class SplashMark extends StatefulWidget {
  /// Width of the mark's box; height derives from [aspectRatio]. The pill spans
  /// 352/384 of the width, centred.
  final double width;
  final bool animate;

  /// Fill of the pill. Defaults to white on dark themes and to the icon tile's
  /// near-black on light ones, where a white pill would disappear.
  final Color? color;
  const SplashMark({super.key, this.width = 136, this.animate = true, this.color});

  /// Box aspect (width / height), kept from the previous mark so layouts don't shift.
  static const double aspectRatio = 384 / 182;

  @override
  State<SplashMark> createState() => _SplashMarkState();
}

class _SplashMarkState extends State<SplashMark> with SingleTickerProviderStateMixin {
  static const _times = 3;
  late final AnimationController _t =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));
  late final AppLifecycleListener _lifecycle;

  // Moves only when asked to, while it is on the screen and when the system allows
  // motion: under "reduce motion" (MediaQuery.disableAnimations) the cut rests in place.
  bool _moves = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: _move);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SplashMark old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final moves = widget.animate && !MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled;
    if (moves == _moves) return;
    _moves = moves;
    if (moves) return _move();
    _t.stop();
    _t.value = 0;
  }

  void _move() {
    if (_moves && !_t.isAnimating) _t.repeat(count: _times);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ??
        (Theme.of(context).brightness == Brightness.dark ? SplashPalette.mark : SplashPalette.tile);
    return Semantics(
      label: 'Specrails',
      image: true,
      child: SizedBox(
        width: widget.width,
        height: widget.width / SplashMark.aspectRatio,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => _move(),
          child: AnimatedBuilder(
            animation: _t,
            builder: (_, _) => CustomPaint(painter: MarkPainter(cutOffset: _cutOffset(_t.value), color: color)),
          ),
        ),
      ),
    );
  }

  // Chevron travel in mark units (the pill is 372 wide): 0 → +220 (ease-in, 30%),
  // jump to -260, back to 0 (ease-out, until 62%), then rest.
  static const _exit = Cubic(0.6, 0, 1, 0.5);
  static const _enter = Cubic(0, 0.5, 0.35, 1);
  static double _cutOffset(double t) {
    if (t < 0.3) return 220 * _exit.transform(t / 0.3);
    if (t < 0.62) return -260 + 260 * _enter.transform((t - 0.3) / 0.32);
    return 0;
  }
}

/// Brand palette of the mark (brand/specrails-icon.svg): a white pill on a
/// near-black tile, both flat.
class SplashPalette {
  static const mark = Color(0xFFFFFFFF);
  static const tile = Color(0xFF121212);
}

/// Paints the mark into a box of [SplashMark.aspectRatio]: a flat [color] pill
/// (no gradient, gloss or glow) with the chevron punched through it. [cutOffset]
/// shifts the cut horizontally, in mark units (0 = resting position).
class MarkPainter extends CustomPainter {
  final double cutOffset;
  final Color color;
  const MarkPainter({this.cutOffset = 0, this.color = SplashPalette.mark});

  // Geometry of brand/specrails-mark.svg (viewBox 0 0 372 84).
  static const _w = 372.0, _h = 84.0;
  static final _pill = RRect.fromRectAndRadius(
      const Rect.fromLTWH(0, 0, _w, _h), const Radius.circular(_h / 2));

  @override
  void paint(Canvas canvas, Size size) {
    // The pill spans 352/384 of the box width, centred vertically.
    final s = size.width * (352 / 384) / _w;
    canvas.translate(size.width * (16 / 384), (size.height - _h * s) / 2);
    canvas.scale(s);

    // The pill, with the chevron cleared out of its own layer so the hole is transparent.
    canvas.saveLayer(_pill.outerRect.inflate(2), Paint());
    canvas.drawRRect(_pill, Paint()..color = color);
    final chevron = Path()
      ..moveTo(168 + cutOffset, -24)
      ..lineTo(234 + cutOffset, 42)
      ..lineTo(168 + cutOffset, 108);
    canvas.drawPath(
      chevron,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 28
        ..strokeJoin = StrokeJoin.miter
        ..blendMode = BlendMode.clear,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(MarkPainter old) => old.cutOffset != cutOffset || old.color != color;
}

/// Full-screen splash background: the graphite work area with one faint
/// neutral glow behind the mark (no brand hues). Wraps [child] (typically a
/// [SplashMark] + caption) centered on screen.
class SplashBackdrop extends StatelessWidget {
  final Widget child;
  final Animation<double>? glowPulse;
  const SplashBackdrop({super.key, required this.child, this.glowPulse});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(color: c.background),
      child: Stack(fit: StackFit.expand, children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.2),
              radius: 1.1,
              colors: [c.textPrimary.withValues(alpha: 0.05), Colors.transparent],
              stops: const [0, 0.6],
            ),
          ),
        ),
        Center(child: child),
      ]),
    );
  }
}
