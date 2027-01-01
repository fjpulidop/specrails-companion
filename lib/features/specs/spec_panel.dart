import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/device.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart';
import '../../data/intent_change.dart' show Amend;
import '../../data/intent_providers.dart' show Writing, intentActsProvider, toIntent;
import '../../data/mission_drafts.dart';
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/common.dart';
import '../cloud/order_launch_sheet.dart';
import '../cloud/order_status.dart';
import 'intent_acts.dart';
import 'intent_card.dart';
import 'intent_card_parts.dart' show CardAdd, outcomeStyle;
import 'intent_gesture.dart';
import 'intent_later.dart' show RestWriting;
import 'intent_moves.dart';
import 'spec_actions.dart';
import 'spec_agreed.dart';
import 'spec_build_gesture.dart';
import 'spec_intent_editor.dart';
import 'spec_intent_reading.dart';
import 'spec_launch_sheet.dart';
import 'spec_merge.dart';
import 'spec_state_pill.dart';
import 'spec_tasks.dart';
import 'spec_ui.dart';
import 'spec_words.dart';
import 'spec_repositories.dart';

/// How often a Spec that is being built is read again: time, spend and what
/// the supervisor last did move without Desktop saying so.
const specRefreshEvery = Duration(seconds: 15);

/// Everything about one Spec, as the Desktop window shows it: what waits for
/// the person first, then the Intent they correct, or the Spec and how its
/// build stands (criteria, what is left to deliver, the last verification,
/// the review, decisions, rules and limit, what the supervisor did).
///
/// It owns no scrolling: a sheet or a screen hosts it.
class SpecPanel extends ConsumerStatefulWidget {
  final String projectId;
  final int specId;

  /// The mission the panel is shown in, when it is shown in one.
  final String? missionId;

  /// Opens a mission (the Spec's own, when the panel is shown elsewhere; the
  /// one a build just started in).
  final ValueChanged<String>? onOpenMission;

  /// Shows the title: off where the host already does.
  final bool heading;

  /// The screen hosts pending tasks and the merge in its action dock, and what agrees to an Intent or builds a saved Spec at its foot.
  final bool actionsDocked;

  /// The card of an Intent, for whoever hosts its gesture.
  final GlobalKey<IntentCardState>? card;
  const SpecPanel({super.key, required this.projectId, required this.specId, this.missionId, this.onOpenMission, this.heading = true, this.actionsDocked = false, this.card});

  @override
  ConsumerState<SpecPanel> createState() => _SpecPanelState();
}

class _SpecPanelState extends ConsumerState<SpecPanel> {
  Timer? _timer;
  String? _busy;
  late final GlobalKey<IntentCardState> _card = widget.card ?? GlobalKey<IntentCardState>();

