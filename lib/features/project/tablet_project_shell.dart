import '../board/specs_columns_board.dart';
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import '../../widgets/adaptive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/breakpoints.dart';
import '../../core/theme.dart';
import '../../data/mission_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/common.dart';
import '../specs/spec_rails_list.dart';
import '../specs/spec_screen.dart';
import '../board/specs_zone.dart';
import 'right_panel_drawer.dart';

/// The project's board: a SPECS zone (the cards by where their Spec stands)
/// and a RAILS zone (the Specs the agent builds alone, and the chains) under
/// one shared surface, with the project's options in a swipe-in
/// [RightPanelDrawer] (Scaffold.endDrawer). Wide screens show the two zones
/// side-by-side with a draggable split; narrow ones a Specs|Rails selector
/// over one zone.
///
/// The live WS wiring stays in the parent ProjectShell — this widget is pure
/// presentation over the same Riverpod providers the phone uses.
class TabletProjectShell extends ConsumerStatefulWidget {
  final String projectId;
  final String projectName;
  final bool embedded;
  /// Opens a mission (the one a Spec is defined or built in).
  final ValueChanged<String>? onOpenMission;

  /// "+": a new mission (an Intent is defined in a mission).
  final VoidCallback? onNewMission;
  const TabletProjectShell({super.key, required this.projectId, required this.projectName, this.embedded = false, this.onOpenMission, this.onNewMission});

  @override
  ConsumerState<TabletProjectShell> createState() => _TabletProjectShellState();
}

class _TabletProjectShellState extends ConsumerState<TabletProjectShell> {
  // Split ratio of the SPECS pane (landscape). Ephemeral UI state — no need to
  // persist or globalise.
  double _ratio = 0.5;

  String get _pid => widget.projectId;

  @override
  Widget build(BuildContext context) {
    final canvas = SafeArea(child: LayoutBuilder(builder: (context, constraints) =>
      constraints.maxWidth >= Breakpoints.specsRailsSideBySide ? _wide(constraints.maxWidth) : _narrow()));
    if (widget.embedded) return canvas;
    return Scaffold(
      appBar: AppNavBar(floating: true, 
        title: Text(widget.projectName),
        actions: [
          const LinkPill(),
          Builder(
            builder: (ctx) => IconButton(
              tooltip: context.tr('Project options'),
              icon: const Icon(Icons.menu_open),
              onPressed: () => Scaffold.of(ctx).openEndDrawer(),
            ),
          ),
        ],
      ),
      endDrawer: RightPanelDrawer(projectId: _pid, projectName: widget.projectName, isTablet: true),
      body: canvas,
    );
  }

  // ── Landscape: SPECS | handle | RAILS ──────────────────────────────────────
  Widget _wide(double totalWidth) {
    final leftFlex = (_ratio * 1000).round();
    final rightFlex = ((1 - _ratio) * 1000).round();
    final columnsFit = totalWidth >= specsColumnsWidth;
    if (columnsFit && _columns) {
      return Column(children: [_layoutToggle(), Expanded(child: SpecsColumnsBoard(projectId: _pid, onOpenMission: widget.onOpenMission))]);
    }
    final zones = Row(children: [
      Expanded(flex: leftFlex, child: _specsPane()),
      _SplitHandle(
        onDelta: (dx) => setState(() => _ratio = (_ratio + dx / totalWidth).clamp(0.3, 0.7)),
      ),
      Expanded(flex: rightFlex, child: _railsPane()),
    ]);
    return columnsFit ? Column(children: [_layoutToggle(), Expanded(child: zones)]) : zones;
  }

