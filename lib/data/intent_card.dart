import 'mcp_client.dart';
import 'spec_models.dart';

// What the card of an Intent says, worked out from its record exactly as
// Desktop works it out: the same questions, the same choices, the same list of
// criteria. Nothing here asks for anything or changes anything.

/// A question of the Intent and its place in it, which is how it is answered.
typedef PlacedQuestion = ({int position, SpecQuestion question});

/// Questions nobody has touched.
List<SpecQuestion> untouchedQuestions(SpecRecord record) => [for (final q in record.openQuestions) if (!q.settled) q];

/// The option the agent would choose, when it recommends one.
QuestionOption? recommendedOption(SpecQuestion question) => question.options.where((o) => o.recommended).firstOrNull;

/// The option that stands: the one the person chose, or the recommended one
/// until they touch the question. -1 when none does.
int chosenOption(SpecQuestion question) => question.options.indexWhere((o) => question.answer == null ? !question.delegated && o.recommended : o.text == question.answer);

/// What stands as its answer, in words; null while there is none, and when whoever builds it decides.
String? standingAnswer(SpecQuestion question) => question.delegated ? null : question.answer ?? recommendedOption(question)?.text;

/// The person settled it, with an answer or by leaving it to the agent.
bool isSettledByThem(SpecQuestion question) => !question.byRecommendation && (question.answer != null || question.delegated && question.byPerson);

/// It was left to whoever builds it without asking the person.
bool isLeftToBuilder(SpecQuestion question) => question.delegated && !question.byPerson;

/// Nothing goes on until it is answered: nobody has, and nobody recommends an answer.
bool stopsAll(SpecQuestion question) => !question.settled && recommendedOption(question) == null;
List<PlacedQuestion> unansweredQuestions(SpecRecord record) => [
  for (final (position, question) in record.openQuestions.indexed)
    if (stopsAll(question)) (position: position, question: question),
];

/// The same question, whatever its case, its spaces and how it ends: the steps
/// of a plan that ask it share one answer, which Desktop writes in all of them.
bool isSameQuestion(String one, String other) => _plain(one) == _plain(other);
String _plain(String text) => text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').replaceFirst(RegExp(r'[\s.!?。？]+$'), '').trim();

/// Where a card shows each question of its Intent, or of every step of its
/// plan: with what is the person's to decide, or with what will be done if they
/// say nothing, when they had enough to decide without it. While the card is
/// open each stays where it was first shown, so that answering it never takes
/// it from under their finger. One that everything waits for is always theirs.
class QuestionPlaces {
  final _aside = <String, bool>{};

  ({List<PlacedQuestion> theirs, List<PlacedQuestion> aside}) of(SpecRecord record) {
    final theirs = <PlacedQuestion>[], aside = <PlacedQuestion>[];
    for (final (position, question) in record.openQuestions.indexed) {
      final key = '${record.id}:${question.question}';
      final beside = !stopsAll(question) && (_aside[key] ?? (isLeftToBuilder(question) || question.byRecommendation));
      _aside[key] = beside;
      (beside ? aside : theirs).add((position: position, question: question));
    }
    return (theirs: theirs, aside: aside);
  }
}

/// What agreeing settles of what was asked: everything but what was left to whoever builds it.
Iterable<SpecQuestion> _settledByAgreeing(SpecRecord record) => record.openQuestions.where((question) => !isLeftToBuilder(question));

/// Whether a step before it in the plan asks the same: one answer, given there, holds in both.
bool isAskedBefore(Iterable<SpecRecord> before, SpecQuestion question) => before.any((step) => step.openQuestions.any((other) => isSameQuestion(other.question, question.question)));

/// What the Intents of a plan after the one it [starts] with leave to the person, once each.
List<({SpecRecord record, SpecQuestion question})> askedLater(List<SpecRecord> steps, int? starts) => [
  for (final (index, step) in steps.indexed)
    if (step.id != starts && step.state == 'intent')
      for (final question in step.openQuestions)
        if (!isLeftToBuilder(question) && !question.byRecommendation && !isAskedBefore(steps.take(index), question)) (record: step, question: question),
];

