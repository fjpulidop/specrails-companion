import 'inbox_options_sheet.dart';
import '../../data/mission_providers.dart';
import 'package:flutter/material.dart';
import '../../widgets/decision_flow.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/inbox_models.dart';
import '../../data/mcp_client.dart';
import '../../data/inbox_providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../cloud/cloud_notice.dart';
import '../cloud/order_status.dart';
import '../specs/spec_chain.dart' show openChainScreen;
import '../specs/spec_screen.dart';
import '../today/spend_limits_screen.dart';
import 'inbox_format.dart';

/// The decision surface: everything across projects that waits for the person,
/// grouped by project, newest first. A row opens what it is about (its Spec,
/// its mission); its options are the moves Desktop offers, each run as its own
/// call. What the phone cannot do stays on Desktop.
class InboxScreen extends ConsumerStatefulWidget {
  /// Opens a mission of a project (the app shell's navigation).
  final void Function(String projectId, String projectName, String missionId)? onOpenMission;
  const InboxScreen({super.key, this.onOpenMission});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  final _busy = <String>{};
  final _keys = <String, GlobalKey>{};
  String? _flash;

  GlobalKey _keyFor(String id) => _keys.putIfAbsent(id, () => GlobalKey());

  void _toast(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    // An Undo stays a few seconds, then goes (as any toast).
    m.showSnackBar(SnackBar(content: Text(message), action: action, persist: false, duration: const Duration(seconds: 6)));
  }

