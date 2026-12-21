import 'dart:async';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_models.dart';
import '../../widgets/adaptive.dart';
import 'agent_activity.dart';
import 'model_picker.dart' show providerLabel;

/// What the mission is up to, in one row of pills above the message box: what
/// the agent is doing now, its sub-agents and its plan of work, as Desktop
/// shows them. Each is there only when there is something to say; a tap opens
/// the whole of it.
class MissionStatusPills extends StatelessWidget {
  final bool working;

  /// The tool called last (the provider's name); null: thinking.
  final String? tool;

  /// A turn the agent started on its own, after its sub-agents finished.
  final bool background;
  final List<MissionSubagent> agents;
  final MissionPlan? plan;
  final VoidCallback? onActivity, onAgents, onPlan;

  /// More pills after these (the work in flight).
  final List<Widget> more;

  /// Pills before these: what the mission is about (its Spec), which must be
  /// in sight on the narrowest phone without sliding the row.
  final List<Widget> lead;
  const MissionStatusPills({super.key, required this.working, this.tool, this.background = false, this.agents = const [], this.plan, this.onActivity, this.onAgents, this.onPlan, this.more = const [], this.lead = const []});

  @override
  Widget build(BuildContext context) {
    final running = agents.where((a) => a.running).toList();
    final plan = this.plan;
    final pills = [
      ...lead,
      if (working || background)
        ActivityPill(
          key: const ValueKey('pill-activity'),
          label: () {
            // A turn of the agent's own accord says what it is for until it calls a tool.
            if (background && !working && tool == null) return context.tr('Agent is reviewing background results…');
            final a = agentActivity(tool, agent: running.lastOrNull?.description);
            return context.trf(a.key, a.values);
          }(),
          onTap: onActivity,
        ),
      if (agents.isNotEmpty) _AgentsPill(key: const ValueKey('pill-agents'), agents: agents, running: running.length, onTap: onAgents),
      if (plan != null) _PlanPill(key: const ValueKey('pill-plan'), plan: plan, onTap: onPlan),
      ...more,
    ];
    return AnimatedSize(
      duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: pills.isEmpty
          ? const SizedBox(width: double.infinity)
          : SizedBox(
              key: const ValueKey('mission-status'),
              height: 42,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(14, 5, 14, 5),
                itemCount: pills.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => pills[i],
              ),
            ),
    );
  }
}

/// One pill of the row. [tint]: the colour of what is live (its border and a
/// wash of it); null: at rest.
class MissionPill extends StatelessWidget {
  final List<Widget> children;
  final Color? tint;
  final VoidCallback? onTap;
  final String semantics;
  const MissionPill({super.key, required this.children, required this.semantics, this.tint, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tint = this.tint;
    return Semantics(
      button: onTap != null,
      label: semantics,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            // Over the conversation: the wash sits on the page's own colour.
            color: tint == null ? c.surface : Color.alphaBlend(tint.withValues(alpha: .07), c.surface),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tint?.withValues(alpha: .4) ?? c.border),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }
}

TextStyle _pillText(BuildContext context, {bool muted = false}) =>
    TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: muted ? context.colors.textMuted : context.colors.textPrimary);

/// Desktop's live dot: a solid point and a ring leaving it, over and over.
class LiveDot extends StatefulWidget {
  final Color? color;
  final double size;
  const LiveDot({super.key, this.color, this.size = 6});
  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 2));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _c.stop();
      _c.value = 1;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? context.colors.info;
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size * 2.2,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, child) {
            // `lamp-ring`: out to 2.2× by 70 % of the beat, then rest.
            final t = const Cubic(.16, 1, .3, 1).transform((_c.value / .7).clamp(0.0, 1.0));
            return Stack(alignment: Alignment.center, children: [
              Opacity(
                opacity: .5 * (1 - t),
                child: Container(width: widget.size * (1 + 1.2 * t), height: widget.size * (1 + 1.2 * t), decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              ),
              child!,
            ]);
          },
          child: Container(width: widget.size, height: widget.size, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        ),
      ),
    );
  }
}

/// "Terminal", "Reading", "Thinking…": a new one slides in over the last.
class ActivityPill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const ActivityPill({super.key, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return MissionPill(
      semantics: '${context.tr('Working')}: $label',
      onTap: onTap,
      children: [
        const LiveDot(),
        const SizedBox(width: 5),
        AnimatedSize(
          duration: still ? Duration.zero : const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          alignment: Alignment.centerLeft,
          child: AnimatedSwitcher(
            duration: still ? Duration.zero : const Duration(milliseconds: 160),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
            transitionBuilder: (child, a) {
              // The new word rises in, the old one leaves upwards.
              final entering = child.key == ValueKey(label);
              return FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween(begin: Offset(0, entering ? .25 : -.25), end: Offset.zero).animate(a), child: child),
              );
            },
            child: ConstrainedBox(
              key: ValueKey(label),
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pillText(context)),
            ),
          ),
        ),
      ],
    );
  }
}

