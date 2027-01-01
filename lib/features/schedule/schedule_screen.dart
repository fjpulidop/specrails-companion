import 'dart:async';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_orders.dart' show OrderPlace;
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../../data/schedule_models.dart';
import '../../data/schedule_providers.dart';
import '../../data/spec_providers.dart' show refreshSpecs;
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../../widgets/decision_flow.dart';
import '../cloud/order_words.dart' show orderComputer;
import '../specs/spec_chain.dart' show openChainScreen;
import '../specs/spec_screen.dart' show openSpecScreen;
import '../specs/spec_ui.dart' show OutOfReach, SpecButton;
import 'schedule_form.dart';

/// How near it is, while it is near enough to count.
String soonWords(BuildContext context, DateTime startsAt, DateTime now) {
  final minutes = (startsAt.difference(now).inSeconds / 60).ceil(), hours = minutes ~/ 60, rest = minutes % 60;
  if (minutes < 1) return context.tr('about to start');
  return hours == 0 ? context.trf('in {minutes} min', {'minutes': minutes}) : context.trf(rest == 0 ? 'in {hours} h' : 'in {hours} h {minutes} min', {'hours': hours, 'minutes': rest});
}

/// Why what is scheduled is not here, and whether trying again could bring it.
({String words, bool again}) unreadWords(BuildContext context, Object? error) {
  final answer = error is ScheduleUnread ? error.answer : null;
  if (error is ScheduleUnread && answer == null) return (words: context.tr('None of your computers can be asked now. Open Specrails on one of them.'), again: true);
  if (error is ScheduleUnread && error.isOlder) return (words: context.tr('Update Specrails on that computer to schedule from here.'), again: true);
  return (words: answer == null ? context.tr('Could not load.') : mcpFailureText(context, answer), again: true);
}

/// The Specs and the chains that start by themselves at an hour, and how last night went. One screen for every project: the night is of the computer.
class ScheduleScreen extends ConsumerStatefulWidget {
  /// The button of the menu, where this is a place of it.
  final Widget? leading;
  final void Function(String projectId, String projectName, String missionId) onOpenMission;
  const ScheduleScreen({super.key, this.leading, required this.onOpenMission});

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  Timer? _clock;
  String? _busy;

