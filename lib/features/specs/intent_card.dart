import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/intent_card.dart';
import '../../data/intent_change.dart';
import '../../data/intent_providers.dart';
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import 'intent_acts.dart';
import 'intent_card_parts.dart';
import 'intent_criteria.dart';
import 'intent_decisions.dart';
import 'intent_folds.dart';
import 'intent_gesture.dart';
import 'intent_questions.dart';
import 'intent_sight.dart';
import 'intent_sketch.dart';
import 'intent_state.dart';
import 'spec_actions.dart';
import 'spec_repositories.dart';
import 'spec_ui.dart';

/// Whether an Intent is shown as the card that one yes agrees to. With a
/// Desktop that does not know of it, it is edited part by part, as always.
bool isIntentCard(WidgetRef ref, SpecStanding standing) {
  if (standing.record.state != 'intent') return false;
  final edits = ref.watch(canSpecProvider('edit'));
  return standing.summary.intent != null ? !edits || ref.watch(canSpecProvider('agree')) : !edits && saysMoreThanBefore(standing.record);
}

/// Its agent is at work and has not written anything yet.
bool isBeingLookedAt(SpecStanding standing) => (standing.usage?.turnLive ?? false) && intentIsBlank(standing.record);

/// What has to be written before anybody can agree to it.
List<IntentGap> missingOf(SpecStanding standing) => [
  for (final gap in intentGaps(standing.record, buildable: standing.repositories.length))
    if (!const {'acceptance', 'questions', 'marks'}.contains(gap.kind)) gap,
];

/// An Intent as the person agrees to it: what it will do, what only they can
/// decide, what will be true at the end and what was decided for them.
/// Everything else is one line until it is opened. Each thing is corrected
/// where it is written; the gesture that agrees to it is at the foot of the screen.
class IntentCard extends ConsumerStatefulWidget {
  final SpecKey to;
  final SpecStanding standing;

  /// Its other actions, beside its name.
  final Widget? aside;
  const IntentCard({super.key, required this.to, required this.standing, this.aside});

  @override
  ConsumerState<IntentCard> createState() => IntentCardState();
}

class IntentCardState extends ConsumerState<IntentCard> with InSight {
  final _rest = GlobalKey<CardLineState>(), _marks = GlobalKey<CardLineState>(), _unwritten = GlobalKey();
  final _questions = QuestionPlaces();
  Timer? _timer;

  SpecRecord get _record => widget.standing.record;
  IntentView get _view => widget.standing.summary.intent ?? const IntentView(stage: '');
  bool get _readOnly => widget.standing.elsewhere != null || !ref.read(canSpecProvider('item'));

  @override
  void initState() {
    super.initState();
    // Desktop says that it changed only to whoever has the project open.
    _timer = Timer.periodic(keptPressEvery, (_) {
      if (_view.stage == 'checking' || (_record.autoCheck?.running ?? false) || isBeingLookedAt(widget.standing)) ref.invalidate(specStandingProvider(widget.to));
    });
    _begin();
  }

