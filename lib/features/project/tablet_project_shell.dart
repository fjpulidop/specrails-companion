import '../board/specs_columns_board.dart';
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/breakpoints.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../board/add_spec_flow.dart';
import '../board/specs_zone.dart';
import '../jobs/job_history_screen.dart';
import '../jobs/rails_zone.dart';
import 'right_panel_drawer.dart';

/// The iPad/tablet "project selected" canvas: a persistent SPECS zone and RAILS
/// zone under one shared surface, with the desktop's right sidebar reborn as a
/// swipe-in [RightPanelDrawer] (Scaffold.endDrawer). Landscape shows the two
/// zones side-by-side with a draggable split; portrait/Split-View shows a
/// Specs|Rails segmented selector over one zone.
///
/// The live WS wiring stays in the parent ProjectShell — this widget is pure
/// presentation over the same Riverpod providers the phone uses.
class TabletProjectShell extends ConsumerStatefulWidget {
  final String projectId;
  final String projectName;
  final bool embedded;
  const TabletProjectShell({super.key, required this.projectId, required this.projectName, this.embedded = false});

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
      appBar: AppBar(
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
      return Column(children: [_layoutToggle(), Expanded(child: SpecsColumnsBoard(projectId: _pid))]);
    }
    // Both zones are visible → cross-zone drag is meaningful here.
    final zones = Row(children: [
      Expanded(flex: leftFlex, child: _specsPane(drag: true)),
      _SplitHandle(
        onDelta: (dx) => setState(() => _ratio = (_ratio + dx / totalWidth).clamp(0.3, 0.7)),
      ),
      Expanded(flex: rightFlex, child: _railsPane(drag: true)),
    ]);
    return columnsFit ? Column(children: [_layoutToggle(), Expanded(child: zones)]) : zones;
  }

  /// Wide screens choose between specs + rails and the full status board.
  bool _columns = false;
  Widget _layoutToggle() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
    child: Align(
      alignment: Alignment.centerRight,
      child: SegmentedButton<bool>(
        key: const ValueKey('board-layout'),
        segments: const [
          ButtonSegment(value: false, label: AppText('Specs and rails'), icon: Icon(Icons.view_column_outlined)),
          ButtonSegment(value: true, label: AppText('Board'), icon: Icon(Icons.view_week_outlined)),
        ],
        selected: {_columns},
        onSelectionChanged: (s) => setState(() => _columns = s.first),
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
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: AppText('Specs'), icon: Icon(Icons.assignment_outlined)),
              ButtonSegment(value: 1, label: AppText('Rails'), icon: Icon(Icons.play_circle_outline)),
            ],
            selected: {railsSelected ? 1 : 0},
            onSelectionChanged: (s) => ref.read(projectTabProvider.notifier).set(s.first),
          ),
        ),
      ),
      Expanded(child: railsSelected ? _railsPane() : _specsPane()),
    ]);
  }

  // ── Zones ──────────────────────────────────────────────────────────────────
  Widget _specsPane({bool drag = false}) {
    final tickets = ref.watch(ticketsProvider(_pid)).maybeWhen(data: (l) => l, orElse: () => const <Ticket>[]);
    final onRail = ref.watch(railsProvider(_pid)).maybeWhen(
          data: (rails) => {
            for (final r in rails)
              for (final id in (r['ticketIds'] ?? const []) as List) (id as num).toInt(),
          },
          orElse: () => const <int>{},
        );
    final pending = tickets.where((t) => t.status != 'done' && !onRail.contains(t.id)).length;
    return _ZonePane(
      title: 'Specs',
      count: pending,
      action: IconButton(
        tooltip: context.tr('Add spec'),
        icon: Icon(Icons.add_circle_outline, color: context.colors.primary),
        onPressed: () {
          if (demoGuard(context, ref)) return;
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => AddSpecFlow(projectId: _pid, projectName: widget.projectName),
          ));
        },
      ),
      child: SpecsZone(
        projectId: _pid,
        dragWrap: drag ? _specDragWrap : null,
        doneDropBucket: drag ? _statusBucket('done', 'Drop here to mark Done', Icons.check_circle_outline, context.colors.success) : null,
        todoDropBucket: drag ? _statusBucket('todo', 'Drop here to move back to To Do', Icons.undo, context.colors.info) : null,
      ),
    );
  }

  Widget _railsPane({bool drag = false}) {
    final running = ref.watch(railsProvider(_pid)).maybeWhen(
          data: (rails) => rails.where((r) => (r['status'] ?? r['state']) == 'running' || r['jobId'] != null).length,
          orElse: () => 0,
        );
    return _ZonePane(
      title: 'Rails',
      count: running,
      countActive: running > 0,
      action: IconButton(
        tooltip: context.tr('Execution history'),
        icon: Icon(Icons.history, color: context.colors.textMuted),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => JobHistoryScreen(projectId: _pid)),
        ),
      ),
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(railsProvider(_pid));
          ref.invalidate(queueProvider(_pid));
          ref.invalidate(jobsProvider(_pid));
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [RailsZone(projectId: _pid, showInlineHeader: false, railDropWrap: drag ? _railDropWrap : null)],
        ),
      ),
    );
  }

  // ── Drag-and-drop layer (wide tablet only) ──────────────────────────────────

  /// Wrap a spec tile so a long-press lifts it (long-press, not plain drag, so
  /// the list still scrolls on touch). Ghost follows the finger across panes.
  Widget _specDragWrap(BuildContext context, Ticket t, Widget child) {
    return LongPressDraggable<int>(
      data: t.id,
      delay: const Duration(milliseconds: 180),
      onDragStarted: () => HapticFeedback.mediumImpact(),
      feedback: _DragGhost(label: '#${t.id} · ${t.title}'),
      childWhenDragging: Opacity(opacity: 0.35, child: child),
      child: child,
    );
  }

  /// Wrap a rail tile as a drop target. Accepts a spec unless the rail is running
  /// or already holds it; highlights primary (accept) or red (reject-on-running).
  Widget _railDropWrap(BuildContext context, int railIndex, Map<String, dynamic> rail, Widget child) {
    final running = (rail['status'] ?? rail['state']) == 'running' || rail['jobId'] != null;
    final ids = railTicketIds(rail);
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) => !running && !ids.contains(d.data),
      onAcceptWithDetails: (d) => _dropOnRail(railIndex, d.data),
      builder: (ctx, candidate, rejected) {
        final ok = candidate.isNotEmpty;
        final bad = rejected.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: ok
                ? context.colors.primary.withValues(alpha: 0.10)
                : (bad ? context.colors.danger.withValues(alpha: 0.10) : Colors.transparent),
          ),
          child: child,
        );
      },
    );
  }

  Future<void> _dropOnRail(int railIndex, int ticketId) async {
    if (demoGuard(context, ref)) return;
    HapticFeedback.selectionClick();
    final rails = ref.read(railsProvider(_pid)).asData?.value ?? const <Map<String, dynamic>>[];
    if (railIndex >= rails.length) return;
    final ok = await assignTicketToRail(ref, pid: _pid, target: railIndex, ticketId: ticketId, rails: rails);
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.trf('Moved #{id} to {rail}', {'id': ticketId, 'rail': railLabel(rails[railIndex], railIndex)}))),
      );
    }
  }

  /// A drop bucket pinned in a spec list that flips a dragged spec's status.
  Widget _statusBucket(String targetStatus, String label, IconData icon, Color color) {
    return DragTarget<int>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (d) async {
        if (demoGuard(context, ref)) return;
        HapticFeedback.selectionClick();
        await ref.read(repoProvider)?.patchTicket(_pid, d.data, status: targetStatus);
        ref.invalidate(ticketsProvider(_pid));
      },
      builder: (ctx, candidate, rejected) {
        final hot = candidate.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 16),
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: hot ? color.withValues(alpha: 0.16) : context.colors.surfaceAlt.withValues(alpha: 0.35),
            border: Border.all(color: hot ? color : Colors.transparent, width: 1.5),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 18, color: hot ? color : context.colors.textMuted),
            const SizedBox(width: 8),
            AppText(label, style: TextStyle(color: hot ? color : context.colors.textMuted, fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
        );
      },
    );
  }
}

/// The feedback widget that follows the finger during a spec drag.
class _DragGhost extends StatelessWidget {
  final String label;
  const _DragGhost({required this.label});
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: Transform.scale(
          scale: 1.04,
          child: Opacity(
            opacity: 0.92,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 280),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: context.colors.surfaceAlt,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.colors.primary.withValues(alpha: 0.5)),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 16, offset: const Offset(0, 6))],
              ),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      );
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
