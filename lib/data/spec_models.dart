// The Spec of a card as Desktop holds it (`specrails_specs(record)`): what is
// being defined (an Intent), what was saved, how its build stands and what
// waits for the person. The phone shows it and asks Desktop for every change;
// nothing here decides anything Desktop does not.

Map<String, dynamic> _map(Object? raw) => raw is Map ? Map<String, dynamic>.from(raw) : const {};
List<Map<String, dynamic>> _maps(Object? raw) => [for (final e in (raw is List ? raw : const [])) if (e is Map) Map<String, dynamic>.from(e)];
List<String> _strings(Object? raw) => [for (final e in (raw is List ? raw : const [])) '$e'];
String? _text(Object? raw) => raw is String && raw.isNotEmpty ? raw : null;
int _int(Object? raw) => raw is num ? raw.toInt() : 0;
double? _double(Object? raw) => raw is num ? raw.toDouble() : null;

/// A criterion that a choice of the person wrote: its words then, and the ones it had. With none [before], it added it.
typedef WrittenCriterion = ({String id, String text, String? before});
List<WrittenCriterion> _wrote(Object? raw) => [for (final item in _maps(raw)) (id: '${item['id'] ?? ''}', text: '${item['text'] ?? ''}', before: _text(_map(item['before'])['text']))];

/// What a choice of the person took out of an Intent, and what it made it say otherwise. Taken back, all of it is there again.
class ChoiceTook {
  final List<({String id, String text})> criteria, decisions;

  /// What the outcome, and how it will be seen, said until then and say since.
  final ({String was, String now})? outcome, seeing;
  const ChoiceTook({this.criteria = const [], this.decisions = const [], this.outcome, this.seeing});

  /// What went with it, in words.
  List<String> get texts => [for (final gone in [...criteria, ...decisions]) gone.text];

  factory ChoiceTook.fromJson(Object? raw) {
    final j = _map(raw);
    List<({String id, String text})> gone(String list) => [for (final each in _maps(j[list])) (id: '${_map(each['was'])['id'] ?? ''}', text: '${_map(each['was'])['text'] ?? ''}')];
    ({String was, String now})? line(String name) => j[name] is Map ? (was: '${_map(j[name])['was'] ?? ''}', now: '${_map(j[name])['is'] ?? ''}') : null;
    return ChoiceTook(criteria: gone('criteria'), decisions: gone('decisions'), outcome: line('outcome'), seeing: line('seeing'));
  }
}

/// Why it is only read here: another of the person's computers has it. Null for any other wait, or for none.
/// Null too when that one does what is asked from here: see [_at].
String? _elsewhere(Object? hold) => hold is Map && hold['acts'] == true ? null : _at(hold);

/// Which of the person's other computers has it, in Desktop's words, whether or not it can be told what to do from here.
String? _at(Object? hold) => hold is Map && hold['kind'] == 'elsewhere' ? _text(hold['reason']) : null;

/// Whether [text] reached the phone with something taken out of it: Desktop
/// never tells a phone a path of the computer, and writes this in its place.
/// Such a text is not the whole text, so the phone does not edit it.
bool holdsRedaction(String text) => text.contains('[path]');

/// `intent` (being defined), `saved`, `building`, `stopped`, `delivered`,
/// `closed` or `discarded`.
typedef SpecState = String;

const specStates = ['intent', 'saved', 'building', 'stopped', 'delivered', 'closed', 'discarded'];

/// Whether the Spec is over: nothing more is built or decided on it.
bool specIsOver(SpecState state) => state == 'closed' || state == 'discarded';

/// The order a list of Specs is read in: what is being built or stopped first,
/// then what was delivered, what is saved, and what is still an Intent.
int specStateRank(SpecState state) => switch (state) {
  'building' || 'stopped' => 0,
  'delivered' => 1,
  'saved' => 2,
  'intent' => 3,
  _ => 4,
};

class SpecCriterion {
  final String id, text;

  /// `judgement`: only the person can say whether it is met.
  final bool judgement;
  final bool accepted;

  /// Worded by the agent: it waits for the person to accept it.
  final bool byAgent;
  final bool retired;

  /// How it will be shown to be met, and what the person had read before the agent reworded it.
  final String? shown, before;
  const SpecCriterion({required this.id, required this.text, this.judgement = false, this.accepted = false, this.byAgent = false, this.retired = false, this.shown, this.before});

  factory SpecCriterion.fromJson(Map<String, dynamic> j) => SpecCriterion(
    id: '${j['id'] ?? ''}',
    text: '${j['text'] ?? ''}',
    judgement: j['kind'] == 'judgement',
    accepted: j['accepted'] == true,
    byAgent: j['proposedBy'] == 'agent',
    retired: _text(j['retiredBy']) != null,
    shown: _text(j['shown']),
    before: _text(j['before']),
  );
}

class SpecQuestion {
  final String question;
  final String? answer;

  /// Left for the agent to decide.
  final bool delegated;

  /// The answers it offers; none when it only takes a written one.
  final List<QuestionOption> options;

  /// What the answer changes, as an example.
  final String? changes;

  /// The person settled it, or its recommended answer was taken without them
  /// touching it. Neither: nobody has, or it was left to whoever builds it.
  final bool byPerson, byRecommendation;

  /// The criteria that its answer wrote, and what went with it.
  final List<WrittenCriterion> wrote;
  final ChoiceTook took;

  /// The person's own words that answered it, when it was talking.
  final String? said;
  const SpecQuestion({required this.question, this.answer, this.delegated = false, this.options = const [], this.changes, this.byPerson = false, this.byRecommendation = false, this.wrote = const [], this.took = const ChoiceTook(), this.said});

  bool get settled => answer != null || delegated;

  factory SpecQuestion.fromJson(Map<String, dynamic> j) => SpecQuestion(
    question: '${j['question'] ?? ''}',
    answer: _text(j['answer']),
    delegated: j['delegated'] == true,
    options: _maps(j['options']).map(QuestionOption.fromJson).toList(),
    changes: _text(j['changes']),
    byPerson: j['settledBy'] == 'person',
    byRecommendation: j['settledBy'] == 'recommended',
    wrote: _wrote(j['wrote']),
    took: ChoiceTook.fromJson(j['took']),
    said: _text(_map(j['said'])['text']),
  );
}

/// What the fresh reader marked in an Intent.
class ReaderMark {
  final String id, text;

  /// `criterion` (it cannot be observed), `coverage` (nothing covers it) or
  /// `question` (it would have to be guessed).
  final String about;
  final String? criterionId, suggestion;
  final bool open;

  /// How it was settled, in words, and where that is (a path, or `conversation`). [answeredBy]: the
  /// criterion or the decision that settled it.
  final String? settled, where, answeredBy;

  /// Who settled it: `agent`, `person` or `builder` (it was left to them); null when nobody says.
  final String? settledBy;
  const ReaderMark({required this.id, required this.text, this.about = 'question', this.criterionId, this.suggestion, this.open = true, this.settled, this.where, this.answeredBy, this.settledBy});

  factory ReaderMark.fromJson(Map<String, dynamic> j) => ReaderMark(
    id: '${j['id'] ?? ''}',
    text: '${j['text'] ?? ''}',
    about: '${j['about'] ?? 'question'}',
    criterionId: _text(j['criterionId']),
    suggestion: _text(j['suggestion']),
    open: (j['state'] ?? 'open') == 'open',
    settled: _text(_map(j['settled'])['text']),
    where: _text(_map(j['settled'])['where']),
    answeredBy: _text(j['answeredBy']),
    settledBy: _text(_map(j['settled'])['by']) ?? (j['state'] == 'dismissed' ? 'person' : null),
  );
}

class SpecDecision {
  final String id, text, reason;
  final bool byAgent, outsideSpec;

  /// Taken while the Intent was being defined: the person agreed to it with the rest.
  final bool defining;

  /// The other reasonable way, with what it writes and what to be careful with.
  final QuestionOption? otherwise;

  /// What the agent had decided, when the person turned it over: [text] is then what they want.
  final String? turned;

  /// The criteria that turning it over wrote, and what went with it.
  final List<WrittenCriterion> wrote;
  final ChoiceTook took;

  /// The person's own words it came from, or that turned it over, when it was talking.
  final String? said;

  /// The decisions it took the place of, and the decision (`D3`) or the amendment (`A2`) that took its own.
  final List<String> replaces;
  final String? replacedBy;

  /// It leaves something empty that only the person can give, and whether they have said that it is in its place.
  final bool beforePublishing, filledIn;
  const SpecDecision({
    required this.id,
    required this.text,
    this.reason = '',
    this.byAgent = true,
    this.outsideSpec = false,
    this.defining = false,
    this.otherwise,
    this.turned,
    this.wrote = const [],
    this.took = const ChoiceTook(),
    this.said,
    this.replaces = const [],
    this.replacedBy,
    this.beforePublishing = false,
    this.filledIn = false,
  });

  /// The person took the other way it offers.
  bool get takenOtherwise => turned != null && otherwise?.text == text;

  /// They asked for it, or turned it over: it is not one that the agent took for them.
  bool get askedByThem => turned != null || !byAgent;