  @override
  void initState() {
    super.initState();
    // «en 43 min» goes by itself.
    _clock = Timer.periodic(const Duration(seconds: 20), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  void _open(ScheduleRow row) {
    void onMission(String mission) => widget.onOpenMission(row.projectId, row.projectName, mission);
    if (row.isChain) {
      openChainScreen(context, projectId: row.projectId, chainId: row.id, onOpenMission: onMission);
    } else {
      openSpecScreen(context, projectId: row.projectId, specId: int.parse(row.id), onOpenMission: onMission);
    }
  }

  /// Leaving something for tonight is said by its button; what starts now or is taken off is asked first, as at the computer.
  Future<void> _run(McpOffer offer, {Iterable<String> projects = const []}) async {
    if (demoGuard(context, ref) || _busy != null) return;
    setState(() => _busy = offer.id);
    try {
      final on = ref.read(schedulePlaceProvider)?.id;
      final done = await runMcpOffer(context, ref, on == null ? offer : offer.on(on), sure: const {'tonight', 'tonight_all'}.contains(offer.id));
      if (done?.ok == true) _again(projects);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _again([Iterable<String> projects = const []]) {
    if (!mounted) return;
    ref.invalidate(scheduleProvider);
    for (final project in projects.toSet()) {
      refreshSpecs(ref, project);
    }
  }

  Future<void> _form(ScheduleForm form) async {
    if (await openScheduleForm(context, form)) _again();
  }

  bool _can(McpOffer offer) => offer.needs.isEmpty && (ref.read(mobileCapabilitiesProvider).value?.canMcp(offer.tool, '${offer.args['action']}') ?? false);

  /// What can be done with one of them. Without anything to do with it, it is opened.
  Future<void> _row(ScheduleRow row, ScheduleList? list) async {
    final offers = [for (final offer in row.offers) if (_can(offer)) offer], start = list?.start;
    final canMove = start != null && offers.any((offer) => offer.id == 'now');
    if (offers.isEmpty && !canMove) return _open(row);
    final picked = await _pick(row.name, [
      (icon: row.isChain ? Icons.link : Icons.article_outlined, label: context.tr(row.isChain ? 'Open chain' : 'Open Spec'), danger: false, does: () => _open(row)),
      if (canMove) (icon: Icons.schedule, label: context.tr('Move to another time…'), danger: false, does: () => _form(ScheduleForm.move(row, start))),
      for (final offer in offers) (icon: _iconOf(offer), label: offer.label, danger: false, does: () => _run(offer, projects: [row.projectId])),
    ], under: [row.line, ?row.why, ?row.note].where((line) => line.isNotEmpty).join('\n'));
    if (mounted) picked?.call();
  }

  Future<void> _list(ScheduleList list) async {
    final start = list.start;
    final picked = await _pick(list.title, [
      if (start != null) (icon: Icons.tune, label: context.tr('Change time and limits…'), danger: false, does: () => _form(ScheduleForm.change(list, start))),
      if (start != null && list.isAhead) (icon: Icons.add, label: context.tr('Add Specs…'), danger: false, does: () => _form(ScheduleForm.add(start: start))),
      for (final offer in list.offers) if (_can(offer)) (icon: _iconOf(offer), label: offer.label, danger: false, does: () => _run(offer, projects: list.rows.map((row) => row.projectId))),
    ], under: list.counts);
    if (mounted) picked?.call();
  }

  static IconData _iconOf(McpOffer offer) => switch (offer.id) {
    'tonight' || 'tonight_all' => Icons.nightlight_outlined,
    'check' => Icons.refresh,
    'remove' => Icons.remove_circle_outline,
    _ => Icons.play_arrow_outlined,
  };

  Future<VoidCallback?> _pick(String title, List<({IconData icon, String label, bool danger, VoidCallback does})> choices, {String under = ''}) => showModalBottomSheet<VoidCallback>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.colors.background,
    builder: (ctx) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              if (under.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(under, style: TextStyle(fontSize: 14, height: 1.4, color: context.colors.textMuted))),
            ]),
          ),
          AppListSection(children: [
            for (final choice in choices) AppListTile(leading: Icon(choice.icon, color: context.colors.textMuted), title: Text(choice.label), navigates: false, onTap: () => Navigator.pop(ctx, choice.does)),
          ]),
        ]),
      ),
    ),
  );

  Widget _rows(List<ScheduleRow> rows, [ScheduleList? list]) => ScheduleBox([for (final row in rows) _RowTile(key: ValueKey('schedule-row-${row.ref}'), row: row, onTap: () => _row(row, list))]);

  Widget _acts(List<McpOffer> offers, Iterable<ScheduleRow> rows) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Wrap(spacing: 8, runSpacing: 8, children: [for (final offer in offers) SpecButton(offer.label, key: ValueKey('schedule-act-${offer.id}'), busy: _busy == offer.id, onPressed: _busy != null ? null : () => _run(offer, projects: rows.map((row) => row.projectId)))]),
  );

  List<Widget> _listOf(ScheduleList list) {
    final c = context.colors, now = DateTime.now(), startsAt = list.startsAt, isNear = list.aside.isNotEmpty && startsAt != null && startsAt.isAfter(now);
    final acts = [for (final offer in list.offers) if (_can(offer) && !list.isAhead) offer], raises = list.holdForYou && list.start != null && list.offers.any((offer) => offer.id == 'raise');
    return [
      ScheduleHeading(list.title, aside: isNear ? soonWords(context, startsAt, now) : list.isAhead ? '' : list.counts, onMore: () => _list(list), moreKey: ValueKey('schedule-more-${list.ref}')),
      _rows(list.rows, list),
      if (list.others case final others?) _under(others),
      if (list.hold case final hold? when !list.isAhead) _under(hold, color: list.holdForYou ? c.warning : null),
      if (list.where.isNotEmpty) _under(list.where),
      if (raises) Padding(padding: const EdgeInsets.only(top: 10), child: Align(alignment: AlignmentDirectional.centerStart, child: SpecButton(context.tr('Change time and limits…'), onPressed: () => _form(ScheduleForm.change(list, list.start!))))),
      if (acts.isNotEmpty) _acts(acts, list.rows),
    ];
  }

  Widget _under(String text, {Color? color}) => Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 0), child: Text(text, style: TextStyle(fontSize: 13, height: 1.4, color: color ?? context.colors.textMuted)));

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(scheduleProvider), c = context.colors, places = ref.watch(schedulePlacesProvider).value ?? const <OrderPlace>[], place = ref.watch(schedulePlaceProvider);
    // What another computer said is not of the one that they chose now.
    final isOfAnother = place != null && ref.watch(scheduleToldProvider).at != place.id, page = isOfAnother ? null : read.value;
    final Widget body;
    if (page == null) {
      final why = read.hasError && !(isOfAnother && read.isLoading) ? unreadWords(context, read.error) : null;
      body = why != null || (read.hasValue && read.value == null)
          ? ListView(padding: const EdgeInsets.fromLTRB(24, 80, 24, 24), children: [
              EmptyState(icon: Icons.cloud_off, message: why?.words ?? context.tr('Update Specrails on that computer to schedule from here.')),
              if (why?.again ?? false) Center(child: TextButton(onPressed: _again, child: Text(context.tr('Try again')))),
            ])
          : const Center(child: CircularProgressIndicator());
    } else {
      final empty = page.empty;
      body = ListView(key: const ValueKey('schedule-list'), padding: const EdgeInsets.fromLTRB(16, 4, 16, 110), children: [
        if (empty != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 90, 12, 0),
            child: Column(children: [
              Icon(Icons.nightlight_outlined, size: 40, color: c.textMuted),
              const SizedBox(height: 12),
              Text(empty.title, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c.textPrimary)),
              const SizedBox(height: 6),
              Text(empty.body, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.4, color: c.textMuted)),
            ]),
          ),
        if (page.now case final now? when now.rows.isNotEmpty) ...[ScheduleHeading(now.title, aside: now.aside), _rows(now.rows)],
        for (final list in page.lists) ..._listOf(list),
        if (page.awake case final awake?) _under(awake, color: page.awakeIsWrong ? c.warning : null),
        if (page.last case final last? when last.rows.isNotEmpty) ...[
          ScheduleHeading(last.title, aside: last.aside),
          _rows(last.rows),
          if ([for (final offer in last.offers) if (_can(offer)) offer] case final acts when acts.isNotEmpty) _acts(acts, last.rows),
        ],
      ]);
    }
    return Scaffold(
      appBar: AppNavBar(floating: true, title: const AppText('Scheduled'), leading: widget.leading, actions: const [LinkPill()]),
      body: Column(children: [
        const OutOfReach(),
        if (place != null && places.length > 1) _Computer(place, onTap: () => pickSchedulePlace(context, ref, places, place)),
        Expanded(child: RefreshIndicator(onRefresh: () => ref.refresh(scheduleProvider.future).then((_) {}, onError: (_) {}), child: ReadableWidth(child: body))),
      ]),
      floatingActionButton: page == null
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('schedule-new'),
              heroTag: null,
              shape: const StadiumBorder(),
              backgroundColor: c.primary,
              foregroundColor: c.onPrimary,
              onPressed: () => _form(const ScheduleForm.add()),
              icon: Icon(isApple(context) ? CupertinoIcons.add : Icons.add),
              label: Text(context.tr('Schedule'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
    );
  }
}

