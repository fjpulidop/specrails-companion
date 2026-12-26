import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/intent_card.dart' show carefulOf, sinceAgreed;
import '../../data/intent_providers.dart' show SpecKey;
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import 'intent_acts.dart';
import 'intent_card_parts.dart';
import 'intent_folds.dart';
import 'intent_plan.dart' show isPlanUndoable;
import 'intent_sketch.dart';
import 'spec_actions.dart';
import 'spec_build_gesture.dart';
import 'spec_ui.dart';

/// What they agreed to besides its text and its criteria: how they will see it, and what to be careful with.
List<Widget> specAgreedOn(BuildContext context, SpecKey to, SpecRecord record) {
  final style = TextStyle(fontSize: 15, height: 1.4, color: context.colors.textPrimary);
  return [
    if (record.seeing case final seeing?) Padding(key: const ValueKey('spec-seeing'), padding: const EdgeInsets.only(top: 12), child: ReadApart(child: Text(context.trf('How you will see it: {how}', {'how': seeing}), style: style))),
    if (record.sketch case final sketch?) Padding(padding: const EdgeInsets.only(top: 12), child: IntentSketch(to: to, sketch: sketch)),
    if (carefulOf(record).isNotEmpty) const SizedBox(height: 6),
    for (final text in carefulOf(record)) CarefulLine(text),
  ];
}

/// What the agent did to a criterion building alone, after they agreed to the rest.
String? sinceAgreedText(BuildContext context, SpecRecord record, String criterionId) => switch (sinceAgreed(record, criterionId)) {
  'added' => context.tr('The agent added it after you agreed'),
  'changed' => context.tr('The agent reworded it after you agreed'),
  _ => null,
};

/// How each question was settled, and by whom.
List<Widget> specAnswers(BuildContext context, SpecRecord record) => [
  for (final (index, question) in record.openQuestions.indexed)
    if (question.settled)
      SpecLine(
        key: ValueKey('spec-answer-$index'),
        icon: Icons.question_answer_outlined,
        text: [question.question, ?question.answer].join(' '),
        under: [
          context.tr(question.delegated ? 'Left to the agent' : question.byRecommendation ? 'The recommended answer' : 'You answered'),
          if (question.said != null) context.trf('You said: “{words}”', {'words': question.said!}),
        ],
      ),
];

/// Why it was decided, by whom, and what it was before the person wanted something else. Of one that another took the
/// place of, only which: the rest is said there.
List<String> decisionWords(BuildContext context, SpecDecision decision) => decision.replacedBy != null
    ? [context.trf('replaced by {id}', {'id': decision.replacedBy!})]
    : [
        if (decision.turned case final was?) context.trf('It was: {text}', {'text': was}) else if (decision.reason.isNotEmpty) decision.reason,
        if (decision.said != null) context.trf('You said: “{words}”', {'words': decision.said!}),
        [
          context.tr(decision.turned != null ? 'As you asked' : decision.byAgent ? 'the agent' : 'you'),
          if (decision.outsideSpec) context.tr('repair outside the Spec'),
          ?insteadOf(context, decision.replaces),
          if (decision.beforePublishing) context.tr(decision.filledIn ? 'filled in' : 'still empty: you fill it in'),
        ].join(' · '),
      ];

/// The decisions that something took the place of. Null: none.
String? insteadOf(BuildContext context, List<String> decisions) => decisions.isEmpty ? null : context.trf('instead of {ids}', {'ids': decisions.join(', ')});

/// What was found in the project while it was defined, and what Auto Check settled without the person.
List<Widget> specFolds(BuildContext context, SpecKey to, SpecRecord record) => [
  if (record.found case final found? when !found.isEmpty) CardLine(key: const ValueKey('spec-fold-found'), text: context.tr('What was found in the project'), quiet: true, detail: (_) => IntentFound(found)),
  if (record.marks.isNotEmpty) CardLine(key: const ValueKey('spec-fold-check'), text: checkWords(context, record), quiet: true, detail: (_) => IntentMarks(to: to, record: record, readOnly: true)),
];

/// What there is to say of the moment they agreed to it: that it can still be
/// taken back, in which words it was when it was talking, and why its build
/// could not start.
class SpecAgreedLines extends ConsumerWidget {
  final SpecKey to;
  final SpecStanding standing;

  /// The mission it was opened from, and the way to another one.
  final String? missionId;
  final ValueChanged<String>? onOpenMission;
  const SpecAgreedLines({super.key, required this.to, required this.standing, this.missionId, this.onOpenMission});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = standing.record, agreed = record.agreed;
    // "Save it for later" says nothing of the building they asked for afterwards.
    final said = agreed?.then == 'save' && record.state != 'saved' ? null : agreed?.said;
    // A yes to a whole plan is taken back whole, on its chain.
    final plan = chainOfSpec(ref.watch(specChainsProvider(to.pid)).value ?? const [], to.id);
    final undo = standing.undoable && standing.elsewhere == null && ref.watch(canSpecProvider('undo')) && (plan == null || !isPlanUndoable(ref, to.pid, plan));
    // Where it can be built, what there is to press says it.
    final failed = record.state == 'saved' && !isBuiltFromHere(context, ref, to, standing) && !isSolved(standing) ? record.notStarted : null;
    if (said == null && !undo && failed == null) return const SizedBox.shrink();
    return Column(key: const ValueKey('spec-agreed'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (said != null) Padding(padding: const EdgeInsets.only(top: 4), child: CardSaid(context.trf('You said: “{words}”', {'words': said}))),
      if (failed != null) SpecLine(key: const ValueKey('spec-not-started'), icon: Icons.warning_amber_rounded, color: context.colors.warning, text: context.trf('It is saved, but it could not start: {reason}', {'reason': notStartedText(context, failed)})),
      if (undo) Transform.translate(offset: const Offset(-8, 0), child: CardQuiet(context.tr('Undo'), key: const ValueKey('spec-undo'), icon: Icons.undo, onPressed: () => takeBackYes(context, ref, to, (repo) => repo.undo(to.pid, to.id), missionId: missionId, onOpenMission: onOpenMission))),
    ]);
  }
}
