import 'inbox_options_sheet.dart';
import '../../data/mission_providers.dart';
import 'package:flutter/material.dart';
import '../../widgets/decision_flow.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/notice_address.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_door.dart' show CloudNews;
import '../../data/cloud/cloud_news.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/inbox_models.dart';
import '../../data/mcp_client.dart';
import '../../data/inbox_providers.dart';
import '../../data/providers.dart';
import '../../data/schedule_providers.dart' show schedulesProvider;
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../cloud/cloud_notice.dart';
import '../cloud/order_status.dart';
import '../schedule/schedule_screen.dart';
import '../specs/intent_card_parts.dart' show bringIntoView;
import '../specs/spec_chain.dart' show openChainScreen;
import '../specs/spec_screen.dart';
import '../today/spend_limits_screen.dart';
import 'inbox_format.dart';
import 'news_format.dart';
import 'what_waits_in_view.dart';

/// The decision surface: everything across projects that waits for the person,
/// grouped by project, newest first. A row opens what it is about (its Spec,
/// its mission); its options are the moves Desktop offers, each run as its own
/// call. What the phone cannot do stays on Desktop.
///
/// Read from the cloud, under it is what happened in the last day and waits for
/// nobody: a Spec that is ready, an agent that answered.
class InboxScreen extends ConsumerStatefulWidget {
  /// Opens a mission of a project (the app shell's navigation).
  final void Function(String projectId, String projectName, String missionId)? onOpenMission;

  /// What starts by itself at an hour, and what it waits for.
  final VoidCallback? onOpenSchedule;
  const InboxScreen({super.key, this.onOpenMission, this.onOpenSchedule});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  final _busy = <String>{};
  final _keys = <String, GlobalKey>{};
  String? _flash;

  /// What happened and the person had not seen when they came. Being here they see it, and it is still marked until they go.
  final _marks = <String>{};
  late final AppLifecycleListener _visit;

  @override
  void initState() {
    super.initState();
    _visit = AppLifecycleListener(onHide: () => setState(_marks.clear));
  }

  @override
  void dispose() {
    _visit.dispose();
    super.dispose();
  }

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
    if (ctx != null) bringIntoView(ctx);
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

  /// What the row is about: its Spec, its mission, or its options. A plan is agreed to on its own screen, and there is
  /// also what can be asked for of a chain read from the cloud, which has no options.
  Future<void> _open(InboxItem item) async {
    final go = _go(item);
    // What nobody builds is gone on with from its options: its Spec only says who had it.
    if (item.kind == InboxKind.abandoned && !ref.read(onlyReadsProvider)) return _options(item);
    // What a night waits for is done where the whole night is.
    if (isOfSchedule(item) && ref.read(schedulesProvider)) {
      if (widget.onOpenSchedule case final open?) return open();
      await pushScreen(context, (_) => ScheduleScreen(onOpenMission: (project, name, mission) => widget.onOpenMission?.call(project, name, mission)));
      return;
    }
    final spec = item.specId;
    if (spec != null && item.kind != InboxKind.chain) return go.spec!(spec);
    if (item.chainId case final chain? when const {InboxKind.intent, InboxKind.start, InboxKind.finished}.contains(item.kind) || ref.read(onlyReadsProvider)) return openChainScreen(context, projectId: item.projectId, chainId: chain, onOpenMission: go.mission);
    final mission = item.mission;
    if (mission != null && go.mission != null) return go.mission!(mission);
    await _options(item);
  }

