import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart' show personTasksOf;
import '../../data/intent_providers.dart' show SpecKey, intentActsProvider, intentAgreementProvider, startingOf, toIntent;
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../cloud/order_status.dart' show specItem;
import 'intent_card.dart' show notSavedText;
import 'intent_gesture.dart';
import 'spec_actions.dart';
import 'spec_launch_sheet.dart';
import 'spec_ui.dart';

/// What the chain of a saved Spec has to do with building it, which keeps the chain's order: the chain starts its own Specs
/// once running, and until it is launched only its first one to be built starts by itself (the chain then runs).
/// [waits]: why it is not its turn. [begins]: it is that first one.
({String? waits, String? begins}) placeInChain(BuildContext context, WidgetRef ref, SpecKey to) {
  final chain = chainOfSpec(ref.watch(specChainsProvider(to.pid)).value ?? const [], to.id);
  if (chain == null || chain.state == 'done') return (waits: null, begins: null);
  if (chain.state == 'running') return (waits: context.trf('The chain «{name}» starts it when its turn comes.', {'name': chain.name}), begins: null);
  final first = chain.members.where((member) => member.state != 'discarded' && !member.finished).firstOrNull;
  if (first != null && first.id != to.id) return (waits: context.trf('It comes after #{id} in its chain «{name}»: its Specs are built in order.', {'id': first.id, 'name': chain.name}), begins: null);
  return (waits: null, begins: chain.state == 'draft' ? context.trf('It is the first of its chain «{name}»: building it gets the chain going, and the next Specs follow on the same branch.', {'name': chain.name}) : null);
}

/// Whether it is saved, and what there is to do now is to build it from here.
bool isBuiltFromHere(BuildContext context, WidgetRef ref, SpecKey to, SpecStanding standing) =>
    standing.record.state == 'saved' &&
    standing.elsewhere == null &&
    ref.watch(canSpecProvider('start')) &&
    placeInChain(context, ref, to).waits == null &&
    personTasksOf(standing, ref.watch(orderAboutProvider(specItem(to.pid, to.id))).value).isEmpty;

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

  // One sent off alone keeps them where they are, unless it is built in another mission.
  void _alone() => showSpecLaunchSheet(
    context,
    projectId: widget.to.pid,
    standing: widget.standing,
    missionId: widget.missionId,
    onStarted: (mission) {
      if (mission != widget.missionId) widget.onOpenMission?.call(mission);
    },
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors, record = widget.standing.record, failed = record.notStarted, begins = placeInChain(context, ref, widget.to).begins;
    // It is not built without what they have just written about it.
    final acts = ref.watch(intentActsProvider(widget.to)), off = acts.unwrittenIn(record).any((change) => change.hasPlaceIn(record)) ? context.tr(notSavedText) : null;
    final starting = startingOf(ref.watch(intentAgreementProvider(toIntent(widget.to)))), busy = _busy || starting != null || acts.underway > 0;
    final live = ref.watch(onlyReadsProvider) ? null : GestureButton(context.tr('Build it now'), key: const ValueKey('spec-build-live'), primary: true, sending: _busy || starting == 'live', busy: busy, off: off, sides: 18, onPressed: off == null ? _live : null);
    final alone = GestureButton(context.tr('Leave it to build alone…|spec'), key: const ValueKey('spec-build-alone'), sending: starting == 'alone', busy: busy, off: off, onPressed: off == null ? _alone : null);
    return GestureFrame(
      before: [
        ...widget.before,
        if (failed != null) SpecLine(key: const ValueKey('spec-not-started'), icon: Icons.warning_amber_rounded, color: c.warning, text: context.trf('It is saved, but it could not start: {reason}', {'reason': notStartedText(context, failed)})),
        if (off != null || starting == null && (failed == null || begins != null)) Text(off ?? begins ?? context.tr('Saved. Build it with the agent, or let the agent build it alone.'), style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted)),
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