  @override
  void didUpdateWidget(IntentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _begin();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// The first time there is something to read, all of it is simply what it says.
  void _begin() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || intentIsBlank(_record)) return;
    ref.read(seenPartsProvider(widget.to).notifier).begin(_record, below: {for (final text in _below) carefulPart(text).key});
    look();
  });

  /// What to be careful with that has no room over the buttons, or there are none.
  List<String> get _below {
    final careful = carefulOf(_record);
    return _readOnly || !carefulFits(context, careful) ? careful : const [];
  }

  @override
  List<Unread> get unread {
    final to = toIntent(widget.to), had = ref.read(hadInFrontProvider(to));
    if (had == null) return const [];
    final parts = {for (final part in cardParts(_record)) part.key: part}, inside = {for (final part in _inside) part.key};
    GlobalKey? at(String part) => placeOf(saidAt(part)).currentContext != null ? placeOf(saidAt(part)) : inside.contains(part) && _rest.currentContext != null ? _rest : null;
    return [for (final part in newsIn(cardSays(_record), had)) (of: to, part: parts[part]!, at: at(part))];
  }

  @override
  void agree() => ref.read(seenPartsProvider(widget.to).notifier).agree(_record);

  /// What a small change keeps in one line: what was decided for them, how they will see it, and the folds.
  List<CardPart> get _inside {
    final aside = {for (final placed in _questions.of(_record).aside) questionPart(placed.question).key};
    return [
      for (final part in cardParts(_record))
        if (const {seeingPart, ...foldedParts}.contains(part.key) || part.key.startsWith('decision:') || aside.contains(saidAt(part.key))) part,
    ];
  }

  // ─── Taking them to what is needed ─────────────────────────────────────

  void _show(String place) => showPlace(placeOf(place));

  @override
  void goTo(String missing) {
    _show(missing);
    switch (missing) {
      case 'title' || 'problem' || 'outcome':
        _edit(missing);
      case 'criteria':
        addIntentCriterion(context, ref, widget.to);
    }
  }

  @override
  void goToQuestion() {
    if (unansweredQuestions(_record).firstOrNull case final placed?) _show(questionPart(placed.question).key);
  }

  @override
  void goToNews(String? at) {
    told(toIntent(widget.to), cardSays(_record));
    _goToPart(at);
  }

  @override
  void goToUnwritten([String? at]) => ref.read(intentActsProvider(widget.to)).unwrittenIn(_record).isEmpty ? _goToPart(at) : showPlace(_unwritten);

  void _goToPart(String? part) {
    // What is nowhere on it is looked for from the beginning.
    if (part == null) return _show('title');
    if (_inside.any((inside) => inside.key == part)) _rest.currentState?.open();
    _show(saidAt(part));
  }

  @override
  void goToMarks() {
    _rest.currentState?.open();
    onceShown(() {
      _marks.currentState?.open();
      _show('check');
    });
  }

  Future<void> _edit(String field) {
    // What it says is in front of them as they write.
    ref.read(seenPartsProvider(widget.to).notifier).see(cardParts(_record).where((part) => part.key == field));
    return editIntentText(
      context,
      ref,
      widget.to,
      field: field,
      title: context.tr(switch (field) {
        'title' => 'Title',
        'problem' => 'Problem',
        _ => 'Outcome',
      }),
      current: switch (field) {
        'title' => _record.title,
        'problem' => _record.problem,
        _ => _record.outcome,
      },
      hint: context.tr(_asks[field]!),
      minLines: field == 'title' ? 1 : 2,
    );
  }

  static const _asks = {'title': 'One line that names it', 'problem': 'Why this is worth doing', 'outcome': 'What will be true when it is done'};

  // ─── What it shows ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    ref.watch(canSpecProvider('item'));
    final record = _record, view = _view, readOnly = _readOnly, looking = isBeingLookedAt(widget.standing);
    final seen = ref.watch(seenPartsProvider(widget.to));
    final parts = {for (final part in cardParts(record)) part.key: part};
    Fresh fresh(String part) => switch (parts[part]) {
      null => Fresh.no,
      final part => freshOf(seen, part),
    };
    final (:theirs, :aside) = _questions.of(record);
    final going = ref.watch(intentActsProvider(widget.to).select((acts) => acts.changes));
    final first = view.stage == 'checking' ? null : unansweredQuestions(record).where((placed) => !going.answers(placed.question)).firstOrNull;
    final rest = _theRest(readOnly, aside), folds = _folds(readOnly);
    final repositories = Column(key: placeOf('repositories'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SpecRepositoriesSection(
        pid: widget.to.pid,
        standing: widget.standing,
        readOnly: readOnly,
        mark: freshSpan(context, fresh('repositories')),
        onChoose: (ids) => changeIntent(context, ref, widget.to, ChooseRepositories(ids)),
      ),
      if (sinceRead(context, seen, parts['repositories'], reads: (ids) => ids.split('\n').map(widget.standing.repositoryName).join(', ')) case final before?) Padding(padding: const EdgeInsets.only(top: 4), child: before),
    ]);
    Widget section(String title, Widget body) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Semantics(header: true, child: SpecHeading(context.tr(title))), body]);
    return Column(
      key: const ValueKey('intent-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: KeyedSubtree(
              key: placeOf('title'),
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  CardText(
                    record.title,
                    asks: context.tr(_asks['title']!),
                    style: TextStyle(fontSize: 15, height: 1.35, fontWeight: FontWeight.w600, color: c.textPrimary),
                    fresh: fresh('title'),
                    onEdit: readOnly || looking ? null : () => _edit('title'),
                  ),
                  if (sinceRead(context, seen, parts['title'], sentence: 'It used to be called: {text}') case final before?) Padding(padding: const EdgeInsets.only(bottom: 6), child: before),
                ]),
              ),
            ),
          ),
          ?widget.aside,
        ]),
        _State(to: widget.to, standing: widget.standing, view: view, looking: looking, readOnly: readOnly),
        if (!looking) ...[
          const SizedBox(height: 14),
          KeyedSubtree(
            key: placeOf(outcomePart),
            child: CardText(
              record.outcome,
              asks: context.tr(_asks['outcome']!),
              style: outcomeStyle(context),
              fresh: fresh(outcomePart),
              onEdit: readOnly ? null : () => _edit('outcome'),
            ),
          ),
          ?sinceRead(context, seen, parts[outcomePart]),
          if (record.problem.trim().isEmpty) KeyedSubtree(key: placeOf('problem'), child: CardText('', asks: context.tr(_asks['problem']!), style: const TextStyle(), onEdit: readOnly ? null : () => _edit('problem'))),
          IntentUnwritten(key: _unwritten, to: widget.to, record: record),
          if (theirs.isNotEmpty) ...[
            if (view.small) const SizedBox(height: 18) else Semantics(header: true, child: SpecHeading(context.tr('Yours to decide'))),
            for (final (index, placed) in theirs.indexed)
              Padding(
                key: ValueKey('intent-question-${placed.position}'),
                padding: EdgeInsets.only(top: index == 0 ? 4 : 22),
                child: KeyedSubtree(key: placeOf(questionPart(placed.question).key), child: IntentQuestion(to: widget.to, placed: placed, first: first?.position == placed.position, readOnly: readOnly)),
              ),
          ],
          KeyedSubtree(
            key: placeOf('criteria'),
            child: view.small
                ? Padding(padding: const EdgeInsets.only(top: 14), child: _criteria(readOnly))
                : readOnly && asAgreed(record).isEmpty
                ? const SizedBox.shrink()
                : section('When it is done', _criteria(readOnly)),
          ),
          if (record.completes case final later?)
            Padding(
              key: placeOf(completesPart),
              padding: const EdgeInsets.only(top: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                CardSaid(context.trf('Its last criteria are written later: {text}', {'text': later}), fresh: fresh(completesPart)),
                ?sinceRead(context, seen, parts[completesPart]),
              ]),
            ),
          if (!view.small)
            ...[...rest, ?_drawing(), repositories, ...folds]
          else ...[
            ?_drawing(),
            repositories,
            if (rest.isNotEmpty || folds.isNotEmpty)
              CardLine(key: _rest, text: context.tr('Details'), quiet: true, fresh: freshest(seen, _inside), freshInside: true, detail: (_) => Column(key: const ValueKey('intent-details'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [...rest, ...folds])),
          ],
          if (_below.isNotEmpty) const SizedBox(height: 12),
          for (final text in _below) KeyedSubtree(key: placeOf(carefulPart(text).key), child: CarefulLine(text, fresh: fresh(carefulPart(text).key))),
          if (hasLittleRoom(context)) IntentGesture(to: widget.to, onCard: true),
        ],
      ],
    );
  }

  Widget _criteria(bool readOnly) => IntentCriteria(to: widget.to, record: _record, plain: _view.small, readOnly: readOnly, placeOf: placeOf);

  /// How it will look. It is drawn to agree on that: it is never folded.
  Widget? _drawing() {
    final sketch = _record.sketch;
    return sketch == null ? null : Padding(key: placeOf(sketchPart), padding: const EdgeInsets.only(top: 16), child: IntentSketch(to: widget.to, sketch: sketch, fresh: freshOf(ref.watch(seenPartsProvider(widget.to)), (key: sketchPart, text: sketch.hash))));
  }

  /// What was decided for them and how they will see it. A small change keeps it in one line, with the folds.
  List<Widget> _theRest(bool readOnly, List<PlacedQuestion> aside) {
    final record = _record, seeing = record.seeing;
    final seen = ref.watch(seenPartsProvider(widget.to)), seeingNow = (key: seeingPart, text: seeing ?? '');
    return [
      if (aside.isNotEmpty || definingDecisions(record).isNotEmpty) ...[
        Semantics(header: true, child: SpecHeading(context.tr('What I will do if you say nothing'))),
        IntentDecisions(to: widget.to, record: record, aside: aside, readOnly: readOnly, placeOf: placeOf),
      ],
      if (seeing != null)
        Padding(
          key: placeOf(seeingPart),
          padding: const EdgeInsets.only(top: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ReadApart(
              child: Text.rich(
                TextSpan(text: context.trf('How you will see it: {how}', {'how': seeing}), children: [?freshSpan(context, freshOf(seen, seeingNow))]),
                style: TextStyle(fontSize: 15, height: 1.4, color: context.colors.textPrimary),
              ),
            ),
            ?sinceRead(context, seen, seeingNow),
          ]),
        ),
    ];
  }

  /// What nobody has to read before agreeing, one line each.
  List<Widget> _folds(bool readOnly) {
    final record = _record, folds = intentFolds(context, ref, widget.to, widget.standing, readOnly: readOnly), seen = ref.watch(seenPartsProvider(widget.to));
    return [
      if (folds.isNotEmpty) const SizedBox(height: 14),
      for (final (:name, :label, :part, :body) in folds)
        KeyedSubtree(
          key: placeOf(name),
          child: CardLine(
            key: name == 'check' ? _marks : ValueKey('intent-fold-$name'),
            text: label,
            fresh: part == null ? Fresh.no : freshOf(seen, part),
            quiet: name != 'check' || record.openMarks.isEmpty,
            onOpened: part == null ? null : () => ref.read(seenPartsProvider(widget.to).notifier).see([part]),
            detail: body,
          ),
        ),
    ];
  }
}