  void _openNews(CloudNews one) {
    setState(() => _marks.remove(one.key));
    final NoticeAddress(:place, :project, :id) = one.where;
    final onOpenMission = widget.onOpenMission == null ? null : (String mission) => widget.onOpenMission!(project, one.projectName, mission);
    switch (place) {
      case NoticePlace.mission:
        onOpenMission?.call(id);
      case NoticePlace.chain:
        openChainScreen(context, projectId: project, chainId: id, onOpenMission: onOpenMission);
      default:
        openSpecScreen(context, projectId: project, specId: int.parse(id), onOpenMission: onOpenMission);
    }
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
    final happened = [for (final one in ref.watch(cloudNewsProvider) ?? const <CloudNews>[]) if (!one.waits) one];
    _marks
      ..addAll(ref.read(cloudNewsProvider.notifier).takeCounted())
      ..addAll([for (final one in happened) if (!one.seen) one.key]);
    final caps = ref.watch(mobileCapabilitiesProvider).value;
    // With nothing to choose from here, a row only leads to what it is about.
    final onlyReads = ref.watch(onlyReadsProvider);
    final canOpen = (caps?.canMcp('specrails_inbox', 'open') ?? false) && !onlyReads;
    final snoozes = ref.watch(offersProvider((tool: 'specrails_inbox', action: 'snooze')));
    final colors = context.colors;

    /// The one-tap move of a row: Desktop's recommendation, when the phone may run it as it is.
    McpOffer? quick(InboxItem item) {
      final offer = item.primary;
      // Nobody agrees to an Intent from here, where they have not read it, nor merges a plan: that is done where all of it is. An engine is put right on its computer.
      if (offer == null || caps == null || isDoneOnItsScreen(item) || isOfSchedule(item) || item.engine != null) return null;
      return inboxOfferUse(offer, served: caps.canMcp(offer.tool, '${offer.args['action'] ?? ''}')) == InboxOfferUse.run ? offerReadHere(context, ref, offer) : null;
    }

    /// Which computer has it: from here that one may be asked, which its own screen offers.
    String? held(InboxItem item) {
      final spec = item.specId, chain = item.chainId;
      if (spec == null && chain == null) return null;
      final about = spec != null ? specItem(item.projectId, spec) : chainItem(item.projectId, chain!);
      // With what waits to be told, its own words say both.
      final where = item.elsewhere && item.waits == null && onlyReads && item.why != null ? heldWords(context, ref, about, item.why!) : null;
      if (item.engine == null) return where;
      return engineWords(context, item, computer: onlyReads ? ref.watch(orderAboutProvider(about)).value?.at?.name : ref.watch(desktopProvider)?.hubName, where: where);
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
          AppText('Could not load what needs you', style: TextStyle(color: colors.textMuted)),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh), label: const AppText('Retry')),
        ]),
      ]);
    } else if (items.isEmpty && happened.isEmpty) {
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
          if (items.isEmpty)
            Padding(
              key: const ValueKey('inbox-nobody-waits'),
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 18),
              child: Column(children: [
                Icon(Icons.check_circle_outline, size: 48, color: colors.success),
                const SizedBox(height: 12),
                const AppText('No agent is waiting for you', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              ]),
            ),
          for (final group in groups) ...[
            _GroupHeader(group.projectName, count: group.items.length, key: ValueKey('inbox-group-${group.projectId}')),
            for (final item in group.items)
              KeyedSubtree(
                key: _keyFor(item.id),
                child: SaysWhatWaits.row(item, child: InboxRow(
                  item: item,
                  busy: _busy.contains(item.id),
                  highlighted: _flash == item.id,
                  primary: quick(item),
                  onPrimary: (offer) => _run(item, offer),
                  onOpen: () => _open(item),
                  onSnooze: snoozes ? (until, label) => _snooze(item, until, label) : null,
                  onOptions: canOpen && !isDoneOnItsScreen(item) && !isOfSchedule(item) && item.engine == null ? () => _options(item) : null,
                  headline: held(item),
                  leads: onlyReads || isDoneOnItsScreen(item) || isOfSchedule(item),
                  // Nobody asks a computer for that yes, nor for those answers. Its screen says how else.
                  leadsTo: ref.watch(specsOnlyReadProvider) && item.kind == InboxKind.intent ? 'It is answered on a computer' : null,
                )),
              ),
          ],
          if (happened.isNotEmpty) ...[
            _GroupHeader(context.tr('What happened'), count: happened.length, key: const ValueKey('inbox-happened')),
            for (final one in happened)
              SaysWhatWaits(
                key: ValueKey(one.key),
                names: (other) => other.key == one.key,
                child: NewsRow(one, isMarked: _marks.contains(one.key), onOpen: () => _openNews(one)),
              ),
          ],
        ],
      );
    }
    return SaysWhatWaits(
      counts: (_) => true,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: body),
        ),
      ),
    );
  }
}