  /// It still waits for what only the person can give.
  bool get toFillIn => beforePublishing && !filledIn && replacedBy == null;

  factory SpecDecision.fromJson(Map<String, dynamic> j) => SpecDecision(
    id: '${j['id'] ?? ''}',
    text: '${j['text'] ?? ''}',
    reason: '${j['reason'] ?? ''}',
    byAgent: j['by'] != 'person',
    outsideSpec: j['outsideSpec'] == true,
    defining: j['defining'] == true,
    otherwise: _text(_map(j['otherwise'])['text']) == null ? null : QuestionOption.fromJson(_map(j['otherwise'])),
    turned: _text(_map(j['turned'])['text']),
    wrote: _wrote(_map(j['turned'])['wrote']),
    took: ChoiceTook.fromJson(_map(j['turned'])['took']),
    said: _text(_map(_map(j['turned'])['said'])['text']) ?? _text(_map(j['said'])['text']),
    replaces: _strings(j['replaces']),
    replacedBy: _text(j['replacedBy']),
    beforePublishing: j['beforePublishing'] == true,
    filledIn: j['filledIn'] is Map,
  );
}

/// A criterion that somebody asked to add, change or retire after the Spec was saved.
class SpecAmendment {
  final String id, criterionId, reason;

  /// `added`, `changed` or `retired`.
  final String change;

  /// What it said, what it would say, and how that would be shown to be met.
  final String? before, after, shown;

  /// `pending` (it waits for the person), `applied` or `rejected`.
  final String state;
  final bool byAgent;

  /// The agent did it with nobody there: it was decided the moment it was asked for.
  final bool alone;

  /// The person's own words it came from.
  final String? said;

  /// The decisions it takes the place of.
  final List<String> replaces;
  const SpecAmendment({required this.id, required this.change, required this.criterionId, this.reason = '', this.before, this.after, this.shown, this.state = 'applied', this.byAgent = true, this.alone = false, this.said, this.replaces = const []});

  bool get pending => state == 'pending';

  factory SpecAmendment.fromJson(Map<String, dynamic> j) => SpecAmendment(
    id: '${j['id'] ?? ''}',
    change: '${j['change'] ?? 'changed'}',
    criterionId: '${j['criterionId'] ?? ''}',
    reason: '${j['reason'] ?? ''}',
    before: _text(j['before']),
    after: _text(j['after']),
    shown: _text(j['shown']),
    state: '${j['state'] ?? 'applied'}',
    byAgent: j['by'] != 'person',
    alone: j['by'] == 'agent' && j['at'] != null && j['decidedAt'] == j['at'],
    said: _text(_map(j['said'])['text']),
    replaces: _strings(j['replaces']),
  );
}

/// How a criterion is shown to be met.
class SpecProof {
  final String criterionId;

  /// `test`, `evidence` or `note`.
  final String kind;

  /// The command line that runs it, when it runs something.
  final String command;
  final String? artifact, note;

  /// The content it last passed on.
  final String? passedOn;
  const SpecProof({required this.criterionId, this.kind = 'test', this.command = '', this.artifact, this.note, this.passedOn});

  factory SpecProof.fromJson(Map<String, dynamic> j) {
    final command = _map(j['command']);
    return SpecProof(
      criterionId: '${j['criterionId'] ?? ''}',
      kind: '${j['kind'] ?? 'test'}',
      command: command.isEmpty ? '' : ['${command['command'] ?? ''}', ..._strings(command['args'])].join(' ').trim(),
      artifact: _text(j['artifact']),
      note: _text(j['note']),
      passedOn: _text(j['passedOn']),
    );
  }
}

class ReviewFinding {
  final String id, text, about;
  final bool blocking, open;
  final String? file;
  final int? line;

  /// What whoever uses the work would suffer (`money`, `twice`, `lost`, `shown`, `stuck` or `invented`), and why whoever built it leaves it as it is.
  final String? harm, left;

  /// It takes a minute to put right.
  final bool quick;
  const ReviewFinding({required this.id, required this.text, this.about = '', this.blocking = false, this.open = true, this.file, this.line, this.harm, this.left, this.quick = false});

  factory ReviewFinding.fromJson(Map<String, dynamic> j) => ReviewFinding(
    id: '${j['id'] ?? ''}',
    text: '${j['text'] ?? ''}',
    about: '${j['about'] ?? ''}',
    blocking: j['blocking'] == true,
    open: (j['state'] ?? 'open') == 'open',
    file: _text(j['file']),
    line: j['line'] is num ? (j['line'] as num).toInt() : null,
    harm: _text(j['harm']),
    left: _text(j['left']),
    quick: j['quick'] == true,
  );
}

class ReviewRound {
  final int round;
  final DateTime? at;

  /// `full`, or `check` (it only looks at what was open).
  final bool full;
  final bool approved;
  final String summary;
  const ReviewRound({required this.round, this.at, this.full = true, this.approved = false, this.summary = ''});

  factory ReviewRound.fromJson(Map<String, dynamic> j) => ReviewRound(round: _int(j['round']), at: DateTime.tryParse('${j['at']}'), full: j['kind'] != 'check', approved: j['approved'] == true, summary: '${j['summary'] ?? ''}');
}

/// Why a Spec stopped: the rule (`budget`, `noProgress`, `specrailsFailure`,
/// `machine`, `keepTheBar`, `personOnly`, `prClosed`, `missionElsewhere`,
/// `missionArchived`, `cardDeleted`) or `person`, and what was written.
class SpecStop {
  final String rule, reason;

  /// Nothing moved because its agent could not do its turns: `signin`, `notStarted`, `silent` or `failed`.
  final String? code;

  /// What its engine said when its last turns failed.
  final String? said;
  const SpecStop({required this.rule, this.reason = '', this.code, this.said});

  static SpecStop? fromJson(Object? raw) => raw is Map ? SpecStop(rule: '${raw['rule'] ?? 'person'}', reason: '${raw['reason'] ?? ''}', code: _text(raw['code']), said: _text(raw['said'])) : null;
}

/// What each rule that stops a Spec is called, as the app's texts have it. The rule of a newer Desktop is none of them, and
/// a code is never shown.
const ruleNames = {
  'budget': 'Limit',
  'machine': 'The machine',
  'keepTheBar': 'Keep the bar',
  'personOnly': 'What only a person has',
  'noProgress': 'No progress',
  'specrailsFailure': 'Failure of Specrails',
  'prClosed': 'Pull request closed',
  'missionElsewhere': 'Its mission is on another computer',
  'missionArchived': 'Its mission is archived',
  'cardDeleted': 'It was deleted',
  'person': 'your own decision',
};

class SpecDelivery {
  final List<String> pullRequests;

  /// Branches that stayed on the computer, each with its repository: it has no remote.
  final List<({String branch, String repository})> localBranches;
  /// Something of it is on its remote with no pull request, because it could not be opened.
  final bool unopened;
  final bool withOpenFindings, unreviewedChanges;
  final DateTime? deliveredAt;
  const SpecDelivery({this.deliveredAt, this.pullRequests = const [], this.localBranches = const [], this.unopened = false, this.withOpenFindings = false, this.unreviewedChanges = false});

  static SpecDelivery? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final each = _maps(raw['pullRequests']);
    return SpecDelivery(
      deliveredAt: DateTime.tryParse('${raw['deliveredAt']}'),
      pullRequests: {?_text(raw['prUrl']), for (final p in each) ?_text(p['prUrl'])}.toList(),
      localBranches: [for (final p in each) if (p['local'] == true) (branch: '${p['branch'] ?? ''}', repository: '${p['repositoryId'] ?? ''}')],
      unopened: each.any((p) => _text(p['prUrl']) == null && p['local'] != true),
      withOpenFindings: raw['withOpenFindings'] == true,
      unreviewedChanges: raw['unreviewedChanges'] == true,
    );
  }
}

/// The rules a Spec is built under when nobody is present. Only the person
/// changes them, on Desktop or here.
class SpecRules {
  final bool machineStrict;
  final List<String> machineAllow;
  final bool keepTheBar;

  /// Null: no limit.
  final double? minutes, spendUsd;
  final List<String> provided;

  /// Null: the rule is off.
  final ({int warnAt, int stopAt})? noProgress;
  final int retries;
  const SpecRules({this.machineStrict = true, this.machineAllow = const [], this.keepTheBar = true, this.minutes = 240, this.spendUsd, this.provided = const [], this.noProgress = (warnAt: 3, stopAt: 6), this.retries = 1});

  factory SpecRules.fromJson(Object? raw) {
    final j = _map(raw), machine = _map(j['machine']), budget = _map(j['budget']), progress = j['noProgress'];
    return SpecRules(
      machineStrict: machine['strict'] != false,
      machineAllow: _strings(machine['allow']),
      keepTheBar: j['keepTheBar'] != false,
      minutes: _double(budget['minutes']),
      spendUsd: _double(budget['spendUsd']),
      provided: _strings(_map(j['personOnly'])['provided']),
      noProgress: progress is Map ? (warnAt: _int(progress['warnAt']), stopAt: _int(progress['stopAt'])) : null,
      retries: _int(_map(j['specrailsFailure'])['retries']),
    );
  }

