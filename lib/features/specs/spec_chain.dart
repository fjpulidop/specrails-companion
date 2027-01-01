import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/notice_address.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart';
import '../../data/intent_providers.dart' show Agreement, intentActsProvider, lapsedOn, toPlan;
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../../data/mission_providers.dart' show canSpecProvider, missionRepositoryProvider, specsOnlyReadProvider;
import '../../data/models.dart' show Project;
import '../../data/providers.dart' show projectsProvider;
import '../cloud/order_launch_sheet.dart';
import '../cloud/order_status.dart';
import '../inbox/what_waits_in_view.dart';
import '../missions/missions_screen.dart' show effortLabel;
import '../missions/model_picker.dart';
import '../missions/status_pills.dart' show LiveDot, MissionPill;
import '../project/project_live.dart';
import 'intent_acts.dart' show takeBackYes;
import 'intent_card.dart' show notSavedText;
import 'intent_card_parts.dart' show CardQuiet, FromTheTop;
import 'intent_gesture.dart';
import 'intent_later.dart' show RestWriting;
import 'intent_plan.dart';
import 'intent_state.dart';
import 'spec_actions.dart';
import 'spec_build_gesture.dart' show OrderFoot;
import 'spec_limit_field.dart';
import 'spec_screen.dart';
import 'spec_merge.dart';
import 'spec_state_pill.dart';
import 'spec_ui.dart';
import 'spec_words.dart';

// A chain on the phone: several saved Specs in order, launched at once and
// built one after another on one branch. Here it is seen, launched, held and
// launched again; its order and its name are changed on Desktop.

/// Where a chain stands, in a word or two: while the Spec it is at waits, for what.
String chainStandingLabel(BuildContext context, SpecChain chain) => chain.pause != null ? railStandingLabel(context, chain.pause!) : context.tr(switch (chain.standing) {
  'ready' => 'Saved|chain',
  'working' => 'Working|chain',
  'asks' => 'Needs your answer',
  'checks' => 'Waiting for its checks|chain',
  'stopped' => 'A Spec stopped|chain',
  'held' => 'Held|chain',
  'done' => 'Done|chain',
  _ => 'Plan|chain',
});

Color chainTone(BuildContext context, SpecChain chain) {
  final c = context.colors;
  return switch (chain.standing) {
    'working' || 'checks' => chain.pause != null ? c.warning : c.info,
    'asks' => c.primary,
    'stopped' => c.danger,
    'held' => chain.heldReason != null ? c.danger : c.warning,
    'done' => c.success,
    _ => c.textMuted,
  };
}

/// How far a chain is: how many Specs it holds while it is a plan, how many
/// are finished once it was launched.
String chainProgressWords(BuildContext context, SpecChain chain) => chain.launched
    ? context.trf('{done}/{total} finished', {'done': chain.done, 'total': chain.total})
    : countWords(context, chain.total, '{count} Spec|chain', '{count} Specs|chain');

/// What the person has to know first about a chain, when there is something.
String? chainNote(BuildContext context, SpecChain chain) {
  if (chain.prClosed) return context.tr('Its pull request was closed without being merged. Launch it again to build its Specs again on a new one, or discard it.');
  if (chain.heldReason != null) return context.trf('Specrails held it: {reason}', {'reason': heldText(context, chain.heldReason!, chain.heldStart)});
  if (chain.standing == 'stopped' && chain.current != null) return context.trf('#{id} stopped. The Specs behind it wait until it goes on.', {'id': chain.current!});
  if (chain.standing == 'asks' && chain.current != null) return context.trf('It is the turn of #{id}, and it needs something from you before it is built. Open it: the chain goes on from there.', {'id': chain.current!});
  if (chain.state == 'held') return context.tr('Nothing new starts until it is launched again. A Spec already at work goes on.');
  if (!chain.launched && chain.unsaved > 0) {
    if (lapsedOn(null, chain.kept, chain.lapsed) case final lapsed?) return lapsedInShort(context, lapsed, plan: true);
    final intent = chain.intent;
    return intent != null ? intentStageWords(context, intent).says : countWords(context, chain.unsaved, '{count} Intent is not saved yet.', '{count} Intents are not saved yet.');
  }
  return null;
}

