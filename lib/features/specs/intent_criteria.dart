import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/intent_card.dart';
import '../../data/intent_change.dart';
import '../../data/intent_providers.dart';
import '../../data/spec_models.dart';
import 'intent_acts.dart';
import 'intent_card_parts.dart';
import 'spec_ui.dart';
import 'spec_words.dart' show countWords;

/// Adds a criterion the person writes.
Future<void> addIntentCriterion(BuildContext context, WidgetRef ref, SpecKey to) => writeOnIntent<CriterionDraft>(
  context,
  ref,
  to,
  (onWriting) => askSpecCriterion(context, title: context.tr('Add a criterion'), action: context.tr('Add it'), onWriting: onWriting),
  (draft) => draft.text.isEmpty ? null : AddCriterion(draft.text, judgement: draft.judgement),
);

/// What will be true at the end: the list that agreeing leaves, one line each.
/// What an answer makes of it is right under its question (see [ComesOfIt]).
class IntentCriteria extends StatelessWidget {
  final SpecKey to;
  final SpecRecord record;

  /// The questions that show under them what their answers write.
  final List<PlacedQuestion> answered;

  /// A small change: a list to read, more than to open.
  final bool plain;
  final bool readOnly;

  /// Where each part is, to take them there.
  final GlobalKey Function(String part) placeOf;
  const IntentCriteria({super.key, required this.to, required this.record, this.answered = const [], this.plain = false, this.readOnly = false, required this.placeOf});

  /// Those that no question of [answered] shows under it.
  static List<CardCriterion> of(SpecRecord record, List<PlacedQuestion> answered) => [
    for (final item in asAgreed(record).criteria)
      if (answeredIn(record, item) case final by when by == null || !answered.any((placed) => placed.question.question == by)) item,
  ];

  @override
  Widget build(BuildContext context) {
    final list = of(record, answered);
    return Column(key: const ValueKey('intent-criteria'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final item in list)
        IntentCriterion(
          key: placeOf(criterionPart(item).key),
          to: to,
          record: record,
          item: item,
          note: item.recommended == null ? null : context.tr('From the recommended answer'),
          plain: plain,
          readOnly: readOnly,
        ),
      if (!readOnly && (!plain || list.isEmpty)) _Add(to),
    ]);
  }
}

class _Add extends ConsumerWidget {
  final SpecKey to;
  const _Add(this.to);

  @override
  Widget build(BuildContext context, WidgetRef ref) => CardAdd(context.tr('Add a criterion'), key: const ValueKey('intent-add-criterion'), onPressed: () => addIntentCriterion(context, ref, to));
}

/// What the answer that stands makes of the Intent, under its question: the criteria it writes or says otherwise, and
/// what goes with it.
class ComesOfIt extends StatelessWidget {
  final SpecKey to;
  final SpecRecord record;
  final SpecQuestion question;
  final bool readOnly;
  final GlobalKey Function(String part) placeOf;
  const ComesOfIt({super.key, required this.to, required this.record, required this.question, this.readOnly = false, required this.placeOf});

  @override
  Widget build(BuildContext context) {
    final written = [for (final item in asAgreed(record).criteria) if (answeredIn(record, item) == question.question) item], gone = takenOut(record, question);
    if (written.isEmpty && gone.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final item in written) IntentCriterion(key: placeOf(criterionPart(item).key), to: to, record: record, item: item, plain: true, readOnly: readOnly),
        TakenOut(gone),
      ]),
    );
  }
}

/// What goes with a choice: in words when it is one thing, and how many until they open it when they are more.
class TakenOut extends StatelessWidget {
  final List<String> texts;
  const TakenOut(this.texts, {super.key});

  @override
  Widget build(BuildContext context) => switch (texts) {
    [] => const SizedBox.shrink(),
    [final text] => Padding(key: const ValueKey('intent-taken-out'), padding: const EdgeInsets.symmetric(vertical: 4), child: CardSaid(context.trf('This takes out: {text}', {'text': text}))),
    _ => CardLine(
      key: const ValueKey('intent-taken-out'),
      text: countWords(context, texts.length, 'This takes out {count} thing', 'This takes out {count} things'),
      quiet: true,
      detail: (_) => CardDetail(children: [for (final text in texts) CardSaid(text)]),
    ),
  };
}