/// What the agent decided while defining, and the person agrees to with the rest.
List<SpecDecision> definingDecisions(SpecRecord record) => [for (final d in record.decisions) if (d.defining) d];

/// A criterion as the person agrees to it. [recommended]: it is not written yet;
/// the recommended answer to that question, which nobody has touched, writes it or rewords the one that was there.
class CardCriterion {
  final SpecCriterion criterion;
  final String? recommended;

  /// What tells it from the others: its identifier, or its place in that answer while it has none.
  final String key;
  CardCriterion(this.criterion, {this.recommended, int place = 0}) : key = criterion.id.isEmpty ? '$recommended#$place' : criterion.id;
}

/// What an Intent says once it is agreed to.
typedef AgreedIntent = ({String outcome, String seeing, List<CardCriterion> criteria, List<SpecDecision> decisions});

/// The Intent as agreeing leaves it: what it says, with all that the
/// recommended answers nobody has touched change in it. It is what the person
/// says yes to, so it is what they are shown.
AgreedIntent asAgreed(SpecRecord record) => untouchedQuestions(record).fold(
  (outcome: record.outcome, seeing: record.seeing ?? '', criteria: [for (final c in record.activeCriteria) CardCriterion(c)], decisions: definingDecisions(record)),
  (agreed, question) => switch (recommendedOption(question)) {
    null => agreed,
    final option => _withAnswer(agreed, question.question, option),
  },
);

/// The same with one answer more: what it takes out, rewords, adds and says otherwise. What the person asked for never goes with it.
AgreedIntent _withAnswer(AgreedIntent agreed, String question, QuestionOption option) {
  final criteria = [for (final c in agreed.criteria) if (!option.drop.contains(c.criterion.id)) c];
  for (final (place, item) in option.criteria.indexed) {
    final at = item.id == null ? -1 : criteria.indexWhere((c) => c.criterion.id == item.id);
    // It is about a criterion that is gone, or the Intent already says it.
    if (item.id != null && at == -1 || criteria.any((c) => c.criterion.text == item.text)) continue;
    final was = at == -1 ? null : criteria[at].criterion;
    final written = CardCriterion(
      SpecCriterion(id: was?.id ?? '', text: item.text, judgement: item.judgement ?? was?.judgement ?? false, byAgent: true, shown: item.shown ?? was?.shown, before: was?.text),
      recommended: question,
      place: place,
    );
    at == -1 ? criteria.add(written) : criteria[at] = written;
  }
  return (outcome: option.outcome ?? agreed.outcome, seeing: option.seeing ?? agreed.seeing, criteria: criteria, decisions: [for (final d in agreed.decisions) if (d.askedByThem || !option.drop.contains(d.id)) d]);
}

/// The question whose standing answer makes a criterion say what it says, where
/// there is one: it is read there, so that whoever answers sees what comes of it.
String? answeredIn(SpecRecord record, CardCriterion item) =>
    item.recommended ?? record.openQuestions.where((question) => question.wrote.any((written) => written.id == item.criterion.id && written.text == item.criterion.text)).lastOrNull?.question;

/// What went with the answer that stands, or would go by agreeing to the recommended one, in words.
List<String> takenOut(SpecRecord record, SpecQuestion question) {
  if (question.settled) return question.took.texts;
  final drop = recommendedOption(question)?.drop ?? const [];
  return [
    for (final c in record.activeCriteria) if (drop.contains(c.id)) c.text,
    for (final d in definingDecisions(record)) if (!d.askedByThem && drop.contains(d.id)) d.text,
  ];
}

/// What the agent decided for them, that can be counted as its own: what it
/// took while defining and they agree to, and what they had enough to decide without.
int decidedForThem(SpecRecord record, List<PlacedQuestion> aside) => asAgreed(record).decisions.where((d) => !d.askedByThem).length + aside.length;

