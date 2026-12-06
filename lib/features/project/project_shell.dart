import '../../core/localization.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/breakpoints.dart';
import '../../data/connection_manager.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../core/theme_preference.dart';
import '../analytics/analytics_tab.dart';
import 'right_panel_drawer.dart';
import 'tablet_project_shell.dart';
import '../missions/missions_screen.dart';

/// Per-project container: subscribes the live WS link to this project's topics
/// and invalidates the relevant data providers as events arrive, so every tab
/// stays fresh without polling.
/// Width from which two missions show side by side.
const splitMissionsWidth = 1200.0;

class ProjectShell extends ConsumerStatefulWidget {
  final String projectId;
  final String projectName;

  /// Opens on this mission (from the cross-project Missions list).
  final String? initialMissionId;
  const ProjectShell({
    super.key,
    required this.projectId,
    required this.projectName,
    this.initialMissionId,
  });

  @override
  ConsumerState<ProjectShell> createState() => _ProjectShellState();
}

class _ProjectShellState extends ConsumerState<ProjectShell> {
  /// The mission open in the right-hand pane of a split view (wide tablets).
  String? _beside;

  /// Keeps the main missions pane's state when the split opens or closes.
  final _mainMissions = GlobalKey();

  StreamSubscription? _sub;
  double _navigationDrag = 0;
  StreamSubscription? _linkSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(projectTabProvider.notifier)
          .set(
            3,
          ); // Missions is the primary workspace; legacy tab indices stay stable
      _wireLiveUpdates();
    });
  }

  @override
  void didUpdateWidget(ProjectShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) {
      _sub?.cancel();
      _linkSub?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(projectTabProvider.notifier).set(3);
        _wireLiveUpdates();
      });
    }
  }

  void _wireLiveUpdates() {
    final mgr = ref.read(connectionManagerProvider);
    if (mgr == null) return;
    mgr.subscribe(
      {widget.projectId},
      {
        'queue',
        'tickets',
        'rails',
        'phase',
        'spending',
        'activity',
        'alerts',
        'chat',
        'missions',
      },
    );
    // Re-fetch this project's snapshot on the (re)connect edge — the data
    // fetched at mount can fail before the gateway is reachable after a restart,
    // and the WS only delivers DELTAS, not a fresh snapshot.
    LinkState lastLink = mgr.currentLink;
    _linkSub = mgr.linkState.listen((s) {
      if (s == LinkState.online && lastLink != LinkState.online) {
        ref.invalidate(ticketsProvider(widget.projectId));
        ref.invalidate(railsProvider(widget.projectId));
        ref.invalidate(queueProvider(widget.projectId));
        ref.invalidate(jobsProvider(widget.projectId));
      }
      lastLink = s;
    });
    _sub = mgr.messages.listen((m) {
      final pid = m['projectId'];
      final type = (m['type'] ?? '').toString();
      // FROZEN: hub.* WS types — desktop gateway v1 wire contract
      if (pid != null && pid != widget.projectId && !type.startsWith('hub.')) {
        return;
      }
      if (type == 'queue') {
        ref.invalidate(queueProvider(widget.projectId));
        ref.invalidate(jobsProvider(widget.projectId));
      } else if (type.startsWith('ticket_')) {
        ref.invalidate(ticketsProvider(widget.projectId));
      } else if (type.startsWith('rail.')) {
        ref.invalidate(railsProvider(widget.projectId));
        ref.invalidate(jobsProvider(widget.projectId));
        // Finished/failed notifications: jobOutcomeAnnouncerProvider (every project).
      } else if (type.startsWith('loop.run_')) {
        // rails-as-loops: a rail running a Loop reports via loop.run_* (no jobId,
        // mapped onto the 'rails' topic). Refresh rails/jobs the same as rail.*.
        ref.invalidate(railsProvider(widget.projectId));
        ref.invalidate(jobsProvider(widget.projectId));
      } else if (type == 'spending.invalidated') {
        ref.invalidate(spendingProvider); // whole family (all engine filters)
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _linkSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(projectTabProvider).clamp(0, 3);
    final selected = tab == 3
        ? 0
        : tab == 2
        ? 2
        : 1;
    void navigate(int value) =>
        ref.read(projectTabProvider.notifier).set(const [3, 0, 2][value]);
    final tablet = Breakpoints.isTablet(context);
    final workspace = IndexedStack(
      index: selected,
      children: [
        LayoutBuilder(
          builder: (context, size) {
            // Two missions side by side where there is room for both.
            final roomForTwo = size.maxWidth >= splitMissionsWidth;
            final main = MissionsScreen(
              key: _mainMissions,
              projectId: widget.projectId,
              projectName: widget.projectName,
              initialMissionId: widget.initialMissionId,
              onOpenBeside: roomForTwo ? (id) => setState(() => _beside = id) : null,
            );
            final beside = _beside;
            if (!roomForTwo || beside == null) return main;
            return Row(children: [
              Expanded(child: main),
              const VerticalDivider(width: 1),
              Expanded(
                child: MissionsScreen(
                  key: ValueKey('beside-$beside'),
                  projectId: widget.projectId,
                  projectName: widget.projectName,
                  initialMissionId: beside,
                  detailOnly: true,
                  onClose: () => setState(() => _beside = null),
                ),
              ),
            ]);
          },
        ),
        TabletProjectShell(
          projectId: widget.projectId,
          projectName: widget.projectName,
          embedded: true,
        ),
        AnalyticsTab(projectId: widget.projectId),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.projectName),
        actions: [
          const LinkPill(),
          const ThemeToggle(),
          Builder(
            builder: (ctx) => IconButton(
              tooltip: context.tr('Project options'),
              icon: const Icon(Icons.menu_open),
              onPressed: () => Scaffold.of(ctx).openEndDrawer(),
            ),
          ),
        ],
      ),
      endDrawer: RightPanelDrawer(
        projectId: widget.projectId,
        projectName: widget.projectName,
        isTablet: tablet,
      ),
      body: Row(
        children: [
          if (tablet)
            NavigationRail(
              selectedIndex: selected,
              onDestinationSelected: navigate,
              labelType: NavigationRailLabelType.all,
              destinations: [
                NavigationRailDestination(
                  icon: Icon(Icons.chat_bubble_outline),
                  label: AppText('Missions'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.view_kanban_outlined),
                  label: AppText('Board'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.insights_outlined),
                  label: AppText('Analytics'),
                ),
              ],
            ),
          if (tablet) const VerticalDivider(width: 1),
          Expanded(key: const ValueKey('workspace'), child: workspace),
        ],
      ),
      bottomNavigationBar: tablet
          ? null
          : GestureDetector(
              onHorizontalDragStart: (_) => _navigationDrag = 0,
              onHorizontalDragUpdate: (d) =>
                  _navigationDrag += d.primaryDelta ?? 0,
              onHorizontalDragEnd: (_) {
                if (_navigationDrag.abs() > 45) {
                  navigate(
                    (selected + (_navigationDrag < 0 ? 1 : -1)).clamp(0, 2),
                  );
                }
              },
              child: NavigationBar(
                selectedIndex: selected,
                onDestinationSelected: navigate,
                destinations: [
                  NavigationDestination(
                    icon: Icon(Icons.chat_bubble_outline),
                    selectedIcon: Icon(Icons.chat_bubble),
                    label: context.tr('Missions'),
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.view_kanban_outlined),
                    selectedIcon: Icon(Icons.view_kanban),
                    label: context.tr('Board'),
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.insights_outlined),
                    label: context.tr('Analytics'),
                  ),
                ],
              ),
            ),
    );
  }
}