/// Whose night it is, for who has more than one computer.
class _Computer extends StatelessWidget {
  final OrderPlace place;
  final VoidCallback onTap;
  const _Computer(this.place, {required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors, name = orderComputer(context, place.name);
    return ReadableWidth(
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          button: true,
          label: '${context.tr('Where')}: $name',
          excludeSemantics: true,
          onTap: onTap,
          child: InkWell(
            key: const ValueKey('schedule-computer'),
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.computer, size: 18, color: c.textMuted),
                const SizedBox(width: 8),
                Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.textMuted))),
                const SizedBox(width: 4),
                Icon(isApple(context) ? CupertinoIcons.chevron_down : Icons.expand_more, size: isApple(context) ? 14 : 18, color: c.textMuted),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// «Esta noche, 23:30», with how near it is, or how it went.
class ScheduleHeading extends StatelessWidget {
  final String title, aside;
  final VoidCallback? onMore;
  final Key? moreKey;
  const ScheduleHeading(this.title, {super.key, this.aside = '', this.onMore, this.moreKey});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(4, onMore == null ? 24 : 14, 0, onMore == null ? 10 : 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Semantics(header: true, child: Text(title, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -.2, color: c.textPrimary))),
              if (aside.isNotEmpty) Text(aside, style: TextStyle(fontSize: 14, color: c.textMuted)),
            ],
          ),
        ),
        if (onMore != null) IconButton(key: moreKey, tooltip: context.trf('More actions for {name}', {'name': title}), onPressed: onMore, icon: Icon(isApple(context) ? CupertinoIcons.ellipsis : Icons.more_horiz, color: c.textMuted)) else const SizedBox(width: 4),
      ]),
    );
  }
}

/// Things one under the other, in one box.
class ScheduleBox extends StatelessWidget {
  final List<Widget> children;
  const ScheduleBox(this.children, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, child) in children.indexed) ...[if (i > 0) Divider(height: .5, thickness: .5, indent: 14, endIndent: 14, color: c.border), child],
      ]),
    );
  }
}

class _RowTile extends StatelessWidget {
  final ScheduleRow row;
  final VoidCallback onTap;
  const _RowTile({super.key, required this.row, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors, why = row.why, isLive = row.mark == 'working';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(row.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, height: 1.3, color: c.textPrimary)),
              const SizedBox(height: 3),
              // What it waits for says more than where it is.
              Text(why ?? row.line, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.35, color: why != null && row.forYou ? c.warning : isLive ? c.info : c.textMuted)),
            ]),
          ),
          if (row.pullRequest case final number?) Padding(padding: const EdgeInsets.only(left: 10), child: Text('PR $number', style: TextStyle(fontSize: 13.5, color: c.textMuted))),
          const SizedBox(width: 8),
          Icon(isApple(context) ? CupertinoIcons.chevron_forward : Icons.chevron_right, size: isApple(context) ? 16 : 20, color: c.textMuted.withValues(alpha: .8)),
        ]),
      ),
    );
  }
}