/// The first line: where it stands, and what can be done about that when something can.
class _State extends ConsumerWidget {
  final SpecKey to;
  final SpecStanding standing;
  final IntentView view;
  final bool looking, readOnly;
  const _State({required this.to, required this.standing, required this.view, required this.looking, required this.readOnly});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = standing.record, running = record.autoCheck?.running ?? false;
    final words = intentStageWords(context, view, record: record, gaps: missingOf(standing), looking: looking);
    bool can(String op) => !readOnly && !looking && ref.watch(canSpecProvider(op));
    final detail = view.stage == 'failed' ? record.reading?.detail ?? record.autoCheck?.detail : null;
    final acts = [
      if (running && can('stop_auto_check')) CardQuiet(context.tr('Stop'), key: const ValueKey('intent-stop-auto-check'), icon: Icons.stop_circle_outlined, onPressed: () => actOnIntent(context, ref, to, (repo) => repo.stopAutoCheck(to.pid, to.id))),
      if (!running && view.stage == 'failed' && can('check')) CardQuiet(context.tr('Try again'), key: const ValueKey('intent-check'), icon: Icons.refresh, onPressed: () => checkIntent(context, ref, to)),
      if (!running && view.stage == 'unread' && can('auto_check')) CardQuiet(context.tr('Run Auto Check and save it'), key: const ValueKey('intent-auto-check'), icon: Icons.auto_awesome_outlined, onPressed: () => runAutoCheck(context, ref, to)),
    ];
    final light = !looking && view.small, asked = record.small != null && record.small!.byPerson && !record.small!.on;
    return IntentStateLine(
      key: ValueKey('intent-state-${looking ? 'looking' : view.stage}'),
      view: view,
      words: words,
      live: looking || running,
      detail: detail,
      acts: [
        ...acts,
        if (light) Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12), child: CardSaid(context.tr('Small change'))),
        if ((light || asked) && can('item')) CardQuiet(context.tr(light ? 'Take a closer look' : 'Treat it as a small change'), key: const ValueKey('intent-small'), icon: light ? Icons.search : Icons.bolt_outlined, onPressed: () => changeIntent(context, ref, to, GoLight(!light))),
      ],
    );
  }
}