  SpecRules copyWith({Object? minutes = _keep, Object? spendUsd = _keep, bool? keepTheBar, Object? noProgress = _keep, int? retries}) => SpecRules(
    machineStrict: machineStrict,
    machineAllow: machineAllow,
    keepTheBar: keepTheBar ?? this.keepTheBar,
    minutes: identical(minutes, _keep) ? this.minutes : minutes as double?,
    spendUsd: identical(spendUsd, _keep) ? this.spendUsd : spendUsd as double?,
    provided: provided,
    noProgress: identical(noProgress, _keep) ? this.noProgress : noProgress as ({int warnAt, int stopAt})?,
    retries: retries ?? this.retries,
  );

  /// The rules the phone changes, as Desktop takes each (`options.value`).
  /// The two lists of free text (what the machine may do, what was handed
  /// over) stay Desktop's: the phone reads them with the machine's paths
  /// taken out, so writing them back would lose those.
  Map<String, Object?> get editable => {
    'budget': {'minutes': minutes, 'spendUsd': spendUsd},
    'keepTheBar': keepTheBar,
    'noProgress': noProgress == null ? null : {'warnAt': noProgress!.warnAt, 'stopAt': noProgress!.stopAt},
    'specrailsFailure': {'retries': retries},
  };

  /// Whether every figure is one Desktop takes.
  bool get valid {
    bool positive(double? v) => v == null || (v.isFinite && v > 0);
    final p = noProgress;
    return positive(minutes) && positive(spendUsd) && (p == null || (p.warnAt >= 1 && p.stopAt > p.warnAt)) && retries >= 0 && retries <= 10;
  }
}

const Object _keep = Object();

/// Why the build of something saved could not start: in the computer's words, the name of that reason when it has one, and what it is about: Specs by their number, or the computer that has it.
typedef NotStarted = ({String reason, String code, List<String> about});

NotStarted? notStartedOf(Object? raw) {
  final j = _map(raw), reason = _text(j['reason']);
  return reason == null ? null : (reason: reason, code: _text(j['code']) ?? '', about: _strings(j['details']));
}

/// A plan that Desktop holds because one of its Specs ([spec]) could not start, and what refused it.
typedef HeldStart = ({int spec, NotStarted why});

HeldStart? heldStartOf(Object? raw) => switch ((_map(raw)['spec'], notStartedOf(raw))) {
  (final num spec, final why?) => (spec: spec.toInt(), why: why),
  _ => null,
};

class SpecRecord {
  final int id;
  final SpecState state;

  /// `live` (the person is present) or `alone` (on a rail).
  final String? mode;
  final String title, problem, outcome;
  final List<SpecCriterion> criteria;
  final List<String> constraints, outOfScope;
  final List<SpecQuestion> openQuestions;
  final List<ReaderMark> marks;
  final List<SpecDecision> decisions;
  final List<SpecAmendment> amendments;
  final List<SpecProof> proofs;
  final List<ReviewFinding> findings;
  final List<ReviewRound> reviews;
  final SpecStop? stop;
  final SpecDelivery? delivery;
  final String? conversationId;

  /// The repositories of the project it is built in, by id (none named: Desktop picks the only one there is).
  final List<String> repositoryIds;

  /// A fresh reader has read it at least once.
  final bool read;

  /// Since when it is as it is.
  final DateTime? updatedAt;

  /// What the agent saw in the project while defining it.
  final SpecFound? found;

  /// How the person will see the result, and what its last criteria wait for (a step of a plan).
  final String? seeing, completes;
  final SpecSketch? sketch;

  /// Whether it goes the lighter way of a small change, and whether the person said so. Null: nobody did.
  final ({bool on, bool byPerson})? small;

  /// What it may collide with (the law, money, safety, other people's data), whatever is chosen.
  final List<String> careful;

  /// What comes after it, a line each: nothing of it is agreed to with this one.
  final List<String> later;
  final IntentReading? reading;
  final SpecAutoCheck? autoCheck;

  /// The yes of the person that saved it.
  final SpecAgreed? agreed;

  /// It was saved and its build could not start: why.
  final NotStarted? notStarted;
  const SpecRecord({
    required this.id,
    this.state = 'intent',
    this.mode,
    this.title = '',
    this.problem = '',
    this.outcome = '',
    this.criteria = const [],
    this.constraints = const [],
    this.outOfScope = const [],
    this.openQuestions = const [],
    this.marks = const [],
    this.decisions = const [],
    this.amendments = const [],
    this.proofs = const [],
    this.findings = const [],
    this.reviews = const [],
    this.stop,
    this.delivery,
    this.conversationId,
    this.repositoryIds = const [],
    this.read = false,
    this.updatedAt,
    this.found,
    this.seeing,
    this.completes,
    this.sketch,
    this.small,
    this.careful = const [],
    this.later = const [],
    this.reading,
    this.autoCheck,
    this.agreed,
    this.notStarted,
  });

  factory SpecRecord.fromJson(Object? raw) {
    final j = _map(raw);
    return SpecRecord(
      id: _int(j['id']),
      state: '${j['state'] ?? 'intent'}',
      mode: _text(j['mode']),
      title: '${j['title'] ?? ''}',
      problem: '${j['problem'] ?? ''}',
      outcome: '${j['outcome'] ?? ''}',
      criteria: _maps(j['criteria']).map(SpecCriterion.fromJson).toList(),
      constraints: _strings(j['constraints']),
      outOfScope: _strings(j['outOfScope']),
      openQuestions: _maps(j['openQuestions']).map(SpecQuestion.fromJson).toList(),
      marks: _maps(j['marks']).map(ReaderMark.fromJson).toList(),
      decisions: _maps(j['decisions']).map(SpecDecision.fromJson).toList(),
      amendments: _maps(j['amendments']).map(SpecAmendment.fromJson).toList(),
      proofs: _maps(j['proofs']).map(SpecProof.fromJson).toList(),
      findings: _maps(j['findings']).map(ReviewFinding.fromJson).toList(),
      reviews: _maps(j['reviews']).map(ReviewRound.fromJson).toList(),
      stop: SpecStop.fromJson(j['stop']),
      delivery: SpecDelivery.fromJson(j['delivery']),
      conversationId: _text(j['conversationId']),
      repositoryIds: _strings(j['repositoryIds']),
      read: j['readerSeen'] != null,
      updatedAt: DateTime.tryParse('${j['updatedAt'] ?? ''}')?.toLocal(),
      found: SpecFound.fromJson(j['found']),
      seeing: _text(j['seeing']),
      completes: _text(j['completes']),
      sketch: SpecSketch.fromJson(j['sketch']),
      small: _map(j['small'])['on'] is bool ? (on: _map(j['small'])['on'] as bool, byPerson: _map(j['small'])['by'] == 'person') : null,
      careful: _strings(j['careful']),
      later: _strings(j['later']),
      reading: IntentReading.fromJson(j['reading']),
      autoCheck: SpecAutoCheck.fromJson(j['autoCheck']),
      agreed: SpecAgreed.fromJson(j['agreed']),
      notStarted: notStartedOf(j['notStarted']),
    );
  }

  bool get alone => mode == 'alone';

  /// The criteria that count: a retired one is history.
  List<SpecCriterion> get activeCriteria => [for (final c in criteria) if (!c.retired) c];

  /// It is saved and not delivered: its criteria and its rules can still change.
  bool get canChange => const {'saved', 'building', 'stopped'}.contains(state);
  List<ReaderMark> get openMarks => [for (final m in marks) if (m.open) m];
  List<SpecAmendment> get pendingAmendments => [for (final a in amendments) if (a.pending) a];

  /// What was left empty for the person to give, and still is.
  List<SpecDecision> get toFillIn => [for (final d in decisions) if (d.toFillIn) d];
  SpecProof? proofOf(String criterionId) => proofs.where((p) => p.criterionId == criterionId).firstOrNull;

  /// One full review and at most two that only check: a delivery opens one more check.
  bool get reviewsExhausted {
    final lastFull = reviews.lastIndexWhere((r) => r.full);
    if (lastFull == -1 || reviews.length - 1 - lastFull < 2) return false;
    // A delivery opens another check, even when it shares the last review's timestamp.
    final sent = delivery?.deliveredAt, reviewed = reviews.last.at;
    return sent == null || reviewed == null || sent.isBefore(reviewed);
  }
}

/// What an Intent still lacks before it can be saved.
class IntentGap {
  /// `title`, `problem`, `outcome`, `criteria`, `acceptance`, `questions` or `marks`.
  final String kind;
  final List<String> ids;
  final int count;
  const IntentGap(this.kind, {this.ids = const [], this.count = 0});
}

