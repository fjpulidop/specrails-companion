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

/// Adds a criterion the person writes.
Future<void> addIntentCriterion(BuildContext context, WidgetRef ref, SpecKey to) => writeOnIntent(context, ref, to, (isWriting) async {
  final draft = await askSpecCriterion(context, title: context.tr('Add a criterion'), action: context.tr('Add it'), onWriting: isWriting);
  return draft == null || draft.text.isEmpty ? null : AddCriterion(draft.text, judgement: draft.judgement);
});

/// What will be true at the end: the list that agreeing leaves, one line each,
/// with what the recommended answers would write in it.
class IntentCriteria extends ConsumerWidget {
  final SpecKey to;
  final SpecRecord record;

  /// A small change: a list to read, more than to open.
  final bool plain;
  final bool readOnly;

  /// Where each part is, to take them there.
  final GlobalKey Function(String part) placeOf;
  const IntentCriteria({super.key, required this.to, required this.record, this.plain = false, this.readOnly = false, required this.placeOf});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = asAgreed(record);
    final seen = ref.watch(seenPartsProvider(to));
    return Column(key: const ValueKey('intent-criteria'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final item in list)
        KeyedSubtree(key: placeOf(criterionPart(item).key), child: CardLine(
          key: ValueKey('intent-criterion-${item.key}'),
          text: item.criterion.text,
          fresh: freshTogether(seen, criterionParts(item)),
          plain: plain,
          note: item.recommended != null
              ? context.tr('From the recommended answer')
              : record.reading?.after.contains(item.criterion.id) ?? false
              ? context.tr('Reworded after the last reading')
              : null,
          onOpened: () => ref.read(seenPartsProvider(to).notifier).see(criterionParts(item)),
          detail: (context) => _detail(context, ref, item),
        )),
      if (!readOnly && (!plain || list.isEmpty))
        Align(alignment: Alignment.centerLeft, child: CardQuiet(context.tr('Add a criterion'), key: const ValueKey('intent-add-criterion'), icon: Icons.add, onPressed: () => addIntentCriterion(context, ref, to))),
    ]);
  }

  Widget _detail(BuildContext context, WidgetRef ref, CardCriterion item) {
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
          SpecButton(context.tr('Change it'), key: ValueKey('intent-change-${criterion.id}'), onPressed: () => _change(context, ref, item)),
          SpecButton(context.tr('Remove'), key: ValueKey('intent-remove-${criterion.id}'), onPressed: () => changeIntent(context, ref, to, ChangeCriterion(criterion, remove: true))),
          CardSaid(criterion.id),
        ]),
    ]);
  }

  Future<void> _change(BuildContext context, WidgetRef ref, CardCriterion item) async {
    final criterion = item.criterion, how = criterion.shown ?? '';
    if (lockedText(context, criterion.text)) return;
    // What it says is in front of them as they write.
    ref.read(seenPartsProvider(to).notifier).see(criterionParts(item));
    await writeOnIntent(context, ref, to, (isWriting) async {
      final draft = await askSpecCriterion(
        context,
        title: context.trf('Criterion {id}', {'id': criterion.id}),
        text: criterion.text,
        judgement: criterion.judgement,
        // Written back without the places of the computer, it would lose them.
        shown: holdsRedaction(how) ? null : how,
        action: context.tr('Save'),
        onWriting: isWriting,
      );
      if (draft == null) return null;
      final text = draft.text == criterion.text ? null : draft.text, judgement = draft.judgement == criterion.judgement ? null : draft.judgement;
      final shown = draft.shown == null || draft.shown == how ? null : draft.shown;
      return text == null && judgement == null && shown == null ? null : ChangeCriterion(criterion, text: text, judgement: judgement, shown: shown);
    });
  }
}
