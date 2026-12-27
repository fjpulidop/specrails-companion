import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart' show OrderItem, footTasksOf;
import '../../data/intent_providers.dart' show SpecKey, intentActsProvider, toIntent;
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../cloud/order_launch_sheet.dart';
import '../cloud/order_status.dart' show OnlyThere, OrderNote, OrderRows, nothingToAsk, ordersToTell, specItem;
import 'intent_card.dart' show notSavedText;
import 'intent_gesture.dart';
import 'intent_sight.dart' show mostGestureLetters;
import 'spec_actions.dart';
import 'spec_launch_sheet.dart';
import 'spec_merge.dart' show leftToMerge;
import 'spec_state_pill.dart' show startOnItsWay;
import 'spec_ui.dart';

/// What the chain of a saved Spec has to do with building it, which keeps the chain's order: the chain starts its own Specs
/// once running, and until it is launched only its first one to be built starts by itself (the chain then runs).
/// [waits]: why it is not its turn. [begins]: it is that first one.
({String? waits, String? begins}) placeInChain(BuildContext context, WidgetRef ref, SpecKey to) {
  final chain = chainOfSpec(ref.watch(specChainsProvider(to.pid)).value ?? const [], to.id);
  if (chain == null || chain.state == 'done') return (waits: null, begins: null);
  if (chain.state == 'running') return (waits: context.trf('The chain “{name}” starts it when its turn comes.', {'name': chain.name}), begins: null);
  final first = chain.members.where((member) => member.state != 'discarded' && !member.finished).firstOrNull;
  if (first != null && first.id != to.id) return (waits: context.trf('It comes after #{id} in its chain “{name}”: its Specs are built in order.', {'id': first.id, 'name': chain.name}), begins: null);
  return (waits: null, begins: chain.state == 'draft' ? context.trf('It is the first of its chain “{name}”: building it gets the chain going, and the next Specs follow on the same branch.', {'name': chain.name}) : null);
}

/// Whether it is saved, and what there is to do now is to build it from here.
bool isBuiltFromHere(BuildContext context, WidgetRef ref, SpecKey to, SpecStanding standing) =>
    standing.record.state == 'saved' &&
    standing.elsewhere == null &&
    ref.watch(canSpecProvider('start')) &&
    placeInChain(context, ref, to).waits == null &&
    footTasksOf(standing, ref.watch(orderAboutProvider(specItem(to.pid, to.id))).value).isEmpty;

/// Whether what kept it from starting is in the way no more: there is a commit now where there was none.
bool isSolved(SpecStanding standing) => standing.record.notStarted?.code == 'repository_has_no_commits' && standing.noCommits.isEmpty;

/// What is left to do with it that only its computer does.
OnlyThere? onlyThereOf(WidgetRef ref, SpecKey to, SpecStanding standing) => switch (standing.record.state) {
  'intent' => OnlyThere.agree,
  'delivered' when leftToMerge(standing, ref.watch(specChainsProvider(to.pid)).value ?? const []) != null => OnlyThere.merge,
  _ => null,
};

/// Whether it is read through the cloud and what is next is theirs: what can be asked about it, or where it is done, is
/// where its gesture would be.
bool isAskedAtTheFoot(WidgetRef ref, SpecKey to, SpecStanding standing) =>
    ref.watch(specsOnlyReadProvider) &&
    switch (standing.record.state) {
      'intent' || 'saved' => true,
      _ => onlyThereOf(ref, to, standing) != null && footTasksOf(standing, ref.watch(orderAboutProvider(specItem(to.pid, to.id))).value).isEmpty,
    };

/// There, to have one of their computers build a saved Spec, how that goes, or where what is next is done.
class SpecAskGesture extends ConsumerWidget {
  final SpecKey to;
  final SpecStanding standing;
  const SpecAskGesture({super.key, required this.to, required this.standing});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = specItem(to.pid, to.id), about = ref.watch(orderAboutProvider(item)).value, can = about?.of('spec.start'), told = ordersToTell(ref, item);
    // What was asked already is not asked twice.
    final only = onlyThereOf(ref, to, standing), asks = only == null && can != null && !ref.watch(ordersAskedProvider).holds(item, can, about!);
    if (!asks && told.isEmpty) return OrderFoot(item, only: only);
    return GestureFrame(
      before: [
        if (told.isNotEmpty) OrderRows(item),
        if (only != null) OrderNote(item, only: only),
        if (asks) Text(context.tr('One of your computers can build it alone. You choose which.'), style: TextStyle(fontSize: 14, height: 1.35, color: context.colors.textMuted)),
      ],
      buttons: asks ? (context, _) => GestureButton(context.tr('Launch it on a computer…'), key: const ValueKey('order-start'), primary: true, onPressed: () => showOrderLaunchSheet(context, item: item, can: can)) : null,
    );
  }
}

/// At the foot of its screen, why nothing can be asked about [item]. Nothing while that is not known.
class OrderFoot extends ConsumerWidget {
  final OrderItem item;

