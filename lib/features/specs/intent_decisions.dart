import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/intent_card.dart';
import '../../data/intent_change.dart';
import '../../data/intent_providers.dart';
import '../../data/spec_models.dart';
import 'intent_acts.dart';
import 'intent_card_parts.dart';
import 'intent_criteria.dart' show TakenOut;
import 'intent_questions.dart';
import 'spec_ui.dart';

/// What the agent will do if nobody says otherwise. A line opens to say why,
/// and to have it another way: the one it offers, or one the person writes.
class IntentDecisions extends ConsumerWidget {
  final SpecKey to;
  final SpecRecord record;

  /// The questions that do not wait for them (see [QuestionPlaces]).
  final List<PlacedQuestion> aside;

  /// Which step of a plan they are of, where those of all of them are listed together.
  final String? step;
  final bool readOnly;

  /// Where each part is, to take them there.
  final GlobalKey Function(String part) placeOf;
  const IntentDecisions({super.key, required this.to, required this.record, required this.aside, this.step, this.readOnly = false, required this.placeOf});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seen = ref.watch(seenPartsProvider(to));
    return Column(key: const ValueKey('intent-decisions'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final decision in asAgreed(record).decisions)
        KeyedSubtree(key: placeOf(decisionPart(decision).key), child: CardLine(
          key: ValueKey('intent-decision-${decision.id}'),
          text: decision.text,
          step: step,
          // What they asked for themselves is nothing new to them.
          fresh: decision.askedByThem ? Fresh.no : freshOf(seen, decisionPart(decision)),
          note: decision.askedByThem ? context.tr('As you asked') : null,
          onOpened: () => ref.read(seenPartsProvider(to).notifier).see([decisionPart(decision)]),
          detail: (context) => _decision(context, ref, decision, beforeOf(ref.read(seenPartsProvider(to)), decisionPart(decision))),
        )),
      // They had enough to decide without these, and they can still say.
      for (final placed in aside)
        () {
          final question = placed.question, answer = standingAnswer(question), part = questionPart(question);
          return KeyedSubtree(key: placeOf(part.key), child: CardLine(
            key: ValueKey('intent-aside-${placed.position}'),
            text: [question.question, ?answer].join(' '),
            step: step,
            fresh: isLeftToBuilder(question) ? Fresh.no : freshTogether(seen, questionParts(question)),
            note: answer == null ? context.tr('I will decide it as I build') : null,
            onOpened: () => ref.read(seenPartsProvider(to).notifier).see(questionParts(question)),
            detail: (context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final said in [
                if (question.changes case final changes?) CardSaid(changes),
                ?saidBefore(context, beforeOf(ref.read(seenPartsProvider(to)), answerPart(question)), now: answerPart(question).text),
              ])
                Padding(padding: EdgeInsets.only(bottom: readOnly ? 0 : 8), child: said),
              if (!readOnly) IntentAnswers(to: to, placed: placed),
            ]),
          ));
        }(),
    ]);
  }

  Widget _decision(BuildContext context, WidgetRef ref, SpecDecision decision, String? before) {
    final turned = decision.turned, other = decision.otherwise;
    return CardDetail(children: [
      if (turned != null && decision.took.texts.isNotEmpty) TakenOut(decision.took.texts),
      if (turned != null) CardSaid(context.trf('It was: {text}', {'text': turned})) else if (decision.reason.isNotEmpty) CardSaid(context.trf('Why: {text}', {'text': decision.reason})),
      if (turned == null) ?saidBefore(context, before, now: decision.text),
      if (!readOnly) ...[
        if (turned == null && other != null)
          SpecButton(
            [context.trf('Instead: {text}', {'text': other.text}), if (other.careful != null) context.trf('Careful: {text}', {'text': other.careful!})].join('\n'),
            key: ValueKey('intent-turn-${decision.id}'),
            whole: true,
            onPressed: () => changeIntent(context, ref, to, TurnDecision(decision)),
          ),
        CardActions(children: [
          if (turned != null) SpecButton(context.tr('Leave it as it was'), key: ValueKey('intent-back-${decision.id}'), onPressed: () => changeIntent(context, ref, to, TurnDecision(decision, back: true))),
          CardQuiet(context.tr('Something else…'), key: ValueKey('intent-instead-${decision.id}'), onPressed: () => _instead(context, ref, decision)),
        ]),
      ],
    ]);
  }

  Future<void> _instead(BuildContext context, WidgetRef ref, SpecDecision decision) {
    ref.read(seenPartsProvider(to).notifier).see([decisionPart(decision)]);
    return writeOnIntent<String>(
      context,
      ref,
      to,
      (onWriting) => askSpecText(context, title: decision.text, hint: context.tr('What you want instead'), action: context.tr('Save'), onWriting: onWriting),
      (text) => text.isEmpty ? null : TurnDecision(decision, instead: text),
    );
  }
}