/// What it may collide with as it stands: said of the whole, and of what was
/// chosen or would be taken by agreeing.
List<String> carefulOf(SpecRecord record) => {
  ...record.careful,
  for (final question in record.openQuestions)
    if (chosenOption(question) case final at when at != -1) ?question.options[at].careful,
  for (final decision in record.decisions)
    if (decision.takenOtherwise) ?decision.otherwise!.careful,
}.toList();

/// What the agent did to a criterion building alone, after they agreed to the
/// rest: `added` or `changed`. Nobody has said yes to it. Null for any other.
String? sinceAgreed(SpecRecord record, String criterionId) {
  final applied = [for (final change in record.amendments) if (change.criterionId == criterionId && change.state == 'applied') change];
  if (!(applied.lastOrNull?.alone ?? false)) return null;
  return applied.any((change) => change.change == 'added' && change.alone) ? 'added' : 'changed';
}

/// Whether it was defined with what only the card shows. One from before that is shown as it always was.
bool saysMoreThanBefore(SpecRecord record) =>
    record.reading != null || record.found != null || record.seeing != null || record.careful.isNotEmpty || definingDecisions(record).isNotEmpty || record.openQuestions.any((q) => q.options.isNotEmpty) || record.criteria.any((c) => c.shown != null);

/// Nothing has been written in it yet.
bool intentIsBlank(SpecRecord record) => record.outcome.trim().isEmpty && record.problem.trim().isEmpty && record.activeCriteria.isEmpty && record.openQuestions.isEmpty;

/// Something of the card that the person reads: a name that stays when its words change, and the words.
typedef CardPart = ({String key, String text});

const outcomePart = 'outcome', seeingPart = 'seeing', completesPart = 'completes', laterPart = 'later', sketchPart = 'sketch';
CardPart questionPart(SpecQuestion question) => (key: 'question:${question.question}', text: [question.question, ?question.changes, for (final option in question.options) option.text].join('\n'));

/// What stands as the answer to a question. One the agent will choose is not the same as none.
CardPart answerPart(SpecQuestion question) => (key: 'answer:${question.question}', text: question.delegated ? '\n' : standingAnswer(question) ?? '');
CardPart criterionPart(CardCriterion criterion) => (key: 'criterion:${criterion.key}', text: criterion.criterion.text);

/// How a criterion will be shown.
CardPart shownPart(CardCriterion criterion) => (key: 'shown:${criterion.key}', text: criterion.criterion.shown ?? '');

/// Who judges it.
CardPart judgePart(CardCriterion criterion) => (key: 'judge:${criterion.key}', text: criterion.criterion.judgement ? 'person' : 'proof');
CardPart decisionPart(SpecDecision decision) => (key: 'decision:${decision.id}', text: decision.text);
CardPart carefulPart(String text) => (key: 'careful:$text', text: text);
bool isCareful(String part) => part.startsWith('careful:');

/// All that is said together of a question, and of a criterion. The first part names it.
List<CardPart> questionParts(SpecQuestion question) => [questionPart(question), answerPart(question)];
List<CardPart> criterionParts(CardCriterion criterion) => [criterionPart(criterion), shownPart(criterion), judgePart(criterion)];

