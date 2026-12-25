import 'intent_card.dart';
import 'mcp_client.dart';
import 'spec_models.dart';
import 'spec_repository.dart';

/// Words the person typed, and what they were about when that was something the agent wrote.
typedef TypedWords = ({String about, String text});

/// One thing the person changes on the card of an Intent, or of what is saved, by what it is about,
/// so that it can still find its place when that moved while they were at it.
sealed class IntentChange {
  const IntentChange();

  /// One that they typed, as [toJson] left it on the phone.
  factory IntentChange.typed(Map json) => switch (json) {
    {'question': final String question} => SettleQuestion(json['at'] as int, SpecQuestion(question: question), answer: json['answer'] as String),
    {'decision': final String id} => TurnDecision(SpecDecision(id: id, text: json['about'] as String), instead: json['instead'] as String),
    {'criterion': final String id} => ChangeCriterion(SpecCriterion(id: id, text: json['about'] as String), text: json['text'] as String?, shown: json['shown'] as String?, judgement: json['judgement'] as bool?),
    {'field': final String field} => WriteField(field, json['value'] as Object),
    {'amendment': final String amendment} => Amend(
      amendment,
      criterion: json['of'] == null ? null : SpecCriterion(id: json['of'] as String, text: json['about'] as String),
      text: json['text'] as String?,
      judgement: json['judgement'] as bool,
      reason: json['reason'] as String,
      since: json['since'] as int,
    ),
    _ => AddCriterion(json['text'] as String, judgement: json['judgement'] as bool),
  };

  /// What they typed and what it is about. Only what has [words] is ever left on the phone.
  Map<String, Object?> toJson() => const {};

  Future<McpEnvelope> send(SpecRepository repo, String pid, int id);

  /// The parts of the card that are the change itself, as [record] stands: before it, or after it.
  Set<String> parts(SpecRecord record);

  /// The criteria that come with it, as [record] stands: an answer, or a
  /// decision turned over, also writes criteria, or leaves them as they were.
  Iterable<WrittenCriterion> brings(SpecRecord record) => const [];

  /// What they typed, when they typed something.
  TypedWords? get words => null;

  /// What was missing of it and this writes (see [IntentGap.kind]).
  String? get fills => null;

  /// Whether [record] already says it: whoever wrote it did not hear that it was done.
  bool isIn(SpecRecord record);

  /// Whether what it is about is in [now].
  bool hasPlaceIn(SpecRecord now) => now.state == 'intent';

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
  Map<String, Object?> toJson() => {'question': question.question, 'at': position, 'answer': answer};

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.settle(pid, id, position, asked: question.question, option: option, chosen: _chosen, answer: answer, delegated: delegated);

  /// False when it only opens it again.
  bool get isAnswer => option != null || answer != null || delegated;

  /// The option by what it says: the agent may have put another in its place.
  String? get _chosen => option == null ? null : question.options[option!].text;

  /// Where it is among the options of [now]. -1 when it took none, or that one is not there any more.
  int optionIn(SpecQuestion now) => option == null ? -1 : now.options.indexWhere((other) => other.text == _chosen);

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
  bool isIn(SpecRecord record) => switch (_asked(record)) {
    null => false,
    final asked => delegated ? asked.delegated && asked.byPerson : asked.answer == (_chosen ?? answer) && !asked.delegated && (asked.byPerson || asked.answer == null),
  };

  @override
  bool hasPlaceIn(SpecRecord now) => super.hasPlaceIn(now) && _asked(now) != null;

  @override
  IntentChange? movedTo(SpecRecord now) {
    final at = now.openQuestions.indexWhere((q) => q.question == question.question);
    if (at == -1) return null;
    final there = option == null ? null : optionIn(now.openQuestions[at]);
    return there == -1 || at == position && there == option ? null : SettleQuestion(at, now.openQuestions[at], option: there, answer: answer, delegated: delegated);
  }
}

/// Turns a decision over: the other way it offers, one in their own words, or back to what the agent had decided.
class TurnDecision extends IntentChange {
  final SpecDecision decision;
  final String? instead;
  final bool back;
  const TurnDecision(this.decision, {this.instead, this.back = false});

  @override
  Map<String, Object?> toJson() => {'decision': decision.id, 'about': decision.text, 'instead': instead};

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

  @override
  bool isIn(SpecRecord record) => switch (_stands(record)) {
    null => false,
    final stands => back ? stands.turned == null : instead == null ? stands.takenOtherwise : stands.turned != null && stands.text == instead,
  };

  @override
  bool hasPlaceIn(SpecRecord now) => super.hasPlaceIn(now) && _stands(now) != null;
}

/// Words a criterion, says who judges it or how it will be shown, or takes it out.
class ChangeCriterion extends IntentChange {
  final SpecCriterion criterion;
  final String? text, shown;
  final bool? judgement;
  final bool remove;

  /// The reader's marks that writing it settles, in the reader's own words.
  final List<String> answers;
  const ChangeCriterion(this.criterion, {this.text, this.shown, this.judgement, this.remove = false, this.answers = const []});

  @override
  Map<String, Object?> toJson() => {'criterion': criterion.id, 'about': criterion.text, 'text': text, 'shown': shown, 'judgement': judgement};

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.item(pid, id, criterion: criterion.id, text: text, judgement: judgement, shown: shown, remove: remove, answers: answers);

  @override
  Set<String> parts(SpecRecord record) => criterionSays(criterion.id);

  @override
  TypedWords? get words => answers.isNotEmpty || (text ?? '').isEmpty && (shown ?? '').isEmpty ? null : (about: criterion.text, text: [?text, ?shown].join('\n'));