/// A Spec's place in its chain, as a small mark beside its state: "2/3".
class ChainChip extends ConsumerWidget {
  final String projectId;
  final int specId;
  const ChainChip({super.key, required this.projectId, required this.specId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chain = chainOfSpec(ref.watch(specChainsProvider(projectId)).value ?? const [], specId);
    final place = chain?.placeOf(specId);
    if (chain == null || place == null) return const SizedBox.shrink();
    final c = context.colors;
    return Semantics(
      label: '${chain.name} $place/${chain.members.length}',
      excludeSemantics: true,
      child: Padding(
        key: ValueKey('spec-chain-chip-$specId'),
        padding: const EdgeInsets.only(left: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.link, size: 13, color: c.textMuted),
          const SizedBox(width: 3),
          Text('$place/${chain.members.length}', style: TextStyle(fontSize: 12, color: c.textMuted)),
        ]),
      ),
    );
  }
}

/// One chain: its name, where it stands, how far it is and each of its Specs
/// in the order they are built. A Spec opens on a tap.
class SpecChainCard extends ConsumerStatefulWidget {
  final String projectId;
  final SpecChain chain;

  /// The mission it was opened from, and the way to another one.
  final String? missionId;
  final ValueChanged<String>? onOpenMission;

  /// The project's rails by Spec, when the surface has them: a Spec on one says in its row what its rail has done.
  final Map<int, RailRow> rails;
  const SpecChainCard({super.key, required this.projectId, required this.chain, this.missionId, this.onOpenMission, this.rails = const {}});

  @override
  ConsumerState<SpecChainCard> createState() => _SpecChainCardState();
}

class _SpecChainCardState extends ConsumerState<SpecChainCard> {
  String? _busy;

  Future<void> _run(String name, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() => _busy = name);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _open(int id) => openSpecScreen(context, projectId: widget.projectId, specId: id, onOpenMission: widget.onOpenMission);

  /// The first of its Specs with something they wrote that is not in it yet: on its way, or not saved ([isMissing]).
  /// Nothing is built without it.
  ({int id, bool isMissing})? _unwrittenIn(SpecChain chain) {
    for (final member in chain.members) {
      final key = (pid: widget.projectId, id: member.id), acts = ref.watch(intentActsProvider(key));
      if (acts.underway > 0) return (id: member.id, isMissing: false);
      if (acts.written.isEmpty) continue;
      final record = ref.watch(specStandingProvider(key)).value?.record;
      if (record != null && acts.isMissingIn(record)) return (id: member.id, isMissing: true);
    }
    return null;
  }