/// Everything that can be read on the card, part by part, and what stands of
/// it: what the person has in front when they press, and what is said
/// afterwards to be new, or to say something else. What the reader left
/// marked, and what was left to whoever builds it, are not in it: agreeing
/// means the same with or without them.
List<CardPart> cardParts(SpecRecord record) {
  final agreed = asAgreed(record);
  return [
    for (final part in [
      (key: 'title', text: record.title),
      (key: outcomePart, text: agreed.outcome.trim()),
      for (final question in _settledByAgreeing(record)) ...questionParts(question),
      for (final criterion in agreed.criteria) ...criterionParts(criterion),
      (key: completesPart, text: record.completes ?? ''),
      (key: laterPart, text: record.later.join('\n')),
      for (final decision in agreed.decisions) decisionPart(decision),
      (key: seeingPart, text: agreed.seeing.trim()),
      (key: sketchPart, text: record.sketch?.hash ?? ''),
      (key: 'repositories', text: record.repositoryIds.join('\n')),
      (key: 'problem', text: record.problem.trim()),
      (key: 'outOfScope', text: record.outOfScope.join('\n')),
      (key: 'constraints', text: record.constraints.join('\n')),
      for (final text in carefulOf(record)) carefulPart(text),
    ])
      // A question without an answer, or a criterion without a way to show it, is something to read.
      if (part.text.isNotEmpty || saidAt(part.key) != part.key) part,
  ];
}

/// Where on the card a part is said: the answer of a question with it, and how a criterion is shown, and who judges it, with its words.
String saidAt(String part) => part.replaceFirst(RegExp('^answer:'), 'question:').replaceFirst(RegExp('^(shown|judge):'), 'criterion:');

/// What a part said when the person last had it in front, and what it had said before that.
typedef SeenPart = ({String text, String? before});

/// Whether something of the card appeared, or was reworded, since the person last had it in front.
enum Fresh { no, added, changed }

/// How [part] stands against what they had [seen]. Before they have seen any of it, it is simply what it says.
Fresh freshOf(Map<String, SeenPart> seen, CardPart part) {
  final known = seen[part.key];
  if (seen.isEmpty || known?.text == part.text) return Fresh.no;
  if (known != null) return part.key == laterPart && _isLeftOf(part.text, known.text) ? Fresh.no : Fresh.changed;
  // The same words under another name are not new: the recommended answer they had read, now chosen.
  final kind = part.key.split(':').first;
  return const {'criterion', 'shown', 'judge', 'decision'}.contains(kind) && seen.entries.any((other) => other.key.startsWith('$kind:') && other.value.text == part.text) ? Fresh.no : Fresh.added;
}

/// Of what comes after it, a line that went is a step of its plan by now: the ones that are left say what they said.
bool _isLeftOf(String text, String had) => had.split('\n').toSet().containsAll(text.split('\n'));

/// The same of [parts] that are said together: when only what is said of the first one is new, it is the first one that changed.
Fresh freshTogether(Map<String, SeenPart> seen, List<CardPart> parts) {
  final own = freshOf(seen, parts.first);
  return own == Fresh.no && freshest(seen, parts.skip(1)) != Fresh.no ? Fresh.changed : own;
}

/// What to say of several parts where only their name is said.
Fresh freshest(Map<String, SeenPart> seen, Iterable<CardPart> parts) {
  final each = {for (final part in parts) freshOf(seen, part)};
  return each.contains(Fresh.changed) ? Fresh.changed : each.contains(Fresh.added) ? Fresh.added : Fresh.no;
}

/// What [part] said before, as far as the person knows; null when it always said this.
String? beforeOf(Map<String, SeenPart> seen, CardPart part) {
  final known = seen[part.key];
  return known == null || known.text == part.text ? known?.before : known.text;
}

/// Whether a yes takes [part] with it. It takes nothing of what comes after: those lines may become steps of a plan
/// meanwhile, and it is the same yes.
bool isAgreedTo(CardPart part) => part.key != laterPart;

/// What a yes takes of [cardParts], by their name, to tell whether it still says the same.
typedef CardSays = Map<String, String>;
CardSays cardSays(SpecRecord record) => {for (final part in cardParts(record).where(isAgreedTo)) part.key: part.text};

/// Where the card says a criterion (see [criterionParts]).
Set<String> criterionSays(String key) => {'criterion:$key', 'shown:$key', 'judge:$key'};

