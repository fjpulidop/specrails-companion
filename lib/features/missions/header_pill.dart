import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/ai_quota_provider.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/connection_manager.dart';
import '../../data/mission_models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../cloud/cloud_notice.dart';
import 'ai_quota_button.dart';
import 'context_ring.dart';
import 'usage_pill.dart';
import '../../widgets/menu_back_icon.dart';

/// The header's actions in one pill holding the context ring, AI quota and "…",
/// wearing the link to Desktop as a halo.
///
/// It is born from the status dot other screens show in the same corner: the
/// dot grows into a ringed circle, the circle stretches left into the pill,
/// then the buttons fade in. When the ring arrives later, the pill widens to
/// make room and the ring scales in.
class MissionHeaderPill extends ConsumerStatefulWidget {
  final QuotaScope? quotaScope;
  final ContextUsage? usage;

  /// What the agents processed or cost (a Desktop with consumption by agent):
  /// replaces the context ring with the figure and a bar of who did the work.
  final MissionUsageSummary? consumption;
  final VoidCallback? context, more;

  /// What the "…" opens, as spoken (a mission's actions; a project's options).
  final String moreLabel;

  /// Already there (a screen shown again): no birth from the link's dot.
  final bool born;

  /// The agent is at work: the green halo breathes.
  final bool working;

  /// What is on the screen may be old, and its words say so: the halo does not call it live.
  final bool isLost;
  const MissionHeaderPill({super.key, this.quotaScope, required this.usage, this.consumption, required this.context, required this.more, this.working = false, this.isLost = false, this.moreLabel = 'Mission actions', this.born = false});
  @override
  ConsumerState<MissionHeaderPill> createState() => _HeaderPillState();
}

class _HeaderPillState extends ConsumerState<MissionHeaderPill> with SingleTickerProviderStateMixin {
  static const _pad = 2.0, _dot = 10.0;
  late final AnimationController _birth;
  bool _born = false;

  @override
  void initState() {
    super.initState();
    _birth = AnimationController(vsync: this, duration: const Duration(milliseconds: 760));
    if (widget.born) {
      _born = true;
      _birth.value = 1;
    }
  }

  @override
  void dispose() {
    _birth.dispose();
    super.dispose();
  }

