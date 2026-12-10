import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/inbox_models.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_models.dart';
import '../../data/mission_providers.dart';
import '../deliveries/decision_flow.dart';

/// The offers Desktop makes for one inbox row (`specrails_inbox(open)`), as
/// far as the phone may run them. Returns true when one ran.
Future<bool> showInboxOptionsSheet(BuildContext context, WidgetRef ref, InboxItem item, MobileCapabilities caps) async {
  final client = ref.read(mcpClientProvider);
  if (client == null) return false;
  final ran = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.surface,
    builder: (_) => _InboxOptions(item: item, caps: caps, client: client),
  );
  return ran == true;
}

class _InboxOptions extends ConsumerStatefulWidget {
  final InboxItem item;
  final MobileCapabilities caps;
  final McpClient client;
  const _InboxOptions({required this.item, required this.caps, required this.client});
  @override
  ConsumerState<_InboxOptions> createState() => _InboxOptionsState();
}

class _InboxOptionsState extends ConsumerState<_InboxOptions> {
  McpEnvelope? _env;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final env = await widget.client.call('specrails_inbox', {'action': 'open', 'ref': 'inbox:${widget.item.id}'});
      if (mounted) setState(() => _env = env);
    });
  }

  /// Cannot be undone, or reaches outside this machine (discard, merge…).
  static bool _destructive(McpOffer o) => o.weighty || o.args['decision'] == 'discard';

  /// Changes nothing: it reads (the logs, the delivery, why it failed).
  static bool _readOnly(McpOffer o) {
    final action = '${o.args['action'] ?? ''}';
    return action == 'get' || action == 'open' || action == 'diagnose' || o.tier == 'read';
  }

  static IconData _iconOf(McpOffer o) {
    final action = '${o.args['action'] ?? ''}';
    final choice = '${o.args['choice'] ?? o.args['decision'] ?? ''}';
    if (_destructive(o)) return Icons.delete_outline;
    if (action == 'diagnose') return Icons.auto_awesome_outlined;
    if (action == 'get') return Icons.subject;
    if (action == 'open' || o.tool == 'specrails_deliveries') return Icons.rate_review_outlined;
    if (choice == 'start_over') return Icons.restart_alt;
    if (choice == 'continue_to_review') return Icons.fact_check_outlined;
    if (action == 'remedy' || action == 'resume' || action == 'limit') return Icons.play_arrow_rounded;
    if (action == 'approve') return Icons.check;
    if (action == 'reject') return Icons.close;
    if (action == 'answer') return Icons.reply;
    return Icons.arrow_forward;
  }

  /// Only what this Desktop lets the phone run; the rest stays on Desktop.
  bool _runnable(McpOffer offer) => widget.caps.canMcp(offer.tool, '${offer.args['action'] ?? ''}');

  @override
  Widget build(BuildContext context) {
    final env = _env;
    final c = context.colors;
    Widget body;
    if (env == null) {
      body = const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
    } else if (!env.ok) {
      body = Padding(padding: const EdgeInsets.all(20), child: Text(mcpFailureText(context, env)));
    } else {
      final runnable = env.offers.where(_runnable).toList();
      final elsewhere = env.offers.length - runnable.length;
      // Desktop's recommendation first; reads (logs, explain, open) after the
      // moves; what cannot be undone last, apart, in red.
      final recommended = runnable.where((o) => o.id == env.recommended).toList();
      final rest = runnable.where((o) => o.id != env.recommended).toList();
      final destructive = rest.where(_destructive).toList();
      final reads = rest.where((o) => !_destructive(o) && _readOnly(o)).toList();
      final moves = rest.where((o) => !_destructive(o) && !_readOnly(o)).toList();
      Widget row(McpOffer offer, {bool primary = false}) => _OfferRow(
            key: ValueKey('inbox-offer-${offer.id}'),
            offer: offer,
            icon: _iconOf(offer),
            primary: primary,
            danger: _destructive(offer),
            onTap: _running
                ? null
                : () async {
                    setState(() => _running = true);
                    final result = await runMcpOffer(context, ref, offer);
                    if (!context.mounted) return;
                    setState(() => _running = false);
                    if (result?.ok == true) Navigator.pop(context, true);
                  },
          );
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (env.summary.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(env.summary, style: TextStyle(fontSize: 15, height: 1.35, color: c.textMuted))),
          for (final o in recommended) row(o, primary: true),
          for (final o in moves) row(o),
          if (reads.isNotEmpty && (recommended.isNotEmpty || moves.isNotEmpty)) const SizedBox(height: 8),
          for (final o in reads) row(o),
          if (destructive.isNotEmpty) ...[
            Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1, color: c.border)),
            for (final o in destructive) row(o),
          ],
          if (runnable.isEmpty) AppText('Nothing to decide from the phone here.', style: TextStyle(color: c.textMuted)),
          if (elsewhere > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                Icon(Icons.computer, size: 14, color: c.textMuted),
                const SizedBox(width: 6),
                Expanded(child: Text(context.trf('{count} more options on Desktop', {'count': elsewhere}), style: TextStyle(fontSize: 12, color: c.textMuted))),
              ]),
            ),
        ],
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Flexible(child: SingleChildScrollView(child: body)),
          ],
        ),
      ),
    );
  }
}

/// One offer as a row: its icon, what it is and what it does, left-aligned.
/// Desktop's recommendation is filled; what cannot be undone reads in red.
class _OfferRow extends StatelessWidget {
  final McpOffer offer;
  final IconData icon;
  final bool primary, danger;
  final VoidCallback? onTap;
  const _OfferRow({super.key, required this.offer, required this.icon, this.primary = false, this.danger = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = primary ? c.onPrimary : (danger ? c.danger : c.textPrimary);
    final sub = primary ? c.onPrimary.withValues(alpha: .72) : c.textMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: primary ? c.primary : c.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 20, color: fg)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(offer.label, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: fg)),
                  if (offer.effect != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(offer.effect!, style: TextStyle(fontSize: 13, height: 1.3, color: sub))),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