  /// Gives the chain up, once the person says so: its Specs not closed are discarded and it leaves the rails.
  Future<void> _discard(SpecChain chain) async {
    final yes = await confirmSpecAction(
      context,
      title: context.trf('Discard the chain “{name}”?', {'name': chain.name}),
      body: context.tr('Its Specs that are not closed are discarded and it leaves the rails. Their work stays on its branch, and each Spec can be restored.'),
      action: context.tr('Discard the chain'),
      danger: true,
    );
    if (!yes || !mounted) return;
    await _run('discard', () => runSpecAction(context, ref, widget.projectId, (repo) => repo.discardChain(widget.projectId, chain.id)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final chain = widget.chain, pid = widget.projectId;
    final tone = chainTone(context, chain);
    final note = chainNote(context, chain);
    // Their yes to have it built is given, here or on the computer, and its first Spec is on its way.
    final starting = startOnItsWay(ref, toPlan(pid, chain.id), chain.starting) != null;
    // Through the cloud it is launched and held in an order, which lets them choose the computer and says how it goes ([_there]).
    final about = ref.watch(orderAboutProvider(chainItem(pid, chain.id))).value;
    final canLaunch = ref.watch(canSpecProvider('launch_chain')), launches = canLaunch && about?.of('chain.launch') == null;
    final holds = ref.watch(canSpecProvider('hold_chain')) && (about?.at == null || about?.of('chain.hold') == null), discards = ref.watch(canSpecProvider('discard_chain'));
    final unwritten = canLaunch && !chain.over && chain.state != 'running' ? _unwrittenIn(chain) : null, goes = _busy == null && !starting && unwritten == null;
    return Card(
      key: ValueKey('spec-chain-${chain.id}'),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (chain.standing == 'working' && chain.pause == null) Padding(padding: const EdgeInsets.only(top: 4, right: 8), child: LiveDot(color: c.info)),
            Expanded(
              child: NameAndState(
                name: Text(chain.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: c.textPrimary)),
                state: StateChip(starting ? context.tr('Starting') : chain.prClosed ? context.tr('Stopped · Pull request closed') : chainStandingLabel(context, chain), key: ValueKey('chain-standing-${chain.standing}'), tone: tone),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Text(chainProgressWords(context, chain), style: TextStyle(fontSize: 13, color: c.textMuted)),
          if (note != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(note, style: TextStyle(fontSize: 13, height: 1.35, color: chain.needsPerson ? c.textPrimary : c.textMuted))),
          if (unwritten case (:final id, isMissing: true))
            SpecLine(key: ValueKey('chain-unwritten-${chain.id}'), icon: Icons.edit_outlined, text: context.trf('{what}: {fields}', {'what': '#$id', 'fields': context.tr(notSavedText)}), onTap: () => _open(id)),
          if (chain.at case final where?) SpecLine(key: ValueKey('chain-elsewhere-${chain.id}'), icon: Icons.computer, color: c.info, text: heldWords(context, ref, chainItem(pid, chain.id), where)),
          if (isPlanUndoable(ref, pid, chain))
            Transform.translate(
              offset: const Offset(-8, 0),
              child: CardQuiet(
                context.tr('Undo'),
                key: ValueKey('chain-undo-${chain.id}'),
                icon: Icons.undo,
                onPressed: _busy == null ? () => _run('undo', () => takeBackYes(context, ref, (pid: pid, id: chain.current!), (repo) => repo.undoChain(pid, chain.id), missionId: widget.missionId, onOpenMission: widget.onOpenMission)) : null,
              ),
            ),
          const SizedBox(height: 6),
          for (final (index, member) in chain.members.indexed) _member(context, index, member, isStarting: starting && member.id == chain.current),
          if (chain.members.any((member) => ref.watch(specSummariesProvider(pid)).value?[member.id]?.rest?.state == 'writing')) RestWriting(key: ValueKey('chain-rest-${chain.id}')),
          // Every Spec finished: the pull request they share, or the branch where there is no remote, is the person's to merge once it can go in.
          if (chain.unmerged && chain.elsewhere == null) SpecMergeRow(projectId: pid, chainId: chain.id, refreshKey: chain.members.map((m) => m.state).join()),
          if (chain.members.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(context.tr('No Spec in this chain yet.'), style: TextStyle(fontSize: 13, color: c.textMuted))),
          // Its pull request was closed: two choices, side by side or one under the other on a narrow screen.
          if (chain.prClosed && (launches || discards))
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 6),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                if (launches) SpecButton(
                  context.tr('Launch the chain again'),
                  key: ValueKey('chain-launch-again-${chain.id}'),
                  icon: Icons.play_arrow,
                  filled: true,
                  busy: _busy == 'launch',
                  onPressed: goes ? () => _run('launch', () => runSpecAction(context, ref, pid, (repo) => repo.launchChain(pid, chain.id))) : null,
                ),
                if (discards) SpecButton(
                  context.tr('Discard the chain'),
                  key: ValueKey('chain-discard-${chain.id}'),
                  danger: true,
                  busy: _busy == 'discard',
                  onPressed: _busy == null ? () => _discard(chain) : null,
                ),
              ]),
            )
          else if (!chain.prClosed && !chain.over && (launches || holds))
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 6),
              child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                // One yes goes for all of it, on a screen where all of it is said.
                if (isPlanCard(ref, chain))
                  SpecButton(
                    context.tr('Open'),
                    key: ValueKey('chain-open-${chain.id}'),
                    onPressed: () => openChainScreen(context, projectId: pid, chainId: chain.id, missionId: widget.missionId, onOpenMission: widget.onOpenMission),
                  )
                else if (chain.state == 'draft' && launches)
                  SpecButton(
                    context.tr('Build the plan…'),
                    key: ValueKey('chain-launch-${chain.id}'),
                    icon: Icons.play_arrow,
                    filled: true,
                    busy: starting,
                    onPressed: goes && chain.standing == 'ready' ? () => showChainLaunchSheet(context, projectId: pid, chain: chain) : null,
                  ),
                if (chain.state == 'running' && holds)
                  SpecButton(
                    context.tr('Hold'),
                    key: ValueKey('chain-hold-${chain.id}'),
                    icon: Icons.pause,
                    busy: _busy == 'hold',
                    onPressed: _busy == null ? () => _run('hold', () => runSpecAction(context, ref, pid, (repo) => repo.holdChain(pid, chain.id))) : null,
                  ),
                if (chain.state == 'held' && launches)
                  SpecButton(
                    context.tr('Launch again'),
                    key: ValueKey('chain-launch-again-${chain.id}'),
                    icon: Icons.play_arrow,
                    filled: true,
                    busy: _busy == 'launch',
                    onPressed: goes ? () => _run('launch', () => runSpecAction(context, ref, pid, (repo) => repo.launchChain(pid, chain.id))) : null,
                  ),
                Text(context.tr('Its order and its name are changed on Desktop.'), style: TextStyle(fontSize: 12, height: 1.3, color: c.textMuted)),
              ]),
            ),
          ..._there(chain),
        ]),
      ),
    );
  }

  /// What can be asked about it of one of the person's computers, through the cloud, and how what was asked goes.
  List<Widget> _there(SpecChain chain) {
    final item = chainItem(widget.projectId, chain.id), about = ref.watch(orderAboutProvider(item)).value;
    if (about == null) return const [];
    final asked = ref.watch(ordersAskedProvider), at = about.at;
    final launch = about.of('chain.launch'), hold = at == null ? null : about.of('chain.hold');
    bool open(OrderCan can) => _busy == null && !asked.holds(item, can, about);
    return [
      if (hold != null) Padding(padding: const EdgeInsets.only(top: 6), child: GoesTo(at!)),
      if (launch != null || hold != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            if (launch != null)
              SpecButton(
                context.tr(chain.launched ? 'Launch it again…' : 'Build the plan…'),
                key: ValueKey('order-chain-launch-${chain.id}'),
                icon: Icons.play_arrow,
                filled: true,
                onPressed: open(launch) ? () => showOrderLaunchSheet(context, item: item, can: launch, isPlan: !chain.launched) : null,
              ),
            if (hold != null)
              SpecButton(
                context.tr('Hold'),
                key: ValueKey('order-chain-hold-${chain.id}'),
                icon: Icons.pause,
                busy: _busy == 'hold',
                onPressed: open(hold) ? () => _run('hold', () => askComputer(context, ref, item, hold, to: at!)) : null,
              ),
          ]),
        ),
      OrderRows(item),
    ];
  }

  Widget _member(BuildContext context, int index, ChainMember member, {required bool isStarting}) {
    final c = context.colors;
    // Why it is stopped, while it is: a Spec that was discarded keeps its last stop on file, and that is not where it stands.
    final stop = member.state == 'stopped' ? member.stop : null;
    // On a rail: what it has done, as the rails list said it, so each Spec is said once.
    final rail = member.waitsFor == null ? widget.rails[member.id] : null;
    final line = stop != null
        ? stopDetail(context, stop)
        : member.asks > 0
        ? countWords(context, member.asks, 'One question waits for you', '{count} questions wait for you')
        : member.waitsFor != null
        ? context.trf('Waits for #{id}', {'id': member.waitsFor!})
        : null;
    final under = rail != null ? railUnderText(context, rail) : stopSaid(context, stop);
    final built = member.state != 'intent' && member.state != 'saved' && member.state != 'discarded' && member.criteria > 0;
    String facts(int? worked) => rail != null ? railFactsText(context, rail, worked: worked) : [if (built) context.trf('{proven}/{total} shown', {'proven': member.proven, 'total': member.criteria}), ?line].join(' · ');
    return Pressable(
      key: ValueKey('chain-member-${member.id}'),
      onTap: () => _open(member.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 22, child: Text('${index + 1}', style: TextStyle(fontSize: 13, color: c.textMuted))),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              NameAndState(
                name: Text('#${member.id} · ${member.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, height: 1.3, color: c.textPrimary)),
                // How its rail stands says more than its state: "Delivered" while its checks are watched would read as done.
                state: SpecStatePill(state: member.state, mode: member.mode, stop: member.stop, standing: member.standing, isStarting: isStarting),
              ),
              if (facts(null).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: WorkedTime(
                    ms: rail?.wholeWorkedMs ?? 0,
                    isGoing: rail?.isGoing == true && rail?.elsewhere == null,
                    builder: (context, ms) => Text(facts(ms), key: ValueKey('chain-member-facts-${member.id}'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.3, color: c.textMuted)),
                  ),
                ),
              if (rail != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(railLastText(context, rail), key: ValueKey('chain-member-last-${member.id}'), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.3, color: c.textMuted)),
                ),
              if (under != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(under, key: ValueKey('chain-member-under-${member.id}'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.3, color: c.textMuted)),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// The chains the rails list shows as active: one that finished stays in sight until its Specs are closed.
List<SpecChain> shownChains(List<SpecChain> chains) => [for (final chain in chains) if (!chain.archived) chain];

/// The chains of a project, for the top of the rails list: nothing when it
/// has none. One that finished stays in sight until its Specs are closed.
class SpecChainsSection extends ConsumerWidget {
  final String projectId;
  final ValueChanged<String>? onOpenMission;

  /// The project's rails by Spec: a Spec on one says in its row what its rail has done.
  final Map<int, RailRow> rails;
  const SpecChainsSection({super.key, required this.projectId, this.onOpenMission, this.rails = const {}});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chains = shownChains(ref.watch(specChainsProvider(projectId)).value ?? const <SpecChain>[]);
    if (chains.isEmpty) return const SizedBox.shrink();
    return Column(key: const ValueKey('spec-chains'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 4), child: Text(context.tr('Chains'), style: TextStyle(fontSize: 13, color: context.colors.textMuted))),
      for (final chain in chains) SpecChainCard(projectId: projectId, chain: chain, onOpenMission: onOpenMission, rails: rails),
    ]);
  }
}

