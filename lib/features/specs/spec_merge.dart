import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart' show footTasksOf;
import '../../data/mission_providers.dart';
import '../../data/cloud/cloud_providers.dart' show DataSource, sourceProvider;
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

/// Why its pull request could not be opened.
String notOpenedText(BuildContext context, MergeView view) {
  final part = view.unopened.where((part) => part.why != null).firstOrNull;
  return switch (part?.why) {
    'no-tool' => context.tr('The GitHub CLI (gh) is not installed on the computer that delivered it.'),
    'signed-out' => context.tr('Nobody is signed in to the GitHub CLI on the computer that delivered it: run gh auth login there.'),
    'refused' => context.trf('GitHub answered: {detail}', {'detail': part?.detail ?? ''}),
    _ => context.tr('It was not noted why.'),
  };
}

/// What holds back a branch that stayed on the computer, because its repository has no remote. A few files by name, and how many more there are.
String mergeHeldText(BuildContext context, MergeBranch held) {
  final files = [held.files.take(3).join(', '), if (held.files.length > 3) '+${held.files.length - 3}'].join(' ');
  return switch (held.state) {
    'conflict' => context.trf('It conflicts with {base} in {files}.', {'base': held.base, 'files': files}),
    'undelivered' => context.tr('The branch has commits made after the delivery. Ask its agent to deliver them too.'),
    'uncommitted' => context.trf('You have uncommitted changes in files it changes too: {files}. Commit them or put them aside first.', {'files': files}),
    'busy' => context.tr('A merge or a rebase is halfway in that repository. Finish it first.'),
    'gone' => context.tr('One of the two branches is not there any more. If the work is already in, close the Spec from its menu.'),
    _ => context.tr('Git could not say whether it goes in without conflicts.'),
  };
}

/// What a delivered Spec merges: its own pull requests, or its branch where
/// there is no remote; for a Spec of a chain whose every Spec finished, what
/// its chain shares.
class MergeTarget {
  final int? specId;
  final String? chainId;
  final String? chainName;

  /// Read GitHub again when this changes (the Spec or the chain moved).
  final String refreshKey;
  const MergeTarget({this.specId, this.chainId, this.chainName, required this.refreshKey});
}

/// What [standing]'s Spec merges now, or null when it has nothing to merge
/// here (not delivered, a chain still at work, or another computer has it: it
/// is merged there).
MergeTarget? mergeTargetOf(SpecStanding standing, Iterable<SpecChain> chains) => standing.elsewhere == null ? leftToMerge(standing, chains) : null;

