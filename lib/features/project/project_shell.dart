import '../../core/localization.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../widgets/adaptive.dart';
import '../../core/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/breakpoints.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../analytics/analytics_tab.dart';
import 'right_panel_drawer.dart';
import 'project_live.dart';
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

  /// Hosted by the app shell: its menu button, and where a chosen mission opens.
  final Widget? leading;
  final ValueChanged<String>? onOpenMission;
  const ProjectShell({
    super.key,
    required this.projectId,
    required this.projectName,
    this.initialMissionId,
    this.leading,
    this.onOpenMission,
  });

  @override
  ConsumerState<ProjectShell> createState() => _ProjectShellState();
}

class _ProjectShellState extends ConsumerState<ProjectShell> {
  /// The mission open in the right-hand pane of a split view (wide tablets).
  String? _beside;

  /// Keeps the main missions pane's state when the split opens or closes.
  final _mainMissions = GlobalKey();


  @override
  void initState() {
    super.initState();
    // Missions is the primary workspace; legacy tab indices stay stable.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(projectTabProvider.notifier).set(3);
    });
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
              onOpenMission: widget.onOpenMission,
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
    return ProjectLive(projectId: widget.projectId, child: Scaffold(
      appBar: AppNavBar(
        title: Text(widget.projectName),
        previousTitle: context.tr('Projects'),
        leading: widget.leading,
        // Phones: the project's three views as one segmented control under the
        // title (a single navigation, no second tab bar).
        bottom: tablet
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(44),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: isApple(context)
                        ? CupertinoSlidingSegmentedControl<int>(
                            key: const ValueKey('project-sections'),
                            groupValue: selected,
                            onValueChanged: (v) {
                              if (v == null) return;
                              HapticFeedback.selectionClick();
                              navigate(v);
                            },
                            children: {
                              0: AppText('Missions', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                              1: AppText('Board', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                              2: AppText('Analytics', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                            },
                          )
                        : SegmentedButton<int>(
                            key: const ValueKey('project-sections'),
                            showSelectedIcon: false,
                            segments: [
                              ButtonSegment(value: 0, label: AppText('Missions')),
                              ButtonSegment(value: 1, label: AppText('Board')),
                              ButtonSegment(value: 2, label: AppText('Analytics')),
                            ],
                            selected: {selected},
                            onSelectionChanged: (v) => navigate(v.first),
                          ),
                  ),
                ),
              ),
        actions: [
          const LinkPill(),
          Builder(
            builder: (ctx) => IconButton(
              tooltip: context.tr('Project options'),
              icon: Icon(isApple(context) ? CupertinoIcons.ellipsis_circle : Icons.menu_open),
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
    ));
  }
}