/// [buildable]: how many repositories of the project a Spec can be built in; with several, the
/// Intent names the ones its work changes.
List<IntentGap> intentGaps(SpecRecord record, {int buildable = 0}) {
  final criteria = record.activeCriteria;
  final pending = [for (final c in criteria) if (!c.accepted) c.id];
  final unanswered = record.openQuestions.where((q) => !q.settled).length;
  final marks = record.openMarks.length;
  return [
    if (record.title.trim().isEmpty) const IntentGap('title'),
    if (record.problem.trim().isEmpty) const IntentGap('problem'),
    if (record.outcome.trim().isEmpty) const IntentGap('outcome'),
    if (criteria.isEmpty) const IntentGap('criteria'),
    if (pending.isNotEmpty) IntentGap('acceptance', ids: pending, count: pending.length),
    if (unanswered > 0) IntentGap('questions', count: unanswered),
    if (marks > 0) IntentGap('marks', count: marks),
    if (buildable > 1 && record.repositoryIds.isEmpty) const IntentGap('repositories'),
  ];
}

/// A repository of the project a Spec can be built in: its id and the name people use.
class SpecRepositoryRef {
  final String id, name;
  const SpecRepositoryRef(this.id, this.name);
  static SpecRepositoryRef? fromJson(Map<String, dynamic> j) {
    final id = _text(j['id']);
    return id == null ? null : SpecRepositoryRef(id, _text(j['name']) ?? id);
  }
}

/// One Spec at a glance: what a board card, a list row and the pill of its
/// mission show.
class SpecSummary {
  final int id;
  final String? ref;
  final SpecState state;
  final String? mode, conversationId;
  final String title;
  final int criteria, accepted, proven, judgement, pendingAmendments, marks, openFindings, blockingFindings;
  final SpecStop? stop;
  final String? prUrl;

  /// What an Intent lacks, in Desktop's words.
  final List<String> missing;

  /// Another computer has it: which one and what it does with it, in Desktop's words.
  final String? elsewhere;

  /// How the card of an Intent stands. Null once it is saved, and from a Desktop
  /// that does not say it: there the Intent is edited part by part, as before.
  final IntentView? intent;

  /// How much that only the person can give is still empty.
  final int toFillIn;

  /// Saved, and its building is being started this way (`live` or `alone`).
  final String? starting;

  /// What stands of their yes to it (see [SpecStanding.kept] and [SpecStanding.lapsed]).
  final HeldYes? kept;
  final LapsedYes? lapsed;

  /// How what comes after it stands, when that can be defined too. Null: nothing comes after it, or nobody can be asked for it there.
  final RestOfPlan? rest;

  /// Of the Spec of a mission: the whole plan that it is a step of went to another one, which goes on with it.
  final ({String id, String name, String missionId})? planGone;

  /// Of the Spec of a mission: the other Intents that it is defining.
  final List<SpecSummary> beside;
  const SpecSummary({
    required this.id,
    this.ref,
    this.state = 'intent',
    this.mode,
    this.conversationId,
    this.title = '',
    this.criteria = 0,
    this.accepted = 0,
    this.proven = 0,
    this.judgement = 0,
    this.pendingAmendments = 0,
    this.marks = 0,
    this.openFindings = 0,
    this.blockingFindings = 0,
    this.stop,
    this.prUrl,
    this.missing = const [],
    this.elsewhere,
    this.intent,
    this.toFillIn = 0,
    this.starting,
    this.kept,
    this.lapsed,
    this.rest,
    this.planGone,
    this.beside = const [],
  });

  factory SpecSummary.fromJson(Object? raw) {
    final j = _map(raw), criteria = _map(j['criteria']), findings = _map(j['findings']), plan = _map(j['plan']);
    return SpecSummary(
      id: _int(j['id']),
      ref: _text(j['ref']),
      state: '${j['state'] ?? 'intent'}',
      mode: _text(j['mode']),
      conversationId: _text(j['conversationId']),
      title: '${j['title'] ?? ''}',
      criteria: _int(criteria['total']),
      accepted: _int(criteria['accepted']),
      proven: _int(criteria['proven']),
      judgement: _int(criteria['judgement']),
      pendingAmendments: _int(_map(j['amendments'])['pending']),
      marks: _int(j['marks']),
      openFindings: _int(findings['open']),
      blockingFindings: _int(findings['blocking']),
      stop: SpecStop.fromJson(j['stop']),
      prUrl: _text(_map(j['delivery'])['prUrl']),
      missing: _strings(j['missing']),
      elsewhere: _elsewhere(j['hold']),
      intent: IntentView.fromJson(j['intent']),
      toFillIn: _int(j['toFillIn']),
      starting: _text(j['starting']),
      kept: _heldYes(j),
      lapsed: lapsedYesOf(j['lapsed']),
      rest: _restOf(j['rest']),
      planGone: _text(plan['conversationId']) == null ? null : (id: '${plan['id'] ?? ''}', name: '${plan['name'] ?? ''}', missionId: plan['conversationId'] as String),
      beside: [for (final other in _maps(j['beside'])) SpecSummary.fromJson(other)],
    );
  }

  bool get alone => mode == 'alone';
  bool get over => specIsOver(state);

  /// Something on it waits for the person: it stopped, an amendment asks, or
  /// what was delivered still lacks something that only they can give.
  bool get needsPerson => state == 'stopped' || pendingAmendments > 0 || state == 'delivered' && toFillIn > 0;

  /// The mission it goes on in, when it is not [missionId]: it was defined there, and another one took it up or builds it.
  String? goesOnIn(String missionId) => conversationId == missionId ? null : conversationId;
}

/// What stands between a Spec and its delivery.
class DeliveryGap {
  /// `proof`, `amendment`, `verification`, `review` or `findings`.
  final String kind;
  final List<String> refs;

  /// Only the computer where it is built knows whether this is left.
  final bool notKnown;

  /// There is a proof, and its command came from another computer and is not accepted on the one that builds it.
  final bool notAccepted;
  const DeliveryGap(this.kind, {this.refs = const [], this.notKnown = false, this.notAccepted = false});

  factory DeliveryGap.fromJson(Map<String, dynamic> j) => DeliveryGap('${j['kind'] ?? ''}', refs: _strings(j['refs']), notKnown: j['notKnown'] == true, notAccepted: j['notAccepted'] == true);
}

class VerificationCheck {
  final String? criterion;
  final String command, repository;

  /// `passed`, `new` (the change broke it), `preexisting` (it already
  /// failed), `flaky`, `environment` or `not-run`.
  final String outcome;
  final String? detail;
  const VerificationCheck({this.criterion, this.command = '', this.repository = '', this.outcome = 'passed', this.detail});

  factory VerificationCheck.fromJson(Map<String, dynamic> j) =>
      VerificationCheck(criterion: _text(j['criterion']), command: '${j['command'] ?? ''}', repository: '${j['repository'] ?? ''}', outcome: '${j['class'] ?? 'passed'}', detail: _text(j['detail']));
}

class LastVerification {
  final String status, candidateHash;
  final bool deliverable;
  final DateTime? at;
  final List<VerificationCheck> checks;
  const LastVerification({this.status = '', this.candidateHash = '', this.deliverable = false, this.at, this.checks = const []});

  static LastVerification? fromJson(Object? raw) => raw is! Map
      ? null
      : LastVerification(
          status: '${raw['status'] ?? ''}',
          candidateHash: '${raw['candidateHash'] ?? ''}',
          deliverable: raw['deliverable'] == true,
          at: DateTime.tryParse('${raw['at'] ?? ''}'),
          checks: _maps(raw['checks']).map(VerificationCheck.fromJson).toList(),
        );
}

/// What was done in a Spec by every computer that worked on it.
typedef SpecTotal = ({int workedMs, double? spentUsd});

SpecTotal? _total(Object? raw) => raw is! Map ? null : (workedMs: _int(raw['workedMs']), spentUsd: _double(raw['spentUsd']));

/// The step of its plan that the agent of a Spec is on, in its own words.
typedef PlanStep = ({int number, int of, String text});

PlanStep? _step(Object? raw) => raw is! Map || _text(raw['text']) == null ? null : (number: _int(raw['number']), of: _int(raw['of']), text: raw['text'] as String);

/// What a Spec has worked and spent on the computer that has it, which is what its limits count.
class SpecUsage {
  final int? workedMs;
  final int turns;

  /// Its agent works: the time goes on from what was read.
  final bool isGoing;
  final PlanStep? step;

  /// Null: the provider does not say what it costs.
  final double? spentUsd;
  final bool turnLive;

  /// With what the other computers did. Null: no other has worked on it.
  final SpecTotal? total;
  const SpecUsage({this.workedMs, this.turns = 0, this.isGoing = false, this.step, this.spentUsd, this.turnLive = false, this.total});

  /// The figures where only one fits.
  int? get wholeWorkedMs => total?.workedMs ?? workedMs;
  double? get wholeSpentUsd => total == null ? spentUsd : total!.spentUsd;

  static SpecUsage? fromJson(Object? raw) => raw is! Map ? null : SpecUsage(workedMs: raw['workedMs'] is num ? _int(raw['workedMs']) : null, turns: _int(raw['turns']), isGoing: raw['workingSince'] != null, step: _step(raw['step']), spentUsd: _double(raw['spentUsd']), turnLive: raw['turnLive'] == true, total: _total(raw['total']));
}

