import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import 'decision_flow.dart';

/// One of [offers], picked in the system's own sheet; the ones that throw
/// work away in red. Null when the person backs out.
Future<McpOffer?> pickMcpOffer(BuildContext context, List<McpOffer> offers) {
  final c = context.colors;
  if (isApple(context)) {
    return showCupertinoModalPopup<McpOffer>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          for (final o in offers)
            CupertinoActionSheetAction(
              key: ValueKey('more-${o.id}'),
              isDestructiveAction: o.decision.contains('discard'),
              onPressed: () => Navigator.pop(ctx, o),
              child: Text(o.label),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: Text(context.tr('Cancel'))),
      ),
    );
  }
  return showModalBottomSheet<McpOffer>(
    context: context,
    backgroundColor: c.surface,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final o in offers)
            ListTile(
              key: ValueKey('more-${o.id}'),
              title: Text(o.label, style: TextStyle(color: o.decision.contains('discard') ? c.danger : null)),
              subtitle: o.effect == null ? null : Text(o.effect!),
              onTap: () => Navigator.pop(ctx, o),
            ),
        ]),
      ),
    ),
  );
}

/// The delivery states that wait for the person (Desktop's PrDecision).
const deliveryAwaits = {'on_review', 'no_changes', 'pr_draft', 'pr_ready', 'pr_closed', 'implementation_failed', 'pr_failed'};

/// Everything Desktop lets the person do with a delivery now (merge, publish,
/// open a PR, ask for changes, discard…), as buttons on the card that shows
/// it: the one it recommends first, a change request beside it, the rest
/// under "More options". Each runs through Desktop's own preview and yes.
///
/// With a [runRef], the moves of its run too (run it again, continue, change
/// the model…): Desktop's card of a failed or waiting run leads with those.
class DeliveryDecisions extends ConsumerStatefulWidget {
  final String? deliveryRef, runRef;
  final String projectId;

  /// What the card shows of the delivery: a change reads the moves again.
  final Object revision;
  final bool enabled;
  final VoidCallback? onDecided;
  const DeliveryDecisions({super.key, this.deliveryRef, this.runRef, required this.projectId, required this.revision, this.enabled = true, this.onDecided});
  @override
  ConsumerState<DeliveryDecisions> createState() => _DeliveryDecisionsState();
}

class _DeliveryDecisionsState extends ConsumerState<DeliveryDecisions> {
  List<McpOffer> _offers = const [];
  bool _busy = false;
  ({String message, VoidCallback? retry})? _failure;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void didUpdateWidget(DeliveryDecisions old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision || old.deliveryRef != widget.deliveryRef || old.runRef != widget.runRef) _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final client = ref.read(mcpClientProvider);
    if (client == null) return;
    final envelopes = await Future.wait([
      if (widget.runRef case final run?) client.call('specrails_runs', {'action': 'get', 'ref': run, 'project': widget.projectId}),
      if (widget.deliveryRef case final delivery?) client.call('specrails_deliveries', {'action': 'get', 'ref': delivery, 'project': widget.projectId}),
    ]);
    if (!mounted || !envelopes.any((env) => env.ok)) return;
    setState(() => _offers = [
      for (final env in envelopes)
        if (env.ok)
          for (final offer in env.offers)
            // The card has its own Stop; what still needs a word has its own control.
            if (offer.id != 'stop' && (offer.needs.isEmpty || offer.needsNote)) offer,
    ]);
  }

  Future<void> _decide(McpOffer offer) async {
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final env = await runMcpOffer(context, ref, offer, quiet: true, onFailure: (message, retry) {
        if (mounted) setState(() => _failure = (message: message, retry: retry == null ? null : () => _decide(offer)));
      });
      if (env == null) return;
      if (env.ok) HapticFeedback.mediumImpact();
      await _load();
      widget.onDecided?.call();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_offers.isEmpty && _failure == null) return const SizedBox.shrink();
    final enabled = widget.enabled && !_busy;
    final primary = _offers.firstOrNull;
    final changes = _offers.skip(1).where((o) => o.needsNote).firstOrNull;
    final rest = [for (final o in _offers.skip(1)) if (o != changes) o];
    const size = Size.fromHeight(46);
    return Column(
      key: const ValueKey('delivery-decisions'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Throwing work away never looks like the way forward.
        if (primary != null && primary.decision.contains('discard'))
          OutlinedButton(
            key: ValueKey('card-offer-${primary.id}'),
            onPressed: enabled ? () => _decide(primary) : null,
            style: OutlinedButton.styleFrom(minimumSize: size, foregroundColor: context.colors.danger),
            child: Text(primary.label, textAlign: TextAlign.center),
          )
        else if (primary != null)
          FilledButton(
            key: ValueKey('card-offer-${primary.id}'),
            onPressed: enabled ? () => _decide(primary) : null,
            style: FilledButton.styleFrom(minimumSize: size),
            child: _busy
                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: context.colors.textMuted))
                : Text(primary.label, textAlign: TextAlign.center),
          ),
        if (changes != null || rest.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(children: [
            if (changes != null)
              Expanded(
                child: OutlinedButton(
                  key: ValueKey('card-offer-${changes.id}'),
                  onPressed: enabled ? () => _decide(changes) : null,
                  style: OutlinedButton.styleFrom(minimumSize: size),
                  child: Text(changes.label, textAlign: TextAlign.center),
                ),
              ),
            if (changes != null && rest.isNotEmpty) const SizedBox(width: 8),
            if (rest.isNotEmpty)
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('card-offers-more'),
                  onPressed: enabled
                      ? () async {
                          final picked = await pickMcpOffer(context, rest);
                          if (picked != null && mounted) await _decide(picked);
                        }
                      : null,
                  style: OutlinedButton.styleFrom(minimumSize: size),
                  child: AppText('More options', textAlign: TextAlign.center),
                ),
              ),
          ]),
        ],
        if (_failure case final failure?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Icon(isApple(context) ? CupertinoIcons.exclamationmark_circle : Icons.error_outline, size: 17, color: context.colors.danger),
              const SizedBox(width: 8),
              Expanded(child: Text(failure.message, style: TextStyle(fontSize: 13, color: context.colors.textMuted))),
              if (failure.retry != null) TextButton(onPressed: failure.retry, child: AppText('Try again')),
            ]),
          ),
      ],
    );
  }
}