  /// Reveal and briefly highlight a row (a tapped notification, a deep link).
  void _reveal(String id) {
    final ctx = _keys[id]?.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250), alignment: .1);
    setState(() => _flash = id);
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (mounted && _flash == id) setState(() => _flash = null);
    });
  }

  Future<void> _refresh() => ref.read(inboxProvider.notifier).refresh();

  InboxDestinations _go(InboxItem item) => InboxDestinations(
        spec: (id) => openSpecScreen(
          context,
          projectId: item.projectId,
          specId: id,
          onOpenMission: widget.onOpenMission == null ? null : (mission) => widget.onOpenMission!(item.projectId, item.projectName, mission),
        ),
        mission: widget.onOpenMission == null ? null : (mission) => widget.onOpenMission!(item.projectId, item.projectName, mission),
        limits: (scope) => pushScreen(context, (_) => SpendLimitsScreen(projectId: scope == 'project' ? item.projectId : null, projectName: item.projectName)),
      );

  /// What the row is about: its Spec, its mission, or its options.
  Future<void> _open(InboxItem item) async {
    final go = _go(item);
    final spec = item.specId, plan = item.kind == InboxKind.intent || item.kind == InboxKind.start ? item.chainId : null;
    if (plan != null) return openChainScreen(context, projectId: item.projectId, chainId: plan, onOpenMission: go.mission);
    if (spec != null && item.kind != InboxKind.chain) return go.spec!(spec);
    final mission = item.mission;
    if (mission != null && go.mission != null) return go.mission!(mission);
    await _options(item);
  }

  Future<void> _options(InboxItem item) async {
    final caps = ref.read(mobileCapabilitiesProvider).value;
    if (caps == null || !caps.canMcp('specrails_inbox', 'open')) return;
    if (await showInboxOptionsSheet(context, ref, item, caps, go: _go(item))) _refresh();
  }

  /// Runs the move Desktop recommends (Desktop asks first when it must).
  Future<void> _run(InboxItem item, McpOffer offer) async {
    if (demoGuard(context, ref) || _busy.contains(item.id)) return;
    setState(() => _busy.add(item.id));
    try {
      final result = await runMcpOffer(context, ref, offer);
      if (result?.ok == true) await _refresh();
    } finally {
      if (mounted) setState(() => _busy.remove(item.id));
    }
  }

  /// Snooze ([until]) or Done (null): hidden here at once, and on Desktop and
  /// MCP once Desktop records it.
  void _snooze(InboxItem item, DateTime? until, String label) {
    final snooze = ref.read(inboxSnoozeProvider.notifier);
    if (until == null) {
      snooze.done(item).ignore();
    } else {
      snooze.snooze(item, until).ignore();
    }
    _toast(label, action: SnackBarAction(label: context.tr('Undo'), onPressed: () => snooze.unsnooze(item).ignore()));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(inboxFocusProvider, (_, id) {
      if (id == null) return;
      ref.read(inboxFocusProvider.notifier).focus(null);
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _reveal(id) : null);
    });
    final inbox = ref.watch(wholeInboxProvider);
    final items = ref.watch(visibleInboxProvider);
    final groups = groupInbox(items);
    final caps = ref.watch(mobileCapabilitiesProvider).value;
    // With nothing to choose from here, a row only leads to what it is about.
    final onlyReads = ref.watch(onlyReadsProvider);
    final canOpen = (caps?.canMcp('specrails_inbox', 'open') ?? false) && !onlyReads;
    final snoozes = ref.watch(offersProvider((tool: 'specrails_inbox', action: 'snooze')));
    final colors = context.colors;

    /// The one-tap move of a row: Desktop's recommendation, when the phone may run it as it is.
    McpOffer? quick(InboxItem item) {
      final offer = item.primary;
      // Nobody agrees to an Intent from here, where they have not read it: that is done in its card.
      if (offer == null || caps == null || item.kind == InboxKind.intent) return null;
      return inboxOfferUse(offer, served: caps.canMcp(offer.tool, '${offer.args['action'] ?? ''}')) == InboxOfferUse.run ? offer : null;
    }

    /// Which computer has it: from here that one may be asked, which its own screen offers.
    String? held(InboxItem item) {
      final why = item.elsewhere && onlyReads ? item.why : null, spec = item.specId, chain = item.chainId;
      if (why == null || (spec == null && chain == null)) return null;
      return heldWords(context, ref, spec != null ? specItem(item.projectId, spec) : chainItem(item.projectId, chain!), why);
    }

    if (caps?.offers('specrails_inbox', 'list') == false) return const CloudHasNot();

    Widget body;
    if (!inbox.loadedOnce && !inbox.failed) {
      body = const Center(key: ValueKey('inbox-loading'), child: CircularProgressIndicator());
    } else if (!inbox.loadedOnce && inbox.failed) {
      body = ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
        const SizedBox(height: 96),
        Column(key: const ValueKey('inbox-error'), children: [
          Icon(Icons.cloud_off, size: 44, color: colors.textMuted),
          const SizedBox(height: 12),
          AppText('Could not load the inbox', style: TextStyle(color: colors.textMuted)),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh), label: const AppText('Retry')),
        ]),
      ]);
    } else if (items.isEmpty) {
      body = ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
        if (inbox.failed) const _OfflineBanner(),
        const SizedBox(height: 96),
        Column(key: const ValueKey('inbox-empty'), children: [
          Icon(Icons.check_circle_outline, size: 48, color: colors.success),
          const SizedBox(height: 12),
          const AppText('Nothing needs you', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          AppText('Intents, Specs, chains and limits that need a decision will show up here.', textAlign: TextAlign.center, style: TextStyle(color: colors.textMuted)),
        ]),
      ]);
    } else {
      body = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (inbox.failed) const _OfflineBanner(),
          for (final group in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 2),
              child: Row(children: [
                Expanded(child: Text(group.projectName, key: ValueKey('inbox-group-${group.projectId}'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .4, color: colors.textMuted))),
                Text('${group.items.length}', style: TextStyle(fontSize: 12, color: colors.textMuted)),
              ]),
            ),
            for (final item in group.items)
              KeyedSubtree(
                key: _keyFor(item.id),
                child: InboxRow(
                  item: item,
                  busy: _busy.contains(item.id),
                  highlighted: _flash == item.id,
                  primary: quick(item),
                  onPrimary: (offer) => _run(item, offer),
                  onOpen: () => _open(item),
                  onSnooze: snoozes ? (until, label) => _snooze(item, until, label) : null,
                  onOptions: canOpen && item.kind != InboxKind.intent ? () => _options(item) : null,
                  headline: held(item),
                  leads: onlyReads || item.kind == InboxKind.intent,
                ),
              ),
          ],
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: body),
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();
  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('inbox-offline-banner'),
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: context.colors.warning.withValues(alpha: .14), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Icon(Icons.wifi_off, size: 16, color: context.colors.warning),
          const SizedBox(width: 8),
          const Expanded(child: AppText('Offline. Showing the last inbox Desktop sent.', style: TextStyle(fontSize: 12))),
        ]),
      );
}