/// The name of a group and how many it has: a project, or what happened.
class _GroupHeader extends StatelessWidget {
  final String name;
  final int count;
  const _GroupHeader(this.name, {super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    final muted = context.colors.textMuted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 2),
      child: Row(children: [
        Expanded(child: Text(name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .4, color: muted))),
        Text('$count', style: TextStyle(fontSize: 12, color: muted)),
      ]),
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
          const Expanded(child: AppText('Disconnected · showing the last received state.', style: TextStyle(fontSize: 12))),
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

  /// What can be done is in the screen that it opens. [leadsTo]: where it is done, when it is not there either.
  final bool leads;
  final String? leadsTo;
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
    this.leadsTo,
    this.busy = false,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final headline = this.headline ?? inboxHeadline(context, item);
    // What waits and which computer has it: neither of the two is left out. Nor what an engine needs, or said.
    final isWhole = item.waits != null || item.kind == InboxKind.abandoned || item.engine != null;
    final move = primary, opens = leads && leadsTo == null ? inboxOpens(context, item) : null;
    return _RowCard(
      id: item.id,
      icon: inboxKindIcon(item.kind),
      color: inboxKindColor(context, item.kind),
      what: inboxKindLabel(context, item),
      at: item.at,
      title: inboxTitle(context, item),
      isHighlighted: highlighted,
      onOpen: busy ? null : onOpen,
      more: [
        if (headline != null) ...[
          const SizedBox(height: 3),
          Text(headline, key: ValueKey('inbox-headline-${item.id}'), maxLines: isWhole ? null : 3, overflow: isWhole ? null : TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: colors.textMuted)),
        ],
        // An engine is put right on its computer: there is nothing to press for it here.
        if (item.engine == null) const SizedBox(height: 10),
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
          else if (move == null && item.engine == null)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(opens != null ? Icons.arrow_forward : Icons.computer, size: 14, color: colors.textMuted),
              const SizedBox(width: 6),
              Flexible(child: Text(opens ?? context.tr(leadsTo ?? 'Decide on Desktop'), key: ValueKey('inbox-desktop-only-${item.id}'), style: TextStyle(fontSize: 12, color: colors.textMuted))),
            ]),
        ]),
      ],
      side: switch (onSnooze) {
        null => null,
        final snooze => PopupMenuButton<int>(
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
      },
    );
  }
}

/// Something that happened, and waits for nobody.
class NewsRow extends StatelessWidget {
  final CloudNews one;

  /// The person had not seen it when they came.
  final bool isMarked;
  final VoidCallback? onOpen;
  const NewsRow(this.one, {super.key, this.isMarked = false, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _RowCard(
      id: one.key,
      icon: newsIcon(one),
      color: newsColor(context, one),
      what: newsWords(context, one),
      at: one.at,
      title: newsTitle(context, one),
      onOpen: onOpen,
      more: [
        const SizedBox(height: 3),
        Text(one.projectName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: colors.textMuted)),
      ],
      side: !isMarked
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Semantics(
                label: context.tr('Not seen yet'),
                child: Container(key: ValueKey('inbox-mark-${one.key}'), width: 8, height: 8, decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle)),
              ),
            ),
    );
  }
}

/// The card of a row: its lamp, what it is and since when, its title, and under it what each kind of row has to add.
class _RowCard extends StatelessWidget {
  final String id;
  final IconData icon;
  final Color color;
  final String what, title;
  final DateTime? at;
  final List<Widget> more;
  final Widget? side;
  final bool isHighlighted;
  final VoidCallback? onOpen;
  const _RowCard({required this.id, required this.icon, required this.color, required this.what, required this.at, required this.title, required this.more, this.side, this.isHighlighted = false, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnimatedContainer(
      key: ValueKey('inbox-row-$id'),
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: isHighlighted ? colors.primary.withValues(alpha: .10) : colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isHighlighted ? colors.primary : colors.border),
      ),
      child: InkWell(
        key: ValueKey('inbox-open-$id'),
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3, right: 10),
                child: Icon(icon, key: ValueKey('inbox-lamp-$id'), size: 18, color: color),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The words are the app's own: with large letters they take the lines they need.
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: what, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
                        if (at case final at?) TextSpan(text: ' · ${inboxAge(context, at)}', style: TextStyle(color: colors.textMuted)),
                      ]),
                      style: const TextStyle(fontSize: 11),
                    ),
                    const SizedBox(height: 3),
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    ...more,
                  ],
                ),
              ),
              ?side,
            ],
          ),
        ),
      ),
    );
  }
}
