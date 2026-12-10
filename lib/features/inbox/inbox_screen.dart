import 'inbox_options_sheet.dart';
import '../../data/mission_providers.dart';
import '../deliveries/deliveries_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../deliveries/decision_flow.dart';
import '../../widgets/adaptive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/inbox_models.dart';
import '../../data/inbox_providers.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import 'inbox_format.dart';
import 'inbox_sheets.dart';
import '../../widgets/swipe_back_route.dart';

/// The decision surface: everything across projects that waits for the person,
/// grouped by project, newest first, with the one safe action each row offers.
/// Merge, discard and settings stay on Desktop.
class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});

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

  Future<void> _finish(InboxOutcome outcome, {String? done}) async {
    switch (outcome) {
      case InboxDone():
        if (done != null) _toast(done);
      case InboxStale():
        _toast(context.tr('That changed on Desktop. Refreshing.'));
      case InboxTierOff():
        _toast(context.tr('This action is turned off in Desktop settings (Settings ▸ MCP).'));
      case InboxOverBudget():
        _toast(context.tr('A budget is still reached. Raise it on Desktop or wait for the reset.'));
      case InboxFailed(:final detail):
        _toast(detail == 'offline' ? context.tr('Offline. Reconnect to Desktop and try again.') : context.tr('Could not complete that action.'));
      case InboxConfirm():
        break; // answered by [_confirmed] before it gets here
    }
    await _refresh();
  }

  /// Runs [call]; when Desktop holds it for a yes, shows Desktop's own preview
  /// (what it does, what it may cost, whether it can be undone) under [title]
  /// and resends with the confirmation. The row is busy only while a call is
  /// on the wire. Null when the person backed out.
  Future<InboxOutcome?> _confirmed(InboxItem item, String title, Future<InboxOutcome> Function() call) async {
    final repo = ref.read(repoProvider);
    if (repo == null) return null;
    final outcome = await _withBusy(item, call);
    if (outcome is! InboxConfirm) return outcome;
    if (!mounted) return null;
    final yes = await showMcpConfirmSheet(context, title, outcome.confirmation);
    if (yes != true || !mounted) return null;
    HapticFeedback.mediumImpact();
    return _withBusy(item, () => repo.confirmInboxAction(outcome.confirmation));
  }

  Future<void> _run(InboxItem item, InboxAction action) async {
    if (demoGuard(context, ref)) return;
    final repo = ref.read(repoProvider);
    if (repo == null || _busy.contains(item.id)) return;
    final label = inboxActionLabel(context, action.id);
    switch (action.id) {
      case InboxActionId.answer:
        final outcome = await showModalBottomSheet<InboxOutcome>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => AnswerSheet(
            title: item.title,
            loadQuestion: () => repo.inboxQuestion(item),
            send: (answer) => repo.answerQuestion(item, answer),
          ),
        );
        if (outcome != null && mounted) await _finish(outcome, done: context.tr('Answer sent'));
      case InboxActionId.approve:
        final outcome = await _confirmed(item, label, () => repo.approve(item));
        if (outcome != null && mounted) await _finish(outcome, done: context.tr('Approved'));
      case InboxActionId.resume:
        var outcome = await _confirmed(item, label, () => repo.resumeRun(item));
        if (outcome is InboxOverBudget && outcome.isRunCap && mounted) {
          // The row is idle while the person decides; it is busy only on the wire.
          final choice = await showModalBottomSheet<RunCapChoice>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => RunCapSheet(budget: outcome as InboxOverBudget),
          );
          if (choice == null || !mounted) return;
          outcome = await _confirmed(item, label, () => repo.resumeRun(item, ignoreCap: choice.ignore, raiseTo: choice.raiseTo));
        }
        if (outcome != null && mounted) await _finish(outcome, done: context.tr('Resumed'));
      case InboxActionId.retry:
        final outcome = await _confirmed(item, label, () => repo.retryRun(item));
        if (outcome != null && mounted) await _finish(outcome, done: context.tr('Retry started'));
      case InboxActionId.createPr:
        // Desktop always asks first (it pushes a branch): its preview is the confirmation.
        final outcome = await _confirmed(item, context.tr('Create a draft PR?'), () => repo.createDraftPr(item));
        if (outcome != null && mounted) await _finish(outcome, done: context.tr('Draft PR created'));
    }
  }

  /// Runs [call] with the row marked busy for exactly as long as it is on the wire.
  Future<T> _withBusy<T>(InboxItem item, Future<T> Function() call) async {
    setState(() => _busy.add(item.id));
    try {
      return await call();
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
    final inbox = ref.watch(inboxProvider);
    final items = ref.watch(visibleInboxProvider);
    final groups = groupInbox(items);
    final caps = ref.watch(mobileCapabilitiesProvider).value;
    final canReview = caps?.canMcp('specrails_deliveries', 'get') ?? false;
    final colors = context.colors;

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
          AppText('Runs and reviews that need a decision will show up here.', textAlign: TextAlign.center, style: TextStyle(color: colors.textMuted)),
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
                  onAction: (a) => _run(item, a),
                  onSnooze: (until, label) => _snooze(item, until, label),
                  onReview: item.kind == InboxKind.review && canReview
                      ? () async {
                          await Navigator.of(context).push(AppPageRoute(
                            builder: (_) => DeliveryScreen(deliveryRef: item.deliveryId, projectId: item.projectId),
                          ));
                          _refresh();
                        }
                      : null,
                  onOptions: caps != null && caps.canMcp('specrails_inbox', 'open')
                      ? () async {
                          if (await showInboxOptionsSheet(context, ref, item, caps)) _refresh();
                        }
                      : null,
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

/// One waiting thing: lamp, title, how long, why, and its one safe action.
class InboxRow extends StatelessWidget {
  final InboxItem item;
  final bool busy;
  final bool highlighted;
  final void Function(InboxAction action) onAction;
  /// [until] null marks the row Done.
  final void Function(DateTime? until, String label) onSnooze;

  /// Opens the delivery to read its changes and decide (review rows, when Desktop serves it).
  final VoidCallback? onReview;

  /// Lists what Desktop offers for this row (rows without a one-tap action).
  final VoidCallback? onOptions;
  const InboxRow({
    super.key,
    required this.item,
    required this.onAction,
    required this.onSnooze,
    this.onReview,
    this.onOptions,
    this.busy = false,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final lamp = inboxKindColor(context, item.kind);
    final headline = inboxHeadline(context, item);
    final primary = item.primary;
    return AnimatedContainer(
      key: ValueKey('inbox-row-${item.id}'),
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: highlighted ? colors.primary.withValues(alpha: .10) : colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: highlighted ? colors.primary : colors.border),
      ),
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
                Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                if (headline != null) ...[
                  const SizedBox(height: 3),
                  Text(headline, key: ValueKey('inbox-headline-${item.id}'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: colors.textMuted)),
                ],
                const SizedBox(height: 10),
                if (onReview != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: OutlinedButton.icon(
                      key: ValueKey('inbox-review-${item.id}'),
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: onReview,
                      icon: const Icon(Icons.rate_review_outlined, size: 16),
                      label: const AppText('Review changes'),
                    ),
                  ),
                if (primary != null)
                  Tooltip(
                    message: primary.enabled ? '' : context.tr('Turned off in Desktop settings (Settings ▸ MCP)'),
                    child: FilledButton.icon(
                      key: ValueKey('inbox-primary-${item.id}'),
                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: busy || !primary.enabled ? null : () => onAction(primary),
                      icon: busy
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : Icon(inboxActionIcon(primary.id), size: 16),
                      label: Text(inboxActionLabel(context, primary.id)),
                    ),
                  )
                else if (onOptions != null)
                  OutlinedButton.icon(
                    key: ValueKey('inbox-options-${item.id}'),
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: busy ? null : onOptions,
                    icon: const Icon(Icons.tune, size: 16),
                    label: const AppText('See options'),
                  )
                else
                  Row(children: [
                    Icon(Icons.computer, size: 14, color: colors.textMuted),
                    const SizedBox(width: 6),
                    AppText('Decide on Desktop', key: ValueKey('inbox-desktop-only-${item.id}'), style: TextStyle(fontSize: 12, color: colors.textMuted)),
                  ]),
              ],
            ),
          ),
          PopupMenuButton<int>(
            key: ValueKey('inbox-more-${item.id}'),
            tooltip: context.tr('More actions'),
            icon: Icon(moreIcon(context), color: colors.textMuted),
            onSelected: (v) {
              final now = DateTime.now();
              if (v == 0) {
                onSnooze(now.add(const Duration(hours: 1)), context.tr('Snoozed for 1 hour'));
              } else if (v == 1) {
                onSnooze(tomorrowMorning(now), context.tr('Snoozed until tomorrow'));
              } else {
                onSnooze(null, context.tr('Marked as done'));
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
    );
  }
}
