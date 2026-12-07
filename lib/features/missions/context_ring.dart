import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_models.dart';
import '../deliveries/decision_flow.dart';

/// At or above this share of the window the ring warns; at the second, it is
/// at risk (Desktop's thresholds).
const contextWarningPercent = 75.0;
const contextDangerPercent = 90.0;

/// 18612 → "18.6k", 200000 → "200k", 1000000 → "1M".
String compactTokens(int value) {
  String trim(double n) {
    final r = (n * 10).round() / 10;
    return r == r.roundToDouble() ? r.round().toString() : r.toString();
  }

  if (value >= 1000000) return '${trim(value / 1000000)}M';
  if (value >= 1000) return '${trim(value / 1000)}k';
  return '$value';
}

Color contextColor(BuildContext context, double percent) {
  final c = context.colors;
  if (percent >= contextDangerPercent) return c.danger;
  if (percent >= contextWarningPercent) return c.warning;
  return c.textPrimary;
}

/// The "context used" ring: how full the mission's provider session is.
/// An empty, neutral ring when not known yet.
class ContextRing extends StatelessWidget {
  final ContextUsage usage;
  final double size;
  const ContextRing({super.key, required this.usage, this.size = 18});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final percent = usage.percent ?? 0;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: (percent / 100).clamp(0, 1).toDouble()),
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => CustomPaint(
        size: Size.square(size),
        painter: _RingPainter(
          value: usage.known ? value : 0,
          track: c.textMuted.withValues(alpha: .3),
          color: contextColor(context, percent),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double value;
  final Color track, color;
  _RingPainter({required this.value, required this.track, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 2.2;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(rect, 0, 2 * pi, false, base);
    if (value <= 0) return;
    canvas.drawArc(
      rect,
      -pi / 2,
      2 * pi * value,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color || old.track != track;
}

/// What the ring means, in a small sheet: how much of the window the mission
/// uses, and "Start fresh with a summary" (a spend: it confirms with its cost).
Future<void> showContextSheet(
  BuildContext context,
  WidgetRef ref, {
  required ContextUsage usage,
  required String missionId,
  required bool busy,
  required bool inIntent,
  required bool canRenew,
  required VoidCallback onRenewed,
}) {
  HapticFeedback.selectionClick();
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.colors.background,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
    builder: (sheet) {
      final c = sheet.colors;
      final apple = isApple(sheet);
      final percent = usage.percent ?? 0;
      final tone = contextColor(sheet, percent);
      final reason = !canRenew
          ? null
          : inIntent
          ? sheet.tr('An Intent owns this session: start fresh once it ends.')
          : busy
          ? sheet.tr('Wait for the agent to finish its turn.')
          : null;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(sheet.tr('Context'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4)),
              const SizedBox(height: 14),
              if (usage.known) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${percent.round()}%', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: tone, letterSpacing: -0.8)),
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        sheet.trf('{used} of {window} tokens', {'used': compactTokens(usage.used!), 'window': compactTokens(usage.window!)}),
                        style: TextStyle(fontSize: 15, color: c.textMuted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (percent / 100).clamp(0, 1).toDouble(),
                    minHeight: 6,
                    color: tone,
                    backgroundColor: c.textMuted.withValues(alpha: .2),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Text(
                sheet.tr(usage.known
                    ? (percent >= contextWarningPercent
                          ? 'The conversation is filling the model\'s memory. Starting fresh with a summary keeps answers sharp.'
                          : 'How much of the model\'s memory this mission\'s conversation uses.')
                    : 'Not measured yet: the next turn will tell.'),
                style: TextStyle(fontSize: 15, color: c.textMuted, height: 1.35),
              ),
              if (usage.compacted) ...[
                const SizedBox(height: 6),
                Text(sheet.tr('The provider already compacted it once.'), style: TextStyle(fontSize: 13, color: c.textMuted)),
              ],
              if (canRenew) ...[
                const SizedBox(height: 18),
                FilledButton.icon(
                  key: const ValueKey('context-renew'),
                  onPressed: reason != null
                      ? null
                      : () async {
                          Navigator.pop(sheet);
                          final env = await runMcpOffer(
                            context,
                            ref,
                            McpOffer(
                              id: 'renew',
                              label: context.tr('Start fresh with a summary'),
                              tool: 'specrails_missions',
                              tier: 'spend',
                              args: {'action': 'renew', 'ref': 'mission:$missionId'},
                            ),
                          );
                          if (env?.ok == true) onRenewed();
                        },
                  icon: Icon(apple ? CupertinoIcons.arrow_2_circlepath : Icons.autorenew, size: 18),
                  label: Text(sheet.tr('Start fresh with a summary')),
                ),
                if (reason != null) ...[
                  const SizedBox(height: 8),
                  Text(reason, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.textMuted)),
                ],
              ],
            ],
          ),
        ),
      );
    },
  );
}
