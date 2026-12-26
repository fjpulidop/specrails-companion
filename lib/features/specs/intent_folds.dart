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
import 'spec_words.dart';

/// How an Auto Check that is over ended. Null while it goes on.
String? autoCheckEnd(BuildContext context, SpecAutoCheck run) => run.running
    ? null
    : run.state == 'saved'
    ? context.tr('It settled everything and saved the Spec.')
    : switch (run.reason) {
        'passes' => context.trf('It stopped after {count} passes: the reader still had suggestions. Settle them yourself or run it again.', {'count': run.maxPasses}),
        'person' => context.tr('You stopped it. What it had settled stays.'),
        'edited' => context.tr('It stopped because the Intent was edited. What it had settled stays.'),
        'interrupted' => context.tr('It was interrupted when Specrails closed. Run it again to go on.'),
        'specrails' => context.tr('It stopped because Specrails could not read the Intent. Nothing you did caused it.'),
        _ => context.tr('It stopped: what is still marked is yours to settle.'),
      };

/// Something of the card that does not have to be read before agreeing: one line until somebody opens it.
/// [part]: the words of the Intent it holds, when it holds some.
typedef CardFold = ({String name, String label, CardPart? part, WidgetBuilder body});
const foldedParts = {'problem', 'outOfScope', 'constraints'};

/// Whether Auto Check has something to tell: marks are for when its reading is over.
bool _wasRead(SpecRecord record, IntentView? view) =>
    view?.stage != 'checking' && !(record.autoCheck?.running ?? false) && (record.marks.isNotEmpty || record.autoCheck != null || record.read && record.reading?.state == 'done');

String checkWords(BuildContext context, SpecRecord record) {
  final left = record.openMarks.length, settled = record.marks.length - left;
  if (left > 0) return countWords(context, left, 'Auto Check: one thing it would still change', 'Auto Check: {count} things it would still change');
  return settled > 0 ? countWords(context, settled, 'Auto Check: one thing settled', 'Auto Check: {count} things settled') : context.tr('Auto Check: nothing to change');
}

/// The folds of [record], in their order: only the ones that hold something.
List<CardFold> intentFolds(BuildContext context, WidgetRef ref, SpecKey to, SpecStanding standing, {bool readOnly = false}) {
  final record = standing.record;
  CardFold words(CardPart part, String label, List<String> items, VoidCallback onEdit) => (
    name: part.key,
    label: label,
    part: part,
    body: (context) {
      return CardDetail(children: [
        for (final item in items) CardSaid(item, strong: true),
        ?saidBefore(context, beforeOf(ref.read(seenPartsProvider(to)), part), now: part.text),
        if (!readOnly) CardQuiet(context.tr('Edit'), key: ValueKey('intent-edit-${part.key}'), icon: Icons.edit_outlined, onPressed: onEdit),
      ]);
    },
  );
  final problem = context.tr('Problem'), leftOut = context.tr('What I leave out'), respected = context.tr('What has to be respected');
  return [
    for (final part in cardParts(record))
      ...switch (part.key) {
        'problem' => [words(part, problem, [record.problem], () => editIntentText(context, ref, to, field: 'problem', title: problem, current: record.problem))],
        'outOfScope' => [words(part, leftOut, record.outOfScope, () => editIntentLines(context, ref, to, field: 'outOfScope', title: leftOut, current: record.outOfScope))],
        'constraints' => [words(part, respected, record.constraints, () => editIntentLines(context, ref, to, field: 'constraints', title: respected, current: record.constraints))],
        _ => const <CardFold>[],
      },
    if (record.found case final found? when !found.isEmpty) (name: 'found', label: context.tr('What I found'), part: null, body: (context) => IntentFound(found)),
    if (_wasRead(record, standing.summary.intent)) (name: 'check', label: checkWords(context, record), part: null, body: (context) => IntentMarks(to: to, record: record, readOnly: readOnly)),
  ];
}

