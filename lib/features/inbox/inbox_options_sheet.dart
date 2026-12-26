import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/inbox_models.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_models.dart';
import '../../data/mission_providers.dart';
import '../../data/providers.dart' show desktopProvider;
import '../../widgets/decision_flow.dart';
import '../cloud/order_words.dart' show orderComputer;
import 'inbox_format.dart' show inboxTitle, limitSpentText;

/// Where an inbox offer leads when it reads instead of changing something.
class InboxDestinations {
  final void Function(int specId)? spec;
  final void Function(String missionId)? mission;

  /// The spend limits of [scope] (`app` or `project`).
  final void Function(String scope)? limits;
  const InboxDestinations({this.spec, this.mission, this.limits});
}

/// One inbox row opened (`specrails_inbox(open)`): why it waits and every move
/// Desktop offers, as far as the phone may make them. A move runs its own
/// call (Desktop asks first when it must); a read opens what it reads.
/// Returns true when a move ran.
Future<bool> showInboxOptionsSheet(BuildContext context, WidgetRef ref, InboxItem item, MobileCapabilities caps, {InboxDestinations go = const InboxDestinations()}) async {
  final client = ref.read(mcpClientProvider);
  if (client == null) return false;
  final picked = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.surface,
    builder: (_) => _InboxOptions(item: item, caps: caps, client: client),
  );
  if (picked is McpOffer && context.mounted) openInboxOffer(picked, go);
  return picked == true;
}

/// Opens what a read offer reads.
void openInboxOffer(McpOffer offer, InboxDestinations go) {
  final ref = '${offer.args['ref'] ?? ''}';
  switch (inboxOfferUse(offer, served: true)) {
    case InboxOfferUse.openSpec:
      final id = int.tryParse(refIdOf(ref));
      if (id != null) go.spec?.call(id);
    case InboxOfferUse.openMission:
      if (ref.startsWith('mission:')) go.mission?.call(refIdOf(ref));
    case InboxOfferUse.openLimits:
      go.limits?.call('${offer.args['scope'] ?? 'app'}');
    default:
      break;
  }
}

/// Asks the new amount of a spend limit; null when the person backed out.
/// [clearable]: an empty field clears the limit (answered as 0).
Future<double?> askLimitAmount(BuildContext context, {required String period, double? current, bool clearable = false}) async {
  final controller = TextEditingController(text: current == null ? '' : current.toStringAsFixed(2));
  final value = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: AppText(limitPeriodLabel(period)),
      content: TextField(
        key: const ValueKey('limit-amount'),
        controller: controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(prefixText: '\$ ', hintText: clearable ? ctx.tr('Empty: no limit') : null),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const AppText('Cancel')),
        FilledButton(key: const ValueKey('limit-amount-save'), onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const AppText('Save')),
      ],
    ),
  );
  if (value == null) return null;
  if (value.isEmpty) return clearable ? 0 : null;
  final number = double.tryParse(value.replaceAll(',', '.'));
  return number != null && number > 0 ? number : null;
}

/// Interface key for a spend limit's period.
String limitPeriodLabel(String period) => switch (period) {
  'day' => 'Per day',
  'week' => 'Per week',
  'month' => 'Per month',
  _ => period,
};

Object? _opOf(McpOffer offer) => offer.args['options'] is Map ? (offer.args['options'] as Map)['op'] : null;