class _AgentsPill extends StatelessWidget {
  final List<MissionSubagent> agents;
  final int running;
  final VoidCallback? onTap;
  const _AgentsPill({super.key, required this.agents, required this.running, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final live = running > 0;
    final count = agents.length == 1 ? context.tr('1 agent') : context.trf('{n} agents', {'n': agents.length});
    final state = live ? context.trf('{n} working', {'n': running}) : null;
    return MissionPill(
      semantics: state == null ? count : '$count, $state',
      tint: live ? c.info : null,
      onTap: onTap,
      children: [
        if (live) const LiveDot() else Icon(Icons.smart_toy_outlined, size: 15, color: c.textMuted),
        const SizedBox(width: 5),
        Text(count, style: _pillText(context, muted: !live)),
        if (state != null) Text(' · $state', style: _pillText(context, muted: true)),
      ],
    );
  }
}

class _PlanPill extends StatelessWidget {
  final MissionPlan plan;
  final VoidCallback? onTap;
  const _PlanPill({super.key, required this.plan, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // What a glance needs beyond the count: a step that is stuck, else work going on in parallel.
    final extra = plan.blocked > 0
        ? context.trf(plan.blocked == 1 ? '{n} step blocked' : '{n} steps blocked', {'n': plan.blocked})
        : plan.running > 1
        ? context.trf('{n} at once', {'n': plan.running})
        : null;
    return MissionPill(
      semantics: [
        context.trf('Work plan: {done} of {total} steps done', {'done': plan.done, 'total': plan.steps.length}),
        ?extra,
      ].join(', '),
      onTap: onTap,
      children: [
        _PlanRing(plan: plan),
        const SizedBox(width: 7),
        Text(context.tr('Plan'), style: _pillText(context)),
        const SizedBox(width: 6),
        Text('${plan.done}/${plan.steps.length}', style: _pillText(context, muted: true).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        if (extra != null) ...[
          const SizedBox(width: 6),
          if (plan.blocked > 0) ...[Icon(Icons.report_outlined, size: 13, color: c.warning), const SizedBox(width: 3)],
          Text(extra, style: _pillText(context, muted: plan.blocked == 0).copyWith(color: plan.blocked > 0 ? c.warning : null)),
        ],
      ],
    );
  }
}

/// How far the plan got, as a ring that fills from the top; green when done.
class _PlanRing extends StatelessWidget {
  final MissionPlan plan;
  const _PlanRing({required this.plan});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: plan.done / plan.steps.length),
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOut,
      builder: (_, value, _) => CustomPaint(size: const Size.square(16), painter: _RingPainter(value, c.border, plan.finished ? c.success : c.primary)),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double value;
  final Color track, arc;
  const _RingPainter(this.value, this.track, this.arc);
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(size.center(Offset.zero), 6, paint..color = track);
    if (value > 0) canvas.drawArc(Rect.fromCircle(center: size.center(Offset.zero), radius: 6), -pi / 2, 2 * pi * value, false, paint..color = arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.track != track || old.arc != arc;
}

// ── Sheets ──────────────────────────────────────────────────────────────────

/// Something the agent did this turn: what, and when the phone heard of it.
typedef ActivityEntry = ({String label, DateTime at});

/// What the agent has been doing this turn, the latest last.
class ActivityList extends StatelessWidget {
  final List<ActivityEntry> entries;
  final bool working;
  const ActivityList({super.key, required this.entries, required this.working});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    String clock(DateTime at) => '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}:${at.second.toString().padLeft(2, '0')}';
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: AppText(working ? 'Thinking…' : 'No activity yet', style: TextStyle(color: c.textMuted)),
      );
    }
    return Column(children: [
      for (final (i, e) in entries.indexed)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(children: [
            SizedBox(width: 14, child: Center(child: working && i == entries.length - 1 ? const LiveDot() : Container(width: 5, height: 5, decoration: BoxDecoration(color: c.textMuted, shape: BoxShape.circle)))),
            const SizedBox(width: 12),
            Expanded(child: Text(e.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.textPrimary))),
            Text(clock(e.at), style: TextStyle(fontSize: 12, color: c.textMuted, fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        ),
    ]);
  }
}

/// How a sub-agent's phase reads (an interface key).
String subagentPhaseLabel(String phase) => switch (phase) {
  'running' => 'Working',
  'idle' => 'Done',
  'failed' => 'Failed',
  'stopped' => 'Stopped',
  'killed' => 'Killed',
  _ => 'Interrupted',
};

/// `12s`, `3m 5s`, `1h 4m`, as Desktop writes them.
String shortDuration(Duration d) {
  if (d.isNegative) return '0s';
  if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}m';
  if (d.inMinutes > 0) return '${d.inMinutes}m ${d.inSeconds % 60}s';
  return '${d.inSeconds}s';
}

/// The mission's sub-agents: what each was asked, how it goes and for how
/// long; the ones at work can be stopped.
class SubagentList extends StatefulWidget {
  final List<MissionSubagent> agents;