/// The plan of a mission in the row above its message box: how many Specs it
/// holds and what is left before it can be launched, how far its chain is, or
/// how it ended.
class PlanPill extends StatelessWidget {
  final SpecChain chain;

  /// What came of the last thing they pressed on it here.
  final Agreement? stands;
  final VoidCallback onTap;
  const PlanPill({super.key, required this.chain, this.stands, required this.onTap});

  static String words(BuildContext context, SpecChain chain, {Agreement? stands}) {
    if (!chain.launched) {
      if (chain.starting != null) return '${chain.name} · ${context.tr('Starting')}';
      if (lapsedOn(stands, chain.kept, chain.lapsed) case final lapsed?) return lapsedInShort(context, lapsed, plan: true);
      if (keptWords(context, chain.kept, plan: true) case final pressed?) return pressed;
      final intent = chain.intent;
      final left = chain.unsaved == 0
          ? context.tr('Saved|plan')
          : intent != null && intentStages.contains(intent.stage)
          ? intentStageWords(context, intent).says
          : countWords(context, chain.unsaved, '{count} not saved yet', '{count} not saved yet');
      return '${countWords(context, chain.total, 'Plan of {count} Spec', 'Plan of {count} Specs')} · $left';
    }
    // Its name last: it is what can be cut in a row as narrow as this one.
    return [chainStandingLabel(context, chain), chainProgressWords(context, chain), if (chain.unmerged) context.tr('not merged yet'), chain.name].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = words(context, chain, stands: stands), starts = !chain.launched && chain.starting != null;
    final intent = chain.launched || starts ? null : chain.intent, waits = chain.needsPerson || intent?.stage == 'asks' || !chain.launched && lapsedOn(stands, chain.kept, chain.lapsed) != null;
    final tone = starts ? c.info : chain.over ? null : intent != null ? intentTone(context, intent) : chain.launched || chain.needsPerson ? chainTone(context, chain) : null;
    return MissionPill(
      semantics: '${context.tr('Chain')}: $text',
      tint: tone,
      onTap: onTap,
      children: [
        if (starts || chain.standing == 'working' && chain.pause == null || intent?.stage == 'checking') LiveDot(color: c.info) else Icon(waits ? Icons.pending_actions_outlined : Icons.link, size: 16, color: tone ?? c.textMuted),
        const SizedBox(width: 6),
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.textPrimary))),
      ],
    );
  }
}

