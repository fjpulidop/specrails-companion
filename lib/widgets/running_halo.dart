import 'dart:math';
import 'package:flutter/material.dart';
import '../core/theme.dart';

/// Desktop's halo round the message box while the agent works, and round a card
/// at the foot of the screen while what it says is being looked at: a comet of
/// light running round the edge (white into gold on graphite) over a soft
/// glow. It swells in, and when that ends it lets go outwards and fades.
/// Under Reduce Motion the light stands still and only fades.
///
/// The glow is painted once and the comet alone repaints as it runs, each on
/// its own layer, so what is behind is never redrawn for it.
class RunningHalo extends StatefulWidget {
  final bool active;

  /// The corners of the box it goes round.
  final double radius;
  final Widget child;
  const RunningHalo({super.key, required this.active, required this.radius, required this.child});
  @override
  State<RunningHalo> createState() => _RunningHaloState();
}

class _RunningHaloState extends State<RunningHalo> with TickerProviderStateMixin {
  // Desktop's own timings (BuilderHalo).
  late final AnimationController _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  late final AnimationController _show = AnimationController(vsync: this, duration: const Duration(milliseconds: 450), reverseDuration: const Duration(milliseconds: 800));

  bool get _still => MediaQuery.of(context).disableAnimations;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant RunningHalo old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _sync();
  }

  void _sync() {
    if (widget.active) {
      if (_show.status != AnimationStatus.completed) _show.forward();
      if (_still) {
        _run.stop();
      } else if (!_run.isAnimating) {
        _run.repeat();
      }
    } else if (_show.value > 0) {
      _show.reverse().whenComplete(() {
        if (mounted && !widget.active) {
          _run.stop();
          setState(() {}); // gone: nothing left to paint
        }
      });
    }
  }

  @override
  void dispose() {
    _run.dispose();
    _show.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shown = widget.active || _show.value > 0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        widget.child,
        if (shown)
          Positioned(
            left: -1,
            top: -1,
            right: -1,
            bottom: -1,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: AnimatedBuilder(
                  animation: _show,
                  builder: (context, child) {
                    final leaving = !widget.active;
                    final t = (leaving ? Curves.easeInOut : Curves.easeOut).transform(_show.value);
                    // In from a little inside, out a little beyond.
                    final scale = _still ? 1.0 : (leaving ? 1.15 - .15 * t : .8 + .2 * t);
                    return Opacity(opacity: t, child: Transform.scale(scale: scale, child: child));
                  },
                  child: Stack(
                    key: const ValueKey('running-halo'),
                    fit: StackFit.expand,
                    clipBehavior: Clip.none,
                    children: [
                      RepaintBoundary(child: CustomPaint(painter: _GlowPainter(c.primary, c.glow, widget.radius + 1))),
                      RepaintBoundary(child: CustomPaint(painter: _CometPainter(c.primary, c.glow, widget.radius + 1, _run))),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// `0 0 12px 2px primary 45%, inset 0 0 8px 1px glow 30%`, at 60 %.
class _GlowPainter extends CustomPainter {
  final Color primary, glow;
  final double radius;
  const _GlowPainter(this.primary, this.glow, this.radius);

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    // A box-shadow: grown by its spread, blurred, and only outside the box.
    canvas.save();
    canvas.clipPath(Path()
      ..fillType = PathFillType.evenOdd
      ..addRect((Offset.zero & size).inflate(40))
      ..addRRect(box));
    canvas.drawRRect(
      box.inflate(2),
      Paint()
        ..color = primary.withValues(alpha: .45 * .6)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.restore();
    canvas.drawRRect(
      box.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = glow.withValues(alpha: .3 * .6)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.primary != primary || old.glow != glow || old.radius != radius;
}

/// The comet: the first half of the turn lit (primary into glow), the rest dark.
class _CometPainter extends CustomPainter {
  final Color primary, glow;
  final double radius;
  final Animation<double> run;
  _CometPainter(this.primary, this.glow, this.radius, this.run) : super(repaint: run);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shader = SweepGradient(
      colors: [primary.withValues(alpha: 0), primary.withValues(alpha: .9), glow.withValues(alpha: .85), glow.withValues(alpha: 0), glow.withValues(alpha: 0)],
      stops: const [0, .18, .32, .55, 1],
      transform: GradientRotation(run.value * 2 * pi - pi / 2),
    ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(1), Radius.circular(max(0, radius - 1))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(_CometPainter old) => old.primary != primary || old.glow != glow || old.radius != radius;
}