  /// See [OrderNote.only].
  final OnlyThere? only;
  const OrderFoot(this.item, {super.key, this.only});

  @override
  Widget build(BuildContext context, WidgetRef ref) => !nothingToAsk(ref, item)
      ? const SizedBox.shrink()
      : MediaQuery.withClampedTextScaling(
          maxScaleFactor: mostGestureLetters,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 784),
              child: SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 6), child: OrderNote(item, only: only))),
            ),
          ),
        );
}

/// What there is to press of a saved Spec, where the gesture that agreed to it was: to build it, and why it could not start.
class SpecBuildGesture extends ConsumerStatefulWidget {
  final SpecKey to;
  final SpecStanding standing;

  /// The mission it is shown in, when it is shown in one.
  final String? missionId;

  /// Opens the mission it is built in.
  final ValueChanged<String>? onOpenMission;

  /// What else there is to say of it there, and to do with it.
  final List<Widget> before, tools;
  const SpecBuildGesture({super.key, required this.to, required this.standing, this.missionId, this.onOpenMission, this.before = const [], this.tools = const []});

  @override
  ConsumerState<SpecBuildGesture> createState() => _SpecBuildGestureState();
}

class _SpecBuildGestureState extends ConsumerState<SpecBuildGesture> {
  bool _busy = false;

  Future<void> _live() async {
    setState(() => _busy = true);
    try {
      final mission = await buildSpecLive(context, ref, projectId: widget.to.pid, record: widget.standing.record, missionId: widget.missionId);
      if (mission != null) widget.onOpenMission?.call(mission);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // One sent off alone keeps them where they are, unless it is built in another mission. Through the cloud they also choose
  // which of their computers builds it.
  void _alone() {
    final item = specItem(widget.to.pid, widget.to.id);
    if (ref.read(orderAboutProvider(item)).value?.of('spec.start') case final can?) {
      unawaited(showOrderLaunchSheet(context, item: item, can: can));
      return;
    }
    unawaited(showSpecLaunchSheet(
      context,
      projectId: widget.to.pid,
      standing: widget.standing,
      missionId: widget.missionId,
      onStarted: (mission) {
        if (mission != widget.missionId) widget.onOpenMission?.call(mission);
      },
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, record = widget.standing.record, failed = isSolved(widget.standing) ? null : record.notStarted, begins = placeInChain(context, ref, widget.to).begins;
    // Launched through the cloud already: how it goes is said, and it is not asked twice.
    final item = specItem(widget.to.pid, widget.to.id), about = ref.watch(orderAboutProvider(item)).value, can = about?.of('spec.start'), told = ordersToTell(ref, item);
    final isAsked = can != null && ref.watch(ordersAskedProvider).holds(item, can, about!);
    // It is not built without what they have just written about it.
    final acts = ref.watch(intentActsProvider(widget.to)), cannot = cannotBuildYet(context, ref, widget.to.pid, [widget.standing]);
    final off = acts.isMissingIn(record) ? context.tr(notSavedText) : cannot?.why;
    final starting = startOnItsWay(ref, toIntent(widget.to), widget.standing.summary.starting), busy = _busy || isAsked || starting != null || acts.underway > 0;
    final live = ref.watch(specsOnlyReadProvider) ? null : GestureButton(context.tr('Build it now'), key: const ValueKey('spec-build-live'), primary: true, sending: _busy || starting == 'live', busy: busy, off: off, sides: 18, onPressed: off == null ? _live : null);
    final alone = GestureButton(context.tr('Leave it to build alone…|spec'), key: const ValueKey('spec-build-alone'), sending: starting == 'alone', busy: busy, off: off, onPressed: off == null ? _alone : null);
    return GestureFrame(
      before: [
        ...widget.before,
        if (told.isNotEmpty) OrderRows(item),
        if (failed != null && starting == null) SpecLine(key: const ValueKey('spec-not-started'), icon: Icons.warning_amber_rounded, color: c.warning, text: context.trf('It is saved, but it could not start: {reason}', {'reason': notStartedText(context, failed)})),
        if (starting == null && (off != null || failed == null || begins != null)) Text(off ?? begins ?? context.tr('Saved. Build it with the agent, or let the agent build it alone.'), key: const ValueKey('spec-build-note'), style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted)),
        if (off == cannot?.why) ...[
          if (cannot?.fix case final fix?) Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(top: 8), child: SpecButton(fix.label, key: const ValueKey('spec-build-fix'), busy: fix.busy, onPressed: fix.act))),
        ],
      ],
      buttons: (context, width) => width < 600
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (live != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: live),
              Row(children: [Expanded(child: alone), ...widget.tools]),
            ])
          : Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              ...widget.tools,
              const SizedBox(width: 8),
              Flexible(child: alone),
              if (live != null) Flexible(child: Padding(padding: const EdgeInsets.only(left: 8), child: live)),
            ]),
    );
  }
}
