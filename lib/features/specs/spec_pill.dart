import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/spec_models.dart';
import '../missions/status_pills.dart';
import 'intent_card.dart' show isBeingLookedAt, missingOf;
import 'intent_state.dart';
import 'spec_words.dart';

/// What the pill of a mission's Spec says in a few words: what waits for the
/// person first, else where the Spec stands, and how far it is. [bare]: only how
/// it is, that does not say of what.
({String headline, String? meta, bool bare}) specPillWords(BuildContext context, SpecSummary summary, SpecStanding? standing) {
  // The standing arrives a moment after the summary: until it is the same Spec, only the summary speaks.
  final known = standing != null && standing.record.id == summary.id ? standing : null;
  final tasks = known?.personTasks ?? const <PersonTask>[];
  final task = tasks.isNotEmpty ? tasks.first.kind : summary.pendingAmendments > 0 ? 'amendment' : summary.state == 'stopped' ? 'stopped' : null;
  final String headline;
  var bare = false;
  if (task != null) {
    headline = context.tr(switch (task) {
      'amendment' => 'The agent asks to amend a criterion',
      'deliver' => 'Ready to deliver: it waits for your go-ahead',
      'redeliver' => 'Work since the delivery waits to go out',
      'findings' => 'The reviews ran out with findings that block',
      _ => 'The Spec stopped',
    });
  } else if (summary.intent case final intent? when intentStages.contains(intent.stage)) {
    final looking = known != null && isBeingLookedAt(known);
    headline = summary.criteria == 0 && !looking ? context.tr('Defining the Intent') : intentStageWords(context, intent, record: known?.record, gaps: known == null ? const [] : missingOf(known), looking: looking).says;
    bare = summary.criteria > 0 && !looking && intent.stage == 'ready' && known?.record.autoCheck?.running != true;
  } else if (summary.state == 'intent') {
    headline = summary.criteria == 0 ? context.tr('Defining the Intent') : countWords(context, summary.criteria, 'Intent with {count} criterion', 'Intent with {count} criteria');
  } else if (summary.state == 'building' || summary.state == 'delivered') {
    headline = known?.standing != null ? railStandingLabel(context, known!.standing!) : summary.state == 'building' ? context.tr(summary.alone ? 'Working alone' : 'Building it with you') : specStateLabel(context, 'delivered');
  } else {
    headline = specStateLabel(context, summary.state);
    bare = true;
  }
  String? meta;
  if (summary.state == 'intent') {
    if (summary.criteria > 0 && summary.intent == null) {
      final left = known != null ? intentGaps(known.record, buildable: known.repositories.length).length : summary.missing.length + (summary.marks > 0 ? 1 : 0);
      meta = left == 0 ? context.tr('Ready to save') : countWords(context, left, '{count} thing left before saving', '{count} things left before saving');
    }
  } else if (summary.state != 'saved') {
    meta = [
      context.trf('{proven}/{total} shown', {'proven': summary.proven, 'total': summary.criteria}),
      if (known?.usage?.wholeWorkedMs case final ms? when summary.state == 'building') workedWords(ms),
    ].join(' · ');
  }
  return (headline: headline, meta: meta, bare: bare);
}

/// The Spec of the mission, in the row above the message box: what is being
/// defined or built here and where it stands. A tap opens the whole of it.
class SpecPill extends StatelessWidget {
  final SpecSummary summary;
  final SpecStanding? standing;

  /// The agent is in a turn right now.
  final bool working;
  final VoidCallback? onTap;
  const SpecPill({super.key, required this.summary, this.standing, this.working = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final known = standing != null && standing!.record.id == summary.id ? standing : null;
    final words = specPillWords(context, summary, known);
    final intent = summary.criteria == 0 ? null : summary.intent;
    final waits = (known?.personTasks.isNotEmpty ?? false) || summary.needsPerson || intent?.stage == 'asks';
    final tone = intent != null ? intentTone(context, intent) : specTone(context, summary.state, standing: known?.standing, waits: waits);
    final live = intent?.stage == 'checking' || summary.intent != null && known != null && isBeingLookedAt(known) || !waits && (summary.state == 'building' || known?.standing == 'watching-ci') && (working || known?.usage?.turnLive == true || known?.delivering == true);
    final what = context.tr(summary.state == 'intent' ? 'Intent' : 'Spec'), kept = keptWords(context, known?.kept);
    final text = kept ?? (words.meta == null ? words.headline : '${words.headline} · ${words.meta}');
    return MissionPill(
      semantics: '$what: $text',
      tint: tone,
      onTap: onTap,
      children: [
        if (live) LiveDot(color: tone ?? c.info) else Icon(waits ? Icons.pending_actions_outlined : Icons.fact_check_outlined, size: 16, color: tone ?? c.textMuted),
        const SizedBox(width: 6),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(kept == null && words.bare ? '$what · $text' : text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.textPrimary)),
          ),
        ),
      ],
    );
  }
}