  /// Stops these (null: stopping is not offered).
  final Future<void> Function(List<String> ids)? onStop;
  const SubagentList({super.key, required this.agents, this.onStop});
  @override
  State<SubagentList> createState() => _SubagentListState();
}

class _SubagentListState extends State<SubagentList> {
  Timer? _tick;
  final _stopping = <String>{};

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(SubagentList old) {
    super.didUpdateWidget(old);
    _sync();
  }

  /// The clocks run only while an agent does.
  void _sync() {
    if (widget.agents.any((a) => a.running)) {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _stop(List<String> ids) async {
    setState(() => _stopping.addAll(ids));
    try {
      await widget.onStop!(ids);
    } finally {
      if (mounted) setState(() => _stopping.removeAll(ids));
    }
  }

  /// The agents as a tree: each under the one that started it.
  List<(MissionSubagent, int)> get _tree {
    final ids = {for (final a in widget.agents) a.id};
    final out = <(MissionSubagent, int)>[];
    void walk(String? parent, int depth) {
      if (depth > 6) return;
      for (final a in widget.agents) {
        final of = a.parentId != null && ids.contains(a.parentId) && a.parentId != a.id ? a.parentId : null;
        if (of != parent) continue;
        out.add((a, depth));
        walk(a.id, depth + 1);
      }
    }

    walk(null, 0);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    final running = [for (final a in widget.agents) if (a.running) a.id];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (a, depth) in _tree)
          Padding(
            key: ValueKey('agent-${a.id}'),
            padding: EdgeInsets.fromLTRB(20 + 18.0 * depth, 9, 12, 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 20,
                  height: 22,
                  child: Center(
                    child: switch (a.phase) {
                      'running' => const LiveDot(size: 8),
                      'idle' => Icon(apple ? CupertinoIcons.checkmark_circle : Icons.check_circle_outline, size: 17, color: c.success),
                      'failed' => Icon(apple ? CupertinoIcons.xmark_circle : Icons.highlight_off, size: 17, color: c.danger),
                      _ => Icon(apple ? CupertinoIcons.slash_circle : Icons.block, size: 16, color: c.textMuted),
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.description.isEmpty ? context.tr('Agent') : a.description, style: TextStyle(fontSize: 15, height: 1.3, color: a.running ? c.textPrimary : c.textMuted)),
                      const SizedBox(height: 2),
                      Text(
                        [
                          context.tr(subagentPhaseLabel(a.phase)),
                          if (a.provider != null) '${providerLabel(a.provider!)}${a.model == null ? '' : ' · ${a.model}'}' else ?a.type,
                          if (a.startedAt != null && (a.running || a.endedAt != null)) shortDuration((a.endedAt ?? DateTime.now()).difference(a.startedAt!)),
                        ].join(' · '),
                        style: TextStyle(fontSize: 12.5, color: c.textMuted, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                ),
                if (a.running && widget.onStop != null)
                  IconButton(
                    key: ValueKey('stop-agent-${a.id}'),
                    onPressed: _stopping.contains(a.id) ? null : () => _stop([a.id]),
                    tooltip: context.tr('Stop'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(apple ? CupertinoIcons.stop_circle : Icons.stop_circle_outlined, size: 22, color: c.danger),
                  ),
              ],
            ),
          ),
        if (running.length > 1 && widget.onStop != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextButton(
              key: const ValueKey('stop-all-agents'),
              onPressed: _stopping.isNotEmpty ? null : () => _stop(running),
              child: AppText('Stop all agents', style: TextStyle(color: c.danger, fontWeight: FontWeight.w600)),
            ),
          ),
      ],
    );
  }
}

/// The plan of work step by step: what is done, what is under way, what is left.
class PlanList extends StatelessWidget {
  final MissionPlan plan;
  const PlanList({super.key, required this.plan});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final current = plan.current;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.trf('{done} of {total}', {'done': plan.done, 'total': plan.steps.length}), style: TextStyle(fontSize: 14, color: c.textMuted)),
          const SizedBox(height: 10),
          // One segment per step.
          Row(
            children: [
              for (final (i, step) in plan.steps.indexed) ...[
                if (i > 0) const SizedBox(width: 2),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 500),
                    height: 4,
                    decoration: BoxDecoration(
                      color: step.done
                          ? (plan.finished ? c.success : c.primary)
                          : step.blocked
                          ? c.warning
                          : step.review
                          ? c.info.withValues(alpha: .55)
                          : step.now
                          ? c.primary.withValues(alpha: .4)
                          : c.surfaceAlt,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (plan.stale) ...[
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.update, size: 15, color: c.textMuted),
              const SizedBox(width: 8),
              Expanded(child: AppText('The plan may be behind the work: the agent was reminded to update it.', style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted))),
            ]),
          ],
          const SizedBox(height: 14),
          for (final step in plan.steps)
            Semantics(
              label: '${context.tr(step.done ? 'Done' : step.blocked ? 'Blocked' : step.review ? 'Waiting for review' : step.now ? 'In progress' : 'Pending')}: ${step.text}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(padding: const EdgeInsets.only(top: 2), child: _StepMark(step: step)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            step.text,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.3,
                              color: step.now || step.blocked || step.review ? c.textPrimary : c.textMuted,
                              fontWeight: step.now ? FontWeight.w600 : FontWeight.w400,
                              decoration: step.done ? TextDecoration.lineThrough : null,
                              decorationColor: c.textMuted,
                            ),
                          ),
                          if (step.blocked || step.review)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: AppText(step.blocked ? 'Blocked' : 'Waiting for the agent to check it', style: TextStyle(fontSize: 12.5, color: step.blocked ? c.warning : c.info)),
                            ),
                          if (step.helpers.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Wrap(spacing: 6, runSpacing: 6, children: [for (final h in step.helpers) _HelperChip(helper: h)]),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
          if (plan.finished)
            AppText('All steps done.', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.success))
          else if (plan.running > 1)
            Text(context.trf('{n} steps under way at once', {'n': plan.running}), style: TextStyle(fontSize: 13, color: c.textMuted))
          else if (current != null)
            Text(context.trf('Now: {step}', {'step': current.text}), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.textMuted)),
        ],
      ),
    );
  }
}

