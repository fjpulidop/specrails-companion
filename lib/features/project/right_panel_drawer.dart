import 'project_trash_screen.dart';
import '../../data/mission_providers.dart';
import '../deliveries/deliveries_screen.dart';
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../analytics/analytics_tab.dart';
import '../jobs/job_history_screen.dart';
import 'project_settings_screen.dart';
import '../code/code_explorer_screen.dart';
import '../../widgets/swipe_back_route.dart';
import '../../widgets/adaptive.dart';

/// The swipe-in right panel — the companion's faithful echo of the desktop
/// ProjectRightSidebar, mounted as a [Scaffold.endDrawer] (free right→left
/// edge-swipe + AppBar button). Adapts to the surface:
///   - TABLET: Dashboard / Jobs / Analytics / Settings nav (Analytics lives
///     here, not as a board zone), the code explorer, plus project controls.
///   - PHONE: Specs/Rails/Analytics already live in the bottom nav, so the
///     panel surfaces only the EXTRA options (Jobs history, Settings) + the
///     code explorer + project controls. Same gesture, phone-shaped contents.
class RightPanelDrawer extends ConsumerWidget {
  final String projectId;
  final String projectName;
  final bool isTablet;
  const RightPanelDrawer({
    super.key,
    required this.projectId,
    required this.projectName,
    required this.isTablet,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paused = ref
        .watch(queueProvider(projectId))
        .maybeWhen(data: (q) => q.paused, orElse: () => false);
    return Drawer(
      backgroundColor: context.colors.surface,
      width: MediaQuery.of(context).size.width.clamp(0, 360).toDouble(),
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'PROJECT',
                    style: TextStyle(
                      color: context.colors.textMuted,
                      fontSize: 11,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    projectName,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Divider(height: 12),
            if (isTablet)
              _NavRow(
                icon: Icons.dashboard_outlined,
                label: 'Board',

                onTap: () {
                  ref.read(projectTabProvider.notifier).set(0);
                  _close(context);
                },
              ),
            if (ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_deliveries', 'list') ?? false)
              _NavRow(
                key: const ValueKey('drawer-deliveries'),
                icon: Icons.rate_review_outlined,
                label: 'Deliveries',
                onTap: () => _push(context, DeliveriesScreen(projectId: projectId, projectName: projectName)),
              ),
            _NavRow(
              icon: Icons.work_outline,
              label: 'Jobs',
              onTap: () =>
                  _push(context, JobHistoryScreen(projectId: projectId)),
            ),
            if (isTablet)
              _NavRow(
                icon: Icons.bar_chart,
                label: 'Analytics',
                onTap: () => _push(
                  context,
                  _ScreenScaffold(
                    title: 'Analytics',
                    child: AnalyticsTab(projectId: projectId),
                  ),
                ),
              ),
            _NavRow(
              icon: Icons.settings_outlined,
              label: 'Settings',
              // The project's own settings (the app's live in the menu's Settings).
              onTap: () => _push(context, ProjectSettingsScreen(projectId: projectId, projectName: projectName)),
            ),
            _NavRow(
              icon: Icons.code,
              label: context.tr('Code'),
              onTap: () =>
                  _push(context, CodeExplorerScreen(projectId: projectId)),
            ),
            if (ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_missions', 'trash') ?? false)
              _NavRow(
                key: const ValueKey('drawer-trash'),
                icon: Icons.delete_outline,
                label: 'Trash',
                onTap: () => _push(context, ProjectTrashScreen(projectId: projectId)),
              ),
            const Divider(height: 20),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: Text(
                context.tr('Project controls').toUpperCase(),
                style: TextStyle(
                  color: context.colors.textMuted,
                  fontSize: 11,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ListTile(
              leading: Icon(
                paused ? Icons.pause_circle_outline : Icons.play_circle_outline,
                color: paused ? context.colors.warning : context.colors.success,
              ),
              title: const AppText('Queue'),
              subtitle: AppText(
                paused ? 'Paused' : 'Running',
                style: TextStyle(
                  color: paused
                      ? context.colors.warning
                      : context.colors.success,
                  fontSize: 12,
                ),
              ),
              trailing: OutlinedButton(
                onPressed: () async {
                  if (demoGuard(context, ref)) return;
                  final repo = ref.read(repoProvider);
                  if (paused) {
                    await repo?.resumeQueue(projectId);
                  } else {
                    await repo?.pauseQueue(projectId);
                  }
                  ref.invalidate(queueProvider(projectId));
                },
                child: AppText(paused ? 'Resume' : 'Pause'),
              ),
            ),
            // Unpairing is app-wide: it lives in Settings, not in a project.
          ],
        ),
      ),
    );
  }

  void _close(BuildContext context) => Scaffold.of(context).closeEndDrawer();

  void _push(BuildContext context, Widget screen) {
    Scaffold.of(context).closeEndDrawer();
    Navigator.of(context).push(AppPageRoute(builder: (_) => screen));
  }

}

class _NavRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _NavRow({super.key, required this.icon, required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: context.colors.textPrimary),
    title: AppText(label),
    trailing: Icon(
      Icons.chevron_right,
      size: 18,
      color: context.colors.textMuted,
    ),
    onTap: onTap,
  );
}

/// Wraps a board zone widget (e.g. AnalyticsTab) in a Scaffold with an AppBar so
/// it can be pushed as a full screen from the panel.
class _ScreenScaffold extends StatelessWidget {
  final String title;
  final Widget child;
  const _ScreenScaffold({required this.title, required this.child});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppNavBar(floating: true, title: AppText(title), actions: const [LinkPill()]),
    body: child,
  );
}