/// One waiting thing: lamp, title, how long, why, Desktop's recommended move
/// and the rest of its options.
class InboxRow extends StatelessWidget {
  final InboxItem item;
  final bool busy;
  final bool highlighted;

  /// The move one tap makes (Desktop's recommendation), when the phone may make it.
  final McpOffer? primary;
  final void Function(McpOffer offer)? onPrimary;

  /// Opens what the row is about.
  final VoidCallback? onOpen;

  /// [until] null marks the row Done. Null: it cannot be put aside from here.
  final void Function(DateTime? until, String label)? onSnooze;

  /// Lists every move Desktop offers for the row.
  final VoidCallback? onOptions;

  /// In place of what the row says of itself.
  final String? headline;

  /// What can be done is in the screen that it opens.
  final bool leads;
  const InboxRow({
    super.key,
    required this.item,
    this.onSnooze,
    this.primary,
    this.onPrimary,
    this.onOpen,
    this.onOptions,
    this.headline,
    this.leads = false,
    this.busy = false,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final lamp = inboxKindColor(context, item.kind);
    final headline = this.headline ?? inboxHeadline(context, item);
    final move = primary;
    return AnimatedContainer(
      key: ValueKey('inbox-row-${item.id}'),
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: highlighted ? colors.primary.withValues(alpha: .10) : colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: highlighted ? colors.primary : colors.border),
      ),
      child: InkWell(
        key: ValueKey('inbox-open-${item.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: busy ? null : onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3, right: 10),
                child: Semantics(
                  label: inboxKindLabel(context, item.kind),
                  child: Icon(inboxKindIcon(item.kind), key: ValueKey('inbox-lamp-${item.id}'), size: 18, color: lamp),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: inboxKindLabel(context, item.kind), style: TextStyle(fontWeight: FontWeight.w700, color: lamp)),
                        TextSpan(text: ' · ${inboxAge(context, item.at)}', style: TextStyle(color: colors.textMuted)),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                    const SizedBox(height: 3),
                    Text(inboxTitle(context, item), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    if (headline != null) ...[
                      const SizedBox(height: 3),
                      // What waits and which computer has it: neither of the two is left out.
                      Text(headline, key: ValueKey('inbox-headline-${item.id}'), maxLines: item.waits == null ? 2 : 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: colors.textMuted)),
                    ],
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      if (move != null)
                        Tooltip(
                          message: move.off ? context.tr('Turned off in Desktop settings (Settings ▸ MCP)') : '',
                          child: FilledButton.icon(
                            key: ValueKey('inbox-primary-${item.id}'),
                            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                            onPressed: busy || move.off || onPrimary == null ? null : () => onPrimary!(move),
                            icon: busy ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.play_arrow, size: 16),
                            label: Text(move.label),
                          ),
                        ),
                      if (onOptions != null)
                        OutlinedButton.icon(
                          key: ValueKey('inbox-options-${item.id}'),
                          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                          onPressed: busy ? null : onOptions,
                          icon: const Icon(Icons.tune, size: 16),
                          label: const AppText('See options'),
                        )
                      else if (move == null)
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(leads ? Icons.arrow_forward : Icons.computer, size: 14, color: colors.textMuted),
                          const SizedBox(width: 6),
                          Flexible(child: AppText(leads ? 'Open it to see what you can do' : 'Decide on Desktop', key: ValueKey('inbox-desktop-only-${item.id}'), style: TextStyle(fontSize: 12, color: colors.textMuted))),
                        ]),
                    ]),
                  ],
                ),
              ),
              if (onSnooze case final snooze?) PopupMenuButton<int>(
                key: ValueKey('inbox-more-${item.id}'),
                tooltip: context.tr('More actions'),
                icon: Icon(moreIcon(context), color: colors.textMuted),
                onSelected: (v) {
                  final now = DateTime.now();
                  if (v == 0) {
                    snooze(now.add(const Duration(hours: 1)), context.tr('Snoozed for 1 hour'));
                  } else if (v == 1) {
                    snooze(tomorrowMorning(now), context.tr('Snoozed until tomorrow'));
                  } else {
                    snooze(null, context.tr('Marked as done'));
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 0, child: AppText('Snooze for 1 hour')),
                  PopupMenuItem(value: 1, child: AppText('Snooze until tomorrow')),
                  PopupMenuItem(value: 2, child: AppText('Mark as done')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
