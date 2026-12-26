import 'dart:async';
import 'dart:math' show max, min;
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
import '../../widgets/adaptive.dart';
import 'intent_acts.dart';
import 'intent_card.dart';
import 'intent_card_parts.dart';
import 'intent_decisions.dart';
import 'intent_folds.dart';
import 'intent_gesture.dart';
import 'intent_later.dart';
import 'intent_questions.dart';
import 'intent_sight.dart';
import 'intent_sketch.dart';
import 'intent_state.dart';
import 'spec_actions.dart';
import 'spec_screen.dart';
import 'spec_state_pill.dart';
import 'spec_ui.dart';
import 'spec_words.dart';

/// Whether a chain is a plan that one yes agrees to, from here.
bool isPlanCard(WidgetRef ref, SpecChain chain) => chain.intent != null && !chain.launched && chain.unsaved > 0 && chain.elsewhere == null && ref.watch(canSpecProvider('agree_chain'));

/// Whether their yes to a whole plan can still be taken back. Its Specs are built one after another: with
/// nothing built of the first one, nothing is of any.
bool isPlanUndoable(WidgetRef ref, String pid, SpecChain chain) {
  final next = chain.current;
  if (next == null || chain.done > 0 || chain.over || chain.elsewhere != null || !chain.launched && chain.unsaved > 0 || !ref.watch(canSpecProvider('undo_chain'))) return false;
  return ref.watch(specStandingProvider((pid: pid, id: next))).value?.undoable ?? false;
}

/// The Intents and Specs of a plan as they stand, in its order; null for each one that is not known yet.
List<SpecStanding?> stepsOf(WidgetRef ref, String pid, SpecChain chain) => [for (final step in chain.members) if (step.state != 'discarded') ref.watch(specStandingProvider((pid: pid, id: step.id))).value];

const _autoCheckText =
    'Goes through every Intent of the plan, one after another: it takes the recommended answers, settles what the reader marks and saves each one. It leaves you the ones with something only you can answer, and it does not launch the plan.';

/// The Spec a plan starts with, which may be saved already: what that one asks is what everything waits for.
int? startOf(SpecChain plan) => plan.intent?.first?.id ?? plan.members.where((step) => step.state != 'discarded').firstOrNull?.id;

/// How a plan goes once it is built with them.
String planGoesOn(BuildContext context, SpecChain plan) {
  final steps = [for (final step in plan.members) if (step.state != 'discarded') step];
  return steps.where((step) => step.state == 'intent' || step.state == 'saved').length > 1
      ? context.trf('It starts with step {step}, here with you. The others follow on their own.', {'step': steps.indexWhere((step) => step.id == startOf(plan)) + 1})
      : context.tr(buildsWithThemText);
}

/// A step of a plan, its place in it, and what it asks: what is theirs to decide and no step before it asks, and what it does if they say nothing.
typedef _Step = ({SpecStanding standing, int number, List<PlacedQuestion> theirs, List<PlacedQuestion> aside});

/// A plan as the person agrees to it: its steps in the order they are built.
/// It is built with them starting with the first, so what that one asks is in
/// front; what later ones ask, and what was decided for them in any, is one
/// line each until they open it. Each step opens its own card, and one yes goes for all.
class PlanCard extends ConsumerStatefulWidget {
  final String projectId;
  final SpecChain chain;
  final ValueChanged<String>? onOpenMission;
  const PlanCard({super.key, required this.projectId, required this.chain, this.onOpenMission});

  @override
  ConsumerState<PlanCard> createState() => PlanCardState();
}

class PlanCardState extends ConsumerState<PlanCard> with InSight {
  final _questions = QuestionPlaces();
  final _laterLine = GlobalKey<CardLineState>(), _decidedLine = GlobalKey<CardLineState>();
  List<SpecStanding> _steps = const [];
  List<AgreeWay> _ways = const [];
  Timer? _timer;

  /// The last yes that did not go ahead of which they were shown why, by when that was.
  String? _lapsed;