/// Where the work starts and how it works today, as the agent that defined it saw it.
class IntentFound extends StatelessWidget {
  final SpecFound found;
  const IntentFound(this.found, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final mono = TextStyle(fontSize: 13, height: 1.4, color: c.textPrimary, fontFamily: monoFont, fontFamilyFallback: monoFallback);
    Widget part(String title, List<Widget> body) => MergeSemantics(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr(title), style: TextStyle(fontSize: 13, height: 1.4, color: c.textMuted)),
        ...body,
      ]),
    );
    return CardDetail(children: [
      if (found.today case final today?) part('How it works today', [CardSaid(today, strong: true)]),
      if (found.places.isNotEmpty)
        part('Where the work is', [
          for (final place in found.places)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text([place.path, ?place.symbol].join(' · '), style: mono),
                if (place.why.isNotEmpty) CardSaid(place.why),
              ]),
            ),
        ]),
      if (found.reuse.isNotEmpty) part('Already there to use', [for (final item in found.reuse) CardSaid(item, strong: true)]),
      if (found.commands.isNotEmpty) part('How it is checked', [for (final item in found.commands) Text(item, style: mono)]),
      if (found.discarded.isNotEmpty) part('Looked at and ruled out', [for (final item in found.discarded) CardSaid(item, strong: true)]),
    ]);
  }
}

/// What Auto Check marked, how each was settled, and what it would still change.
class IntentMarks extends ConsumerWidget {
  final SpecKey to;
  final SpecRecord record;
  final bool readOnly;
  const IntentMarks({super.key, required this.to, required this.record, this.readOnly = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asked = ref.watch(intentActsProvider(to).select((acts) => acts.asked));
    final marks = [...record.openMarks, for (final mark in record.marks) if (!mark.open) mark];
    final ended = record.autoCheck == null ? null : autoCheckEnd(context, record.autoCheck!);
    return CardDetail(gap: 14, children: [
      CardSaid(context.tr('Auto Check is a second reader that has not seen your conversation. It marks what is vague or missing before anything is built.')),
      if (marks.isEmpty && ended == null) CardSaid(context.tr('It read the whole Intent and would change nothing.'), strong: true),
      for (final mark in marks) mark.open ? _open(context, ref, mark, asked.contains(mark.id)) : _settled(context, mark),
      if (ended != null) CardSaid(ended),
    ]);
  }

  Widget _settled(BuildContext context, ReaderMark mark) => Column(
    key: ValueKey('intent-mark-${mark.id}'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [CardSaid(mark.text, strong: true), CardSaid(settledWords(context, record, mark))],
  );

  Widget _open(BuildContext context, WidgetRef ref, ReaderMark mark, bool asked) {
    final on = record.activeCriteria.where((criterion) => criterion.id == mark.criterionId).firstOrNull;
    final suggestion = mark.suggestion;
    // Taken as it is, without the places the phone does not see, it would write the criterion without them.
    final usable = suggestion != null && !holdsRedaction(suggestion);
    return Column(key: ValueKey('intent-mark-${mark.id}'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      CardSaid(mark.text, strong: true),
      if (on != null) CardSaid(context.trf('About: {text}', {'text': on.text})),
      if (suggestion != null) CardSaid(context.trf('It suggests: {text}', {'text': suggestion})),
      if (!readOnly)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: CardActions(children: [
            if (usable)
              SpecButton(context.tr('Use it'), key: ValueKey('intent-use-${mark.id}'), onPressed: () => changeIntent(context, ref, to, on != null ? ChangeCriterion(on, text: suggestion, answers: [mark.id]) : AddCriterion(suggestion, answers: [mark.id]))),
            SpecButton(context.tr('It is fine as it is'), key: ValueKey('intent-fine-${mark.id}'), onPressed: () => actOnIntent(context, ref, to, (repo) => repo.dismiss(to.pid, to.id, mark.id))),
            if (record.conversationId != null)
              asked
                  ? CardSaid(context.tr('Sent to the agent'))
                  : CardQuiet(context.tr('Let the agent sort it out'), key: ValueKey('intent-sort-${mark.id}'), onPressed: () => askTheAgent(context, ref, to, mark: mark.id)),
          ]),
        ),
    ]);
  }
}

/// How a mark was settled, and where the answer was.
String settledWords(BuildContext context, SpecRecord record, ReaderMark mark) {
  if (mark.settledBy == 'builder') return context.tr('The agent decides it as it builds, and says why');
  if (mark.settled case final text?) return mark.where == null || mark.where == 'conversation' ? text : '$text (${mark.where})';
  final by = record.criteria.where((item) => item.id == mark.answeredBy).firstOrNull?.text ?? record.decisions.where((item) => item.id == mark.answeredBy).firstOrNull?.text;
  if (by != null) return context.trf('Settled with: {text}', {'text': by});
  return context.tr(mark.settledBy == 'person' ? 'You left it as it is' : 'Settled by changing the Intent');
}