/// One thing the supervisor of a rail did.
class RailLogLine {
  /// `started`, `continued`, `warned-budget`, `warned-no-progress`, `woken-ci`,
  /// `woken-conflict`, `stopped`, `finished`, `ended-budget`, `ended-failure`,
  /// `ended-mission`, `resumed`, `rejoined`, `slept`, `closed`, or what it waits for:
  /// `waiting-quota`, `waiting-network`, `waiting-provider`, `waiting-signin`, `waiting-engine`,
  /// `waiting-limit`, `waiting-delivery`, `waiting-ci` or `waiting-queue`.
  final String code;
  final DateTime? at;

  /// Of a wait, what was said; of `slept` and `closed`, from when to when (`<from>/<to>`).
  final String? detail;

  /// It finished and there were no checks to wait for: nobody but its own verification has said that it works.
  final bool unchecked;
  const RailLogLine({required this.code, this.at, this.detail, this.unchecked = false});

  static RailLogLine? fromJson(Object? raw) => raw is! Map ? null : RailLogLine(code: '${raw['code'] ?? ''}', at: DateTime.tryParse('${raw['at'] ?? ''}'), detail: _text(raw['detail']), unchecked: raw['checks'] == 'none');
}

/// What a paused rail says of its wait: when it is tried again, unless somebody has to do something first, and what was said to it.
typedef RailWait = ({DateTime? next, String? said});

RailWait? _wait(Object? raw) => raw is! Map ? null : (next: DateTime.tryParse('${raw['next'] ?? ''}'), said: _text(raw['said']));

/// Nothing of the Spec goes on until what its rail waits for is back.
bool isPaused(String? standing) => standing?.startsWith('paused-') ?? false;

/// What waits for the person on a Spec, in the order it is shown.
class PersonTask {
  /// `amendment`, `deliver`, `redeliver`, `stopped`, `findings` or `fill-in`.
  final String kind;
  final SpecAmendment? amendment;
  final SpecStop? stop;

  /// What was left empty for the person to give (`fill-in`).
  final SpecDecision? decision;

  /// The findings that still block (`findings`).
  final List<String> refs;
  const PersonTask(this.kind, {this.amendment, this.stop, this.decision, this.refs = const []});

  /// What tells one task from another when a new one arrives.
  String get key => amendment?.id ?? decision?.id ?? kind;
}

/// Everything the panel shows of one Spec (`options.op: "state"`).
class SpecStanding {
  final SpecRecord record;
  final SpecSummary summary;
  final SpecRules rules;

  /// The rules this Spec has of its own (the rest are the project's).
  final Set<String> changedRules;
  final List<DeliveryGap> gaps;
  final SpecUsage? usage;
  final LastVerification? lastVerification;

  /// The content as it is now, named: a verification of the same content is current.
  final String? candidateHash;

  /// How its rail stands: `working`, `delivering`, `queued`, `watching-ci`, `stopped`,
  /// `delivered`, or paused by what it waits for (`paused-quota`, `paused-network`,
  /// `paused-provider`, `paused-signin`, `paused-engine`, `paused-limit`). Null when it is not on one.
  final String? standing;
  final RailWait? wait;

  /// The person wrote to its rail: it is with them, and goes back to it by itself.
  final bool goesBack;
  final bool delivering;

  /// Desktop found work since the last delivery that is not in the pull request.
  final bool undelivered;

  /// An Intent: something in it has not been read by the fresh reader.
  final bool unread;
  final List<RailLogLine> log;
  final String? branch;

  /// The project's repositories a Spec can be built in, when it has several (Desktop names them).
  final List<SpecRepositoryRef> repositories;
  String repositoryName(String id) => repositories.where((r) => r.id == id).firstOrNull?.name ?? id;

  /// Another computer has it (see [SpecSummary.elsewhere]).
  final String? elsewhere;

  /// Another computer has it, also when that one does what is asked from here.
  final String? at;

  /// What whoever answers cannot know, by its name (`lastVerification`…): that it is
  /// missing says nothing about the Spec.
  final Set<String> notKnown;

  /// The yes that saved it can still be taken back: nothing has been built.
  final bool undoable;

  /// The yes that Desktop itself holds until the Intent is read, whoever gave it. Null when Desktop does not say.
  final HeldYes? kept;

  /// A yes that waited there and did not go ahead, until they give it again or change something of it.
  final LapsedYes? lapsed;

  /// The Intent as they had it in front when they gave that one.
  final SpecRecord? had;

  /// Where what was built can be seen from the network of the computer, while it waits for the word that delivers it.
  final List<String> seeAt;

  /// Nothing can be built yet in these repositories: nobody has committed anything in them.
  final List<BareRepository> noCommits;

  /// Desktop did not answer: this is how it stood when it last did.
  final bool remembered;
  const SpecStanding({
    required this.record,
    required this.summary,
    this.rules = const SpecRules(),
    this.changedRules = const {},
    this.gaps = const [],
    this.usage,
    this.lastVerification,
    this.candidateHash,
    this.standing,
    this.wait,
    this.goesBack = false,
    this.delivering = false,
    this.undelivered = false,
    this.unread = false,
    this.log = const [],
    this.branch,
    this.repositories = const [],
    this.elsewhere,
    this.at,
    this.notKnown = const {},
    this.undoable = false,
    this.kept,
    this.lapsed,
    this.had,
    this.seeAt = const [],
    this.noCommits = const [],
    this.remembered = false,
  });

  factory SpecStanding.fromJson(Map<String, dynamic> j, {String? elsewhere, String? at, bool remembered = false}) {
    final record = SpecRecord.fromJson(j['record']);
    final repositories = _maps(_map(j['workspace'])['repositories']);
    return SpecStanding(
      record: record,
      summary: SpecSummary.fromJson(j['summary'] is Map ? {..._map(j['summary']), 'ref': ?_text(j['ref'])} : {'id': record.id, 'state': record.state, 'title': record.title}),
      rules: SpecRules.fromJson(j['rules']),
      changedRules: _map(_map(j['record'])['rules']).keys.toSet(),
      gaps: _maps(j['gaps']).map(DeliveryGap.fromJson).toList(),
      usage: SpecUsage.fromJson(j['usage']),
      lastVerification: LastVerification.fromJson(j['lastVerification']),
      candidateHash: _text(j['candidateHash']),
      standing: _text(j['standing']),
      wait: _wait(j['wait']),
      goesBack: j['goesBack'] == true,
      delivering: j['delivering'] == true,
      undelivered: j['undelivered'] == true,
      unread: j['unread'] == true,
      log: [for (final l in _maps(_map(j['supervisor'])['log'])) ?RailLogLine.fromJson(l)],
      branch: repositories.isEmpty ? null : _text(repositories.first['branch']),
      repositories: [for (final r in _maps(j['repositories'])) ?SpecRepositoryRef.fromJson(r)],
      elsewhere: elsewhere,
      at: at ?? elsewhere,
      notKnown: _strings(j['notKnown']).toSet(),
      undoable: j['undoable'] == true,
      kept: _heldYes(j),
      lapsed: lapsedYesOf(j['lapsed']),
      had: j['had'] is Map ? SpecRecord.fromJson(j['had']) : null,
      seeAt: _strings(_map(j['seeAt'])['network']),
      noCommits: [for (final r in _maps(j['noCommits'])) (id: '${r['id'] ?? ''}', name: '${r['name'] ?? ''}', hasFiles: r['hasFiles'] == true)],
      remembered: remembered,
    );
  }

  /// Whether the last verification describes the content as it is now.
  bool get verificationCurrent => lastVerification != null && candidateHash != null && lastVerification!.candidateHash == candidateHash;

  /// How a criterion stands: `unproven`, `proven`, `verified` (it passed on
  /// the content as it is now), `judgement` or `retired`.
  String criterionStanding(SpecCriterion criterion) {
    if (criterion.retired) return 'retired';
    if (criterion.judgement) return 'judgement';
    final proof = record.proofOf(criterion.id);
    if (proof == null || gaps.any((gap) => gap.notAccepted && gap.refs.contains(criterion.id))) return 'unproven';
    return candidateHash != null && proof.passedOn == candidateHash ? 'verified' : 'proven';
  }

  bool get pendingDelivery => record.state == 'delivered' && undelivered && (record.mode ?? 'live') == 'live';

  List<PersonTask> get personTasks {
    final last = [
      if (record.state == 'stopped' && record.stop != null) PersonTask('stopped', stop: record.stop),
      // With the person present the gate checks everything and then waits for their word.
      if (record.state == 'building' && !record.alone && gaps.isEmpty) const PersonTask('deliver'),
      // The reviews ran out and findings still block: only the person can say it goes out as it is.
      if ((record.state == 'building' && !record.alone || pendingDelivery) && gaps.isNotEmpty && record.reviewsExhausted && gaps.every((g) => g.kind == 'findings'))
        PersonTask('findings', refs: [for (final g in gaps) ...g.refs])
      else if (pendingDelivery && record.pendingAmendments.isEmpty && !gaps.any((g) => g.kind == 'proof' || g.kind == 'amendment'))
        const PersonTask('redeliver'),
    ];
    return [
      for (final a in record.pendingAmendments) PersonTask('amendment', amendment: a),
      ...last,
      // It holds nothing back, so while it is built it waits for the last question. From then on it has to be in its place before anybody else sees the work.
      if (last.isNotEmpty || record.state == 'delivered')
        for (final d in record.toFillIn) PersonTask('fill-in', decision: d),
    ];
  }

