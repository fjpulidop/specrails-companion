import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/intent_providers.dart' show intentAgreementProvider, toIntent, toPlan;
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import 'spec_chain.dart' show PlanPill, openChainScreen;
import 'spec_pill.dart';
import 'spec_screen.dart' show openSpecScreen;
import 'spec_ui.dart' show SpecButton;

/// What a mission is about, in the row above its message box. The plan it
/// holds is one pill for all its Specs: its first step is the mission's own
/// Spec, and it is in there. Finished, it stays to say how it ended, until the
/// mission goes on with something else; then it is beside that, and only while
/// something of it is not merged. Every other Intent that the mission is defining,
/// and every other Spec it has built until it is merged, has a pill of its own, and
/// with several each says its number. What it goes on with is in front, unless the
/// plan waits for them. What went to another mission says only that.
List<Widget> missionSpecPills(BuildContext context, WidgetRef ref, {required String projectId, required String missionId, required bool working, required ValueChanged<String> onOpenMission}) {
  final own = ref.watch(missionSpecProvider((pid: projectId, mission: missionId))).value, spec = own == null || own.over ? null : own, gone = own?.planGone;
  final plan = planOfMission(ref.watch(specChainsProvider(projectId)).value ?? const [], missionId);
  bool isStep(SpecSummary one) => plan?.members.any((step) => step.id == one.id) ?? false;
  // A Spec that it had built before the plan is not what it goes on with.
  final goesOn = spec != null && (plan == null || !isStep(spec) && (spec.state == 'intent' || plan.members.any((step) => step.id < spec.id)));
  final showsPlan = plan != null && (!plan.over || !goesOn || plan.unmerged);
  final built = ref.watch(missionBuiltProvider((pid: projectId, mission: missionId)));
  final others = [for (final one in [...?own?.beside, ...built]) if (!isStep(one)) one];
  final several = others.length + (goesOn ? 1 : 0) > 1;
  SpecPill pill(SpecSummary one, {required Key key, SpecStanding? standing}) => SpecPill(
    key: key,
    summary: one,
    standing: standing,
    stands: ref.watch(intentAgreementProvider(toIntent((pid: projectId, id: one.id)))),
    working: working,
    missionId: missionId,
    isNumbered: several,
    onTap: () => openSpecScreen(context, projectId: projectId, specId: one.id, missionId: missionId, onOpenMission: onOpenMission),
  );
  final holds = [
    if (showsPlan)
      PlanPill(
        key: const ValueKey('pill-plan'),
        chain: plan,
        stands: ref.watch(intentAgreementProvider(toPlan(projectId, plan.id))),
        onTap: () => openChainScreen(context, projectId: projectId, chainId: plan.id, missionId: missionId, onOpenMission: onOpenMission),
      ),
  ];
  final isFirst = plan != null && plan.needsPerson && spec?.needsPerson != true;
  return [
    if (isFirst) ...holds,
    if (!showsPlan || goesOn)
      if (gone != null)
        WentOnPill(key: const ValueKey('pill-spec'), plan: true, onTap: () => _showWentOn(context, gone.name, () => onOpenMission(gone.missionId)))
      else if ((spec?.state == 'intent' ? spec!.goesOnIn(missionId) : null) case final mission?)
        WentOnPill(key: const ValueKey('pill-spec'), onTap: () => _showWentOn(context, spec!.title, () => onOpenMission(mission), id: spec.id))
      else if (spec != null)
        pill(spec, key: const ValueKey('pill-spec'), standing: ref.watch(specStandingProvider((pid: projectId, id: spec.id))).value),
    for (final one in others) pill(one, key: ValueKey('pill-spec-${one.id}')),
    if (!isFirst) ...holds,
  ];
}

/// That row leads to the Spec [specId]: by itself, beside another one, or within the plan that the mission holds.
bool missionRowOpens(WidgetRef ref, {required String projectId, required String missionId, required int specId}) {
  final own = ref.watch(missionSpecProvider((pid: projectId, mission: missionId))).value;
  if (own != null && (own.id == specId && (!own.over || own.planGone != null) || own.beside.any((one) => one.id == specId))) return true;
  if (ref.watch(missionBuiltProvider((pid: projectId, mission: missionId))).any((one) => one.id == specId)) return true;
  final plan = planOfMission(ref.watch(specChainsProvider(projectId)).value ?? const [], missionId);
  return plan?.members.any((step) => step.id == specId) ?? false;
}

/// An Intent, or a whole plan (no [id]), as the mission it left has it: another
/// one took it up, and it is read, changed and agreed to there. Here there is
/// only the way to it.
Future<void> _showWentOn(BuildContext context, String title, VoidCallback onOpen, {int? id}) async {
  final opens = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final c = ctx.colors;
      return SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('spec-went-on'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text.rich(
              TextSpan(children: [
                if (id != null) TextSpan(text: '#$id  ', style: TextStyle(color: c.textMuted)),
                TextSpan(text: title.isEmpty ? ctx.tr('Untitled') : title),
              ]),
              style: TextStyle(fontSize: 17, height: 1.3, fontWeight: FontWeight.w600, color: c.textPrimary),
            ),
            const SizedBox(height: 8),
            Text(ctx.tr(id == null ? 'This plan goes on in another mission, with all its steps.' : 'This Intent goes on in another mission: read it, change it and agree to it there.'), style: TextStyle(fontSize: 15, height: 1.4, color: c.textMuted)),
            const SizedBox(height: 16),
            SpecButton(ctx.tr('Open mission'), key: const ValueKey('spec-went-on-open'), icon: Icons.chat_bubble_outline, filled: true, onPressed: () => Navigator.pop(ctx, true)),
          ]),
        ),
      );
    },
  );
  if (opens == true) onOpen();
}

/// What the agent asked at the end of a message, written [at] some time, has
/// been answered another way: since then they agreed to the Spec on its card
/// or gave it out, or one of the two is being done.
bool isAnsweredSince(SpecStanding? standing, DateTime? at) {
  if (standing == null) return false;
  if (standing.delivering || standing.record.state == 'saved' && standing.summary.starting != null) return true;
  return at != null && [standing.record.agreed?.at, standing.record.delivery?.deliveredAt].any((then) => DateTime.tryParse('$then')?.isAfter(at) ?? false);
}