  SpecCriterion? _stands(SpecRecord record) => record.activeCriteria.where((c) => c.id == criterion.id).firstOrNull;

  @override
  bool isIn(SpecRecord record) => switch (_stands(record)) {
    null => remove,
    final now => !remove && (text == null || now.text == text) && (judgement == null || now.judgement == judgement) && (shown == null || (now.shown ?? '') == shown),
  };

  @override
  bool hasPlaceIn(SpecRecord now) => super.hasPlaceIn(now) && _stands(now) != null;
}

/// Writes one criterion more.
class AddCriterion extends IntentChange {
  final String text;
  final bool judgement;
  final List<String> answers;
  const AddCriterion(this.text, {this.judgement = false, this.answers = const []});

  @override
  Map<String, Object?> toJson() => {'text': text, 'judgement': judgement};

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.item(pid, id, text: text, judgement: judgement, answers: answers);

  @override
  Set<String> parts(SpecRecord record) => {for (final c in record.activeCriteria) if (c.text == text) ...criterionSays(c.id)};

  @override
  TypedWords? get words => answers.isNotEmpty ? null : (about: '', text: text);

  @override
  String get fills => 'criteria';

  @override
  bool isIn(SpecRecord record) => record.activeCriteria.any((c) => c.text == text);
}

/// Writes one of its texts or short lists: `title`, `problem`, `outcome`, `constraints` or `outOfScope`.
class WriteField extends IntentChange {
  final String field;
  final Object value;
  const WriteField(this.field, this.value);

  @override
  Map<String, Object?> toJson() => {'field': field, 'value': value};

  String get _text => value is List ? (value as List).join('\n') : '$value';

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.edit(pid, id, {field: value});

  @override
  Set<String> parts(SpecRecord record) => {field};

  @override
  TypedWords? get words => _text.isEmpty ? null : (about: '', text: _text);

  @override
  String? get fills => _text.isEmpty ? null : field;

  @override
  bool isIn(SpecRecord record) => (cardSays(record)[field] ?? '') == _text;
}

/// Changes a criterion of what is saved, adds one or retires one, and says why.
class Amend extends IntentChange {
  /// `changed`, `added` or `retired`.
  final String change, reason;

  /// Null when it is added.
  final SpecCriterion? criterion;

  /// Null when it is retired.
  final String? text;
  final bool judgement;

  /// How many amendments there were when they began to write it, which it is none of, whatever those say.
  final int since;
  const Amend(this.change, {this.criterion, this.text, this.judgement = false, required this.reason, required this.since});

  @override
  Map<String, Object?> toJson() => {'amendment': change, 'of': criterion?.id, 'about': criterion?.text, 'text': text, 'judgement': judgement, 'reason': reason, 'since': since};

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.amend(pid, id, change: change, criterion: criterion?.id, text: text, judgement: judgement, reason: reason);

  @override
  Set<String> parts(SpecRecord record) => const {};

  @override
  TypedWords? get words {
    final typed = [?text, reason].where((words) => words.isNotEmpty).join('\n');
    return typed.isEmpty ? null : (about: criterion?.text ?? '', text: typed);
  }

  @override
  bool isIn(SpecRecord record) => record.amendments.skip(since).any((made) => !made.byAgent && made.change == change && made.after == text && made.reason == reason && (criterion == null || made.criterionId == criterion!.id));

  /// It does not go without saying why.
  @override
  bool hasPlaceIn(SpecRecord now) => now.canChange && reason.isNotEmpty && text != '' && (criterion == null || now.activeCriteria.any((c) => c.id == criterion!.id));
}

/// Says in which repositories of the project it is built.
class ChooseRepositories extends IntentChange {
  final List<String> ids;
  const ChooseRepositories(this.ids);

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.repositories(pid, id, ids);

  @override
  Set<String> parts(SpecRecord record) => const {'repositories'};

  @override
  String? get fills => ids.isEmpty ? null : 'repositories';

  @override
  bool isIn(SpecRecord record) => record.repositoryIds.join('\n') == ids.join('\n');
}

/// Has it go the lighter way of a small change, or in full.
class GoLight extends IntentChange {
  final bool small;
  const GoLight(this.small);

  @override
  Future<McpEnvelope> send(SpecRepository repo, String pid, int id) => repo.small(pid, id, small);

  @override
  Set<String> parts(SpecRecord record) => const {};

  @override
  bool isIn(SpecRecord record) => record.small?.on == small;
}

/// What is on its way counts as done: nobody waits for an answer that has just been given.
extension OnItsWay on Iterable<IntentChange> {
  bool answers(SpecQuestion question) => whereType<SettleQuestion>().where((change) => change.question.question == question.question).lastOrNull?.isAnswer ?? false;
  bool fills(String gap) => any((change) => change.fills == gap);
}

/// What the person had [seen], with what a change of theirs has just written
/// and nothing that somebody else wrote meanwhile. Not even what theirs took
/// the place of: that stays there as it was, for them to be told.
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
    ...takenOver(seen, change, before, after),
  };
}

/// What somebody else had written where a change of theirs has just been written, and the person had not [seen].
CardSays takenOver(CardSays seen, IntentChange change, SpecRecord before, SpecRecord after) {
  final was = cardSays(before), now = cardSays(after);
  return {
    if (seen.isNotEmpty)
      for (final part in change.parts(before))
        if (was[part] case final text? when text.isNotEmpty && text != seen[part] && now.containsKey(part) && text != now[part]) part: text,
  };
}
