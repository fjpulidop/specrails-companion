import 'intent_card.dart';
import 'mcp_client.dart';
import 'spec_models.dart';
import 'spec_repository.dart';

/// Words the person typed, and what they were about when that was something the agent wrote.
typedef TypedWords = ({String about, String text});

/// One thing the person changes on the card of an Intent, by what it is about,
/// so that it can still find its place when the Intent moved while they were at it.
sealed class IntentChange {
  const IntentChange();

  Future<McpEnvelope> send(SpecRepository repo, String pid, int id);

  /// The parts of the card that are the change itself, as [record] stands: before it, or after it.
  Set<String> parts(SpecRecord record);

  /// The criteria that come with it, as [record] stands: an answer, or a
  /// decision turned over, also writes criteria, or leaves them as they were.
  Iterable<WrittenCriterion> brings(SpecRecord record) => const [];

  /// What they typed, when they typed something.
  TypedWords? get words => null;

  /// The same change where that is in [now]. Null when it is not there any more, or was there already.
  IntentChange? movedTo(SpecRecord now) => null;
}

/// Answers a question: with an option, in their own words, leaving it to the agent, or opening it again.
class SettleQuestion extends IntentChange {
  final int position;
  final SpecQuestion question;
  final int? option;
  final String? answer;
  final bool delegated;
  const SettleQuestion(this.position, this.question, {this.option, this.answer, this.delegated = false});

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.settle(pid, id, position, asked: question.question, option: option, answer: answer, delegated: delegated);

  SpecQuestion? _asked(SpecRecord record) => record.openQuestions.where((q) => q.question == question.question).firstOrNull;

  /// Its answer, and the danger it may say.
  @override
  Set<String> parts(SpecRecord record) {
    final asked = _asked(record), at = asked == null ? -1 : chosenOption(asked);
    return {
      if (asked != null) answerPart(asked).key,
      if (at != -1 && asked!.options[at].careful != null) carefulPart(asked.options[at].careful!).key,
    };
  }

  @override
  Iterable<WrittenCriterion> brings(SpecRecord record) => [
    ...?_asked(record)?.wrote,
    for (final item in asAgreed(record))
      if (item.recommended == question.question) (id: item.key, text: item.criterion.text, before: item.criterion.before),
  ];

  @override
  TypedWords? get words => answer == null ? null : (about: question.question, text: answer!);

  @override
  IntentChange? movedTo(SpecRecord now) {
    final at = now.openQuestions.indexWhere((q) => q.question == question.question);
    return at == -1 || at == position ? null : SettleQuestion(at, now.openQuestions[at], option: option, answer: answer, delegated: delegated);
  }
}

/// Turns a decision over: the other way it offers, one in their own words, or back to what the agent had decided.
class TurnDecision extends IntentChange {
  final SpecDecision decision;
  final String? instead;
  final bool back;
  const TurnDecision(this.decision, {this.instead, this.back = false});

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.turn(pid, id, decision.id, instead: instead, back: back);

  SpecDecision? _stands(SpecRecord record) => record.decisions.where((d) => d.id == decision.id).firstOrNull;

  @override
  Set<String> parts(SpecRecord record) {
    final stands = _stands(record);
    return {
      if (stands != null) decisionPart(stands).key,
      if (stands != null && stands.takenOtherwise && stands.otherwise!.careful != null) carefulPart(stands.otherwise!.careful!).key,
    };
  }

  @override
  Iterable<WrittenCriterion> brings(SpecRecord record) => _stands(record)?.wrote ?? const [];

  @override
  TypedWords? get words => instead == null ? null : (about: decision.text, text: instead!);
}

/// Words a criterion, says who judges it or how it will be shown, or takes it out.
class ChangeCriterion extends IntentChange {
  final SpecCriterion criterion;
  final String? text, shown;
  final bool? judgement;
  final bool remove;

  /// The reader's marks that writing it settles.
  final List<String> answers;
  const ChangeCriterion(this.criterion, {this.text, this.shown, this.judgement, this.remove = false, this.answers = const []});

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.item(pid, id, criterion: criterion.id, text: text, judgement: judgement, shown: shown, remove: remove, answers: answers);

  @override
  Set<String> parts(SpecRecord record) => criterionSays(criterion.id);

  @override
  TypedWords? get words => text == null ? null : (about: criterion.text, text: text!);
}

/// Writes one criterion more.
class AddCriterion extends IntentChange {
  final String text;
  final bool judgement;
  final List<String> answers;
  const AddCriterion(this.text, {this.judgement = false, this.answers = const []});

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.item(pid, id, text: text, judgement: judgement, answers: answers);

  @override
  Set<String> parts(SpecRecord record) => {for (final c in record.activeCriteria) if (c.text == text) ...criterionSays(c.id)};
}

/// Writes one of its texts or short lists: `title`, `problem`, `outcome`, `constraints` or `outOfScope`.
class WriteField extends IntentChange {
  final String field;
  final Object value;
  const WriteField(this.field, this.value);

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.edit(pid, id, {field: value});

  @override
  Set<String> parts(SpecRecord record) => {field};
}

/// Says in which repositories of the project it is built.
class ChooseRepositories extends IntentChange {
  final List<String> ids;
  const ChooseRepositories(this.ids);

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.repositories(pid, id, ids);

  @override
  Set<String> parts(SpecRecord record) => const {'repositories'};
}

/// Has it go the lighter way of a small change, or in full.
class GoLight extends IntentChange {
  final bool small;
  const GoLight(this.small);

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.small(pid, id, small);

  @override
  Set<String> parts(SpecRecord record) => const {};
}

/// What the person had [seen], with what a change of theirs has just written
/// and nothing that somebody else wrote meanwhile.
CardSays withTheirs(CardSays seen, IntentChange change, SpecRecord before, SpecRecord after) {
  final says = cardSays(after), theirs = {...change.parts(before), ...change.parts(after)};
  final words = <String, Set<String?>>{};
  for (final written in change.brings(before)) {
    (words[written.id] ??= {}).addAll([written.text, written.before]);
  }
  for (final written in change.brings(after)) {
    (words[written.id] ??= {}).add(written.text);
  }
  // A criterion that says something else by now was written by somebody else.
  final now = {for (final item in asAgreed(after)) item.key: item.criterion.text};
  for (final MapEntry(key: id, value: own) in words.entries) {
    if (!now.containsKey(id) || own.contains(now[id])) theirs.addAll(criterionSays(id));
  }
  return {
    for (final part in seen.entries) if (!theirs.contains(part.key)) part.key: part.value,
    for (final part in says.entries) if (theirs.contains(part.key)) part.key: part.value,
  };
}
