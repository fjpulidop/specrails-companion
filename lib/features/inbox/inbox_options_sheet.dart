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
      final offers = env.offers.where(_runnable).toList();
      final elsewhere = env.offers.length - offers.length;
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (env.summary.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(env.summary, style: TextStyle(color: c.textMuted))),
          for (final offer in offers)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                key: ValueKey('inbox-offer-${offer.id}'),
                onPressed: _running
                    ? null
                    : () async {
                        setState(() => _running = true);
                        final result = await runMcpOffer(context, ref, offer);
                        if (!context.mounted) return;
                        setState(() => _running = false);
                        if (result?.ok == true) Navigator.pop(context, true);
                      },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(offer.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (offer.effect != null) Text(offer.effect!, style: TextStyle(fontSize: 12, color: c.textMuted)),
                  ],
                ),
              ),
            ),
          if (offers.isEmpty) AppText('Nothing to decide from the phone here.', style: TextStyle(color: c.textMuted)),
          if (elsewhere > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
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
            const SizedBox(height: 12),
            body,
          ],
        ),
      ),
    );
  }
}