/// One chain as its own screen: opened from the pill of the mission that
/// planned it. It follows the chain as Desktop moves it. A plan that is still
/// being defined is its card, with the gesture that agrees to it at the foot.
class ChainScreen extends ConsumerStatefulWidget {
  final String projectId, chainId;

  /// The mission it was opened from, when it was opened from one.
  final String? missionId;
  final ValueChanged<String>? onOpenMission;
  const ChainScreen({super.key, required this.projectId, required this.chainId, this.missionId, this.onOpenMission});

  @override
  ConsumerState<ChainScreen> createState() => _ChainScreenState();
}

class _ChainScreenState extends ConsumerState<ChainScreen> {
  final _card = GlobalKey<PlanCardState>();

  ValueChanged<String>? get _open => widget.onOpenMission == null
      ? null
      : (String id) {
          Navigator.of(context).pop();
          widget.onOpenMission!(id);
        };

  @override
  Widget build(BuildContext context) => AgreeHost(to: toPlan(widget.projectId, widget.chainId), card: _card, onOpenMission: _open, isInMission: widget.missionId != null, child: _screen(context));

  Widget _screen(BuildContext context) {
    final projectId = widget.projectId, chainId = widget.chainId, open = _open;
    final async = ref.watch(specChainsProvider(projectId));
    final chains = async.value;
    SpecChain? chain;
    for (final item in chains ?? const <SpecChain>[]) {
      if (item.id == chainId) chain = item;
    }
    final plan = chain != null && isPlanCard(ref, chain);
    // Through the cloud, what only its computer does is said where its gesture would be.
    // When the computer that has it does what is asked from here, its card has all of it.
    final asked = chain != null && !plan && (chain.elsewhere != null || ref.watch(specsOnlyReadProvider)) && ref.watch(cloudOrdersProvider) != null;
    final only = !asked ? null : !chain.launched && chain.unsaved > 0 ? OnlyThere.agree : chain.unmerged ? OnlyThere.merge : null;
    return Scaffold(
      // Its card says its name whole.
      appBar: AppNavBar(floating: true, title: Text(plan ? context.tr('Plan|chain') : chain?.name ?? context.tr('Chain'))),
      bottomNavigationBar: plan ? PlanGesture(projectId: projectId, chain: chain) : only != null ? OrderFoot(chainItem(projectId, chainId), only: only) : null,
      body: SaysWhatWaits.own(NoticeAddress(NoticePlace.chain, project: projectId, id: chainId), child: Column(children: [
        const OutOfReach(),
        Expanded(
          child: ReadableWidth(
            child: RefreshIndicator(
              onRefresh: () async => refreshSpecs(ref, projectId),
              child: ListView(
                key: const ValueKey('chain-screen'),
                padding: const EdgeInsets.only(top: 12, bottom: 32),
                children: [
                  if (chain != null) ...[
                    FromTheTop(
                      of: plan,
                      child: plan ? Padding(padding: const EdgeInsets.symmetric(horizontal: specMargin), child: PlanCard(key: _card, projectId: projectId, chain: chain, onOpenMission: open)) : SpecChainCard(projectId: projectId, chain: chain, missionId: widget.missionId, onOpenMission: open),
                    ),
                    if (asked && only == null && !chain.over) Padding(padding: const EdgeInsets.symmetric(horizontal: specMargin, vertical: 8), child: OrderNote(chainItem(projectId, chain.id))),
                  ] else
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 60),
                      child: chains == null
                          ? NotRead(async, context.tr('It could not be read.'), onAgain: () => ref.invalidate(specChainsProvider(projectId)))
                          // It may have come since they were last read.
                          : async.isLoading && !async.hasError
                          ? const Center(child: CircularProgressIndicator())
                          : EmptyState(icon: Icons.link_off, message: context.tr('This chain is no longer there.')),
                    ),
                ],
              ),
            ),
          ),
        ),
      ])),
    );
  }
}