  ({String pid, int id}) get _key => (pid: widget.projectId, id: widget.specId);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(specRefreshEvery, (_) {
      final standing = ref.read(specStandingProvider(_key)).value;
      final moving = standing != null && (standing.record.state == 'building' || standing.standing == 'watching-ci' || standing.record.state == 'delivered' && !standing.record.alone);
      if (moving && mounted) ref.invalidate(specStandingProvider(_key));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String get _pid => widget.projectId;

  /// Whether [op] can be done from here: what cannot is not on screen.
  bool _can(String op) => ref.read(canSpecProvider(op));

  /// Building it with the agent takes a mission to write in.
  bool get _canLive => _can('start') && !ref.read(specsOnlyReadProvider);

  Future<void> _run(String name, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() => _busy = name);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// [live]: the person builds it with the agent, so they go to the mission even from the one it
  /// was opened in (the Spec's own screen closes); a Spec sent off alone keeps them where they are.
  void _started(String mission, {bool live = false}) {
    if (live || mission != widget.missionId) widget.onOpenMission?.call(mission);
  }

  Future<void> _buildLive(SpecStanding standing) => _run('live', () async {
    final mission = await buildSpecLive(context, ref, projectId: _pid, record: standing.record, missionId: widget.missionId);
    if (mission != null) _started(mission, live: true);
  });

  Future<void> _amend(SpecStanding standing, String change, {SpecCriterion? criterion}) => _run(
    'amend',
    () => writeOnIntent<CriterionDraft>(
      context,
      ref,
      _key,
      (onWriting) => askSpecCriterion(
        context,
        title: amendmentTitle(context, change, criterion),
        text: change == 'changed' ? criterion!.text : '',
        judgement: criterion?.judgement ?? false,
        withReason: true,
        textless: change == 'retired',
        action: context.tr(amendAction(change)),
        onWriting: onWriting,
      ),
      (draft) => Amend(change, criterion: criterion, text: change == 'retired' ? null : draft.text, judgement: draft.judgement, reason: draft.reason, since: standing.record.amendments.length),
    ),
  );

  Future<void> _criterionMenu(SpecStanding standing, SpecCriterion criterion) async {
    final c = context.colors;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: c.surface,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(key: const ValueKey('spec-criterion-change'), leading: const Icon(Icons.edit_outlined), title: Text(ctx.trf('Change {id}', {'id': criterion.id})), onTap: () => Navigator.pop(ctx, 'changed')),
          ListTile(key: const ValueKey('spec-criterion-retire'), leading: Icon(Icons.remove_circle_outline, color: c.danger), title: Text(ctx.trf('Retire {id}', {'id': criterion.id})), onTap: () => Navigator.pop(ctx, 'retired')),
        ]),
      ),
    );
    if (picked != null && mounted) await _amend(standing, picked, criterion: criterion);
  }

  Future<void> _takeBack(SpecStanding standing) async {
    final yes = await confirmSpecAction(
      context,
      title: context.tr('Take the delivery back?'),
      body: context.tr('Its pull request, if it has one, is closed. The work stays where it is and the Spec waits, stopped, to be taken up again.'),
      action: context.tr('Take the delivery back'),
      danger: true,
    );
    if (!yes || !mounted) return;
    // It is on the phone until it is done, or they leave the sheet as it was.
    final drafts = ref.read(draftsProvider).to(ref.read(missionsOwnerProvider)), place = 'take-back:$_pid/${standing.record.id}', had = drafts.of(place);
    var stays = false;
    final done = await askSpecText(
      context,
      title: context.tr('Why'),
      initial: had,
      hint: context.tr('Why it is taken back'),
      action: context.tr('Take the delivery back'),
      most: mostReason,
      onWriting: (now, [typed]) {
        stays = now == Writing.left;
        drafts.keep(place, typed ?? had);
      },
      send: (reason) async {
        stays = true;
        drafts.keep(place, reason);
        final failure = await sendSpecAction(context, ref, _pid, (repo) => repo.takeBack(_pid, standing.record.id, reason));
        stays = failure != null;
        if (!stays) drafts.keep(place, '');
        return failure;
      },
    );
    if (done == null && !stays) drafts.keep(place, '');
  }

  Future<void> _discard(SpecStanding standing) async {
    final yes = await confirmSpecAction(
      context,
      title: context.tr('Discard this Spec?'),
      body: context.tr('It leaves the list of what is being worked on. Its work stays where it is, and you can restore it.'),
      action: context.tr('Discard|spec'),
      danger: true,
    );
    if (yes && mounted) await _run('discard', () => runSpecAction(context, ref, _pid, (repo) => repo.discard(_pid, standing.record.id)));
  }

  Future<void> _stop(SpecStanding standing) async {
    final yes = await confirmSpecAction(
      context,
      title: context.tr('Stop building it?'),
      body: context.tr('Its agent is interrupted. What it did stays, and you can go on from it later.'),
      action: context.tr('Stop building it'),
      danger: true,
    );
    if (yes && mounted) await _run('stop', () => runSpecAction(context, ref, _pid, (repo) => repo.stop(_pid, standing.record.id)));
  }

  /// What can be asked about it of the computer that has it, when the phone reaches it through the cloud.
  OrderItem get _item => specItem(_pid, widget.specId);

  /// [can] can be asked for now: what was asked already is not asked twice.
  bool _open(OrderCan can, OrderAbout about) => _busy == null && !ref.read(ordersAskedProvider).holds(_item, can, about);

  /// Launching it on one of the person's computers, where neither its own card nor the foot of its screen offers it already.
  List<Widget> _launchThere(SpecStanding standing) {
    final about = ref.read(orderAboutProvider(_item)).value, can = about?.of('spec.start'), record = standing.record;
    if (can == null || record.state == 'stopped' && record.stop != null || record.state == 'saved' && (widget.actionsDocked || isBuiltFromHere(context, ref, _key, standing))) return const [];
    final building = record.state == 'building';
    return [
      const SizedBox(height: 16),
      if (!building) ...[
        Text(context.tr('One of your computers can build it alone. You choose which.'), style: TextStyle(fontSize: 14, height: 1.35, color: context.colors.textMuted)),
        const SizedBox(height: 10),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: SpecButton(
          context.tr(building ? 'Build it on another computer…' : 'Launch it on a computer…'),
          key: const ValueKey('order-start'),
          filled: !building,
          onPressed: _open(can, about!) ? () => showOrderLaunchSheet(context, item: _item, can: can) : null,
        ),
      ),
    ];
  }

  /// Stopping it on the computer that builds it.
  List<Widget> _stopThere() {
    final about = ref.read(orderAboutProvider(_item)).value, can = about?.of('spec.stop'), at = about?.at;
    if (can == null || at == null) return const [];
    return [
      const SizedBox(height: 16),
      GoesTo(at),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: SpecButton(context.tr('Stop building it…'), key: const ValueKey('order-stop'), icon: Icons.stop, danger: true, busy: _busy == 'stop', onPressed: _open(can, about!) ? () => _run('stop', () => askToStop(context, ref, _item, can, at)) : null),
      ),
    ];
  }

  /// What [_more] lists, by where the Spec stands and what can be done from here.
  Set<String> _moves(SpecStanding standing) {
    final record = standing.record, state = record.state, about = ref.read(orderAboutProvider(_item)).value;
    // What is asked of its computer in an order says how it goes there: it is not here twice.
    final asksToDiscard = about?.at != null && about?.of('spec.discard') != null, asksToStop = about?.at != null && about?.of('spec.stop') != null;
    return {
      if (isIntentCard(ref, standing) && standing.elsewhere == null) ...intentMoves(ref, standing),
      if (record.conversationId != null && record.conversationId != widget.missionId && widget.onOpenMission != null) 'open',
      if (record.canChange && _can('rule')) 'rules',
      if (state == 'building' && standing.elsewhere == null && !asksToStop && _can('stop')) 'stop',
      // A pull request closes it by itself once it is in.
      if (state == 'delivered' && (record.delivery?.pullRequests ?? const []).isEmpty && _can('close')) 'close',
      if (state == 'delivered' && _can('take_back')) 'take-back',
      if (state == 'discarded' && _can('restore')) 'restore',
      if (state != 'discarded' && state != 'closed' && !asksToDiscard && _can('discard')) 'discard',
      if (asksToDiscard && _open(about!.of('spec.discard')!, about)) 'ask-discard',
    };
  }

  /// What else can be done with it, by where it stands.
  Future<void> _more(SpecStanding standing) async {
    final record = standing.record, moves = _moves(standing);
    // As it was offered when this was opened.
    final about = ref.read(orderAboutProvider(_item)).value;
    final c = context.colors;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: c.surface,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ...intentMoveTiles(ctx, moves, onPick: (move) => Navigator.pop(ctx, move)),
            if (moves.contains('open'))
              ListTile(key: const ValueKey('spec-more-open'), leading: const Icon(Icons.chat_bubble_outline), title: Text(ctx.tr('Open its conversation')), onTap: () => Navigator.pop(ctx, 'open')),
            if (moves.contains('rules'))
              ListTile(key: const ValueKey('spec-more-rules'), leading: const Icon(Icons.tune), title: Text(ctx.tr('Change its rules')), subtitle: Text(ctx.tr('The limit and the other rules of a rail, for this Spec.')), onTap: () => Navigator.pop(ctx, 'rules')),
            if (moves.contains('stop'))
              ListTile(key: const ValueKey('spec-more-stop'), leading: const Icon(Icons.stop_circle_outlined), title: Text(ctx.tr('Stop building it…')), onTap: () => Navigator.pop(ctx, 'stop')),
            if (moves.contains('close'))
              ListTile(key: const ValueKey('spec-more-close'), leading: const Icon(Icons.task_alt), title: Text(ctx.tr('Close it')), subtitle: Text(ctx.tr('Its work is in: nothing more will happen to it.')), onTap: () => Navigator.pop(ctx, 'close')),
            if (moves.contains('take-back'))
              ListTile(key: const ValueKey('spec-more-take-back'), leading: Icon(Icons.undo, color: c.danger), title: Text(ctx.tr('Take the delivery back')), subtitle: Text(ctx.tr('Closes its pull request, if it has one. The work stays and the Spec waits, stopped.')), onTap: () => Navigator.pop(ctx, 'take-back')),
            if (moves.contains('restore'))
              ListTile(key: const ValueKey('spec-more-restore'), leading: const Icon(Icons.restore), title: Text(ctx.tr('Restore')), onTap: () => Navigator.pop(ctx, 'restore')),
            if (moves.contains('discard') || moves.contains('ask-discard'))
              ListTile(key: const ValueKey('spec-more-discard'), leading: Icon(Icons.delete_outline, color: c.danger), title: Text(ctx.tr('Discard|spec')), subtitle: Text(ctx.tr('The Spec is dropped. Its work stays where it is, and it can be restored.')), onTap: () => Navigator.pop(ctx, moves.contains('discard') ? 'discard' : 'ask-discard')),
          ]),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case 'open':
        widget.onOpenMission?.call(record.conversationId!);
      case 'rules':
        await showSpecLaunchSheet(context, projectId: _pid, standing: standing, missionId: widget.missionId, purpose: SpecLaunchPurpose.rules);
      case 'stop':
        await _stop(standing);
      case 'close':
        await _run('close', () => runSpecAction(context, ref, _pid, (repo) => repo.close(_pid, record.id)));
      case 'take-back':
        await _takeBack(standing);
      case 'restore':
        await _run('restore', () => runSpecAction(context, ref, _pid, (repo) => repo.restore(_pid, record.id)));
      case 'discard':
        await _discard(standing);
      case 'ask-discard':
        await _run('discard', () => askToDiscard(context, ref, _item, about!.of('spec.discard')!, about.at!));
      default:
        await doIntentMove(context, ref, _key, record, picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final async = ref.watch(specStandingProvider(_key));
    final standing = async.value;
    if (standing == null) {
      return Padding(
        key: const ValueKey('spec-panel-loading'),
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
        child: NotRead(async, context.tr('The Spec could not be read'), onAgain: () => ref.invalidate(specStandingProvider(_key))),
      );
    }
    final record = standing.record;
    // What can be done from here may change while it is open.
    ref.watch(mobileCapabilitiesProvider);
    final onlyReads = ref.watch(specsOnlyReadProvider);
    ref
      ..watch(orderAboutProvider(_item))
      ..watch(ordersAskedProvider);
    // The dock of its screen says how what was asked goes, unless the dock is the one of its merge.
    final rowsHere = !widget.actionsDocked || mergeTargetOf(standing, ref.watch(specChainsProvider(_pid)).value ?? const []) != null;
    final card = isIntentCard(ref, standing);
    final more = _moves(standing).isEmpty ? null : IconButton(key: const ValueKey('spec-panel-more'), tooltip: context.tr('More actions'), icon: Icon(Icons.more_horiz, color: c.textMuted), onPressed: _busy == null ? () => _more(standing) : null);
    final panel = Padding(
      key: ValueKey('spec-panel-${record.state}'),
      padding: const EdgeInsets.fromLTRB(specMargin, 4, specMargin, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.heading && record.state != 'intent')
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(header: true, child: Text(record.title.isEmpty ? context.tr('Untitled') : record.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.3))),
            ),
          if (!card)
            Row(children: [
              Text('#${record.id}', style: TextStyle(fontSize: 13, color: c.textMuted, fontFamily: monoFont, fontFamilyFallback: monoFallback)),
              const SizedBox(width: 8),
              Expanded(child: Align(alignment: Alignment.centerLeft, child: SpecStatePill.of(standing.summary, standing: standing.standing, isReady: standing.elsewhere == null && standing.personTasks.firstOrNull?.kind == 'deliver', isStarting: startOnItsWay(ref, toIntent(_key), standing.summary.starting) != null))),
              ?more,
            ]),
          if ([?nextTry(context, standing.wait), ?standing.wait?.said] case [final first, ...final rest])
            SpecLine(key: const ValueKey('spec-wait'), icon: Icons.pause_circle_outline, color: c.warning, text: first, under: rest),
          if (!card) ...[
            SpecAgreedLines(to: _key, standing: standing, missionId: widget.missionId, onOpenMission: widget.onOpenMission),
            // Its plan says it where there is one already.
            if (standing.summary.rest?.state == 'writing' && chainOfSpec(ref.watch(specChainsProvider(_pid)).value ?? const [], record.id) == null) const RestWriting(key: ValueKey('spec-rest')),
            IntentUnwritten(to: _key, record: record),
          ],
          if (standing.at case final where?) SpecLine(key: const ValueKey('spec-elsewhere'), icon: Icons.computer, color: c.info, text: heldWords(context, ref, _item, where)),
          if (standing.branch != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Icon(Icons.account_tree_outlined, size: 14, color: c.textMuted),
                const SizedBox(width: 6),
                Expanded(child: Text(standing.branch!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.textMuted, fontFamily: monoFont, fontFamilyFallback: monoFallback))),
              ]),
            ),
          const SizedBox(height: 4),
          if (rowsHere) OrderRows(_item),
          SpecTasks(projectId: _pid, standing: standing, missionId: widget.missionId, onlyEmpty: widget.actionsDocked, onStarted: _started, onLive: (mission) => _started(mission, live: true)),
          if (card) ...[
            IntentCard(key: _card, to: _key, standing: standing, aside: more),
            if (!widget.actionsDocked) Padding(padding: const EdgeInsets.only(top: 16), child: IntentGesture(to: _key)),
          ] else if (record.state == 'intent' && !_can('edit'))
            SpecIntentReading(projectId: _pid, standing: standing)
          else if (record.state == 'intent')
            SpecIntentEditor(projectId: _pid, standing: standing)
          else
            ..._built(standing),
          if (onlyReads && !specIsOver(record.state) && !(widget.actionsDocked && isAskedAtTheFoot(ref, _key, standing))) Padding(padding: const EdgeInsets.only(top: 12), child: OrderNote(_item, only: onlyThereOf(ref, _key, standing))),
        ],
      ),
    );
    // Whoever hears it gets each thing apart and in its place.
    final heard = Semantics(container: true, explicitChildNodes: true, child: panel);
    return widget.actionsDocked ? heard : AgreeHost(to: toIntent(_key), card: _card, onOpenMission: (mission) => _started(mission, live: true), isInMission: widget.missionId != null, child: heard);
  }

  List<Widget> _built(SpecStanding standing) {
    final c = context.colors;
    final record = standing.record, state = record.state;
    final criteria = record.criteria;
    final verification = standing.lastVerification;
    // What blocks comes first.
    final open = record.findings.where((finding) => finding.open), openFindings = [...open.where((finding) => finding.blocking), ...open.where((finding) => !finding.blocking)];
    final settled = record.findings.length - openFindings.length;
    final used = standing.limitUsed, usage = standing.usage;
    final lines = ruleSummary(context, standing.rules);
    final canAmend = record.canChange && _can('amend'), amending = ref.watch(intentActsProvider(_key).select((acts) => acts.changes)).whereType<Amend>();
    final log = standing.log.length > 5 ? standing.log.sublist(standing.log.length - 5) : standing.log;
    final delivery = record.delivery;
    final chains = ref.watch(specChainsProvider(_pid)).value ?? const <SpecChain>[];
    final inChain = state == 'delivered' ? chainOfSpec(chains, record.id) : null;
    final merge = mergeTargetOf(standing, chains);
    final waits = state == 'saved' ? placeInChain(context, ref, _key).waits : null;
    return [
      // In the order of the card they agreed to: what it does, how they will see it, and what is true when it is done.
      if (record.outcome.isNotEmpty) ReadApart(child: Padding(padding: const EdgeInsets.only(top: 10), child: Text(record.outcome, key: const ValueKey('spec-outcome'), style: outcomeStyle(context)))),
      ...specAgreedOn(context, _key, record),
      if (delivery != null) ...[
        const SizedBox(height: 12),
        for (final (index, url) in delivery.pullRequests.indexed)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: ValueKey('spec-pull-request-$index'),
              onPressed: () => openExternal(url),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text(delivery.pullRequests.length == 1 ? context.tr('Pull request') : context.trf('Pull request {number}', {'number': index + 1})),
            ),
          ),
        // The row that merges it names its branch already.
        if (merge == null || ref.read(specsOnlyReadProvider)) for (final where in _stayed(standing, delivery)) SpecLine(icon: Icons.info_outline, text: where),
        if (delivery.withOpenFindings) SpecLine(icon: Icons.warning_amber_rounded, color: c.warning, text: context.tr('Delivered with review findings that still block.')),
        if (delivery.unreviewedChanges) SpecLine(icon: Icons.info_outline, color: c.warning, text: context.tr('Some changes were made after the last review.')),
      ],
      SpecHeading(context.tr('Criteria'), trailing: state == 'saved' ? null : context.trf('{proven}/{total} shown', {'proven': standing.summary.proven, 'total': standing.summary.criteria})),
      for (final criterion in criteria)
        () {
          final how = standing.criterionStanding(criterion);
          final proof = record.proofOf(criterion.id);
          final going = amending.where((change) => change.criterion?.id == criterion.id).firstOrNull;
          return SpecLine(
            key: ValueKey('spec-criterion-${criterion.id}'),
            icon: switch (how) {
              'verified' => Icons.check_circle,
              'proven' => Icons.check_circle_outline,
              'judgement' => Icons.visibility_outlined,
              'retired' => Icons.remove_circle_outline,
              _ => Icons.radio_button_unchecked,
            },
            color: switch (how) {
              'verified' => c.success,
              'proven' => c.info,
              _ => c.textMuted,
            },
            text: '${criterion.id}  ${going?.text ?? criterion.text}',
            under: going != null ? [context.tr('Saving…')] : [
              context.tr(switch (how) {
                'verified' => 'Verified on the current content',
                'proven' => 'Has a proof',
                'judgement' => 'For you to judge',
                'retired' => 'Retired',
                _ => 'Nothing shows it yet',
              }),
              ?sinceAgreedText(context, record, criterion.id),
              // What was agreed to show it, until something does; the ones they judge, always.
              if (criterion.shown != null && how != 'retired' && (proof == null || criterion.judgement)) context.trf('How it is shown: {how}', {'how': criterion.shown!}),
              if (proof != null && how != 'retired') proof.command.isNotEmpty ? proof.command : (proof.note ?? proof.artifact ?? ''),
            ].where((line) => line.isNotEmpty).toList(),
            onTap: canAmend && _busy == null && going == null && !criterion.retired ? () => _criterionMenu(standing, criterion) : null,
          );
        }(),
      for (final added in amending)
        if (added.criterion == null) SpecLine(icon: Icons.radio_button_unchecked, text: added.text!, under: [context.tr('Saving…')]),
      IntentUnwritten(to: _key, record: record, amends: true),
      if (canAmend) CardAdd(context.tr('Add a criterion'), key: const ValueKey('spec-add-criterion'), onPressed: _busy == null ? () => _amend(standing, 'added') : null),
      if (state == 'building' || state == 'stopped') ...[
        SpecHeading(context.tr('Left before it can be delivered')),
        if (standing.gaps.isEmpty)
          SpecLine(icon: Icons.check_circle_outline, color: c.success, text: context.tr('Nothing: every criterion is shown, verified and reviewed.'))
        else
          for (final gap in standing.gaps) SpecLine(key: ValueKey('spec-gap-${gap.kind}'), icon: gap.notKnown ? Icons.computer : Icons.radio_button_unchecked, color: gap.notKnown ? c.textMuted : c.warning, text: deliveryGapText(context, gap, standing)),
      ],
      if (state != 'saved') ...[
        SpecHeading(context.tr('Last verification')),
        if (verification == null)
          Text(context.tr(standing.notKnown.contains('lastVerification') ? 'Only the computer where it is built knows this.' : 'Nothing has been verified yet.'), style: TextStyle(fontSize: 14, color: c.textMuted))
        else ...[
          SpecLine(
            icon: !standing.verificationCurrent ? Icons.update : verification.status == 'passed' ? Icons.check_circle_outline : Icons.error_outline,
            color: !standing.verificationCurrent ? c.textMuted : verification.status == 'passed' ? c.success : c.danger,
            text: context.tr(!standing.verificationCurrent ? 'The content changed since: it no longer describes it.' : verification.status == 'passed' ? 'Passed, and it describes the content as it is now.' : 'Did not pass.'),
            under: [context.trf('{passed}/{total} passed', {'passed': verification.checks.where((k) => k.outcome == 'passed').length, 'total': verification.checks.length})],
          ),
          for (final check in verification.checks)
            if (check.outcome != 'passed')
              SpecLine(
                icon: check.outcome == 'new' ? Icons.error_outline : Icons.info_outline,
                color: check.outcome == 'new' ? c.danger : c.textMuted,
                text: check.criterion == null ? check.command : '${check.criterion}  ${check.command}',
                mono: true,
                under: [
                  context.tr(switch (check.outcome) {
                    'new' => 'A failure of this change',
                    'preexisting' => 'It was already failing before',
                    'flaky' => 'It passed on a second try',
                    'environment' => 'It could not start on this machine',
                    _ => 'It did not run',
                  }),
                  ?check.detail,
                ],
              ),
        ],
      ],
      if (record.reviews.isNotEmpty) ...[
        SpecHeading(context.tr('Review'), trailing: countWords(context, record.reviews.length, '{count} review', '{count} reviews')),
        SpecLine(
          icon: record.reviews.last.approved ? Icons.check_circle_outline : Icons.rate_review_outlined,
          color: record.reviews.last.approved ? c.success : c.warning,
          text: context.tr(record.reviews.last.approved ? 'Approved.' : 'Not approved.'),
          under: [if (record.reviews.last.summary.isNotEmpty) record.reviews.last.summary],
        ),
        for (final finding in openFindings)
          SpecLine(
            key: ValueKey('spec-finding-${finding.id}'),
            icon: finding.blocking ? Icons.block : Icons.sticky_note_2_outlined,
            color: finding.blocking ? c.danger : c.textMuted,
            text: '${finding.id}  ${finding.text}',
            under: findingWords(context, finding),
          ),
        if (settled > 0) Text(countWords(context, settled, '{count} finding settled', '{count} findings settled'), style: TextStyle(fontSize: 13, color: c.textMuted)),
      ],
      if (record.decisions.isNotEmpty || record.amendments.any((a) => !a.pending) || record.openQuestions.any((q) => q.settled)) ...[
        SpecHeading(context.tr('Decisions and amendments')),
        ...specAnswers(context, record),
        for (final decision in record.decisions) SpecLine(icon: Icons.alt_route, text: '${decision.id}  ${decision.text}', struck: decision.replacedBy != null, under: decisionWords(context, decision)),
        for (final amendment in record.amendments)
          if (!amendment.pending)
            SpecLine(
              icon: Icons.edit_note_outlined,
              struck: amendment.state == 'rejected',
              text: switch (amendment.change) {
                'added' => context.trf('Added {id}: {after}', {'id': amendment.criterionId, 'after': amendment.after ?? ''}),
                'retired' => context.trf('Retired {id}: “{before}”', {'id': amendment.criterionId, 'before': amendment.before ?? ''}),
                _ => context.trf('Changed {id}: “{before}” → “{after}”', {'id': amendment.criterionId, 'before': amendment.before ?? '', 'after': amendment.after ?? ''}),
              },
              under: [
                if (amendment.reason.isNotEmpty) amendment.reason,
                if (amendment.said != null) context.trf('You said: “{words}”', {'words': amendment.said!}),
                [context.tr(amendment.byAgent ? 'the agent' : 'you'), ?insteadOf(context, amendment.replaces), if (amendment.state == 'rejected') context.tr('rejected')].join(' · '),
              ],
            ),
      ],
      if (record.problem.isNotEmpty) ...[SpecHeading(context.tr('Problem')), Text(record.problem, style: TextStyle(fontSize: 15, height: 1.4, color: c.textPrimary))],
      SpecRepositoriesSection(pid: _pid, standing: standing),
      SpecHeading(context.tr('Rules and limit')),
      if (usage != null && (state == 'building' || state == 'stopped' || state == 'delivered')) ...[
        if (usage.workedMs != null) _meter(context.tr('Time'), workedWords(usage.workedMs!), standing.rules.minutes == null ? null : minutesWords(standing.rules.minutes!), used.time),
        _meter(context.tr('Spend'), spentWords(context, usage.spentUsd), standing.rules.spendUsd == null ? null : formatUsd(context, standing.rules.spendUsd!), used.spend),
        if (usage.total case (:final workedMs, :final spentUsd))
          _meter(context.tr('On all your computers'), [workedWords(workedMs), if (spentUsd != null) formatUsd(context, spentUsd)].join(' · '), null, null),
        const SizedBox(height: 6),
      ],
      // What nobody chose for it weighs less than what they did.
      for (final MapEntry(key: rule, value: line) in lines.entries)
        Padding(
          key: ValueKey('spec-rule-line-$rule'),
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text.rich(
            TextSpan(text: line, children: [if (standing.changedRules.contains(rule)) TextSpan(text: '  ${context.tr('changed for this Spec')}', style: TextStyle(fontSize: 13, color: c.textMuted))]),
            style: TextStyle(fontSize: 14, height: 1.35, color: standing.changedRules.contains(rule) ? c.textPrimary : c.textMuted),
          ),
        ),
      if (log.isNotEmpty) ...[
        SpecHeading(context.tr('What the supervisor did')),
        for (final line in log)
          if (logLineText(context, line) case final says?) SpecLine(icon: Icons.chevron_right, text: says, under: [?saidUnder(line)], trailing: line.at == null ? null : Text(TimeOfDay.fromDateTime(line.at!.toLocal()).format(context), style: TextStyle(fontSize: 12, color: c.textMuted))),
      ],
      ...specFolds(context, _key, record),
      if (waits != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(waits, key: const ValueKey('spec-chain-order'), style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted))),
      if (!widget.actionsDocked && isBuiltFromHere(context, ref, _key, standing)) Padding(padding: const EdgeInsets.only(top: 16), child: SpecBuildGesture(to: _key, standing: standing, missionId: widget.missionId, onOpenMission: widget.onOpenMission)),
      if (state == 'building') ...[
        const SizedBox(height: 12),
        // They wrote to its rail: it is with them, and goes back to it by itself unless they keep it.
        Text(context.tr(standing.goesBack ? 'If nobody writes for half an hour, the agent goes on alone.' : record.alone ? (ref.read(specsOnlyReadProvider) ? 'The agent decides, records each decision and delivers by itself.' : 'The agent decides, records each decision and delivers by itself. Write in the conversation to step in.') : 'The agent asks you before it amends a criterion, fixes something outside the Spec or delivers.'), style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted)),
        const SizedBox(height: 8),
        Wrap(spacing: 10, runSpacing: 10, children: [
          if (_canLive && (record.alone || standing.goesBack)) SpecButton(context.tr('Work with it live'), key: const ValueKey('spec-go-live'), busy: _busy == 'live', onPressed: _busy == null ? () => _buildLive(standing) : null),
          if (_can('start') && !record.alone) SpecButton(context.tr('Let it go on alone…'), key: const ValueKey('spec-go-alone'), onPressed: _busy == null ? () => showSpecLaunchSheet(context, projectId: _pid, standing: standing, missionId: widget.missionId, onStarted: _started) : null),
        ]),
      ],
      ..._stopThere(),
      ..._launchThere(standing),
      // Delivered: the person merges it once GitHub lets it in (its own pull requests, or its chain's once every
      // Spec of the chain finished). Here, unless the screen holds it at its foot.
      if (merge != null && !widget.actionsDocked)
        SpecMergeRow(projectId: _pid, specId: merge.specId, chainId: merge.chainId, chainName: merge.chainName, refreshKey: merge.refreshKey),
      // A Spec of a chain still at work: it is merged with its chain later, and says so.
      if (inChain != null && merge == null)
        Padding(
          key: const ValueKey('spec-merge-with-chain'),
          padding: const EdgeInsets.only(top: 12),
          child: Text(context.trf('It is merged with its chain “{name}” once every Spec of it has finished.', {'name': inChain.name}), style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted)),
        ),
      const SizedBox(height: 8),
    ];
  }

  /// Where the work stayed when there is no remote. With several repositories it says which ones: they usually share the
  /// name of the branch.
  List<String> _stayed(SpecStanding standing, SpecDelivery delivery) => [
    for (final branch in {for (final stayed in delivery.localBranches) stayed.branch})
      switch ([
        if (delivery.pullRequests.length + delivery.localBranches.length > 1)
          for (final stayed in delivery.localBranches)
            if (stayed.branch == branch) ?standing.repositories.where((repository) => repository.id == stayed.repository).firstOrNull?.name,
      ]) {
        [] => context.trf('This repository has no remote: the work is committed on the branch {branch}.', {'branch': branch}),
        final names => context.trf('No remote in {repositories}: the work is committed on the branch {branch}.', {'repositories': names.join(', '), 'branch': branch}),
      },
  ];

  /// A limit and how much of it is used.
  Widget _meter(String label, String usedWords, String? limitWords, double? fraction) {
    final c = context.colors;
    final near = fraction != null && fraction >= .8;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 14, color: c.textMuted))),
          Text(limitWords == null ? usedWords : context.trf('{used} of {limit}', {'used': usedWords, 'limit': limitWords}), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: near ? c.warning : c.textPrimary)),
        ]),
        if (fraction != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: fraction, minHeight: 4, backgroundColor: c.border, color: near ? c.warning : c.info)),
          ),
      ]),
    );
  }
}
