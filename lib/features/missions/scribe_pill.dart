import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_models.dart';
import 'status_pills.dart';

/// What the Scribe pill says in a few words, as Desktop's does: a check that
/// runs, the last one's verdict, or what the spec still misses.
({String key, Map<String, Object?> values}) scribeLabel(MissionSpec spec) {
  if (spec.checking) return (key: 'Scribe · checking…', values: const {});
  if (spec.state == 'syncing') return (key: 'Scribe · writing the spec…', values: const {});
  if (spec.open > 0) return (key: 'Scribe · {count} open', values: {'count': spec.open});
  if (spec.verdict == 'blocked') return (key: 'Scribe · checks could not run', values: const {});
  if (spec.passed) return (key: spec.current == false ? 'Scribe · passed, files changed since' : 'Scribe · ready', values: const {});
  return (key: 'Scribe', values: const {});
}

/// The colour of what the pill says: live while it works, a warning while
/// something is open, calm when the work is ready to hand off.
Color? _scribeTone(BuildContext context, MissionSpec spec) {
  final c = context.colors;
  if (spec.checking || spec.state == 'syncing') return c.info;
  if (spec.open > 0 || spec.verdict == 'blocked' || spec.verdict == 'failed') return c.warning;
  if (spec.passed && spec.current != false) return c.success;
  return null;
}

/// The scribe of the open Intent, in the row above the message box: Specrails
/// keeps the spec of the work and runs the hand-off's checks before the
/// hand-off, and this says where that stands. A tap lists it.
class ScribePill extends StatelessWidget {
  final MissionSpec spec;
  final VoidCallback? onTap;
  const ScribePill({super.key, required this.spec, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = scribeLabel(spec);
    final text = context.trf(label.key, label.values);
    final tone = _scribeTone(context, spec);
    final live = spec.checking || spec.state == 'syncing';
    return MissionPill(
      semantics: text,
      tint: tone,
      onTap: onTap,
      children: [
        if (live) LiveDot(color: tone ?? c.info) else Icon(spec.passed && spec.open == 0 ? Icons.fact_check_outlined : Icons.edit_note_outlined, size: 16, color: tone ?? c.textMuted),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.textPrimary)),
        ),
      ],
    );
  }
}

/// Everything the pill counts, listed: the checks of the last pre-hand-off
/// with what failed, then what the spec still misses.
class ScribeList extends StatelessWidget {
  final MissionSpec spec;
  const ScribeList({super.key, required this.spec});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final muted = TextStyle(fontSize: 13, height: 1.35, color: c.textMuted);
    final body = TextStyle(fontSize: 14, height: 1.35, color: c.textPrimary);
    Widget heading(String key) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      child: Text(context.tr(key).toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: .6, color: c.textMuted)),
    );
    Widget line(IconData icon, Color color, String text, {List<String> under = const [], String? trailing}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 16, color: color)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: body),
                for (final u in under) Padding(padding: const EdgeInsets.only(top: 2), child: Text(u, style: muted)),
              ],
            ),
          ),
          if (trailing != null) Padding(padding: const EdgeInsets.only(left: 8, top: 1), child: Text(trailing, style: muted)),
        ],
      ),
    );
    final label = scribeLabel(spec);
    final hasChecks = spec.verdict != null;
    final tagged = spec.requirementsTagged, touched = spec.requirementsTouched;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.trf(label.key, label.values), style: TextStyle(fontSize: 14, color: c.textMuted)),
          const SizedBox(height: 6),
          AppText('Specrails keeps the spec of this work and runs the hand-off\'s checks before the hand-off. This is where that stands.', style: muted),
          if (spec.held) ...[
            const SizedBox(height: 10),
            line(Icons.hourglass_top, c.info, context.tr('The agent is running its check before the hand-off. Hand off waits for it.')),
          ],
          if (hasChecks) ...[
            heading('Checks'),
            if (spec.verdict == 'blocked') line(Icons.block, c.warning, context.tr('The checks could not run here.'), under: [if (spec.checksSummary != null) spec.checksSummary!]),
            for (final command in spec.commands)
              line(
                command.ok ? Icons.check_circle_outline : Icons.error_outline,
                command.ok ? c.success : c.danger,
                command.repository == null ? command.command : '${command.repository} · ${command.command}',
                under: command.failures,
                trailing: command.seconds == null ? null : context.trf('{seconds} s', {'seconds': command.seconds}),
              ),
            if (spec.moreCommands > 0) Text(context.trf('+{count} more', {'count': spec.moreCommands}), style: muted),
            if (spec.uncovered.isNotEmpty) line(Icons.help_outline, c.warning, context.trf('No check covers: {names}', {'names': spec.uncovered.join(', ')})),
            if (spec.passed && spec.current == false) line(Icons.update, c.textMuted, context.tr('The files changed since these checks ran.')),
          ],
          if (spec.review case final review?) ...[
            heading('Review before the hand-off'),
            line(
              review.approved ? Icons.check_circle_outline : Icons.rate_review_outlined,
              review.approved ? c.success : c.warning,
              review.score == null ? context.tr(review.approved ? 'Approved' : 'Changes asked for') : context.trf(review.approved ? 'Approved · {score}' : 'Changes asked for · {score}', {'score': review.score}),
              under: [...review.issues, if (review.more > 0) context.trf('+{count} more', {'count': review.more})],
            ),
          ],
          if (spec.hasHealth) ...[
            heading('The spec'),
            if (touched != null && tagged != null)
              line(
                spec.untested.isEmpty ? Icons.check_circle_outline : Icons.error_outline,
                spec.untested.isEmpty ? c.success : c.warning,
                context.trf('{tagged} of {total} requirements have a test', {'tagged': tagged, 'total': touched}),
                under: [for (final r in spec.untested) r.name.isEmpty ? r.id : r.name],
              ),
            if (spec.decisionsTotal > 0)
              line(
                spec.missingDecisions.isEmpty ? Icons.check_circle_outline : Icons.error_outline,
                spec.missingDecisions.isEmpty ? c.success : c.warning,
                context.trf('{accounted} of {total} decisions are in the spec', {'accounted': spec.decisionsAccounted, 'total': spec.decisionsTotal}),
                under: [for (final d in spec.missingDecisions) d.text.isEmpty ? d.id : '${d.id} · ${d.text}'],
              ),
            if (spec.unexplained.isNotEmpty)
              line(
                Icons.error_outline,
                c.warning,
                context.trf('{count} changed files the spec does not explain', {'count': spec.unexplained.length + spec.moreUnexplained}),
                under: [...spec.unexplained, if (spec.moreUnexplained > 0) context.trf('+{count} more', {'count': spec.moreUnexplained})],
              ),
            if (spec.unknownTags > 0)
              line(Icons.sell_outlined, c.warning, context.trf('{count} test tags written by this change cite a requirement that does not exist', {'count': spec.unknownTags})),
          ],
          if (!hasChecks && !spec.hasHealth && !spec.checking) Padding(padding: const EdgeInsets.only(top: 14), child: AppText('Nothing has been checked yet. The first check runs once there is enough work.', style: muted)),
        ],
      ),
    );
  }
}