Future<void> openChainScreen(BuildContext context, {required String projectId, required String chainId, String? missionId, ValueChanged<String>? onOpenMission}) =>
    pushScreen(context, (_) => ProjectLive(projectId: projectId, child: ChainScreen(projectId: projectId, chainId: chainId, missionId: missionId, onOpenMission: onOpenMission)));

/// Launching a chain: the agent builds its Specs alone, one after another.
/// The limit is set here once and goes for every Spec that has not started;
/// the other rules stay as the project has them.
/// [reason]: why it is asked for now. [saysYes]: the person's yes to what the plan says, before it is launched; false when something else comes first.
Future<bool> showChainLaunchSheet(BuildContext context, {required String projectId, required SpecChain chain, String? reason, Future<bool> Function()? saysYes}) async {
  final done = await showWriteSheet<bool>(context, _ChainLaunchSheet(projectId: projectId, chain: chain, reason: reason, saysYes: saysYes));
  return done == true;
}

class _ChainLaunchSheet extends ConsumerStatefulWidget {
  final String projectId;
  final SpecChain chain;
  final String? reason;
  final Future<bool> Function()? saysYes;
  const _ChainLaunchSheet({required this.projectId, required this.chain, this.reason, this.saysYes});

  @override
  ConsumerState<_ChainLaunchSheet> createState() => _ChainLaunchSheetState();
}