  /// How much of each limit is used, 0 to 1; null where there is no limit or
  /// the figure is not known.
  ({double? time, double? spend}) get limitUsed {
    final u = usage;
    final minutes = rules.minutes, spend = rules.spendUsd;
    double clamp(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
    return (
      time: u?.workedMs != null && minutes != null && minutes > 0 ? clamp(u!.workedMs! / (minutes * 60000)) : null,
      spend: u != null && spend != null && spend > 0 && u.spentUsd != null ? clamp(u.spentUsd! / spend) : null,
    );
  }
}

/// A Spec the agent builds with nobody present, as one row of the rails list.
class RailRow {
  final int id;
  final String? ref;
  final String title;

  /// See [SpecStanding.standing].
  final String standing;
  final RailWait? wait;
  final String? conversationId;
  final SpecStop? stop;
  final int workedMs;

  /// See [SpecUsage.isGoing].
  final bool isGoing;
  final PlanStep? step;
  final double? spentUsd, limitMinutes;

  /// See [SpecUsage.total].
  final SpecTotal? total;
  final int criteria, proven;
  final RailLogLine? last;
  final String? prUrl;

  /// Another computer builds it (see [SpecSummary.elsewhere]).
  final String? elsewhere;
  const RailRow({
    required this.id,
    this.ref,
    this.title = '',
    this.standing = 'queued',
    this.wait,
    this.conversationId,
    this.stop,
    this.workedMs = 0,
    this.isGoing = false,
    this.step,
    this.spentUsd,
    this.limitMinutes,
    this.total,
    this.criteria = 0,
    this.proven = 0,
    this.last,
    this.prUrl,
    this.elsewhere,
  });

  factory RailRow.fromJson(Map<String, dynamic> j) {
    final limit = _map(j['limit']), criteria = _map(j['criteria']);
    return RailRow(
      id: _int(j['id']),
      ref: _text(j['ref']),
      title: '${j['title'] ?? ''}',
      standing: '${j['standing'] ?? 'queued'}',
      wait: _wait(j['wait']),
      conversationId: _text(j['conversationId']),
      stop: SpecStop.fromJson(j['stop']),
      workedMs: _int(j['workedMs']),
      isGoing: j['workingSince'] != null,
      step: _step(j['step']),
      spentUsd: _double(j['spentUsd']),
      limitMinutes: _double(limit['minutes']),
      total: _total(j['total']),
      criteria: _int(criteria['total']),
      proven: _int(criteria['proven']),
      last: RailLogLine.fromJson(j['last']),
      prUrl: _text(j['prUrl']),
      elsewhere: _elsewhere(j['hold']),
    );
  }

  /// Whether it still moves by itself (the list keeps reading it).
  bool get moving => standing != 'stopped' && standing != 'delivered';

  /// What was done in it, by every computer that worked on it.
  int get wholeWorkedMs => total?.workedMs ?? workedMs;
}

/// A project's rails and how many may work at once.
class SpecRails {
  final List<RailRow> rails;

  /// Null when nobody says it: it is of each computer.
  final int? capacity;
  const SpecRails({this.rails = const [], this.capacity});

  int get working => rails.where((r) => r.standing == 'working' || r.standing == 'delivering').length;
}

/// What is over on the rails: a chain, or one Spec that was built alone.
class ArchivedRail {
  final bool isChain, cancelled;

  /// `K1`, or the number of the Spec.
  final String id;
  final String name;

  /// When it finished or was cancelled.
  final DateTime? at;

  /// How many of its Specs were completed, of all it had.
  final int done, total;
  final String? prUrl;

  /// What it delivered is known to be merged; false when nobody noted it.
  final bool merged;
  final List<ChainMember> members;
  const ArchivedRail({required this.id, this.isChain = true, this.cancelled = false, this.name = '', this.at, this.done = 0, this.total = 0, this.prUrl, this.merged = false, this.members = const []});

  factory ArchivedRail.fromJson(Map<String, dynamic> j) => ArchivedRail(
    id: '${j['id'] ?? ''}',
    isChain: j['kind'] != 'spec',
    cancelled: j['outcome'] == 'cancelled',
    name: '${j['name'] ?? ''}',
    at: DateTime.tryParse('${j['at'] ?? ''}'),
    done: _int(j['done']),
    total: _int(j['total']),
    prUrl: _text(j['prUrl']),
    merged: j['merged'] == true,
    members: [for (final e in (j['members'] is List ? j['members'] as List : const [])) if (e is Map) ChainMember.fromJson(Map<String, dynamic>.from(e))],
  );
}

/// One Spec of a chain, as the chain's card shows it.
class ChainMember {
  final int id;
  final String title;
  final SpecState state;
  final String? mode, conversationId;
  final int criteria, proven;
  final SpecStop? stop;

  /// Nothing is left to do on it before the next one starts.
  final bool finished;

  /// The chain was launched and this Spec waits for that one.
  final int? waitsFor;

  /// How its rail stands, while it is on one: a delivered Spec still watching its checks is not done.
  final String? standing;

  /// Still an Intent in a chain that was launched: how much it asks that only the person can answer. They may before its turn.
  final int asks;
  const ChainMember({
    required this.id,
    this.title = '',
    this.state = 'intent',
    this.mode,
    this.conversationId,
    this.criteria = 0,
    this.proven = 0,
    this.stop,
    this.finished = false,
    this.waitsFor,
    this.standing,
    this.asks = 0,
  });

  factory ChainMember.fromJson(Map<String, dynamic> j) {
    final criteria = _map(j['criteria']);
    return ChainMember(
      id: _int(j['id']),
      title: '${j['title'] ?? ''}',
      state: '${j['state'] ?? 'intent'}',
      mode: _text(j['mode']),
      conversationId: _text(j['conversationId']),
      criteria: _int(criteria['total']),
      proven: _int(criteria['proven']),
      stop: SpecStop.fromJson(j['stop']),
      finished: j['finished'] == true,
      waitsFor: j['waitsFor'] is num ? (j['waitsFor'] as num).toInt() : null,
      standing: _text(j['standing']),
      asks: _int(j['asks']),
    );
  }
}

/// A chain: several saved Specs in order, launched at once and built one
/// after another on one branch, ending in one pull request.
class SpecChain {
  final String id, name;

  /// `draft` (being put together), `running`, `held` or `done`.
  final String state;

  /// `plan` (something is still an Intent), `ready`, `working`, `asks` (it is
  /// the turn of an Intent they have not agreed to), `checks` (the last
  /// delivery waits for its checks), `stopped` (a Spec stopped and waits for
  /// the person), `held` or `done`.
  final String standing;
  final int total, done;

  /// The Spec being built, waited for or next to start.
  final int? current;

  /// The mission whose plan it is.
  final String? conversationId;

  /// Why Desktop itself held it, and, when that is that one of its Specs could not start, which one and what refused it.
  final String? heldReason;
  final HeldStart? heldStart;
  final String? branch, prUrl;

  /// Who builds its Specs: the agent the person chose, else the one of the
  /// mission that planned it, else the project's (`provider`, `model`, `effort`).
  final ({String provider, String? model, String? effort})? builtBy;
  final List<ChainMember> members;

  /// Another computer has it: which one, in Desktop's words. It is only read here.
  final String? elsewhere;

  /// The same, also when that one does what is asked from here.
  final String? at;

  /// A plan that is still being defined: how all its Intents stand together. Null
  /// once it is saved, and from a Desktop that does not say it.
  final IntentView? intent;

  /// The Auto Check that goes through all its Intents, one after another.
  final PlanAutoCheck? autoCheck;

  /// The yes to the whole plan that Desktop holds until it is read, and the one that did not go ahead (see [SpecStanding.kept] and [SpecStanding.lapsed]).
  final HeldYes? kept;
  final LapsedYes? lapsed;

  /// Not launched yet, and its building is being started this way (`live` or `alone`).
  final String? starting;

  /// Desktop did not answer: this is how it stood when it last did.
  final bool remembered;
  const SpecChain({required this.id, this.name = '', this.state = 'draft', this.standing = 'plan', this.total = 0, this.done = 0, this.current, this.conversationId, this.heldReason, this.heldStart, this.branch, this.builtBy, this.prUrl, this.members = const [], this.elsewhere, this.at, this.intent, this.autoCheck, this.kept, this.lapsed, this.starting, this.remembered = false});