  /// Wide screens choose between specs + rails and the full status board.
  bool _columns = false;
  Widget _layoutToggle() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
    child: Align(
      alignment: Alignment.centerRight,
      child: AppSegmented<bool>(
        key: const ValueKey('board-layout'),
        segments: {false: context.tr('Specs and rails'), true: context.tr('Board')},
        value: _columns,
        onChanged: (v) => setState(() => _columns = v),
      ),
    ),
  );

  // ── Portrait / Split View: segmented Specs|Rails over one zone ─────────────
  Widget _narrow() {
    final raw = ref.watch(projectTabProvider);
    final railsSelected = raw >= 1; // clamp 2 (Analytics, retired here) → Rails
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: SizedBox(
          width: double.infinity,
          child: AppSegmented<int>(
            key: const ValueKey('board-specs-rails'),
            segments: {0: context.tr('Specs'), 1: context.tr('Rails')},
            value: railsSelected ? 1 : 0,
            onChanged: (v) => ref.read(projectTabProvider.notifier).set(v),
          ),
        ),
      ),
      Expanded(child: railsSelected ? _railsPane() : _specsPane()),
    ]);
  }

  /// The Specs the agent builds with nobody present.
  Widget _railsPane() {
    final rails = ref.watch(specRailsProvider(_pid)).value;
    return _ZonePane(
      title: 'Rails',
      // How many are active, as the tab of the list says; lit while one of them works.
      count: activeRails(ref, _pid) ?? 0,
      countActive: (rails?.working ?? 0) > 0,
      action: const SizedBox(height: 48),
      child: RefreshIndicator(
        onRefresh: () async => refreshSpecs(ref, _pid),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            SpecRailsList(projectId: _pid, onOpenMission: widget.onOpenMission, onOpen: (rail) => openSpecScreen(context, projectId: _pid, specId: rail.id, onOpenMission: widget.onOpenMission)),
          ],
        ),
      ),
    );
  }

  // ── Zones ──────────────────────────────────────────────────────────────────
  Widget _specsPane() {
    final tickets = ref.watch(ticketsProvider(_pid)).maybeWhen(data: (l) => l, orElse: () => const <Ticket>[]);
    final summaries = ref.watch(specSummariesProvider(_pid)).value ?? const <int, SpecSummary>{};
    return _ZonePane(
      title: 'Specs',
      count: tickets.where((t) => !specIsOver(cardSpecState(t.status, summaries[t.id]))).length,
      // An Intent is defined in a mission: "+" opens a new one.
      action: !ref.watch(startsMissionsProvider) ? const SizedBox(height: 48) : IconButton(
        key: const ValueKey('board-new-mission'),
        tooltip: context.tr('New mission'),
        icon: Icon(Icons.add_circle_outline, color: context.colors.primary),
        onPressed: widget.onNewMission == null
            ? null
            : () {
                if (demoGuard(context, ref)) return;
                widget.onNewMission!();
              },
      ),
      child: SpecsZone(projectId: _pid, onOpenMission: widget.onOpenMission),
    );
  }
}

/// A board zone: a sticky header (title + count + action) over a body.
class _ZonePane extends StatelessWidget {
  final String title;
  final int count;
  final bool countActive;
  final Widget action;
  final Widget child;
  const _ZonePane({
    required this.title,
    required this.count,
    required this.action,
    required this.child,
    this.countActive = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
        child: Row(children: [
          Text(context.tr(title).toUpperCase(), style: TextStyle(color: context.colors.textMuted, fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            decoration: BoxDecoration(
              color: (countActive ? context.colors.info : context.colors.primary).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text('$count', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: countActive ? context.colors.info : context.colors.primary)),
          ),
          const Spacer(),
          action,
        ]),
      ),
      const Divider(height: 1),
      Expanded(child: child),
    ]);
  }
}

/// Draggable vertical divider between the two zones (landscape).
class _SplitHandle extends StatelessWidget {
  final void Function(double dx) onDelta;
  const _SplitHandle({required this.onDelta});
  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (d) => onDelta(d.delta.dx),
        child: SizedBox(
          width: 14,
          child: Center(
            child: Container(
              width: 3,
              decoration: BoxDecoration(
                color: context.colors.surfaceAlt,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
