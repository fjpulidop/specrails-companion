import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart' show personTasksOf;
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/common.dart';
import '../../widgets/action_dock.dart';
import '../../widgets/decision_flow.dart' show mcpFailureText, showMcpConfirmSheet;
import '../cloud/order_status.dart' show specItem;
import 'spec_actions.dart';
import 'spec_ui.dart';
import 'spec_tasks.dart';

/// How often GitHub is read again while the row is in sight and the delivery
/// is not in yet.
const mergeDockHeight = 184.0 + ActionDock.bottomGap;
const mergeRefreshEvery = Duration(seconds: 30);

/// Why a delivery cannot be merged yet, in the person's words.
String mergeReasonText(BuildContext context, String? reason, String base) => switch (reason) {
  'checks-pending' => context.tr('Its checks are still running.'),
  'checks-failing' => context.tr('One of its checks fails.'),
  'conflict' => context.trf('It conflicts with {base}.', {'base': base}),
  'needs-review' => context.tr('The repository asks for an approval before merging.'),
  'behind' => context.trf('The repository asks for it to be brought up to date with {base} before merging.', {'base': base}),
  'blocked' => context.tr('A rule of the repository does not let it be merged yet.'),
  'checking' => context.tr('GitHub is still working out whether it can be merged.'),
  'closed' => context.tr('The pull request is closed.'),
  'foreign' => context.tr('Its address came with the Spec, and the pull request does not belong to any repository of this project. Specrails does not read it, merge it or close it. If it should be here, add its repository to the project.'),
  _ => context.tr('GitHub could not be asked. It is read again in a moment.'),
};

/// What a delivered Spec merges: its own pull requests, or, for a Spec of a
/// chain whose every Spec finished, the one its chain shares.
class MergeTarget {
  final int? specId;
  final String? chainId;
  final String? chainName;

  /// Read GitHub again when this changes (the Spec or the chain moved).
  final String refreshKey;
  const MergeTarget({this.specId, this.chainId, this.chainName, required this.refreshKey});
}

/// What [standing]'s Spec merges now, or null when it has nothing to merge
/// (not delivered, no pull request, or a chain still at work).
MergeTarget? mergeTargetOf(SpecStanding standing, Iterable<SpecChain> chains) {
  final record = standing.record, delivery = record.delivery;
  if (record.state != 'delivered') return null;
  final chain = chainOfSpec(chains, record.id);
  if (chain == null) {
    if (delivery == null || delivery.pullRequests.isEmpty) return null;
    return MergeTarget(specId: record.id, refreshKey: '${standing.standing}:${delivery.deliveredAt}:${delivery.pullRequests.join()}');
  }
  if (chain.standing != 'done' || chain.prUrl == null) return null;
  return MergeTarget(chainId: chain.id, chainName: chain.name, refreshKey: chain.members.map((m) => m.state).join());
}

/// The button that asks the agent to put it right, and its words while it is at it.
String resolveLabel(BuildContext context, String? reason) => switch (reason) {
  'conflict' => context.tr('Resolve conflicts'),
  'checks-failing' => context.tr('Fix the checks'),
  _ => context.tr('Bring up to date'),
};
String resolvingLabel(BuildContext context, String? reason) => switch (reason) {
  'conflict' => context.tr('Resolving conflicts…'),
  'checks-failing' => context.tr('Fixing the checks…'),
  _ => context.tr('Bringing it up to date…'),
};

/// Merging what a Spec ([specId]) or a chain ([chainId]) delivered: whether
/// GitHub lets it in now, and a button for the person. Desktop merges it
/// itself, exactly as its checks passed, after the person's yes; the agent
/// never does. What its agent can put right (a conflict, failing checks, a
/// branch behind) the button asks it to, in its own mission; the row then
/// says it is at it until the pull request moves on. Nothing shows while
/// there is nothing to merge here.
class SpecMergeRow extends ConsumerStatefulWidget {
  final String projectId;
  final int? specId;
  final String? chainId;

  /// Read again when this changes (the Spec or the chain moved).
  final Object? refreshKey;

  /// Shown on a Spec of a chain: what is merged is the chain's pull request, for all its Specs.
  final String? chainName;

  /// When present, the screen holds this row in its collapsible action dock.
  final DockController? controller;
  final Widget? tools;
  final SpecStanding? pending;
  final bool delivering;
  const SpecMergeRow({super.key, required this.projectId, this.specId, this.chainId, this.refreshKey, this.chainName, this.controller, this.tools, this.pending, this.delivering = false});

  @override
  ConsumerState<SpecMergeRow> createState() => _SpecMergeRowState();
}

