import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/intent_card.dart';
import '../../data/intent_change.dart';
import '../../data/intent_providers.dart';
import '../../data/spec_models.dart';
import 'intent_acts.dart';
import 'intent_card_parts.dart';
import 'spec_ui.dart';

/// One thing only the person can decide: always open, with its answers under it.
class IntentQuestion extends ConsumerWidget {
  final SpecKey to;
  final PlacedQuestion placed;

  /// Nothing goes on until this one is answered.
  final bool first;

  /// Which step of a plan asks it, where the questions of several are listed together.
  final String? step;

  /// It is only read here.
  final bool readOnly;

  /// What the answer that stands makes of the Intent (see `ComesOfIt`), under the answers.
  final Widget? comes;
  const IntentQuestion({super.key, required this.to, required this.placed, this.first = false, this.step, this.readOnly = false, this.comes});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, question = placed.question, seen = ref.watch(seenPartsProvider(to));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        header: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (first && !readOnly) Text(context.tr('Answer this first'), style: TextStyle(fontSize: 13, height: 1.35, fontWeight: FontWeight.w600, color: c.primary)),
          Text.rich(
            TextSpan(text: question.question, children: [?stepSpan(context, step), ?freshSpan(context, freshTogether(seen, questionParts(question)))]),
            style: TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w600, color: c.textPrimary),
          ),
        ]),
      ),
      for (final said in [if (question.changes case final changes?) CardSaid(changes), ?sinceRead(context, seen, answerPart(question))]) Padding(padding: const EdgeInsets.only(top: 3), child: said),
      const SizedBox(height: 8),
      IntentAnswers(to: to, placed: placed, readOnly: readOnly),
      ?comes,
    ]);
  }
}

/// The answers to a question, as choices: the ones it offers, one of their own,
/// or whatever the agent decides. The one that stands if they agree without
/// touching it is marked already.
class IntentAnswers extends ConsumerWidget {
  final SpecKey to;
  final PlacedQuestion placed;
  final bool readOnly;
  const IntentAnswers({super.key, required this.to, required this.placed, this.readOnly = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:position, :question) = placed;
    // What they have just pressed is shown pressed while it goes out.
    final going = ref.watch(intentActsProvider(to).select((acts) => acts.changes.whereType<SettleQuestion>().where((change) => change.question.question == question.question).lastOrNull));
    final reopened = going != null && going.option == null && going.answer == null && !going.delegated;
    final int chosen;
    if (going == null || reopened) {
      chosen = reopened ? question.options.indexWhere((option) => option.recommended) : chosenOption(question);
    } else {
      chosen = going.optionIn(question);
    }
    final theirs = going == null ? isSettledByThem(question) : !reopened;
    final delegated = going == null ? question.delegated : going.delegated;
    final own = going == null ? (question.answer != null && chosen == -1 ? question.answer : null) : going.answer;

    void see() => ref.read(seenPartsProvider(to).notifier).see(questionParts(question));
    void settle({int? option, bool delegated = false}) {
      see();
      changeIntent(context, ref, to, SettleQuestion(position, question, option: option, delegated: delegated));
    }

    Future<void> write() {
      see();
      return writeOnIntent<String>(
        context,
        ref,
        to,
        (onWriting) => askSpecText(context, title: question.question, initial: own != null && !holdsRedaction(own) ? own : '', hint: context.tr('Your answer'), action: context.tr('Save'), onWriting: onWriting),
        (text) => text.isEmpty || text == own ? null : SettleQuestion(position, question, answer: text),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (readOnly && question.options.isEmpty)
        CardSaid(question.answer ?? context.tr(question.delegated ? letTheAgentDecide : 'It is waiting for an answer.'), strong: true)
      else
        ChoiceGroup(label: question.question, children: [
          for (final (index, option) in question.options.indexed)
            ChoiceRow(
              key: ValueKey('intent-option-$position-$index'),
              text: option.text,
              tag: option.recommended ? context.tr('Recommended') : null,
              under: option.careful == null ? null : context.trf('Careful: {text}', {'text': option.careful!}),
              chosen: chosen == index,
              theirs: theirs && chosen == index,
              divided: index > 0,
              // Pressed again, their choice is taken back.
              onTap: readOnly ? null : () => theirs && chosen == index ? settle() : settle(option: index),
            ),
          if (!readOnly || own != null)
            ChoiceRow(
              key: ValueKey('intent-other-$position'),
              text: own ?? context.tr(question.options.isEmpty ? 'Answer' : 'Something else…'),
              icon: question.options.isEmpty && own == null ? Icons.edit_outlined : null,
              chosen: own != null,
              theirs: own != null,
              divided: question.options.isNotEmpty,
              onTap: readOnly ? null : write,
            ),
          if (!readOnly || delegated)
            ChoiceRow(
              key: ValueKey('intent-delegate-$position'),
              text: context.tr(letTheAgentDecide),
              chosen: delegated,
              theirs: theirs && delegated,
              divided: true,
              onTap: readOnly ? null : () => theirs && delegated ? settle() : settle(delegated: true),
            ),
        ]),
      if (own != null && !readOnly)
        Align(alignment: Alignment.centerLeft, child: CardQuiet(context.tr('Take my answer back'), key: ValueKey('intent-reopen-$position'), icon: Icons.undo, onPressed: settle)),
    ]);
  }
}

const letTheAgentDecide = 'Let the agent decide';
