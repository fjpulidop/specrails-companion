import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/common.dart';
import '../../widgets/decision_flow.dart' show mcpFailureText, showMcpConfirmSheet;
import 'spec_actions.dart';
import 'spec_ui.dart';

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
  _ => context.tr('GitHub could not be asked. It is read again in a moment.'),
};

/// Merging what a Spec ([specId]) or a chain ([chainId]) delivered: whether
/// GitHub lets it in now, and a button for the person. Desktop merges it
/// itself, exactly as its checks passed, after the person's yes; the agent
/// never does. Nothing shows while there is nothing to merge here.
class SpecMergeRow extends ConsumerStatefulWidget {
  final String projectId;
  final int? specId;
  final String? chainId;

  /// Read again when this changes (the Spec or the chain moved).
  final Object? refreshKey;

  /// Shown on a Spec of a chain: what is merged is the chain's pull request, for all its Specs.
  final String? chainName;
  const SpecMergeRow({super.key, required this.projectId, this.specId, this.chainId, this.refreshKey, this.chainName});

  @override
  ConsumerState<SpecMergeRow> createState() => _SpecMergeRowState();
}

class _SpecMergeRowState extends ConsumerState<SpecMergeRow> {
  MergeView? _view;
  Timer? _timer;
  bool _busy = false;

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
    final repo = ref.read(specRepositoryProvider);
    if (repo == null) return;
    try {
      final view = await repo.mergeState(widget.projectId, id: widget.specId, chainId: widget.chainId);
      if (mounted && view != null) setState(() => _view = view);
    } catch (_) {
      // The row stays as it was; the next read may answer.
    }
  }

  Future<void> _merge(MergeView view) async {
    if (_busy || demoGuard(context, ref)) return;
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

  @override
  Widget build(BuildContext context) {
    final view = _view;
    if (view == null || view.settled) return const SizedBox.shrink();
    final c = context.colors;
    final ready = view.ready;
    final waiting = view.reason == 'checks-pending' || view.reason == 'checking';
    return Container(
      key: ValueKey('spec-merge-${view.state}'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: (ready ? c.primary : c.textMuted).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: (ready ? c.primary : c.textMuted).withValues(alpha: 0.25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ready ? Icons.merge : waiting ? Icons.hourglass_top : Icons.block, size: 18, color: ready ? c.primary : c.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (widget.chainName case final name?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(context.trf('With its chain «{name}»: one pull request for all its Specs.', {'name': name}), key: const ValueKey('spec-merge-chain'), style: TextStyle(fontSize: 12, color: c.textMuted)),
                ),
              Text(
                ready ? context.trf('{prs} can be merged into {base}', {'prs': view.names, 'base': view.base}) : context.trf('{prs} cannot be merged yet', {'prs': view.names}),
                style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: c.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                ready ? context.tr('Its checks pass and GitHub lets it in. Specrails merges it exactly as they passed; a draft is marked ready first.') : mergeReasonText(context, view.reason, view.base),
                key: const ValueKey('spec-merge-detail'),
                style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        SpecButton(
          context.tr('Merge|pull request'),
          key: const ValueKey('spec-merge-action'),
          icon: Icons.merge,
          filled: true,
          busy: _busy,
          onPressed: ready && !_busy ? () => _merge(view) : null,
        ),
      ]),
    );
  }
}