/// Has Auto Check take care of all that is left. It also saves it, so they are
/// told what it does before, unless what they pressed said it already ([explained]).
Future<void> runAutoCheck(BuildContext context, WidgetRef ref, SpecKey to, {bool explained = false}) async {
  final yes = explained || await confirmSpecAction(context, title: context.tr('Run Auto Check and save it'), body: context.tr(autoCheckText), action: context.tr('Run Auto Check and save it'));
  if (yes && context.mounted) await actOnIntent(context, ref, to, (repo) => repo.autoCheck(to.pid, to.id));
}

const autoCheckText = 'It takes the recommended answers, settles what the reader marks and saves the Spec. If something only you can answer is left, it stops and asks you.';

const notSavedText = 'Something you wrote is not saved';

/// What they wrote and is not in the Intent, because it could not be written or because what it was about has gone. It
/// stays until it is written, they send it to the agent, or throw it away.
class IntentUnwritten extends ConsumerWidget {
  final SpecKey to;
  final SpecRecord record;

  /// Of what is saved: what they wrote about its criteria since, which goes with them. The rest is what they wrote before.
  final bool amends;
  const IntentUnwritten({super.key, required this.to, required this.record, this.amends = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isIntent = record.state == 'intent', all = ref.watch(intentActsProvider(to)).unwrittenIn(record).where((change) => isIntent || (change is Amend) == amends);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final hasPlace in const [true, false])
        if ([for (final change in all) if (change.hasPlaceIn(record) == hasPlace) change] case final left when left.isNotEmpty) ...[
          Semantics(header: true, child: SpecHeading(context.tr(hasPlace ? notSavedText : isIntent ? 'You wrote this, and what it was about has gone' : 'You wrote this, and it is not part of the Spec'))),
          for (final change in left)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (_about(context, change) case final about when about.isNotEmpty) CardSaid(about),
                CardSaid(change.words!.text, strong: true),
                const SizedBox(height: 6),
                CardActions(children: [
                  if (hasPlace)
                    SpecButton(context.tr('Try again'), key: const ValueKey('intent-unwritten-again'), onPressed: () => writeAgain(context, ref, to, change))
                  else if (isIntent && record.conversationId != null)
                    SpecButton(context.tr('Send it to the agent'), key: const ValueKey('intent-unwritten-send'), onPressed: () => askTheAgent(context, ref, to, unwritten: change)),
                  CardQuiet(context.tr('Throw it away'), key: const ValueKey('intent-unwritten-drop'), onPressed: () => ref.read(intentActsProvider(to).notifier).drop(change)),
                ]),
              ]),
            ),
        ],
    ]);
  }

  static String _about(BuildContext context, IntentChange change) => switch (change) {
    WriteField(:final field) => context.tr(switch (field) {
      'title' => 'Title',
      'problem' => 'Problem',
      'outOfScope' => 'What I leave out',
      'constraints' => 'What has to be respected',
      _ => 'Outcome',
    }),
    AddCriterion() => context.tr('A new criterion'),
    Amend(:final change, :final criterion) => amendmentTitle(context, change, criterion),
    _ => change.words!.about,
  };
}

/// What is done to a criterion of what is saved.
String amendmentTitle(BuildContext context, String change, SpecCriterion? criterion) => switch (change) {
  'added' => context.tr('A new criterion'),
  'retired' => context.trf('Retire {id}', {'id': criterion!.id}),
  _ => context.trf('Change {id}', {'id': criterion!.id}),
};