/// "Continue on this computer" by the name of the one that says it: read on the phone, this one would be the phone.
McpOffer offerReadHere(BuildContext context, WidgetRef ref, McpOffer offer) => _opOf(offer) == 'take_over'
    ? offer.named(context.trf('Continue on {computer}', {'computer': orderComputer(context, ref.watch(desktopProvider)?.hubName ?? '')}))
    : offer;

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
      final env = await widget.client.call('specrails_inbox', {'action': 'open', 'ref': widget.item.ref});
      if (mounted) setState(() => _env = env);
    });
  }

  /// Cannot be undone, or drops something (discard, dissolve…).
  static bool _destructive(McpOffer o) => o.weighty || const {'discard', 'dissolve_chain'}.contains(_opOf(o));

  static IconData _iconOf(McpOffer o, InboxOfferUse use) {
    if (_destructive(o)) return Icons.delete_outline;
    return switch (use) {
      InboxOfferUse.openSpec => Icons.description_outlined,
      InboxOfferUse.openMission => Icons.forum_outlined,
      InboxOfferUse.openLimits => Icons.savings_outlined,
      InboxOfferUse.raiseLimit => Icons.trending_up,
      _ => o.id == 'amendment.reject' ? Icons.close : (o.id == 'amendment.accept' ? Icons.check : Icons.play_arrow_rounded),
    };
  }

  InboxOfferUse _use(McpOffer o) => inboxOfferUse(o, served: widget.caps.canMcp(o.tool, '${o.args['action'] ?? ''}'));

  Future<void> _tap(McpOffer offer) async {
    final use = _use(offer);
    if (use != InboxOfferUse.run && use != InboxOfferUse.raiseLimit) {
      Navigator.pop(context, offer);
      return;
    }
    var call = offer;
    if (use == InboxOfferUse.raiseLimit) {
      final limit = widget.item.limit;
      final period = limit?.period ?? 'day';
      final amount = await askLimitAmount(context, period: period, current: limit?.limitUsd);
      if (amount == null || !mounted) return;
      call = offer.withOptions({'limits': {period: amount}});
    }
    setState(() => _running = true);
    final result = await runMcpOffer(context, ref, call);
    if (!mounted) return;
    setState(() => _running = false);
    if (result?.ok == true) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final env = _env;
    final c = context.colors;
    final limit = widget.item.limit;
    Widget body;
    if (env == null) {
      body = const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
    } else if (!env.ok) {
      body = Padding(padding: const EdgeInsets.all(20), child: Text(mcpFailureText(context, env)));
    } else {
      final usable = [for (final o in env.offers) if (_use(o) != InboxOfferUse.desktop) offerReadHere(context, ref, o)];
      final elsewhere = env.offers.length - usable.length;
      // Desktop's recommendation first; reads after the moves; what drops
      // something last, apart, in red.
      final recommended = usable.where((o) => o.id == env.recommended).toList();
      final rest = usable.where((o) => o.id != env.recommended).toList();
      bool reads(McpOffer o) => const {InboxOfferUse.openSpec, InboxOfferUse.openMission, InboxOfferUse.openLimits}.contains(_use(o));
      final destructive = rest.where(_destructive).toList();
      final opens = rest.where((o) => !_destructive(o) && reads(o)).toList();
      final moves = rest.where((o) => !_destructive(o) && !reads(o)).toList();
      Widget row(McpOffer offer, {bool primary = false}) => _OfferRow(
            key: ValueKey('inbox-offer-${offer.id}'),
            offer: offer,
            icon: _iconOf(offer, _use(offer)),
            primary: primary,
            danger: _destructive(offer),
            onTap: _running ? null : () => _tap(offer),
          );
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (env.summary.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(mcpPersonText(env.summary), style: TextStyle(fontSize: 15, height: 1.35, color: c.textMuted))),
          if (limit != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                limitSpentText(context, limit),
                key: const ValueKey('inbox-limit-line'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          for (final o in recommended) row(o, primary: true),
          for (final o in moves) row(o),
          if (opens.isNotEmpty && (recommended.isNotEmpty || moves.isNotEmpty)) const SizedBox(height: 8),
          for (final o in opens) row(o),
          if (destructive.isNotEmpty) ...[
            Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1, color: c.border)),
            for (final o in destructive) row(o),
          ],
          if (usable.isEmpty) AppText('Nothing to decide from the phone here.', style: TextStyle(color: c.textMuted)),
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
            Text(inboxTitle(context, widget.item), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Flexible(child: SingleChildScrollView(child: body)),
          ],
        ),
      ),
    );
  }
}

/// One offer as a row: its icon, what it is and what it does, left-aligned.
/// Desktop's recommendation is filled; what drops something reads in red.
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
              // In the middle of the first line, however large its letters are.
              SizedBox(height: MediaQuery.textScalerOf(context).scale(21), child: Center(child: Icon(icon, size: 20, color: fg))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(offer.label, style: TextStyle(fontSize: 16, height: 21 / 16, fontWeight: FontWeight.w600, color: fg)),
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