/// One criterion of the card, that opens to say how it will be shown and what it said before, and to be changed.
class IntentCriterion extends ConsumerWidget {
  final SpecKey to;
  final SpecRecord record;
  final CardCriterion item;

  /// Something else to know of it without opening it.
  final String? note;
  final bool plain, readOnly;
  const IntentCriterion({super.key, required this.to, required this.record, required this.item, this.note, this.plain = false, this.readOnly = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) => CardLine(
    key: ValueKey('intent-criterion-${item.key}'),
    text: item.criterion.text,
    fresh: freshTogether(ref.watch(seenPartsProvider(to)), criterionParts(item)),
    plain: plain,
    note: note ?? (item.recommended == null && (record.reading?.after.contains(item.criterion.id) ?? false) ? context.tr('Reworded after the last reading') : null),
    onOpened: () => ref.read(seenPartsProvider(to).notifier).see(criterionParts(item)),
    detail: (context) => _detail(context, ref),
  );

  Widget _detail(BuildContext context, WidgetRef ref) {
    final criterion = item.criterion, seen = ref.read(seenPartsProvider(to)), shown = shownPart(item), judge = judgePart(item);
    final shownBefore = beforeOf(seen, shown);
    String isShown(String how) => context.trf('How it is shown: {how}', {'how': how});
    // Not in the Intent yet: it changes with the answer that writes it.
    final editable = !readOnly && item.recommended == null;
    return CardDetail(children: [
      ?saidBefore(context, beforeOf(seen, criterionPart(item)) ?? criterion.before, now: criterion.text),
      if (criterion.shown case final how?) CardSaid(isShown(how), fresh: shownBefore == '' ? Fresh.added : Fresh.no),
      // Where nothing says now how it is shown, this does.
      ?saidBefore(context, shownBefore, now: shown.text, reads: criterion.shown == null ? isShown : null),
      if (criterion.judgement) CardSaid(context.tr('For you to judge')),
      ?saidBefore(context, beforeOf(seen, judge), now: judge.text, reads: (who) => context.tr(who == 'person' ? 'For you to judge' : 'Can be checked')),
      if (editable)
        CardActions(children: [
          SpecButton(context.tr('Change it'), key: ValueKey('intent-change-${criterion.id}'), onPressed: () => _change(context, ref)),
          SpecButton(context.tr('Remove'), key: ValueKey('intent-remove-${criterion.id}'), onPressed: () => changeIntent(context, ref, to, ChangeCriterion(criterion, remove: true))),
          CardSaid(criterion.id),
        ]),
    ]);
  }

  Future<void> _change(BuildContext context, WidgetRef ref) async {
    final criterion = item.criterion, how = criterion.shown ?? '';
    if (lockedText(context, criterion.text)) return;
    // What it says is in front of them as they write.
    ref.read(seenPartsProvider(to).notifier).see(criterionParts(item));
    await writeOnIntent<CriterionDraft>(
      context,
      ref,
      to,
      (onWriting) => askSpecCriterion(
        context,
        title: context.trf('Criterion {id}', {'id': criterion.id}),
        text: criterion.text,
        judgement: criterion.judgement,
        // Written back without the places of the computer, it would lose them.
        shown: holdsRedaction(how) ? null : how,
        action: context.tr('Save'),
        onWriting: onWriting,
      ),
      (draft) {
        final text = draft.text == criterion.text ? null : draft.text, judgement = draft.judgement == criterion.judgement ? null : draft.judgement;
        final shown = draft.shown == null || draft.shown == how ? null : draft.shown;
        return text == null && judgement == null && shown == null ? null : ChangeCriterion(criterion, text: text, judgement: judgement, shown: shown);
      },
    );
  }
}
