import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// The menu's three lines turning into Back as [progress] goes 0 → 1 (or
/// into Forward, mirrored, as it goes 0 → −1): the outer lines fold into a
/// chevron; the middle one fades out (iOS, a bare chevron) or becomes the
/// arrow's shaft (Android).
class MenuBackIcon extends StatelessWidget {
  final double progress;
  final double size;
  final Color color;
  final bool chevron;
  const MenuBackIcon({super.key, required this.progress, required this.size, required this.color, this.chevron = true});

  @override
  Widget build(BuildContext context) {
    final icon = CustomPaint(size: Size.square(size), painter: _MenuBackPainter(progress.abs().clamp(0.0, 1.0), color, chevron));
    return progress < 0 ? Transform.flip(flipX: true, child: icon) : icon;
  }
}

class _MenuBackPainter extends CustomPainter {
  final double t;
  final Color color;
  final bool chevron;
  _MenuBackPainter(this.t, this.color, this.chevron);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final eased = Curves.easeInOut.transform(t);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * .085
      ..strokeCap = StrokeCap.round;
    Offset at(double x, double y) => Offset(x * s, y * s);
    Offset lerp(Offset a, Offset b) => Offset.lerp(a, b, eased)!;
    final tip = chevron ? at(.36, .5) : at(.22, .5);
    final reach = chevron ? .64 : .5;
    // The outer lines fold onto the chevron's arms.
    canvas.drawLine(lerp(at(.2, .3), tip), lerp(at(.8, .3), at(reach, chevron ? .2 : .26)), paint);
    canvas.drawLine(lerp(at(.2, .7), tip), lerp(at(.8, .7), at(reach, chevron ? .8 : .74)), paint);
    // The middle line: gone on iOS, the shaft on Android.
    if (chevron) {
      final fade = 1 - eased;
      if (fade > 0) {
        canvas.drawLine(at(lerpDouble(.2, .5, eased)!, .5), at(lerpDouble(.8, .5, eased)!, .5), paint..color = color.withValues(alpha: color.a * fade));
      }
    } else {
      canvas.drawLine(lerp(at(.2, .5), tip), at(.8, .5), paint);
    }
  }

  @override
  bool shouldRepaint(_MenuBackPainter old) => old.t != t || old.color != color || old.chevron != chevron;
}


/// The "…" turning into Forward as [progress] goes 0 → 1: its three dots
/// draw together into a forward chevron (the dots' line, horizontal on iOS,
/// vertical on Android, bends into ">").
class MoreForwardIcon extends StatelessWidget {
  final double progress;
  final double size;
  final Color color;
  final bool vertical;
  const MoreForwardIcon({super.key, required this.progress, required this.size, required this.color, this.vertical = false});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _MoreForwardPainter(progress.clamp(0.0, 1.0), color, vertical));
}

class _MoreForwardPainter extends CustomPainter {
  final double t;
  final Color color;
  final bool vertical;
  _MoreForwardPainter(this.t, this.color, this.vertical);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final e = Curves.easeInOut.transform(t);
    Offset at(double x, double y) => Offset(x * s, y * s);
    final dots = vertical ? [at(.5, .22), at(.5, .5), at(.5, .78)] : [at(.22, .5), at(.5, .5), at(.78, .5)];
    final chevron = [at(.38, .2), at(.66, .5), at(.38, .8)];
    final p = [for (var i = 0; i < 3; i++) Offset.lerp(dots[i], chevron[i], e)!];
    final fill = Paint()..color = color;
    final radius = s * .085 * (1 - e) + s * .045 * e;
    for (final point in p) {
      canvas.drawCircle(point, radius, fill);
    }
    if (e > 0) {
      final stroke = Paint()
        ..color = color.withValues(alpha: color.a * e)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * .09
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(Path()..moveTo(p[0].dx, p[0].dy)..lineTo(p[1].dx, p[1].dy)..lineTo(p[2].dx, p[2].dy), stroke);
    }
  }

  @override
  bool shouldRepaint(_MoreForwardPainter old) => old.t != t || old.color != color || old.vertical != vertical;
}