/// The steps of a plan in their order: which ones there are, and which ones each goes after.
CardSays orderSays(List<int> steps) => {
  for (final (place, id) in steps.indexed) ...{'$id/': '', for (final before in steps.take(place)) '$id/>$before': ''},
};

/// The same steps in the order that [says].
List<int> orderIn(CardSays says) {
  final after = <int, int>{};
  for (final part in says.keys) {
    after.update(int.parse(part.split('/').first), (count) => count + 1, ifAbsent: () => 0);
  }
  return after.keys.toList()..sort((a, b) => after[a]!.compareTo(after[b]!));
}

/// The same for a whole plan: its order, and what the card of each of its Intents says.
CardSays planSays(List<SpecRecord> steps) {
  final order = orderSays([for (final step in steps) step.id]);
  return {
    for (final step in steps) ...{for (final place in order.keys) if (place.startsWith('${step.id}/')) place: '', for (final MapEntry(key: part, value: text) in cardSays(step).entries) '${step.id}/$part': text},
  };
}

bool saysTheSame(CardSays one, CardSays other) => firstNews(one, other) == null && firstNews(other, one) == null;

/// What keeps its words when its name changes: the recommended answer they had read writes, once it is chosen, the criterion it said.
final _renamed = RegExp(r'(\d+/)?(criterion|shown|judge|decision):');

/// The parts that [now] says and were not said [before], in their order.
Iterable<String> newsIn(CardSays now, CardSays before) => now.keys.where((key) {
  final text = now[key]!;
  if (before[key] == text) return false;
  final kind = before.containsKey(key) ? null : _renamed.matchAsPrefix(key)?.group(0);
  return kind == null || !before.entries.any((other) => other.value == text && other.key.startsWith(kind));
});

/// The first of them. Null: something may have been taken out of it, and the rest is as it was.
String? firstNews(CardSays now, CardSays before) => newsIn(now, before).firstOrNull;

/// What the person has in front when they press: what it says, and what the reader left marked (`<Spec>:<mark>`).
typedef InFront = ({CardSays says, Set<String> marks});
const nothingInFront = (says: <String, String>{}, marks: <String>{});

/// What one Intent shows them, or, of a [plan], all of its steps. While they are being [read], what is marked is not on the card.
InFront inFrontOf(List<SpecRecord> records, {required bool plan, required bool read}) => (
  says: plan ? planSays(records) : cardSays(records.single),
  marks: {if (read) for (final record in records) for (final mark in record.openMarks) '${record.id}:${mark.id}'},
);

/// Why Desktop did not do it, by its name (`changed-since`, `not-sufficient`,
/// `to-decide`…). A Desktop that keeps the name for itself starts the message with it.
String refusalOf(McpEnvelope env) =>
    env.backendCode ??
    RegExp(r'^(?:specrails_\w+\([^)]*\): )?([a-z]+(?:-[a-z]+)+): ').firstMatch(env.errorMessage ?? '')?.group(1) ??
    env.errorCode ??
    '';

/// What the person has to decide before what they agreed to can start.
class AgreeNeeds {
  /// Commands written on another computer and not accepted on this one, a
  /// spending limit that is used up, or the repositories it is built in.
  final bool commands, limit, repositories;

  /// No rail is free: how many work, of how many there are.
  final ({int running, int most})? place;
  const AgreeNeeds({this.commands = false, this.limit = false, this.repositories = false, this.place});

  factory AgreeNeeds.of(McpEnvelope env) {
    final raw = env.error['needs'], needs = raw is Map ? raw : {for (final need in raw is List ? raw : const []) need: true};
    bool some(Object? value) => value is Iterable ? value.isNotEmpty : value != null && value != false;
    final place = needs['place'];
    return AgreeNeeds(
      commands: some(needs['commands']),
      limit: some(needs['limit']),
      repositories: some(needs['repositories']),
      place: place is Map && place['running'] is num && place['most'] is num ? (running: (place['running'] as num).toInt(), most: (place['most'] as num).toInt()) : null,
    );
  }
}