  factory SpecChain.fromJson(Map<String, dynamic> j, {bool remembered = false}) => SpecChain(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? ''}',
    // The row of a chain another computer has carries what can be decided there in place of the word.
    state: j['state'] is Map
        ? switch (j['standing']) { 'plan' || 'ready' => 'draft', 'held' => 'held', 'done' => 'done', _ => 'running' }
        : '${j['state'] ?? 'draft'}',
    elsewhere: _elsewhere(j['state'] is Map ? _map(j['state'])['hold'] : j['hold']),
    at: _at(j['state'] is Map ? _map(j['state'])['hold'] : j['hold']),
    standing: '${j['standing'] ?? 'plan'}',
    total: _int(j['total']),
    done: _int(j['done']),
    current: j['current'] is num ? (j['current'] as num).toInt() : null,
    conversationId: _text(j['conversationId']),
    heldReason: _text(j['heldReason']),
    heldStart: heldStartOf(j['heldStart']),
    branch: _text(j['branch']),
    prUrl: _text(j['prUrl']),
    builtBy: _text(_map(j['builtBy'])['provider']) == null ? null : (provider: _text(_map(j['builtBy'])['provider'])!, model: _text(_map(j['builtBy'])['model']), effort: _text(_map(j['builtBy'])['effort'])),
    members: [for (final e in (j['members'] is List ? j['members'] as List : const [])) if (e is Map) ChainMember.fromJson(Map<String, dynamic>.from(e))],
    intent: IntentView.fromJson(j['intent']),
    autoCheck: PlanAutoCheck.fromJson(j['autoCheck']),
    kept: _heldYes(j),
    lapsed: lapsedYesOf(j['lapsed']),
    starting: _text(j['starting']),
    remembered: remembered,
  );

  bool get launched => state != 'draft';
  bool get autoChecking => autoCheck?.state == 'running';

  /// Its pull request was closed without being merged: launching it again builds its Specs again, or it is given up.
  bool get prClosed => heldReason == 'prClosed';

  /// Nothing is left to do on it: closed, or every Spec finished and Desktop has not closed it yet.
  bool get over => state == 'done' || standing == 'done';

  /// Every Spec of it was closed or discarded: it is among the archived ones. One delivered and not merged is still active.
  bool get archived => members.isNotEmpty && members.every((m) => m.state == 'closed' || m.state == 'discarded');

  /// Something it delivered is still to be merged.
  bool get unmerged => standing == 'done' && members.any((m) => m.state == 'delivered');

  /// Something on it waits for the person: it is the turn of one they have not
  /// agreed to, a Spec stopped, or Desktop held it and says why.
  bool get needsPerson => standing == 'asks' || standing == 'stopped' || (standing == 'held' && heldReason != null);

  /// How the Spec it is at stands, when that is paused: nothing of the chain goes on meanwhile.
  String? get pause {
    final rail = standing == 'working' || standing == 'checks' ? members.where((m) => m.id == current).firstOrNull?.standing : null;
    return isPaused(rail) ? rail : null;
  }

  /// Intents of it that are not saved yet.
  int get unsaved => members.where((m) => m.state == 'intent').length;

  /// The place of a Spec in it, from 1; null when it is not in it.
  int? placeOf(int specId) {
    final index = members.indexWhere((m) => m.id == specId);
    return index == -1 ? null : index + 1;
  }
}

/// The chain a Spec is in, if any.
SpecChain? chainOfSpec(Iterable<SpecChain> chains, int specId) {
  for (final chain in chains) {
    if (chain.placeOf(specId) != null) return chain;
  }
  return null;
}

/// The plan a mission holds: its newest chain that is not finished, else its newest one.
SpecChain? planOfMission(Iterable<SpecChain> chains, String missionId) {
  final own = [for (final chain in chains) if (chain.conversationId == missionId) chain];
  if (own.isEmpty) return null;
  final open = [for (final chain in own) if (!chain.over) chain];
  return open.isNotEmpty ? open.last : own.last;
}

/// The Spec a board card shows when it has no record: a spec from before
/// Specs had criteria reads as an Intent to complete, unless its card is
/// already done or cancelled.
SpecState cardSpecState(String cardStatus, SpecSummary? summary) => summary?.state ?? (cardStatus == 'done' ? 'closed' : cardStatus == 'cancelled' ? 'discarded' : 'intent');

/// One pull request of a delivery, and whether GitHub lets it be merged now.
class MergePr {
  final String url;
  final int? number;

  /// ready, checks-pending, checks-failing, conflict, needs-review, behind,
  /// blocked, checking, merged, closed or unknown.
  final String state;
  final bool draft;

  /// The branch it merges into.
  final String? base;
  const MergePr({required this.url, this.number, this.state = 'unknown', this.draft = false, this.base});

  /// `#28`, or its address when it has no number.
  String get name => number != null ? '#$number' : url;

  factory MergePr.fromJson(Map<String, dynamic> j) => MergePr(
    url: '${j['url'] ?? ''}',
    number: j['number'] is num ? (j['number'] as num).toInt() : null,
    state: '${j['state'] ?? 'unknown'}',
    draft: j['draft'] == true,
    base: _text(j['base']),
  );
}

/// The same of a branch that stayed on the computer, because its repository has no remote: Git says it there.
class MergeBranch {
  /// Where it is, the branch, and the one it goes into.
  final String repository, branch, base;

  /// ready, conflict, undelivered, uncommitted, busy, merged, gone or unknown.
  final String state;

  /// What holds it back, when it is some files.
  final List<String> files;
  const MergeBranch({required this.repository, required this.branch, required this.base, this.state = 'unknown', this.files = const []});

  factory MergeBranch.fromJson(Map<String, dynamic> j) =>
      MergeBranch(repository: '${j['repository'] ?? ''}', branch: '${j['branch'] ?? ''}', base: '${j['base'] ?? 'main'}', state: '${j['state'] ?? 'unknown'}', files: _strings(j['files']));
}

/// What a Spec, or a chain, delivered, and whether the person can merge it
/// now: Desktop reads it from GitHub, or from Git where there is no remote,
/// and merges it itself when asked.
class MergeView {
  /// ready: every open pull request can be merged now. waiting: one cannot
  /// yet ([reason]). merged: all are in. none: nothing to merge here.
  final String state;
  final String? reason;
  final List<MergePr> pullRequests;
  final List<MergeBranch> branches;
  /// What is on its remote with no pull request, because it could not be opened ([reason] not-opened):
  /// why (no-tool, signed-out or refused), when it is known, and what GitHub said.
  final List<({String branch, String? why, String? detail})> unopened;
  final String? chain;

  /// What was left empty in what goes in, for the person to give before it is published. It holds nothing back.
  final List<({int spec, String text})> toFillIn;

  /// The name of the other computer that has it: it is merged there, or here once this one goes on with it.
  final String? elsewhere;

  /// The Spec whose agent can put right what holds it back ([reason]
  /// conflict, checks-failing or behind).
  final int? resolver;

  /// What that agent was asked to put right and is at: the pull request has
  /// not moved since.
  final String? resolving;
  const MergeView({this.state = 'none', this.reason, this.pullRequests = const [], this.branches = const [], this.unopened = const [], this.chain, this.toFillIn = const [], this.elsewhere, this.resolver, this.resolving});

  /// Its agent can be asked to put it right now.
  bool get resolvable => !ready && resolving == null && resolver != null && const {'conflict', 'checks-failing', 'behind'}.contains(reason);

  bool get ready => state == 'ready';

  /// Nothing will change here by itself: no need to read it again.
  bool get settled => state == 'merged' || state == 'none';
  List<MergePr> get open => [for (final pr in pullRequests) if (pr.state != 'merged') pr];

  /// The branches of the computer that are not in yet, and the one that holds the rest back when no pull request does.
  List<MergeBranch> get here => [for (final branch in branches) if (branch.state != 'merged') branch];
  MergeBranch? get held => open.any((pr) => pr.state == reason) ? null : here.where((branch) => branch.state == reason).firstOrNull;
  String get base => [...open.map((pr) => pr.base), ...here.map((branch) => branch.base)].whereType<String>().firstOrNull ?? 'main';
  String get names => {...open.map((pr) => pr.name), ...here.map((branch) => branch.branch), ...unopened.map((part) => part.branch)}.join(', ');

  factory MergeView.fromJson(Map<String, dynamic> j) => MergeView(
    state: '${j['state'] ?? 'none'}',
    reason: _text(j['reason']),
    pullRequests: _maps(j['pullRequests']).map(MergePr.fromJson).toList(),
    branches: _maps(j['branches']).map(MergeBranch.fromJson).toList(),
    unopened: [for (final part in _maps(j['unopened'])) (branch: '${part['branch'] ?? ''}', why: _text(part['why']), detail: _text(part['detail']))],
    chain: _text(j['chain']),
    toFillIn: [for (final empty in _maps(j['toFillIn'])) (spec: _int(empty['spec']), text: '${empty['text'] ?? ''}')],
    elsewhere: _text(j['elsewhere']),
    resolver: j['resolver'] is num ? (j['resolver'] as num).toInt() : null,
    resolving: _text(_map(j['resolving'])['reason']),
  );
}

/// A criterion that a choice would write: a new one, or other words for the one named.
class PreparedCriterion {
  final String? id, shown;
  final String text;

  /// Null: as the one it rewords.
  final bool? judgement;
  const PreparedCriterion({this.id, required this.text, this.shown, this.judgement});

  factory PreparedCriterion.fromJson(Map<String, dynamic> j) =>
      PreparedCriterion(id: _text(j['id']), text: '${j['text'] ?? ''}', shown: _text(j['shown']), judgement: j['kind'] == null ? null : j['kind'] == 'judgement');
}

