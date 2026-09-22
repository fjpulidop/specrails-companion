import 'package:flutter/material.dart';
import '../core/theme.dart';

/// The animated Specrails mark, a faithful port of Specrails Desktop's inline
/// HTML splash (client/index.html): two muted rails pulsing, and a gradient
/// pill that fades in from the left, rests in the centre (~0.5s) and shoots
/// off to the right — on a 2.4s loop. Colors are the desktop app's `specrails` theme.
class SplashMark extends StatefulWidget {
  /// Width of the mark; height derives from the desktop SVG viewBox (384:182).
  final double width;
  final bool animate;
  const SplashMark({super.key, this.width = 136, this.animate = true});

  @override
  State<SplashMark> createState() => _SplashMarkState();
}

class _SplashMarkState extends State<SplashMark> with SingleTickerProviderStateMixin {
  late final AnimationController _t =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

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
    final height = widget.width * 182 / 384;
    return SizedBox(
      width: widget.width,
      height: height,
      child: AnimatedBuilder(
        animation: _t,
        builder: (_, _) => CustomPaint(painter: _MarkPainter(_t.value)),
      ),
    );
  }
}

/// Desktop `specrails` theme splash palette (client/index.html).
class SplashPalette {
  static const bg = Color(0xFF08070F);
  static const primary = Color(0xFF00C3D2);
  static const secondary = Color(0xFF9A6FCE);
  static const muted = Color(0xFF6B6F8C);
}

class _MarkPainter extends CustomPainter {
  final double t; // 0..1 over the 2.4s loop
  _MarkPainter(this.t);

  // CSS ease-in-out approximation (cubic-bezier(.42,0,.58,1)) — close enough
  // visually for the bar pulse and the pill entry.
  static double _easeInOut(double x) => Curves.easeInOut.transform(x.clamp(0, 1));

  // The exit easing from the desktop splash: cubic-bezier(0.6, 0, 0.85, 0.15) —
  // a hard accelerating curve. Cubic.transform matches CSS exactly.
  static const _exit = Cubic(0.6, 0, 0.85, 0.15);

  @override
  void paint(Canvas canvas, Size size) {
    // Desktop SVG viewBox is 384x182 (origin 64,166 normalized away).
    final s = size.width / 384;
    canvas.scale(s);

    // Bars: opacity keyframes 0/100% → 0.28, 50% → 0.6 (bar-2 delayed 0.4s).
    void bar(double y, double phase) {
      final p = (t + phase) % 1.0;
      final opacity = p < 0.5
          ? 0.28 + 0.32 * _easeInOut(p / 0.5)
          : 0.6 - 0.32 * _easeInOut((p - 0.5) / 0.5);
      final paint = Paint()..color = SplashPalette.muted.withValues(alpha: opacity);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(16, y, 352, 18), const Radius.circular(9)),
        paint,
      );
    }

    bar(16, 0); // bar-1
    bar(148, 1.0 - (0.4 / 2.4)); // bar-2: 0.4s delay on the 2.4s loop

    // Pill travel: -1000 → 0 by 28%, rest until 48%, 0 → +1100 by 60%.
    double dx;
    double opacity;
    if (t < 0.28) {
      final p = _easeInOut(t / 0.28);
      dx = -1000 + 1000 * p;
      opacity = p;
    } else if (t < 0.48) {
      dx = 0;
      opacity = 1;
    } else if (t < 0.60) {
      final p = _exit.transform((t - 0.48) / 0.12);
      dx = 1100 * p;
      opacity = 1 - p;
    } else {
      dx = 1100;
      opacity = 0;
    }
    if (opacity <= 0.01) return;

    canvas.save();
    canvas.translate(dx, 0);
    final rect = Rect.fromLTWH(16, 54, 352, 72);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(36));
    final gradient = const LinearGradient(
      colors: [SplashPalette.primary, SplashPalette.secondary],
    ).createShader(rect);

    // Glow halo (the CSS drop-shadows): two blurred passes under the pill.
    final glow1 = Paint()
      ..shader = gradient
      ..color = Colors.white.withValues(alpha: 0.55 * opacity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
    final glow2 = Paint()
      ..color = SplashPalette.secondary.withValues(alpha: 0.35 * opacity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26);
    canvas.drawRRect(rrect, glow2);
    canvas.drawRRect(rrect, glow1);

    final body = Paint()..shader = gradient;
    if (opacity < 1) {
      canvas.saveLayer(rect.inflate(60), Paint()..color = Colors.white.withValues(alpha: opacity));
      canvas.drawRRect(rrect, body);
      canvas.restore();
    } else {
      canvas.drawRRect(rrect, body);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.t != t;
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
              colors: [Color(0x1A00C3D2), Colors.transparent],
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
              colors: [Color(0x149A6FCE), Colors.transparent],
              stops: [0, 0.6],
            ),
          ),
        ),
        Center(child: child),
      ]),
    );
  }
}