/// The same, whichever computer has it.
MergeTarget? leftToMerge(SpecStanding standing, Iterable<SpecChain> chains) {
  final record = standing.record, delivery = record.delivery;
  if (record.state != 'delivered') return null;
  final chain = chainOfSpec(chains, record.id);
  if (chain == null) {
    if (delivery == null || delivery.pullRequests.isEmpty && delivery.localBranches.isEmpty && !delivery.unopened) return null;
    return MergeTarget(specId: record.id, refreshKey: '${standing.standing}:${delivery.deliveredAt}:${delivery.pullRequests.join()}:${delivery.unopened}');
  }
  if (!chain.unmerged) return null;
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
/// GitHub lets it in now (or Git, for a branch that stayed on the computer
/// because there is no remote), and a button for the person. Desktop merges it
/// itself, exactly as its checks passed, after the person's yes; the agent
/// never does. What its agent can put right (a conflict, failing checks, a
/// branch behind) the button asks it to, in its own mission; the row then
/// says it is at it until the pull request moves on. Nothing shows while
/// there is nothing to merge here; of what another computer delivered it says
/// that it is merged there.
class SpecMergeRow extends ConsumerStatefulWidget {
  final String projectId;
  final int? specId;
  final String? chainId;

  /// Read again when this changes (the Spec or the chain moved).
  final Object? refreshKey;

  /// Shown on a Spec of a chain: what is merged is the chain's pull request, or its branch, for all its Specs.
  final String? chainName;

  /// When present, the screen holds this row in its collapsible action dock.
  final DockController? controller;

  /// What else the dock offers, beside its button; and with nothing else to press in it.
  final Widget? tools, toolsAlone;
  final SpecStanding? pending;
  final bool delivering;

  /// What it is about is not known for sure yet: the chains of the project are still being read.
  final bool settling;
  const SpecMergeRow({super.key, required this.projectId, this.specId, this.chainId, this.refreshKey, this.chainName, this.controller, this.tools, this.toolsAlone, this.pending, this.delivering = false, this.settling = false});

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

  /// The last look did not answer, and there is nothing from before to show.
  bool _unread = false;

  /// It is being looked at for the first time, or because something moved: what the dock says may be about to change.
  bool _looking = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    var ticks = 0;
    _timer = Timer.periodic(mergeRefreshEvery, (_) {
      // Through the cloud each look is a trip to its computer.
      if (ref.read(sourceProvider) == DataSource.cloud && ++ticks % 4 != 0) return;
      // What is known is only made sure of: nobody is told each time.
      if (_view?.settled != true) unawaited(_load(quiet: _view != null));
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

  Future<void> _load({bool quiet = false}) async {
    if (!mounted) return;
    final repo = ref.read(specRepositoryProvider);
    if (repo == null) return;
    final request = ++_request;
    if (!quiet) setState(() => _looking = true);
    MergeView? view;
    try {
      view = await repo.mergeState(widget.projectId, id: widget.specId, chainId: widget.chainId);
    } catch (_) {
      // The row stays as it was; the next read may answer.
    }
    if (!mounted || request != _request) return;
    setState(() {
      _looking = false;
      view == null ? _unread = true : _view = view;
    });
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
        if (!first.ok) messenger.showSnackBar(SnackBar(content: Text(specRefusalText(context, first) ?? mcpFailureText(context, first)), duration: const Duration(seconds: 8)));
        return;
      }
      final yes = await showMcpConfirmSheet(
        context,
        context.trf('Merge {prs} into {base}?', {'prs': names, 'base': base}),
        held,
        // With no remote it goes in on the computer: "here" is not this phone.
        says: context.trf(view.open.isEmpty ? 'Specrails merges {prs} into {base} on the computer, exactly as it was delivered. Nothing is published.' : 'Specrails merges {prs} into {base} exactly as its checks passed.', {'prs': names, 'base': base}),
        yes: context.tr('Merge|pull request'),
        also: view.toFillIn.isEmpty ? null : _emptyIn(context, view),
      );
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

  /// What only they can give and is still empty in what is merged. It holds nothing back.
  Widget _emptyIn(BuildContext context, MergeView view) => Column(key: const ValueKey('spec-merge-fill-in'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('Still empty, for you to fill in before it is published:'), style: TextStyle(fontSize: 13, height: 1.35, color: context.colors.textMuted)),
        for (final empty in view.toFillIn) SpecLine(icon: Icons.edit_outlined, text: empty.text),
      ]);

  Future<void> _open() async {
    if (_locked) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context), opened = context.tr('Pull request opened.');
    try {
      final env = await runSpecAction(context, ref, widget.projectId, (repo) => repo.openPullRequest(widget.projectId, id: widget.specId, chainId: widget.chainId));
      if (env == null || !mounted || env.data['merge'] is! Map) return;
      final view = MergeView.fromJson(Map<String, dynamic>.from(env.data['merge'] as Map));
      setState(() => _view = view);
      if (view.reason != 'not-opened') messenger.showSnackBar(SnackBar(content: Text(opened)));
    } finally {
      if (mounted) setState(() => _busy = false);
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

  /// What GitHub, or the project, is still working out: it changes by itself.
  static bool _isWaiting(MergeView? view) => view?.reason == 'checks-pending' || view?.reason == 'checking';

  /// The dock that holds the row. It is the same one whatever it comes to say, so it turns into it in its place.
  Widget _dock({required String summary, String? compactSummary, required IconData icon, required Color tone, required Widget child, Widget? foot}) => ActionDock(
    key: const ValueKey('spec-merge-dock'),
    controller: widget.controller!,
    summary: summary,
    compactSummary: compactSummary,
    icon: icon,
    tone: tone,
    looking: widget.settling || _looking || _isWaiting(_view),
    foot: foot,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final view = _view, looking = widget.settling || _looking;
    final pending = widget.pending;
    final hasTask = pending != null && footTasksOf(pending, ref.watch(orderAboutProvider(specItem(widget.projectId, pending.record.id))).value).isNotEmpty;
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
    if (view?.elsewhere case final where?) {
      final says = SpecLine(key: const ValueKey('spec-merge-elsewhere'), icon: Icons.computer, color: context.colors.info, text: context.trf('It was delivered from {computer}, and it is merged there.', {'computer': where}));
      if (widget.controller == null) return says;
      return _dock(summary: context.tr('Delivered|spec'), icon: Icons.computer, tone: context.colors.info, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [says, ?widget.toolsAlone]));
    }
    // Nothing is not the same as not known: what could not be read is said, with a way to read it again.
    // While it is read again the dock says that, and the row stays.
    if (view == null && _unread && delivery == null && !(looking && widget.controller != null)) {
      final says = Row(key: const ValueKey('spec-merge-unread'), children: [
        Expanded(child: Text(context.tr('Whether it can be merged could not be read.'), style: TextStyle(fontSize: 13, height: 1.35, color: context.colors.textMuted))),
        TextButton(onPressed: () => unawaited(_load()), child: Text(context.tr('Try again'))),
      ]);
      if (widget.controller == null) return says;
      return _dock(summary: context.tr('Delivered|spec'), icon: Icons.task_alt, tone: context.colors.success, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [says, ?widget.toolsAlone]));
    }
    // Through the cloud its computer takes some seconds to answer.
    Widget asking() => SpecLine(key: const ValueKey('spec-merge-asking'), icon: Icons.hourglass_top, text: context.tr('Looking at whether it can be merged…'));
    if (view == null && !_unread && widget.controller == null && ref.watch(sourceProvider) == DataSource.cloud) return asking();
    if (view == null || view.settled) {
      if (delivery != null && widget.controller != null) {
        return _dock(
          summary: context.tr('Pending changes'),
          icon: Icons.upload_outlined,
          tone: context.colors.warning,
          child: Column(mainAxisSize: MainAxisSize.min, children: [delivery, ?widget.tools]),
        );
      }
      if (widget.controller == null || widget.toolsAlone == null && !looking) return const SizedBox.shrink();
      return _dock(
        summary: context.tr('Delivered|spec'),
        // Folded, it has one line for what goes on, and its mark says the rest.
        compactSummary: looking ? context.tr('Looking at whether it can be merged…') : null,
        icon: Icons.task_alt,
        tone: context.colors.success,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (looking) asking(), ?widget.toolsAlone]),
      );
    }
    final c = context.colors;
    final ready = view.ready;
    // Closed without being merged: nothing can merge it any more; its Specs stop shortly.
    final closed = view.reason == 'closed';
    // Of no repository of the project: Specrails does not touch it, so there is nothing to press.
    final foreign = view.reason == 'foreign';
    // It is on its remote and its pull request could not be opened: only that is tried again.
    final unopened = view.reason == 'not-opened';
    final resolving = view.resolving;
    final docked = widget.controller != null, held = view.held;
    final tone = ready ? c.primary : c.textMuted;
    // As tall as its lines: at the foot of the screen the room above is not its own.
    final headline = unopened
        ? context.trf('The pull request of {branches} could not be opened', {'branches': {for (final part in view.unopened) part.branch}.join(', ')})
        : ready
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
            context.trf(view.open.isEmpty && !unopened ? 'With its chain “{name}”: one branch for all its Specs.' : 'With its chain “{name}”: one pull request for all its Specs.', {'name': name}),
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
        unopened
            ? '${notOpenedText(context, view)} ${context.tr('The work is on GitHub already. Trying again only opens the pull request, or takes the one you opened by hand.')}'
            : ready && pending != null
            ? context.tr('Merging now leaves out pending changes.')
            : ready
            ? [
                if (view.open.isNotEmpty) context.tr('Its checks pass and GitHub lets it in. Specrails merges it exactly as they passed; a draft is marked ready first.'),
                if (view.here.isNotEmpty) context.tr('This repository has no remote, so it goes in on the computer. What you have not committed there stays as it is.'),
              ].join('\n')
            : closed
            ? context.tr('Its work did not go in. In a few minutes its Specs stop: then launch them again (a new pull request) or discard them.')
            : held != null
            ? '${view.here.length > 1 ? '${held.repository}: ' : ''}${mergeHeldText(context, held)}'
            : mergeReasonText(context, view.reason, view.base),
        key: const ValueKey('spec-merge-detail'),
        // What only the person can put right is read whole.
        maxLines: docked && pending == null && !foreign && !unopened && view.here.isEmpty ? 2 : null,
        overflow: docked && pending == null && !foreign && !unopened && view.here.isEmpty ? TextOverflow.ellipsis : null,
        style: TextStyle(fontSize: 13, height: 1.35, color: ready && pending != null ? c.warning : c.textMuted),
      ),
      // What a Spec has empty is asked of the person on its page; what the others of its chain have, only here.
      if (widget.chainId != null && view.toFillIn.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: _emptyIn(context, view)),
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
        : unopened
        ? (ref.watch(canSpecProvider('open_pr')) ? SpecButton(context.tr('Try again'), key: const ValueKey('spec-merge-action'), icon: Icons.refresh, filled: pending == null, busy: _busy, onPressed: _locked ? null : _open) : null)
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
    final icon = ready ? Icons.merge : resolving != null ? Icons.build_outlined : _isWaiting(view) ? Icons.hourglass_top : Icons.block;
    if (docked && pending != null) {
      return _dock(
        summary: "${context.tr('Pending changes')} · ${view.open.isEmpty ? '' : 'PR '}${view.names}",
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
      return _dock(
        summary: headline,
        icon: icon,
        tone: tone,
        foot: button == null ? widget.toolsAlone : Row(children: [Expanded(child: button), ?widget.tools]),
        child: KeyedSubtree(key: ValueKey('spec-merge-${view.state}'), child: words),
      );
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
