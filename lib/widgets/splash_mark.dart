import 'package:flutter/material.dart';
import '../core/theme.dart';

/// The animated Specrails mark: the glossy cyan→violet pill with its
/// negative-space chevron cut (brand/specrails-mark.svg). The cut shoots off to
/// the right, re-enters from the left and settles back at ~2/3 of the pill, on a
/// 3.4s loop — the same motion as the animated app tile (specrails-icon-animated.svg).
class SplashMark extends StatefulWidget {
  /// Width of the mark's box; height derives from [aspectRatio]. The pill spans
  /// 352/384 of the width, centred, leaving room for its glow.
  final double width;
  final bool animate;
  const SplashMark({super.key, this.width = 136, this.animate = true});

  /// Box aspect (width / height), kept from the previous mark so layouts don't shift.
  static const double aspectRatio = 384 / 182;

  @override
  State<SplashMark> createState() => _SplashMarkState();
}

class _SplashMarkState extends State<SplashMark> with SingleTickerProviderStateMixin {
  late final AnimationController _t =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _t.repeat();
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Specrails',
      image: true,
      child: SizedBox(
        width: widget.width,
        height: widget.width / SplashMark.aspectRatio,
        child: AnimatedBuilder(
          animation: _t,
          builder: (_, _) => CustomPaint(painter: MarkPainter(cutOffset: _cutOffset(_t.value))),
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

/// Brand palette of the mark (brand/specrails-icon.svg).
class SplashPalette {
  static const bg = Color(0xFF0C0E18);
  static const primary = Color(0xFF1CCBE2);
  static const secondary = Color(0xFFA374DB);
}

/// Paints the mark into a box of [SplashMark.aspectRatio]. [cutOffset] shifts the
/// chevron cut horizontally, in mark units (0 = resting position).
class MarkPainter extends CustomPainter {
  final double cutOffset;
  const MarkPainter({this.cutOffset = 0});

  // Geometry of brand/specrails-mark.svg (viewBox 0 0 372 84).
  static const _w = 372.0, _h = 84.0;
  static final _pill = RRect.fromRectAndRadius(
      const Rect.fromLTWH(0, 0, _w, _h), const Radius.circular(_h / 2));
  static final _gloss = RRect.fromRectAndRadius(
      const Rect.fromLTWH(16, 8, 340, 28), const Radius.circular(14));

  @override
  void paint(Canvas canvas, Size size) {
    // The pill spans 352/384 of the box width, centred vertically.
    final s = size.width * (352 / 384) / _w;
    canvas.translate(size.width * (16 / 384), (size.height - _h * s) / 2);
    canvas.scale(s);

    final gradient = const LinearGradient(colors: [SplashPalette.primary, SplashPalette.secondary])
        .createShader(_pill.outerRect);

    // Bloom under the pill (feGaussianBlur 22 at 55% opacity).
    canvas.drawRRect(
      _pill,
      Paint()
        ..shader = gradient
        ..color = const Color(0x8C000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
    );

    // Pill + gloss, with the chevron punched out of both.
    canvas.saveLayer(_pill.outerRect.inflate(2), Paint());
    canvas.drawRRect(_pill, Paint()..shader = gradient);
    canvas.drawRRect(
      _gloss,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x8CFFFFFF), Color(0x00FFFFFF)],
        ).createShader(_gloss.outerRect),
    );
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
  bool shouldRepaint(MarkPainter old) => old.cutOffset != cutOffset;
}

/// Full-screen splash background: the desktop app's radial gradients + breathing glow.
/// Wraps [child] (typically a [SplashMark] + caption) centered on screen.
class SplashBackdrop extends StatelessWidget {
  final Widget child;
  final Animation<double>? glowPulse;
  const SplashBackdrop({super.key, required this.child, this.glowPulse});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: context.colors.background),
      child: Stack(fit: StackFit.expand, children: [
        // radial-gradient(1200px 600px at 50% 40%, primary 10%)
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.2),
              radius: 1.1,
              colors: [Color(0x1A1CCBE2), Colors.transparent],
              stops: [0, 0.6],
            ),
          ),
        ),
        // radial-gradient(900px 500px at 80% 80%, secondary 8%)
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0.6, 0.6),
              radius: 0.9,
              colors: [Color(0x14A374DB), Colors.transparent],
              stops: [0, 0.6],
            ),
          ),
        ),
        Center(child: child),
      ]),
    );
  }
}
