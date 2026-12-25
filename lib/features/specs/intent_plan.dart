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
import 'intent_questions.dart';
import 'intent_sight.dart';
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

/// A plan as the person agrees to it: its steps in the order they are built,
/// what only they can decide of any of them, and what was decided for them.
/// Each step opens its own card, and one yes goes for all.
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
  List<SpecStanding> _steps = const [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Desktop says that it changed only to whoever has the project open.
    _timer = Timer.periodic(keptPressEvery, (_) {
      if (widget.chain.autoChecking || widget.chain.intent?.stage == 'checking') refreshSpecs(ref, widget.projectId);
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

  @override
  void agree() {
    for (final step in _steps) {
      ref.read(seenPartsProvider(_keyOf(step)).notifier).agree(step.record);
    }
    ref.read(seenOrderProvider(_to).notifier).agree(_order);
  }

  /// What to be careful with of the whole plan, when it has no room over the buttons.
  Set<String> get _below {
    final careful = {for (final step in _steps) ...carefulOf(step.record)};
    return carefulFits(context, careful) ? const {} : careful;
  }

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

  /// What says [part] of a step. What the plan does not say, the line of the step says that it is new.
  GlobalKey? _whereIs(int id, String part) {
    final here = placeOf(isCareful(part) ? part : '$id/${saidAt(part)}');
    return here.currentContext != null ? here : isCareful(part) ? null : placeOf('$id');
  }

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
    const said = {'outcome', 'question', 'answer', 'decision', 'careful'};
    return freshest(ref.read(seenPartsProvider(_keyOf(step))), cardParts(step.record).where((part) => !said.contains(part.key.split(':').first)));
  }

  void _open(int id) => openSpecScreen(context, projectId: widget.projectId, specId: id, onOpenMission: widget.onOpenMission);

  // What is missing, or was marked, is written in the card of its step.
  @override
  void goTo(String missing) {
    if (_steps.where((step) => step.record.state == 'intent' && missingOf(step).isNotEmpty).firstOrNull case final step?) _open(step.record.id);
  }

  @override
  void goToMarks() {
    if (_steps.where((step) => step.record.openMarks.isNotEmpty).firstOrNull case final step?) showPlace(placeOf('${step.record.id}'));
  }

  @override
  void goToQuestion() {
    for (final step in _steps) {
      if (unansweredQuestions(step.record).firstOrNull case final placed?) return showPlace(placeOf('${step.record.id}/${questionPart(placed.question).key}'));
    }
  }

  @override
  void goToNews(String? at) {
    for (final step in _steps) {
      told(toIntent(_keyOf(step)), cardSays(step.record));
    }
    told(_to, orderSays(_order));
    _goToPart(at);
  }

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
    final [step, ...part] = (at ?? '${_order.firstOrNull}').split('/');
    final here = placeOf('$step/${saidAt(part.join('/'))}');
    // What is not said here is said in the card of its step.
    showPlace(here.currentContext == null ? placeOf(step) : here);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, chain = widget.chain, view = chain.intent!, pid = widget.projectId;
    final steps = [for (final step in stepsOf(ref, pid, chain)) ?step];
    // Read, no step is new any more.
    ref.watch(seenOrderProvider(_to));
    _steps = steps;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final below = {for (final text in _below) carefulPart(text).key};
      for (final step in steps) {
        if (!intentIsBlank(step.record)) ref.read(seenPartsProvider(_keyOf(step)).notifier).begin(step.record, below: below);
      }
      if (steps.length == _members.length) ref.read(seenOrderProvider(_to).notifier).begin(_order);
      look();
    });
    final questions = [for (final step in steps) (step: step, places: _questions.of(step.record))];
    final decided = [for (final each in questions) if (each.places.aside.isNotEmpty || definingDecisions(each.step.record).isNotEmpty) each];
    final first = view.stage == 'checking'
        ? null
        : [
            for (final step in steps)
              for (final placed in unansweredQuestions(step.record))
                if (!ref.watch(intentActsProvider(_keyOf(step)).select((acts) => acts.changes.answers(placed.question)))) (id: step.record.id, position: placed.position),
          ].firstOrNull;
    return Column(key: ValueKey('plan-card-${chain.id}'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ConstrainedBox(
        // As high with its menu as without it.
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(chain.name, style: TextStyle(fontSize: 20, height: 1.3, fontWeight: FontWeight.w600, letterSpacing: -.3, color: c.textPrimary)))),
          // One that nobody has read says itself what to do about it.
          if (const {'ready', 'asks', 'failed'}.contains(view.stage) && _stepAlone(steps) == null && !chain.autoChecking && ref.watch(canSpecProvider('auto_check_chain')))
            IconButton(key: const ValueKey('plan-more'), tooltip: context.tr('More actions'), icon: Icon(Icons.more_horiz, color: c.textMuted), onPressed: _more),
        ]),
      ),
      _state(context, view, steps),
      const SizedBox(height: 10),
      for (final (index, member) in _members.indexed)
        KeyedSubtree(key: placeOf('${member.id}'), child: _step(context, index + 1, member, steps.where((step) => step.record.id == member.id).firstOrNull)),
      Padding(padding: const EdgeInsets.only(top: 4), child: CardSaid(context.tr('Its order and its name are changed on Desktop.'))),
      for (final step in steps) IntentUnwritten(key: placeOf('${step.record.id}/unwritten'), to: _keyOf(step), record: step.record),
      if (questions.any((each) => each.places.theirs.isNotEmpty)) ...[
        Semantics(header: true, child: SpecHeading(context.tr('Yours to decide'))),
        for (final (:step, :places) in questions)
          for (final placed in places.theirs)
            Padding(
              key: placeOf('${step.record.id}/${questionPart(placed.question).key}'),
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                CardSaid(step.record.title),
                const SizedBox(height: 2),
                IntentQuestion(to: _keyOf(step), placed: placed, first: first == (id: step.record.id, position: placed.position), readOnly: step.record.state != 'intent'),
              ]),
            ),
      ],
      if (decided.isNotEmpty) ...[
        Semantics(header: true, child: SpecHeading(context.tr('What I will do if you say nothing'))),
        for (final (:step, :places) in decided) IntentDecisions(to: _keyOf(step), record: step.record, aside: places.aside, readOnly: step.record.state != 'intent', placeOf: (part) => placeOf('${step.record.id}/$part')),
      ],
      if (_below.isNotEmpty) const SizedBox(height: 12),
      for (final MapEntry(key: text, value: fresh) in carefulOfAll(ref, pid, [for (final step in steps) step.record]).entries)
        if (_below.contains(text)) KeyedSubtree(key: placeOf(carefulPart(text).key), child: CarefulLine(text, fresh: fresh)),
      if (hasLittleRoom(context)) PlanGesture(projectId: pid, chain: chain, onCard: true),
    ]);
  }

  /// The step that is having an Auto Check of its own, asked for in its card.
  SpecStanding? _stepAlone(List<SpecStanding> steps) => widget.chain.autoChecking ? null : steps.where((step) => step.record.autoCheck?.running ?? false).firstOrNull;

  Future<void> _autoCheck({bool explained = false}) async {
    final pid = widget.projectId, id = widget.chain.id;
    final yes = explained || await confirmSpecAction(context, title: context.tr('Run Auto Check and save it'), body: context.tr(_autoCheckText), action: context.tr('Run Auto Check and save it'));
    if (yes && mounted) await runSpecAction(context, ref, pid, (repo) => repo.autoCheckChain(pid, id));
  }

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
    if (picked == true && mounted) await _autoCheck(explained: true);
  }

  Widget _state(BuildContext context, IntentView view, List<SpecStanding> steps) {
    final pid = widget.projectId, chain = widget.chain, run = chain.autoCheck, alone = _stepAlone(steps);
    // The words are of the step that has an Auto Check of its own, else of the one furthest behind.
    final about = alone ?? steps.where((step) => step.summary.intent?.stage == view.stage).firstOrNull;
    final running = chain.autoChecking || alone != null;
    final failed = [for (final step in steps) if (step.summary.intent?.stage == 'failed') step.record.id];
    return IntentStateLine(
      view: view,
      words: chain.autoChecking
          ? (says: context.trf('Auto Check · Spec {position} of {total}', {'position': min(run!.done + 1, max(run.total, 1)), 'total': max(run.total, 1)}), also: null)
          : intentStageWords(context, view, record: about?.record, gaps: about == null ? const [] : missingOf(about), waiting: steps.fold<int>(0, (sum, step) => sum + unansweredQuestions(step.record).length)),
      live: running,
      detail: switch (view.stage) {
        'failed' => about?.record.reading?.detail,
        'checking' => null,
        _ => switch (run?.state) {
          'done' => context.tr('Auto Check went through the whole plan.'),
          'stopped' => context.tr('You stopped Auto Check. What it saved stays.'),
          'failed' => context.tr('Auto Check stopped: Specrails could not read an Intent. Nothing you did caused it.'),
          _ => null,
        },
      },
      acts: [
        if (alone != null && ref.watch(canSpecProvider('stop_auto_check')))
          CardQuiet(context.tr('Stop'), key: const ValueKey('plan-stop-auto-check'), icon: Icons.stop_circle_outlined, onPressed: () => actOnIntent(context, ref, _keyOf(alone), (repo) => repo.stopAutoCheck(pid, alone.record.id)))
        else if (chain.autoChecking && ref.watch(canSpecProvider('stop_auto_check_chain')))
          CardQuiet(context.tr('Stop'), key: const ValueKey('plan-stop-auto-check'), icon: Icons.stop_circle_outlined, onPressed: () => runSpecAction(context, ref, pid, (repo) => repo.stopAutoCheckChain(pid, chain.id))),
        if (!running && view.stage == 'failed' && failed.isNotEmpty && ref.watch(canSpecProvider('check')))
          CardQuiet(context.tr('Try again'), key: const ValueKey('plan-check'), icon: Icons.refresh, onPressed: () => Future.wait([for (final id in failed) checkIntent(context, ref, (pid: pid, id: id))])),
        if (!running && view.stage == 'unread' && ref.watch(canSpecProvider('auto_check_chain')))
          CardQuiet(context.tr('Run Auto Check and save it'), key: const ValueKey('plan-auto-check'), icon: Icons.auto_awesome_outlined, onPressed: _autoCheck),
      ],
    );
  }

  Widget _step(BuildContext context, int number, ChainMember member, SpecStanding? step) {
    final c = context.colors, record = step?.record, view = step?.summary.intent;
    final outcome = record?.outcome ?? '', criteria = record == null ? 0 : asAgreed(record).length;
    final seen = step == null ? const <String, SeenPart>{} : ref.watch(seenPartsProvider(_keyOf(step))), fresh = step == null ? Fresh.no : _freshStep(step);
    final said = [
      if (criteria > 0) countWords(context, criteria, '{count} criterion', '{count} criteria'),
      if (record?.completes case final later?) context.trf('Its last criteria are written later: {text}', {'text': later}),
      if (view?.stage == 'incomplete') missingOf(step!).map((gap) => intentGapText(context, gap)).join(' '),
      if (record != null && view?.stage != 'checking' && record.openMarks.isNotEmpty) checkWords(context, record),
    ];
    return Pressable(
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
          if (member.state != 'intent') Padding(padding: const EdgeInsets.only(left: 8), child: SpecStatePill(state: member.state)),
          Padding(padding: const EdgeInsets.only(left: 4, top: 1), child: Icon(Icons.chevron_right, size: 20, color: c.textMuted)),
        ]),
      ),
    );
  }
}

/// The gesture of a whole plan: build it, one step after another, or only save it.
class PlanGesture extends ConsumerWidget {
  final String projectId;
  final SpecChain chain;
  final bool onCard;
  const PlanGesture({super.key, required this.projectId, required this.chain, this.onCard = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = [for (final step in stepsOf(ref, projectId, chain)) ?step];
    // They agree to all of it, so all of it has to be there to read.
    if (steps.isEmpty || steps.length != chain.members.where((step) => step.state != 'discarded').length) return const SizedBox.shrink();
    return AgreeGesture(to: toPlan(projectId, chain.id), title: chain.name, steps: steps, view: chain.intent!, kept: chain.kept, isRemembered: chain.remembered, settling: chain.autoChecking, onCard: onCard);
  }
}