class _StepMark extends StatelessWidget {
  final MissionPlanStep step;
  const _StepMark({required this.step});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (step.done) {
      return Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(color: c.success.withValues(alpha: .15), shape: BoxShape.circle),
        child: Icon(isApple(context) ? CupertinoIcons.checkmark_alt : Icons.check, size: 13, color: c.success),
      );
    }
    if (step.blocked) return Icon(Icons.report_outlined, size: 18, color: c.warning);
    if (step.review) return Icon(Icons.visibility_outlined, size: 18, color: c.info);
    if (step.now) {
      return Padding(
        padding: const EdgeInsets.all(1),
        child: SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            value: MediaQuery.of(context).disableAnimations ? .25 : null,
            color: c.primary,
            backgroundColor: c.primary.withValues(alpha: .25),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(1),
      child: CustomPaint(size: const Size.square(16), painter: _DashedCircle(c.textMuted.withValues(alpha: .6))),
    );
  }
}

/// Who works on a step for the agent (a sub-agent or a delegated step) and how it goes.
class _HelperChip extends StatelessWidget {
  final MissionPlanHelper helper;
  const _HelperChip({required this.helper});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tone = helper.running ? c.info : helper.stuck ? c.warning : helper.state == 'done' ? c.success : c.textMuted;
    return Semantics(
      label: '${helper.label}: ${context.tr(switch (helper.state) {
        'running' => 'Working',
        'done' => 'Done',
        'failed' => 'Failed',
        'blocked' => 'Blocked',
        _ => 'Stopped',
      })}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: c.surfaceAlt, borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: tone, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(helper.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.textMuted)),
          ),
        ]),
      ),
    );
  }
}

/// A step not started: a dashed ring.
class _DashedCircle extends CustomPainter {
  final Color color;
  const _DashedCircle(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = color;
    const dashes = 10;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 - 1);
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect, 2 * pi * i / dashes, pi / dashes, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedCircle old) => old.color != color;
}