  @override
  void initState() {
    super.initState();
    // Desktop says that it changed only to whoever has the project open, and to nobody that there is a commit where it will be built.
    _timer = Timer.periodic(keptPressEvery, (_) {
      if (widget.chain.autoChecking || widget.chain.intent?.stage == 'checking' || _steps.any((step) => step.noCommits.isNotEmpty)) refreshSpecs(ref, widget.projectId);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  SpecKey _keyOf(SpecStanding step) => (pid: widget.projectId, id: step.record.id);
  List<ChainMember> get _members => [for (final member in widget.chain.members) if (member.state != 'discarded') member];
  List<int> get _order => [for (final member in _members) member.id];
  AgreeTo get _to => toPlan(widget.projectId, widget.chain.id);
  int? get _starts => startOf(widget.chain);

  List<_Step> get _asked => [
    for (final (index, step) in _steps.indexed)
      if (step.record.state == 'intent')
        if (_questions.of(step.record) case (:final theirs, :final aside))
          (
            standing: step,
            number: _order.indexOf(step.record.id) + 1,
            theirs: [for (final placed in theirs) if (!isAskedBefore([for (final before in _steps.take(index)) before.record], placed.question)) placed],
            aside: aside,
          ),
  ];

  /// What nobody has answered, first of the step it starts with.
  Iterable<(SpecStanding, PlacedQuestion)> get _unanswered => [
    for (final isStart in const [true, false])
      for (final step in _steps)
        if (step.record.state == 'intent' && (step.record.id == _starts) == isStart)
          for (final placed in unansweredQuestions(step.record)) (step, placed),
  ];

  @override
  void agree() {
    for (final step in _steps) {
      ref.read(seenPartsProvider(_keyOf(step)).notifier).agree(step.record);
    }
    ref.read(seenOrderProvider(_to).notifier).agree(_order);
  }

  /// What to be careful with of the whole plan, when it has no room over the buttons.
  Set<String> get _below {
    final careful = _careful;
    return carefulFits(context, careful) ? const {} : careful;
  }

  Set<String> get _careful => {for (final step in _steps) ...carefulOf(step.record)};

  @override
  List<Unread> get unread {
    final all = <Unread>[], order = orderSays(_order);
    for (final step in _steps) {
      final to = toIntent(_keyOf(step)), says = cardSays(step.record);
      for (final part in newsIn(says, ref.read(hadInFrontProvider(to)) ?? says)) {
        all.add((of: to, part: (key: part, text: says[part]!), at: _whereIs(step.record.id, part)));
      }
    }
    for (final part in newsIn(order, ref.read(hadInFrontProvider(_to)) ?? order)) {
      all.add((of: _to, part: (key: part, text: ''), at: placeOf(part.split('/').first)));
    }
    return all;
  }

  /// What says [part] of a step: itself, the line that has it inside or, of what the plan does not say, the line of its step.
  GlobalKey? _whereIs(int id, String part) {
    final at = saidAt(part), here = placeOf(isCareful(part) ? part : '$id/$at');
    if (here.currentContext != null || isCareful(part)) return here.currentContext == null ? null : here;
    final line = switch (at.split(':').first) { 'decision' => _decidedLine, 'question' => _isAside(id, at) ? _decidedLine : _laterLine, _ => null };
    return line?.currentContext == null ? placeOf('$id') : line;
  }

  bool _isAside(int id, String question) => _asked.any((step) => step.standing.record.id == id && step.aside.any((placed) => questionPart(placed.question).key == question));

  /// Whether a step came to the plan, or was put before or after another, since they last had it in front.
  Fresh _freshPlace(int id) {
    final now = _order, before = ref.read(seenOrderProvider(_to)) ?? now;
    if (!before.contains(id)) return Fresh.added;
    final order = [for (final other in now) if (before.contains(other)) other], was = [for (final other in before) if (now.contains(other)) other];
    return order.indexOf(id) == was.indexOf(id) ? Fresh.no : Fresh.changed;
  }

  /// What is new of a step where the plan names it: its place, or something inside it that neither its line nor the lists under it say.
  Fresh _freshStep(SpecStanding step) {
    final place = _freshPlace(step.record.id);
    if (place != Fresh.no) return place;
    const said = {outcomePart, sketchPart, laterPart, 'question', 'answer', 'decision', 'careful'};
    return freshest(ref.read(seenPartsProvider(_keyOf(step))), cardParts(step.record).where((part) => !said.contains(part.key.split(':').first)));
  }

  /// What to say of a closed line that has these [parts] of each step inside.
  Fresh _freshInside(Iterable<(SpecStanding, List<CardPart>)> parts) {
    final each = {for (final (step, parts) in parts) freshest(ref.watch(seenPartsProvider(_keyOf(step))), parts)};
    return each.contains(Fresh.changed) ? Fresh.changed : each.contains(Fresh.added) ? Fresh.added : Fresh.no;
  }

  void _open(int id) => openSpecScreen(context, projectId: widget.projectId, specId: id, onOpenMission: widget.onOpenMission);

  // What is missing, or was marked, is written in the card of its step.
  @override
  void goTo(String missing) {
    final lacking = [for (final step in _steps) if (step.record.state == 'intent' && missingOf(step).isNotEmpty) step.record.id];
    if (lacking.contains(_starts)) return _open(_starts!);
    if (lacking.firstOrNull case final step?) _open(step);
  }

  @override
  void goToMarks() {
    if (_steps.where((step) => step.record.openMarks.isNotEmpty).firstOrNull case final step?) showPlace(placeOf('${step.record.id}'));
  }

  @override
  void goToQuestion() {
    if (_unanswered.firstOrNull case (final step, final placed)) _showQuestion(step, placed);
  }

  @override
  void goToLater() {
    if (_asked.where((step) => step.standing.record.id != _starts && step.theirs.isNotEmpty).firstOrNull case final step?) _showQuestion(step.standing, step.theirs.first);
  }

  void _showQuestion(SpecStanding step, PlacedQuestion placed) {
    if (step.record.id != _starts) _laterLine.currentState?.open();
    onceShown(() {
      // One that a step before it asks too is answered there.
      final here = placeOf('${step.record.id}/${questionPart(placed.question).key}');
      if (here.currentContext != null) return showPlace(here);
      for (final before in _asked) {
        if (before.theirs.where((other) => isSameQuestion(other.question.question, placed.question.question)).firstOrNull case final other?) return showPlace(placeOf('${before.standing.record.id}/${questionPart(other.question).key}'));
      }
    });
  }

  @override
  void goToNews(String? at) {
    for (final step in _steps) {
      told(toIntent(_keyOf(step)), cardSays(step.record));
    }
    told(_to, orderSays(_order));
    _goToPart(at ?? _firstFresh);
  }

  /// Told before, it is still marked.
  String? get _firstFresh => [
    for (final step in _steps)
      if (cardParts(step.record).where((part) => freshOf(ref.read(seenPartsProvider(_keyOf(step))), part) != Fresh.no).firstOrNull case final part?) '${step.record.id}/${part.key}' else if (_freshPlace(step.record.id) != Fresh.no) '${step.record.id}/',
  ].firstOrNull;

  @override
  void goToUnwritten([String? at]) {
    for (final step in _steps) {
      if (ref.read(intentActsProvider(_keyOf(step))).unwrittenIn(step.record).isNotEmpty) return showPlace(placeOf('${step.record.id}/unwritten'));
    }
    _goToPart(at);
  }

  /// To a part of one of its steps, `<Spec>/<part>`.
  void _goToPart(String? at) {
    // What is nowhere on it is looked for from its first step.
    final [step, ...rest] = (at ?? '${_order.firstOrNull}').split('/');
    final part = rest.join('/'), place = _whereIs(int.tryParse(step) ?? -1, part);
    if (place == _laterLine) _laterLine.currentState?.open();
    if (place == _decidedLine) _decidedLine.currentState?.open();
    onceShown(() {
      final here = placeOf('$step/${saidAt(part)}');
      // What is not said here is said in the card of its step.
      showPlace(here.currentContext == null ? placeOf(step) : here);
    });
  }

  /// What stopped a yes of theirs that waited in Desktop is put in front of them, once.
  void _showLapsed() {
    final chain = widget.chain, lapsed = lapsedOn(ref.read(intentAgreementProvider(_to)), chain.kept, chain.lapsed);
    if (lapsed == null || lapsed.at == _lapsed || _steps.length != _members.length) return;
    _lapsed = lapsed.at;
    if (lapsed.why == 'marks') goToMarks();
    if (lapsed.why == 'changed') {
      if (unread.firstOrNull case final news?) goToNews(news.of.id == null ? news.part.key : '${news.of.id}/${news.part.key}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, chain = widget.chain, view = chain.intent!, pid = widget.projectId;
    final steps = [for (final step in stepsOf(ref, pid, chain)) ?step];
    // Read, no step is new any more.
    ref.watch(seenOrderProvider(_to));
    _steps = steps;
    _ways = firstWays(context, ref, pid, plan: planGoesOn(context, chain));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final below = {for (final text in _below) carefulPart(text).key};
      for (final step in steps) {
        if (!intentIsBlank(step.record)) ref.read(seenPartsProvider(_keyOf(step)).notifier).begin(step.record, below: below, had: step.had);
      }
      if (steps.length == _members.length) ref.read(seenOrderProvider(_to).notifier).begin(_order);
      look();
      _showLapsed();
    });
    final asked = _asked, starts = _starts, agreement = ref.watch(intentAgreementProvider(_to));
    bool isAnswered(SpecStanding step, SpecQuestion question) => ref.watch(intentActsProvider(_keyOf(step)).select((acts) => acts.changes.answers(question)));
    final open = view.stage == 'checking' ? const <(SpecStanding, PlacedQuestion)>[] : [for (final (step, placed) in _unanswered) if (!isAnswered(step, placed.question)) (step, placed)];
    // One of a later step that everything has come to wait for says so too.
    final first = open.where((each) => each.$1.record.id == starts || ref.watch(laterStepsProvider(_to)).isAsked).firstOrNull;
    Widget question(_Step step, PlacedQuestion placed, {bool named = false}) => KeyedSubtree(
      key: placeOf('${step.standing.record.id}/${questionPart(placed.question).key}'),
      child: IntentQuestion(
        to: _keyOf(step.standing),
        placed: placed,
        first: first?.$1.record.id == step.standing.record.id && first?.$2.position == placed.position,
        step: named ? context.trf('Step {step}', {'step': step.number}) : null,
      ),
    );
    final now = asked.where((step) => step.standing.record.id == starts && step.theirs.isNotEmpty).firstOrNull;
    final later = [for (final step in asked) if (step.standing.record.id != starts && step.theirs.isNotEmpty) step], laterCount = later.fold(0, (sum, step) => sum + step.theirs.length);
    final waiting = later.fold(0, (sum, step) => sum + step.theirs.where((placed) => stopsAll(placed.question) && !isAnswered(step.standing, placed.question)).length);
    final decided = [for (final step in asked) if (step.aside.isNotEmpty || asAgreed(step.standing.record).decisions.isNotEmpty) step], mine = decided.fold(0, (sum, step) => sum + decidedForThem(step.standing.record, step.aside));
    final stages = {for (final step in steps) if (step.record.state == 'intent') step.summary.intent?.stage};
    final showMarks = agreement is LeftMarks || lapsedOn(agreement, chain.kept, chain.lapsed)?.why == 'marks';
    return Column(key: ValueKey('plan-card-${chain.id}'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ConstrainedBox(
        // As high with its menu as without it.
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(chain.name, style: TextStyle(fontSize: 20, height: 1.3, fontWeight: FontWeight.w600, letterSpacing: -.3, color: c.textPrimary)))),
          if (!const {'incomplete', 'checking'}.contains(view.stage) && _stepAlone(steps) == null && !chain.autoChecking && ref.watch(canSpecProvider('auto_check_chain')))
            IconButton(key: const ValueKey('plan-more'), tooltip: context.tr('More actions'), icon: Icon(Icons.more_horiz, color: c.textMuted), onPressed: _more),
        ]),
      ),
      _state(context, view, steps),
      const SizedBox(height: 10),
      for (final (index, member) in _members.indexed)
        KeyedSubtree(key: placeOf('${member.id}'), child: _step(context, index + 1, member, steps.where((step) => step.record.id == member.id).firstOrNull, saysHow: stages.length > 1, showMarks: showMarks)),
      for (final step in steps) IntentUnwritten(key: placeOf('${step.record.id}/unwritten'), to: _keyOf(step), record: step.record),
      // Of the last one, what comes after the plan; of another, what is still to be written as steps.
      for (final step in steps) IntentLater(key: placeOf('${step.record.id}/$laterPart'), to: _keyOf(step), standing: step),
      if (now != null) ...[
        SpecHeading(context.tr('Yours to decide')),
        for (final (index, placed) in now.theirs.indexed) Padding(padding: EdgeInsets.only(top: index == 0 ? 4 : 22), child: question(now, placed)),
      ],
      if (later.isNotEmpty || decided.isNotEmpty) const SizedBox(height: 16),
      if (later.isNotEmpty)
        CardLine(
          key: _laterLine,
          text: [
            countWords(context, laterCount, '{count} question about a later step', '{count} questions about later steps'),
            if (waiting == laterCount) countWords(context, waiting, 'it can wait', 'they can wait') else if (waiting == 0) countWords(context, laterCount, 'it goes with the recommended answer', 'they go with the recommended answer'),
          ].join(' · '),
          quiet: !ref.watch(laterStepsProvider(_to)).isAsked,
          fresh: _freshInside([for (final step in later) (step.standing, [for (final placed in step.theirs) ...questionParts(placed.question)])]),
          freshInside: true,
          onOpened: () => ref.read(laterStepsProvider(_to).notifier).opened(),
          detail: (_) => Column(key: const ValueKey('plan-later'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (index, (step, placed)) in [for (final step in later) for (final placed in step.theirs) (step, placed)].indexed) Padding(padding: EdgeInsets.only(top: index == 0 ? 4 : 22), child: question(step, placed, named: true)),
          ]),
        ),
      if (decided.isNotEmpty)
        CardLine(
          key: _decidedLine,
          text: mine > 0 ? countWords(context, mine, '{count} decision of mine', '{count} decisions of mine') : context.tr('What I will do if you say nothing'),
          quiet: true,
          fresh: _freshInside([
            for (final step in decided) (step.standing, [for (final decision in asAgreed(step.standing.record).decisions) if (!decision.askedByThem) decisionPart(decision), for (final placed in step.aside) if (!isLeftToBuilder(placed.question)) ...questionParts(placed.question)]),
          ]),
          freshInside: true,
          detail: (_) => Column(key: const ValueKey('plan-decided'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final step in decided)
              IntentDecisions(to: _keyOf(step.standing), record: step.standing.record, aside: step.aside, step: context.trf('Step {step}', {'step': step.number}), placeOf: (part) => placeOf('${step.standing.record.id}/$part')),
          ]),
        ),
      Padding(padding: const EdgeInsets.only(top: 12), child: CardSaid(context.tr('Its order and its name are changed on Desktop.'))),
      if (_below.isNotEmpty) const SizedBox(height: 12),
      for (final MapEntry(key: text, value: fresh) in carefulOfAll(ref, pid, [for (final step in steps) step.record]).entries)
        if (_below.contains(text)) KeyedSubtree(key: placeOf(carefulPart(text).key), child: CarefulLine(text, fresh: fresh)),
      if (_ways.isNotEmpty && !waysFit(context, _careful, _ways)) Padding(padding: const EdgeInsets.only(top: 16), child: AgreeWays(_ways)),
      if (hasLittleRoom(context)) PlanGesture(projectId: pid, chain: chain, onCard: true),
    ]);
  }

  /// The step that is having an Auto Check of its own, asked for in its card.
  SpecStanding? _stepAlone(List<SpecStanding> steps) => widget.chain.autoChecking ? null : steps.where((step) => step.record.autoCheck?.running ?? false).firstOrNull;

  Future<void> _more() async {
    final picked = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: context.colors.surface,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: ListTile(key: const ValueKey('plan-move-auto-check'), leading: const Icon(Icons.auto_awesome_outlined), title: Text(ctx.tr('Run Auto Check and save it')), subtitle: Text(ctx.tr(_autoCheckText)), onTap: () => Navigator.pop(ctx, true)),
        ),
      ),
    );
    if (picked == true && mounted) await runSpecAction(context, ref, widget.projectId, (repo) => repo.autoCheckChain(widget.projectId, widget.chain.id));
  }

  Widget _state(BuildContext context, IntentView view, List<SpecStanding> steps) {
    final pid = widget.projectId, chain = widget.chain, run = chain.autoCheck, alone = _stepAlone(steps), stage = view.stageToBuild;
    // The words are of the step that has an Auto Check of its own, else of the one furthest behind.
    final about = alone ?? steps.where((step) => step.summary.intent?.stage == view.stage).firstOrNull;
    final running = chain.autoChecking || alone != null, left = [for (final member in _members) if (member.state == 'intent') '#${member.id}'];
    final failed = [for (final step in steps) if (step.summary.intent?.stage == 'failed') step.record.id];
    final shown = IntentView(stage: stage, asks: stage == 'asks' ? view.first?.asks ?? view.asks : view.asks, looked: view.looked);
    return IntentStateLine(
      view: shown,
      words: chain.autoChecking
          ? (says: context.trf('Auto Check · Spec {position} of {total}', {'position': min(run!.done + 1, max(run.total, 1)), 'total': max(run.total, 1)}), also: null)
          : intentStageWords(context, shown, record: alone != null || const {'checking', 'failed'}.contains(stage) ? about?.record : null, kept: chain.kept),
      live: running,
      detail: const {'failed', 'checking'}.contains(stage) || running
          ? null
          : switch (run?.state) {
              'done' => 'Auto Check went through the whole plan.',
              'stopped' => 'You stopped Auto Check. What it saved stays.',
              'failed' => 'Auto Check stopped: Specrails could not read an Intent. Nothing you did caused it.',
              _ => null,
            }.map((end) => [context.tr(end), if (left.isNotEmpty) countWords(context, left.length, '{count} Intent is left for you: {specs}.', '{count} Intents are left for you: {specs}.', {'specs': left.join(', ')})].join(' ')),
      acts: [
        if (alone != null && ref.watch(canSpecProvider('stop_auto_check')))
          CardQuiet(context.tr('Stop'), key: const ValueKey('plan-stop-auto-check'), icon: Icons.stop_circle_outlined, onPressed: () => actOnIntent(context, ref, _keyOf(alone), (repo) => repo.stopAutoCheck(pid, alone.record.id)))
        else if (chain.autoChecking && ref.watch(canSpecProvider('stop_auto_check_chain')))
          CardQuiet(context.tr('Stop'), key: const ValueKey('plan-stop-auto-check'), icon: Icons.stop_circle_outlined, onPressed: () => runSpecAction(context, ref, pid, (repo) => repo.stopAutoCheckChain(pid, chain.id))),
        if (!running && stage == 'failed' && failed.isNotEmpty && ref.watch(canSpecProvider('check')))
          CardQuiet(context.tr('Try again'), key: const ValueKey('plan-check'), icon: Icons.refresh, onPressed: () => Future.wait([for (final id in failed) checkIntent(context, ref, (pid: pid, id: id))])),
      ],
    );
  }

  /// [saysHow]: they do not all stand the same, and the plan does not say it for this one. [showMarks]: what the reader left in it is what stopped their last yes.
  Widget _step(BuildContext context, int number, ChainMember member, SpecStanding? step, {required bool saysHow, required bool showMarks}) {
    final c = context.colors, record = step?.record, view = step?.summary.intent, isIntent = member.state == 'intent';
    final outcome = record == null || !isIntent ? '' : asAgreed(record).outcome.trim(), sketch = isIntent ? record?.sketch : null;
    final seen = step == null ? const <String, SeenPart>{} : ref.watch(seenPartsProvider(_keyOf(step))), fresh = step == null ? Fresh.no : _freshStep(step);
    final said = [
      // What it asks is in the lists under it.
      if (isIntent && saysHow && view != null && !const {'ready', 'asks'}.contains(view.stage)) intentStageWords(context, view, record: record, gaps: missingOf(step!)).says,
      if (showMarks && record != null && record.openMarks.isNotEmpty) checkWords(context, record),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Pressable(
        key: ValueKey('plan-step-${member.id}'),
        onTap: () => _open(member.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 24, child: Text('$number', style: TextStyle(fontSize: 15, height: 1.4, color: c.textMuted))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(text: record?.title ?? member.title, children: [?freshSpan(context, fresh)]), style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, color: c.textPrimary)),
                if (outcome.isNotEmpty) Text.rich(TextSpan(text: outcome, children: [?freshSpan(context, freshOf(seen, (key: outcomePart, text: outcome)))]), style: TextStyle(fontSize: 15, height: 1.4, color: c.textPrimary)),
                for (final line in said) Padding(padding: const EdgeInsets.only(top: 2), child: Text(line, style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted))),
              ]),
            ),
            if (!isIntent) Padding(padding: const EdgeInsets.only(left: 8), child: SpecStatePill(state: member.state)),
            Padding(padding: const EdgeInsets.only(left: 4, top: 1), child: Icon(Icons.chevron_right, size: 20, color: c.textMuted)),
          ]),
        ),
      ),
      if (sketch != null)
        Padding(
          key: placeOf('${member.id}/$sketchPart'),
          padding: const EdgeInsets.only(left: 24, bottom: 10),
          child: IntentSketch(to: _keyOf(step!), sketch: sketch, fresh: freshOf(seen, (key: sketchPart, text: sketch.hash)), small: true),
        ),
    ]);
  }
}

extension<T extends Object> on T? {
  R? map<R>(R Function(T value) to) => this == null ? null : to(this as T);
}

/// The gesture of a whole plan: build it with them from its first step, leave all of it to build alone, or only save it.
class PlanGesture extends ConsumerWidget {
  final String projectId;
  final SpecChain chain;
  final bool onCard;
  const PlanGesture({super.key, required this.projectId, required this.chain, this.onCard = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = [for (final step in stepsOf(ref, projectId, chain)) ?step], order = [for (final step in chain.members) if (step.state != 'discarded') step.id];
    // They agree to all of it, so all of it has to be there to read.
    if (steps.isEmpty || steps.length != order.length) return const SizedBox.shrink();
    final building = builtLiveIn(ref, projectId, chain.conversationId, besides: order);
    return AgreeGesture(
      to: toPlan(projectId, chain.id),
      title: chain.name,
      steps: steps,
      view: chain.intent!,
      kept: chain.kept,
      lapsed: chain.lapsed,
      isRemembered: chain.remembered,
      settling: chain.autoChecking,
      starts: startOf(chain),
      goesOn: planGoesOn(context, chain),
      offLive: building == null ? null : AgreeOff(missionBuildsText(context, building)),
      onCard: onCard,
    );
  }
}