/// One answer a question offers, or the other way of a decision: its words,
/// what choosing it writes and what to be careful with if it is chosen.
class QuestionOption {
  final String text;
  final bool recommended;
  final List<PreparedCriterion> criteria;
  final String? careful;

  /// The criteria (`C3`) and the decisions (`D2`) that go with it, and what the outcome and how it will be seen say then.
  final List<String> drop;
  final String? outcome, seeing;
  const QuestionOption({required this.text, this.recommended = false, this.criteria = const [], this.careful, this.drop = const [], this.outcome, this.seeing});

  factory QuestionOption.fromJson(Map<String, dynamic> j) => QuestionOption(
    text: '${j['text'] ?? ''}',
    recommended: j['recommended'] == true,
    criteria: _maps(j['criteria']).map(PreparedCriterion.fromJson).toList(),
    careful: _text(j['careful']),
    drop: _strings(j['drop']),
    outcome: _text(j['outcome']),
    seeing: _text(j['seeing']),
  );
}

/// How the card of an Intent stands, as Desktop works it out.
class IntentView {
  /// `incomplete`, `checking`, `failed`, `asks` (a question without a
  /// recommended answer waits), `unread` or `ready`.
  final String stage;

  /// Questions nobody has touched, with a recommended answer or without.
  final int asks;
  final bool small;

  /// False: it was written without opening the project.
  final bool looked;

  /// Which Intent the person has in front. Their yes sends it back, so that it
  /// never agrees to one they have not seen.
  final String version;

  /// The same of its words alone: nothing that comes and goes while it is read moves it.
  final String words;

  /// Of a plan: the Spec it starts with, and how that one stands.
  final ({int id, String stage, int asks})? first;
  const IntentView({required this.stage, this.asks = 0, this.small = false, this.looked = true, this.version = '', this.words = '', this.first});

  /// How it stands for whoever is asked to build it with them: a plan starts with
  /// its first Spec, so what a later one lacks, or asks, waits for its turn.
  String get stageToBuild => first != null && (stage == 'asks' || stage == 'incomplete') ? first!.stage : stage;

  static IntentView? fromJson(Object? raw) => raw is Map && _text(raw['stage']) != null
      ? IntentView(
          stage: raw['stage'] as String,
          asks: _int(raw['asks']),
          small: raw['small'] == true,
          looked: raw['looked'] != false,
          version: '${raw['version'] ?? ''}',
          words: '${raw['words'] ?? ''}',
          first: _text(_map(raw['first'])['stage']) == null ? null : (id: _int(_map(raw['first'])['id']), stage: '${_map(raw['first'])['stage']}', asks: _int(_map(raw['first'])['asks'])),
        )
      : null;
}

/// How the fresh reader's look at an Intent goes.
class IntentReading {
  /// `reading`, `settling` (the agent has the marks), `done`, `failed` or `not-looked`.
  final String state;

  /// It failed for something that passes: `quota`, `network`, `provider` or `signin`.
  final String? why;

  /// The agent is writing in what the person has just chosen.
  final bool theirs;

  /// The criteria reworded after its last look.
  final Set<String> after;
  const IntentReading({required this.state, this.why, this.theirs = false, this.after = const {}});

  static IntentReading? fromJson(Object? raw) =>
      raw is Map && _text(raw['state']) != null ? IntentReading(state: raw['state'] as String, why: _text(raw['why']), theirs: raw['theirs'] == true, after: _strings(_map(raw['after'])['criteria']).toSet()) : null;
}

/// An Auto Check that settles by itself all that is left, up to the save.
class SpecAutoCheck {
  /// `running`, `saved`, `needs-you`, `stopped` or `failed`.
  final String state;

  /// Why it ended without saving it: `marks`, `passes`, `person`, `edited`, `interrupted` or `specrails`.
  final String? reason;

  /// Which of its readings it is at, and how many it makes at most.
  final int pass, maxPasses;
  const SpecAutoCheck({required this.state, this.reason, this.pass = 1, this.maxPasses = 1});

  bool get running => state == 'running';

  static SpecAutoCheck? fromJson(Object? raw) => raw is Map && _text(raw['state']) != null
      ? SpecAutoCheck(state: raw['state'] as String, reason: _text(raw['reason']), pass: _int(raw['pass']), maxPasses: _int(raw['maxPasses']))
      : null;
}

/// The same for a whole plan, one Intent after another.
class PlanAutoCheck {
  /// `running`, `done`, `stopped` (by the person) or `failed`.
  final String state;

  /// How many Intents it goes through, and how many it has gone through.
  final int total, done;
  const PlanAutoCheck({required this.state, this.total = 0, this.done = 0});

  static PlanAutoCheck? fromJson(Object? raw) => raw is Map && _text(raw['state']) != null ? PlanAutoCheck(state: raw['state'] as String, total: _int(raw['total']), done: _int(raw['done'])) : null;
}

/// The person's yes: when they gave it, what they asked to follow and, when it was in words, which.
class SpecAgreed {
  final String at;

  /// `live`, `alone` or `save`.
  final String then;
  final String? said;
  const SpecAgreed({this.at = '', required this.then, this.said});

  static SpecAgreed? fromJson(Object? raw) => raw is Map ? SpecAgreed(at: '${raw['at'] ?? ''}', then: '${raw['then'] ?? 'save'}', said: _text(_map(raw['said'])['text'])) : null;
}

/// A yes that waits in Desktop for the reading to end: what follows it (`live`,
/// `alone` or `save`), or null when none waits. [asks]: it was given to the
/// whole plan, and waits too for what this Spec asks them. [why]: it could not
/// be read (`quota`, `network`, `provider` or `signin`), and it is tried [again] by itself.
typedef HeldYes = ({String? then, bool asks, String? why, DateTime? again});

HeldYes? _heldYes(Map<String, dynamic> j) {
  if (!j.containsKey('kept')) return null;
  final kept = _map(j['kept']);
  return (then: _text(kept['then']), asks: kept['asks'] == true, why: _text(kept['why']), again: DateTime.tryParse('${kept['again']}')?.toLocal());
}

/// A yes that waited and did not go ahead: there is something they had not seen
/// (`changed`), reading it left a mark (`marks`), it asks them something
/// (`asks`), it could not be read (`unread`), or it was `refused`, for [refusal].
typedef LapsedYes = ({String then, String at, String why, NotStarted refusal});

LapsedYes? lapsedYesOf(Object? raw) => raw is Map && _text(raw['why']) != null
    ? (then: '${raw['then'] ?? 'save'}', at: '${raw['at'] ?? ''}', why: raw['why'] as String, refusal: (reason: '${raw['reason'] ?? ''}', code: '${raw['code'] ?? ''}', about: _strings(raw['details'])))
    : null;

/// What comes after an Intent, defined too once they ask for it: its agent writes it as the next steps of a plan. It can be
/// asked for (`offered`), that is under way (`writing`), or it was not written (`failed`), for [why]: what its agent needs was
/// away, somebody `stopped` it, or its turn ended without all of it (`unfinished`).
typedef RestOfPlan = ({String state, String? why});

RestOfPlan? _restOf(Object? raw) => raw is Map && const {'offered', 'writing', 'failed'}.contains(raw['state']) ? (state: raw['state'] as String, why: _text(raw['why'])) : null;

/// A repository with no commit at all. [hasFiles]: a first one leaves out what is in its folder.
typedef BareRepository = ({String id, String name, bool hasFiles});

/// The sketch that was agreed on; the page itself is asked for apart.
class SpecSketch {
  final String hash;
  final String? note;
  const SpecSketch({required this.hash, this.note});

  static SpecSketch? fromJson(Object? raw) => raw is Map ? SpecSketch(hash: '${raw['hash'] ?? ''}', note: _text(raw['note'])) : null;
}

/// What the agent saw in the project while defining: where to start, never what to do.
class SpecFound {
  final List<({String path, String? symbol, String why})> places;
  final String? today;
  final List<String> reuse, commands, discarded;

  /// How far the folder of the person is from where a build starts ([FolderBase.ref]), in commits, where they are not the same.
  final List<FolderBase> base;
  const SpecFound({this.places = const [], this.today, this.reuse = const [], this.commands = const [], this.discarded = const [], this.base = const []});

  /// It has nothing of what was seen in the project.
  bool get isEmpty => places.isEmpty && today == null && reuse.isEmpty && commands.isEmpty && discarded.isEmpty;

  static SpecFound? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final found = SpecFound(
      places: [for (final p in _maps(raw['places'])) (path: '${p['path'] ?? ''}', symbol: _text(p['symbol']), why: '${p['why'] ?? ''}')],
      today: _text(raw['today']),
      reuse: _strings(raw['reuse']),
      commands: _strings(raw['commands']),
      discarded: _strings(raw['discarded']),
      base: [for (final b in _maps(raw['base'])) (repositoryId: '${b['repositoryId'] ?? ''}', ref: '${b['ref'] ?? ''}', behind: _int(b['behind']), ahead: _int(b['ahead']))],
    );
    return found.isEmpty && found.base.isEmpty ? null : found;
  }
}

/// The folder of a repository against what a build of it starts from.
typedef FolderBase = ({String repositoryId, String ref, int behind, int ahead});