  /// What the usage slot says aloud: the figure, and the main agent's memory when it fills.
  String _usageLabel(BuildContext ctx, MissionUsageSummary usage) {
    final figure = usageFigure(ctx, usage) ?? '—';
    final memory = usage.context;
    return memory != null && memory.high && memory.percent != null
        ? ctx.trf('Usage: {value}. The main agent\'s memory is {percent}% full', {'value': figure, 'percent': memory.percent!.round()})
        : ctx.trf('Usage: {value}', {'value': figure});
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;
  double _phase(double t, double from, double to) => ((t - from) / (to - from)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext ctx) {
    // The link's state, as a halo round the pill (the status dot of the
    // screens without one); none in the demo, nor in the cloud's copy, which has no link to Desktop.
    final manager = ref.watch(connectionManagerProvider), cloud = ref.watch(sourceProvider) == DataSource.cloud;
    final steady = ref.watch(demoModeProvider) || cloud || manager == null ? null : (ref.watch(steadyLinkProvider).asData?.value ?? manager.currentLink);
    final link = widget.isLost && steady == LinkState.online ? LinkState.reconnecting : steady;
    final c = ctx.colors;
    final apple = isApple(ctx);
    final item = apple ? 44.0 : 48.0;
    // The plans' quotas are those of a computer.
    final scope = cloud ? null : widget.quotaScope;
    final usage = widget.usage;
    final consumption = widget.consumption != null && widget.consumption!.shown ? widget.consumption : null;
    final ring = consumption != null
        ? Semantics(
            key: const ValueKey('ring-slot'),
            button: true,
            label: _usageLabel(ctx, consumption),
            excludeSemantics: true,
            child: InkResponse(
              key: const ValueKey('usage-slot'),
              onTap: widget.context,
              radius: 20,
              child: SizedBox(width: item, height: item, child: Center(child: UsageSlot(usage: consumption))),
            ),
          )
        : usage == null
        ? null
        : Semantics(
            key: const ValueKey('ring-slot'),
            button: true,
            label: usage.known ? ctx.trf('Context used: {percent}%', {'percent': usage.percent!.round()}) : ctx.tr('Context'),
            excludeSemantics: true,
            child: InkResponse(
              key: const ValueKey('context-ring'),
              onTap: widget.context,
              radius: 20,
              child: SizedBox(width: item, height: item, child: Center(child: ContextRing(usage: usage, size: 20))),
            ),
          );
    final dots = widget.more == null
        ? null
        : Semantics(
            button: true,
            label: ctx.tr(widget.moreLabel),
            excludeSemantics: true,
            child: InkResponse(
              key: const ValueKey('mission-actions'),
              onTap: widget.more,
              radius: 20,
              child: SizedBox(
                width: item,
                height: item,
                // A swipe Forward folds the dots into a forward chevron.
                child: ValueListenableBuilder<double>(
                  valueListenable: navigationMorph,
                  builder: (context, morph, _) => morph < 0
                      ? Center(child: MoreForwardIcon(key: const ValueKey('more-forward'), progress: -morph, size: 22, color: c.textPrimary, vertical: !apple))
                      : Icon(apple ? CupertinoIcons.ellipsis : Icons.more_vert, size: 20, color: c.textPrimary),
                ),
              ),
            ),
          );
    final count = (ring == null ? 0 : 1) + (dots == null ? 0 : 1);
    if (count == 0 && scope == null) {
      if (cloud) return const CloudLight();
      return link == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(right: 12), child: LinkIndicator(state: link));
    }
    if (!_born) {
      _born = true;
      if (MediaQuery.of(ctx).disableAnimations) {
        _birth.value = 1;
      } else {
        _birth.forward();
      }
    }
    final dotColor = switch (link) {
      LinkState.online => c.success,
      LinkState.connecting || LinkState.reconnecting => c.warning,
      LinkState.offline || LinkState.revoked => c.danger,
      null => c.textMuted,
    };
    final target = count * item + 2 * _pad + (scope == null ? 0 : AiQuotaButton.width);
    // The pill widens (or narrows) as the ring comes and goes.
    final pill = Padding(
      padding: const EdgeInsets.only(right: 8),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: target),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        builder: (context, width, _) => AnimatedBuilder(
          animation: _birth,
          builder: (context, _) {
            final t = _birth.value;
            // 0 → .38: the dot grows into a ringed circle; .38 → .8: the circle
            // stretches left into the pill; .55 → 1: the buttons fade in.
            final grow = Curves.easeOutBack.transform(_phase(t, 0, .38)).clamp(0.0, 1.06);
            final stretch = Curves.easeOutCubic.transform(_phase(t, .38, .8));
            final fill = Curves.easeOut.transform(_phase(t, .1, .45));
            final show = Curves.easeOut.transform(_phase(t, .55, 1));
            final h = _lerp(_dot, item, grow);
            final w = t < .38 ? h : _lerp(item, width, stretch);
            return SizedBox(
              width: w,
              height: item,
              child: Align(
                alignment: Alignment.centerRight,
                child: LinkHalo(
                  state: link,
                  working: widget.working,
                  child: SizedBox(
                    width: w,
                    height: h,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        // A lit dot at first, the pill's surface once grown.
                        color: Color.lerp(dotColor, c.surfaceAlt, fill),
                        shape: StadiumBorder(side: BorderSide(color: c.border.withValues(alpha: .6 * fill), width: .5)),
                        shadows: [BoxShadow(color: Colors.black.withValues(alpha: .18 * fill), blurRadius: 10, offset: const Offset(0, 2))],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(item / 2),
                        child: OverflowBox(
                          // The buttons keep their own width; the pill's edge reveals them.
                          alignment: Alignment.centerRight,
                          minWidth: 0,
                          maxWidth: double.infinity,
                          minHeight: item,
                          maxHeight: item,
                          child: Opacity(
                            opacity: show,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: _pad),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // The ring scales and fades in when it arrives.
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 320),
                                    transitionBuilder: (child, a) => FadeTransition(
                                      opacity: a,
                                      child: ScaleTransition(scale: Tween(begin: .4, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: child),
                                    ),
                                    child: ring ?? const SizedBox.shrink(key: ValueKey('no-ring')),
                                  ),
                                  if (scope != null) AiQuotaButton(scope),
                                  ?dots,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    // Its figures have the place they have, whatever the size of the text.
    return MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: cloud ? Row(mainAxisSize: MainAxisSize.min, children: [const CloudLight(), pill]) : pill);
  }
}