class _ChainLaunchSheetState extends ConsumerState<_ChainLaunchSheet> {
  final _minutes = TextEditingController(), _spend = TextEditingController();

  /// The project's own limit, once read; the sheet starts from it.
  SpecRules? _project;

  /// Who builds its Specs: the agent that would build them now (the mission's that planned it), unless picked here.
  late ModelChoice? _engine = switch (widget.chain.builtBy) {
    final built? => ModelChoice(built.provider, model: built.model, effort: built.effort),
    null => null,
  };
  double? _minutesValue = 240, _spendValue;
  bool _busy = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    _minutes.text = figureText(_minutesValue);
    _load();
  }

  Future<void> _load() async {
    try {
      final rules = await ref.read(specRepositoryProvider)?.projectRules(widget.projectId);
      if (!mounted || rules == null) return;
      final written = _written;
      setState(() {
        _project = rules;
        if (written) return;
        _minutesValue = rules.minutes;
        _spendValue = rules.spendUsd;
        _minutes.text = figureText(rules.minutes);
        _spend.text = figureText(rules.spendUsd);
      });
    } catch (_) {
      // Without the project's limit the sheet keeps the usual one: the launch still says what it sets.
    }
  }

  @override
  void dispose() {
    _minutes.dispose();
    _spend.dispose();
    super.dispose();
  }

  bool get _written => _minutes.text != figureText(_project == null ? 240 : _project!.minutes) || _spend.text != figureText(_project?.spendUsd);
  bool get _valid => (_minutesValue == null || (_minutesValue!.isFinite && _minutesValue! > 0)) && (_spendValue == null || (_spendValue!.isFinite && _spendValue! > 0));

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _failure = null;
    });
    if (widget.saysYes case final saysYes?) {
      final said = await saysYes();
      if (!mounted) return;
      // What comes first is said on the plan, behind this sheet.
      if (!said) return Navigator.of(context).pop(false);
    }
    final project = _project;
    // A limit that says what the project says goes back to the project's; one that moved is set on every Spec.
    final same = project != null && project.minutes == _minutesValue && project.spendUsd == _spendValue;
    final env = await runSpecAction(
      context,
      ref,
      widget.projectId,
      (repo) => repo.launchChain(
        widget.projectId,
        widget.chain.id,
        rules: {'budget': same ? null : {'minutes': _minutesValue, 'spendUsd': _spendValue}},
        engine: switch (_engine) {
          final engine? => {'provider': engine.provider, 'model': ?engine.model, 'effort': ?engine.effort},
          null => null,
        },
      ),
      onFailure: (text) => _failure = text,
    );
    if (!mounted) return;
    if (env != null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _busy = false);
    }
  }

  /// The providers the project has: the picker offers those.
  List<String> get _providers {
    final project = (ref.read(projectsProvider).value ?? const <Project>[]).where((p) => p.id == widget.projectId).firstOrNull;
    return project == null || project.providers.isEmpty ? const ['claude', 'codex'] : project.providers;
  }

  Future<void> _pickEngine() async {
    final repo = ref.read(missionRepositoryProvider);
    if (repo == null) return;
    final picked = await showModelPicker(context, repository: repo, providers: _providers, current: _engine ?? ModelChoice(_providers.first));
    if (picked != null && mounted) setState(() => _engine = picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final engine = _engine;
    return WriteSheet(
      key: const ValueKey('chain-launch-sheet'),
      written: _written,
      busy: _busy,
      ends: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_failure != null) Padding(key: const ValueKey('chain-launch-failure'), padding: const EdgeInsets.only(bottom: 12), child: Text(_failure!, style: TextStyle(fontSize: 13, height: 1.35, color: c.danger))),
        SheetEnds(busy: _busy, goesOn: widget.saysYes == null, SpecButton(context.tr('Build the plan'), key: const ValueKey('chain-launch-confirm'), filled: true, busy: _busy, onPressed: _busy || !_valid ? null : _confirm)),
      ]),
      children: [
        Text(context.tr('Build the plan'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: c.textPrimary)),
        const SizedBox(height: 6),
        Text(
          context.tr('The agent builds each Spec alone, one after another: the next one starts when the one before it is delivered and its checks pass. They share one branch and, if the repository has a remote, end in one pull request. These rules go for every Spec.'),
          style: TextStyle(fontSize: 14, height: 1.4, color: c.textMuted),
        ),
        if (widget.reason case final reason?) Padding(key: const ValueKey('chain-launch-reason'), padding: const EdgeInsets.only(top: 8), child: Text(reason, style: TextStyle(fontSize: 14, height: 1.4, color: c.textPrimary))),
        const SizedBox(height: 14),
        // Who builds its Specs: the mission's agent to begin with, picked like a mission's.
        Text(context.tr('Who builds its Specs'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.textPrimary)),
        Text(context.tr('To begin with, the agent of the mission that planned it. It goes for every Spec that has not started.'), style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted)),
        const SizedBox(height: 6),
        Pressable(
          key: const ValueKey('chain-launch-engine'),
          onTap: _busy ? null : _pickEngine,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(border: Border.all(color: c.border), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Icon(Icons.memory, size: 18, color: c.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  engine == null ? context.tr('The project\'s agent') : [modelChipLabel(context, engine), if (engine.effort != null) context.tr(effortLabel(engine.effort!))].join(' · '),
                  key: const ValueKey('chain-launch-engine-label'),
                  style: TextStyle(fontSize: 15, color: c.textPrimary),
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: c.textMuted),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        Text(context.tr(ruleNames['budget']!), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.textPrimary)),
        Text(context.tr('The most time the agent may work and the most it may spend on each Spec. Time waiting for a usage limit or the network does not count.'), style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted)),
        const SizedBox(height: 6),
        SpecLimitField(label: context.tr('Time'), unit: context.tr('minutes'), controller: _minutes, value: _minutesValue, fallback: 240, keyName: 'minutes', onChanged: (value) => setState(() => _minutesValue = value)),
        SpecLimitField(label: context.tr('Spend'), unit: 'USD', controller: _spend, value: _spendValue, fallback: 10, keyName: 'spend', onChanged: (value) => setState(() => _spendValue = value)),
        const SizedBox(height: 8),
        Text(context.tr('The other rules stay as the project has them. They are changed on Desktop.'), style: TextStyle(fontSize: 12, height: 1.3, color: c.textMuted)),
      ],
    );
  }
}
