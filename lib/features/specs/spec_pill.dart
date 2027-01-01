import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/intent_providers.dart' show Agreement, lapsedOn, startingOf;
import '../../data/spec_models.dart';
import '../missions/status_pills.dart';
import 'intent_card.dart' show isBeingLookedAt, missingOf;
import 'intent_gesture.dart' show lapsedInShort;
import 'intent_state.dart';
import 'spec_ui.dart' show WorkedTime;
import 'spec_words.dart';

/// What the pill of a mission's Spec says in a few words: what waits for the
/// person first, else where the Spec stands, and how far it is. [bare]: only how
/// it is, that does not say of what. [starts]: saved, and its building is on
/// its way. Not [asks]: what waits for them is said in another place, where
/// another mission builds it, or on its own page. [worked]: how much by now, while its agent goes on.
({String headline, String? meta, bool bare}) specPillWords(BuildContext context, SpecSummary summary, SpecStanding? standing, {bool starts = false, bool asks = true, int? worked}) {
  // The standing arrives a moment after the summary: until it is the same Spec, only the summary speaks.
  final known = standing != null && standing.record.id == summary.id ? standing : null;
  final tasks = known?.personTasks ?? const <PersonTask>[];
  final task = !asks ? null : tasks.isNotEmpty ? tasks.first.kind : summary.pendingAmendments > 0 ? 'amendment' : summary.state == 'stopped' ? 'stopped' : summary.state == 'delivered' && summary.toFillIn > 0 ? 'fill-in' : null;
  final String headline;
  var bare = false;
  if (task != null) {
    headline = context.tr(switch (task) {
      'amendment' => 'The agent asks to amend a criterion',
      'deliver' => 'Ready to deliver: it waits for your go-ahead',
      'redeliver' => 'Work since the delivery waits to go out',
      'findings' => 'The reviews ran out with findings that block',
      'fill-in' => 'Something only you can give is still empty',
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
  } else if (starts) {
    headline = context.tr('Starting');
  } else if (summary.state == 'saved' && known?.record.notStarted != null) {
    headline = context.tr('It could not start');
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
    // The proofs come almost all at once, near the end: until then, and while steps are left, its plan says how far it is.
    final step = summary.state == 'building' && known?.at == null ? known?.usage?.step : null;
    meta = [
      if (step != null && (summary.proven == 0 || step.number < step.of))
        context.trf('step {number} of {of}', {'number': step.number, 'of': step.of})
      else
        context.trf('{proven}/{total} shown', {'proven': summary.proven, 'total': summary.criteria}),
      if (known?.usage?.wholeWorkedMs case final ms? when summary.state == 'building') workedWords(worked ?? ms),
    ].join(' · ');
  }
  return (headline: headline, meta: meta, bare: bare);
}

/// The Spec of the mission, in the row above the message box: what is being
/// defined or built here and where it stands. A tap opens the whole of it.
class SpecPill extends StatelessWidget {
  final SpecSummary summary;
  final SpecStanding? standing;

  /// What came of the last thing they pressed on it here.
  final Agreement? stands;

  /// The mission it is shown in, when it may be built in another one: then nothing of it waits for them here.
  final String? missionId;

  /// The agent is in a turn right now.
  final bool working;

  /// It is one of several, and says which.
  final bool isNumbered;
  final VoidCallback? onTap;
  const SpecPill({super.key, required this.summary, this.standing, this.stands, this.missionId, this.working = false, this.isNumbered = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final known = standing != null && standing!.record.id == summary.id ? standing : null;
    final isAway = missionId != null && summary.goesOnIn(missionId!) != null, starts = summary.state == 'saved' && (startingOf(stands) ?? summary.starting) != null;
    ({String headline, String? meta, bool bare}) wordsAt([int? worked]) => specPillWords(context, summary, known, starts: starts, asks: !isAway, worked: worked);
    final words = wordsAt(), usage = known?.usage;
    final intent = summary.criteria == 0 ? null : summary.intent, lapsed = intent == null ? null : lapsedOn(stands, known?.kept ?? summary.kept, known?.lapsed ?? summary.lapsed);
    final waits = !isAway && ((known?.personTasks.isNotEmpty ?? false) || summary.needsPerson || intent?.stage == 'asks' || lapsed != null || !starts && known?.record.notStarted != null);
    final tone = starts ? c.info : intent != null ? intentTone(context, intent) : specTone(context, summary.state, standing: known?.standing, waits: waits);
    final live = starts || intent?.stage == 'checking' || summary.intent != null && known != null && isBeingLookedAt(known) || !waits && (summary.state == 'building' || known?.standing == 'watching-ci') && (working || known?.usage?.turnLive == true || known?.delivering == true);
    final what = '${context.tr(summary.state == 'intent' ? 'Intent' : 'Spec')}${isNumbered ? ' #${summary.id}' : ''}', kept = lapsed != null ? lapsedInShort(context, lapsed) : keptWords(context, known?.kept ?? summary.kept);
    String textOf(({String headline, String? meta, bool bare}) words) => kept ?? (words.meta == null ? words.headline : '${words.headline} · ${words.meta}');
    return MissionPill(
      semantics: '$what: ${textOf(words)}',
      tint: tone,
      onTap: onTap,
      children: [
        if (live) LiveDot(color: tone ?? c.info) else Icon(waits ? Icons.pending_actions_outlined : Icons.fact_check_outlined, size: 16, color: tone ?? c.textMuted),
        const SizedBox(width: 6),
        Flexible(
          child: WorkedTime(
            ms: usage?.wholeWorkedMs ?? 0,
            isGoing: usage?.isGoing == true && known?.at == null,
            builder: (context, ms) {
              final text = textOf(usage?.wholeWorkedMs == null ? words : wordsAt(ms));
              return Text(isNumbered || kept == null && words.bare ? '$what · $text' : text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.textPrimary));
            },
          ),
        ),
      ],
    );
  }
}

/// What is left of an Intent, or of a [plan], in the mission it left: that it goes on in another one. It asks for nothing here.
class WentOnPill extends StatelessWidget {
  final bool plan;
  final VoidCallback onTap;
  const WentOnPill({super.key, this.plan = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors, text = context.tr('Goes on in another mission');
    return MissionPill(
      semantics: '${context.tr(plan ? 'Chain' : 'Intent')}: $text',
      onTap: onTap,
      children: [
        Icon(Icons.arrow_outward, size: 16, color: c.textMuted),
        const SizedBox(width: 6),
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.textPrimary))),
      ],
    );
  }
}