class _SpecMergeRowState extends ConsumerState<SpecMergeRow> {
  MergeView? _view;
  Timer? _timer;
  bool _busy = false;
  bool _sending = false;
  bool get _locked => _busy || _sending || widget.delivering;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _timer = Timer.periodic(mergeRefreshEvery, (_) {
      if (_view?.settled != true) unawaited(_load());
    });
  }

  @override
  void didUpdateWidget(SpecMergeRow old) {
    super.didUpdateWidget(old);
    if (old.refreshKey != widget.refreshKey) unawaited(_load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    final repo = ref.read(specRepositoryProvider);
    if (repo == null) return;
    try {
      final view = await repo.mergeState(widget.projectId, id: widget.specId, chainId: widget.chainId);
      if (mounted && request == _request && view != null) setState(() => _view = view);
    } catch (_) {
      // The row stays as it was; the next read may answer.
    }
  }

  Future<void> _merge(MergeView view) async {
    if (_locked || demoGuard(context, ref)) return;
    final repo = ref.read(specRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    if (repo == null) {
      messenger.showSnackBar(SnackBar(content: Text(context.tr('Desktop is unreachable. Retry when connected.'))));
      return;
    }
    final names = view.names, base = view.base;
    setState(() => _busy = true);
    try {
      McpEnvelope first;
      try {
        first = await repo.merge(widget.projectId, id: widget.specId, chainId: widget.chainId);
      } catch (error) {
        first = McpEnvelope.failure('offline', '$error');
      }
      if (!mounted) return;
      final held = first.confirmation;
      if (!first.needsConfirmation || held == null) {
        // Desktop always asks for the person's yes first; anything else is a refusal to tell.
        if (!first.ok) messenger.showSnackBar(SnackBar(content: Text(mcpFailureText(context, first)), duration: const Duration(seconds: 8)));
        return;
      }
      final yes = await showMcpConfirmSheet(context, context.trf('Merge {prs} into {base}?', {'prs': names, 'base': base}), held);
      if (yes != true || !mounted) return;
      final done = await runSpecAction(context, ref, widget.projectId, (repo) => repo.confirm(held));
      if (done == null || !mounted) return;
      final merged = done.data['merged'] is List ? (done.data['merged'] as List).length : 0;
      final queued = done.data['queued'] is List ? (done.data['queued'] as List).length : 0;
      messenger.showSnackBar(SnackBar(
        content: Text(queued > 0 && merged == 0
            ? context.trf('GitHub took {prs}: it is merged as soon as its queue allows.', {'prs': names})
            : context.trf('{prs} merged into {base}.', {'prs': names, 'base': base})),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
      unawaited(_load());
    }
  }

  Future<void> _resolve(MergeView view) async {
    if (_locked) return;
    setState(() => _busy = true);
    try {
      final env = await runSpecAction(context, ref, widget.projectId, (repo) => repo.resolve(widget.projectId, id: widget.specId, chainId: widget.chainId), done: context.tr('Asked its agent: you can follow it in its mission.'));
      if (env != null && mounted && env.data['merge'] is Map) setState(() => _view = MergeView.fromJson(Map<String, dynamic>.from(env.data['merge'] as Map)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    final pending = widget.pending;
    final hasTask = pending != null && personTasksOf(pending, ref.watch(orderAboutProvider(specItem(widget.projectId, pending.record.id))).value).isNotEmpty;
    final delivery = hasTask
        ? SpecTasks(
            docked: true,
            projectId: widget.projectId,
            standing: pending,
            disabled: _locked,
            onBusy: (value) {
              if (mounted) setState(() => _sending = value);
            },
          )
        : null;
    if (view == null || view.settled) {
      if (delivery != null && widget.controller != null) {
        return ActionDock(
          controller: widget.controller!,
          summary: context.tr('Pending changes'),
          icon: Icons.upload_outlined,
          tone: context.colors.warning,
          child: Column(mainAxisSize: MainAxisSize.min, children: [delivery, ?widget.tools]),
        );
      }
      if (widget.tools == null || widget.controller == null) return const SizedBox.shrink();
      return ActionDock(controller: widget.controller!, summary: context.tr('Delivered|spec'), icon: Icons.task_alt, tone: context.colors.success, child: widget.tools!);
    }
    final c = context.colors;
    final ready = view.ready;
    // Closed without being merged: nothing can merge it any more; its Specs stop shortly.
    final closed = view.reason == 'closed';
    // Of no repository of the project: Specrails does not touch it, so there is nothing to press.
    final foreign = view.reason == 'foreign';
    final waiting = view.reason == 'checks-pending' || view.reason == 'checking';
    final resolving = view.resolving;
    final docked = widget.controller != null;
    final tone = ready ? c.primary : c.textMuted;
    // As tall as its lines: at the foot of the screen the room above is not its own.
    final headline = ready
        ? context.trf('{prs} can be merged into {base}', {'prs': view.names, 'base': view.base})
        : closed
        ? context.trf('{prs} was closed without being merged', {'prs': view.names})
        : foreign
        ? context.trf('{prs} is not from this project', {'prs': view.names})
        : context.trf('{prs} cannot be merged yet', {'prs': view.names});
    final words = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.chainName case final name?)
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(
            context.trf('With its chain “{name}”: one pull request for all its Specs.', {'name': name}),
            key: const ValueKey('spec-merge-chain'),
            maxLines: docked ? 1 : null,
            overflow: docked ? TextOverflow.ellipsis : null,
            style: TextStyle(fontSize: 12, color: c.textMuted),
          ),
        ),
      if (!docked || pending != null) Text(
        headline,
        style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: c.textPrimary),
      ),
      const SizedBox(height: 2),
      Text(
        ready && pending != null
            ? context.tr('Merging now leaves out pending changes.')
            : ready
            ? context.tr('Its checks pass and GitHub lets it in. Specrails merges it exactly as they passed; a draft is marked ready first.')
            : closed
            ? context.tr('Its work did not go in. In a few minutes its Specs stop: then launch them again (a new pull request) or discard them.')
            : mergeReasonText(context, view.reason, view.base),
        key: const ValueKey('spec-merge-detail'),
        maxLines: docked && pending == null && !foreign ? 2 : null,
        overflow: docked && pending == null && !foreign ? TextOverflow.ellipsis : null,
        style: TextStyle(fontSize: 13, height: 1.35, color: ready && pending != null ? c.warning : c.textMuted),
      ),
      if (resolving != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            context.tr('Its agent is at it, in its mission. Once it delivers again and the checks pass, it can be merged.'),
            key: const ValueKey('spec-merge-resolving'),
            maxLines: docked ? 2 : null,
            overflow: docked ? TextOverflow.ellipsis : null,
            style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted),
          ),
        ),
    ]);
    // Merge when it can be merged; ask its agent when it can put it right; at it, say so.
    final Widget? button = closed || foreign
        ? null
        : resolving != null
        ? SpecButton(resolvingLabel(context, resolving), key: const ValueKey('spec-merge-action'), icon: Icons.build_outlined, busy: true)
        : !ref.watch(canSpecProvider(view.resolvable ? 'resolve' : 'merge'))
        ? null
        : view.resolvable
            ? SpecButton(resolveLabel(context, view.reason), key: const ValueKey('spec-merge-action'), icon: Icons.build_outlined, filled: pending == null, busy: _busy, onPressed: _locked ? null : () => _resolve(view))
            : SpecButton(
                context.tr('Merge|pull request'),
                key: const ValueKey('spec-merge-action'),
                icon: Icons.merge,
                filled: pending == null,
                busy: _busy,
                onPressed: ready && !_locked ? () => _merge(view) : null,
              );
    final icon = ready ? Icons.merge : resolving != null ? Icons.build_outlined : waiting ? Icons.hourglass_top : Icons.block;
    if (docked && pending != null) {
      return ActionDock(
        controller: widget.controller!,
        summary: "${context.tr('Pending changes')} · PR ${view.names}",
        icon: Icons.upload_outlined,
        tone: c.warning,
        child: Column(
          // Keep the delivery task mounted as GitHub reports new check states.
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (delivery != null) ...[delivery, const Divider(height: 16)],
            words,
            const SizedBox(height: 6),
            ?button,
            ?widget.tools,
          ],
        ),
      );
    }
    if (docked) {
      // A stable overlay contains the entire dock. When folded, drags in
      // the space it frees pass through to the reading surface below.
      return SizedBox(
        key: const ValueKey('spec-merge-dock'),
        height: mergeDockHeight,
        child: Align(alignment: Alignment.bottomCenter, child: ActionDock(
        controller: widget.controller!,
        summary: headline,
        icon: icon,
        tone: tone,
        child: Column(key: ValueKey('spec-merge-${view.state}'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [words, const SizedBox(height: 8), ?button, ?widget.tools]),
      )));
    }
    return Container(
      key: ValueKey('spec-merge-${view.state}'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tone.withValues(alpha: 0.25)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, size: 18, color: tone), const SizedBox(width: 8), Expanded(child: words)]),
              if (button != null) ...[const SizedBox(height: 10), button],
            ]),
    );
  }
}
