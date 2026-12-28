import '../../core/localization.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../widgets/adaptive.dart';
import '../../core/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/breakpoints.dart';
import '../../data/providers.dart';
import '../analytics/analytics_tab.dart';
import 'right_panel_drawer.dart';
import 'project_live.dart';
import 'tablet_project_shell.dart';
import '../missions/missions_screen.dart';
import '../missions/header_pill.dart';
import '../../data/mission_models.dart';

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

  /// The section it opens on (0 Missions, 1 Board, 2 Analytics); a new value
  /// moves it there (Back to a section seen before).
  final int initialSection;

  /// The person moved to another section (the app's Back history records it).
  final ValueChanged<int>? onSection;

  /// A wide tablet's app shell lists the project's sections in its side menu,
  /// so the project shows no tab bar of its own.
  final bool sectionsInMenu;

  /// Only the missions list, as the first column beside an open chat (wide
  /// tablets); [current] is the mission open beside it.
  final bool listOnly;
  final String? current;

  /// Told the project's missions each time they load (newest first).
  final ValueChanged<List<Mission>>? onMissionsLoaded;
  const ProjectShell({
    super.key,
    required this.projectId,
    required this.projectName,
    this.initialMissionId,
    this.leading,
    this.onOpenMission,
    this.initialSection = 0,
    this.onSection,
    this.sectionsInMenu = false,
    this.listOnly = false,
    this.current,
    this.onMissionsLoaded,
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
      if (mounted) ref.read(projectTabProvider.notifier).set(projectSectionTabs[widget.initialSection.clamp(0, 2)]);
    });
  }

  @override
  void didUpdateWidget(covariant ProjectShell old) {
    super.didUpdateWidget(old);
    if (old.initialSection != widget.initialSection) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(projectTabProvider.notifier).set(projectSectionTabs[widget.initialSection.clamp(0, 2)]);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(projectTabProvider).clamp(0, 3);
    final selected = tab == 3
        ? 0
        : tab == 2
        ? 2
        : 1;
    void navigate(int value) {
      ref.read(projectTabProvider.notifier).set(projectSectionTabs[value]);
      widget.onSection?.call(value);
    }
    final tablet = Breakpoints.isTablet(context);
    // With nothing to list there is no panel: neither its button nor its swipe.
    final options = tablet || ref.watch(projectOptionsProvider).isNotEmpty;
    final workspace = widget.listOnly
        ? MissionsScreen(
            key: _mainMissions,
            projectId: widget.projectId,
            projectName: widget.projectName,
            listOnly: true,
            current: widget.current,
            onOpenMission: widget.onOpenMission,
            onLoaded: widget.onMissionsLoaded,
          )
        : IndexedStack(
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
              onLoaded: widget.onMissionsLoaded,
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
          onOpenMission: widget.onOpenMission,
          // "+" on the board: to the missions, where a new one opens.
          onNewMission: () {
            ref.read(newMissionRequestProvider.notifier).request(widget.projectId);
            navigate(0);
          },
        ),
        AnalyticsTab(projectId: widget.projectId),
      ],
    );
    return ProjectLive(projectId: widget.projectId, child: Scaffold(
      // Integrated, as a mission's: no bar of its own, the link's halo and
      // the project's options in one floating pill.
      appBar: AppNavBar(
        floating: true,
        title: Text(widget.projectName),
        previousTitle: context.tr('Projects'),
        leading: widget.leading,
        actions: [
          Builder(
            builder: (ctx) => MissionHeaderPill(
              key: const ValueKey('project-header-pill'),
              quotaScope: (project: widget.projectId, active: null, computer: null),
              usage: null,
              context: null,
              more: options ? () => Scaffold.of(ctx).openEndDrawer() : null,
              moreLabel: 'Project options',
            ),
          ),
        ],
      ),
      endDrawer: !options ? null : RightPanelDrawer(
        projectId: widget.projectId,
        projectName: widget.projectName,
        isTablet: tablet,
      ),
      // The project's three places as the system's bottom tab bar, under the
      // composer of a chat as in the system's own apps: on phones and narrow
      // tablets. A wide tablet lists them in its side menu instead, as the
      // iPad's own apps nest a folder's places under it.
      bottomNavigationBar: widget.sectionsInMenu || widget.listOnly ? null : ProjectSectionsBar(selected: selected, onSelect: navigate),
      body: KeyedSubtree(key: const ValueKey('workspace'), child: workspace),
    ));
  }
}

/// [projectTabProvider]'s value for each section: Missions, Board, Analytics.
const projectSectionTabs = [3, 0, 2];

/// The project's three places — Missions, Board, Analytics — as the bottom
/// tab bar of a phone, shown on the project and on its missions' chats.
class ProjectSectionsBar extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onSelect;
  const ProjectSectionsBar({super.key, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final apple = isApple(context);
    return AppTabBar(
      key: const ValueKey('project-sections'),
      index: selected,
      onSelect: (i) {
        if (i != selected) HapticFeedback.selectionClick();
        onSelect(i);
      },
      tabs: [
        AppTab(
          key: const ValueKey('section-missions'),
          icon: apple ? CupertinoIcons.chat_bubble_2 : Icons.forum_outlined,
          activeIcon: apple ? CupertinoIcons.chat_bubble_2_fill : Icons.forum,
          label: context.tr('Missions'),
        ),
        AppTab(
          key: const ValueKey('section-board'),
          icon: apple ? CupertinoIcons.square_grid_2x2 : Icons.view_kanban_outlined,
          activeIcon: apple ? CupertinoIcons.square_grid_2x2_fill : Icons.view_kanban,
          label: context.tr('Board'),
        ),
        AppTab(
          key: const ValueKey('section-analytics'),
          icon: apple ? CupertinoIcons.chart_bar : Icons.insights_outlined,
          activeIcon: apple ? CupertinoIcons.chart_bar_fill : Icons.insights,
          label: context.tr('Analytics'),
        ),
      ],
    );
  }
}
