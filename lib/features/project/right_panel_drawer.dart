import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../analytics/analytics_tab.dart';
import '../jobs/job_history_screen.dart';
import '../settings/settings_screen.dart';

/// The swipe-in right panel — the companion's faithful echo of the desktop
/// ProjectRightSidebar, mounted as a [Scaffold.endDrawer] (free right→left
/// edge-swipe + AppBar button). Adapts to the surface:
///   - TABLET: Dashboard / Jobs / Analytics / Settings nav (Analytics lives
///     here, not as a board zone), the locked rows, plus project controls.
///   - PHONE: Specs/Rails/Analytics already live in the bottom nav, so the
///     panel surfaces only the EXTRA options (Jobs history, Settings) + the
///     locked rows + project controls. Same gesture, phone-shaped contents.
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
    final paused = ref.watch(queueProvider(projectId)).maybeWhen(data: (q) => q.paused, orElse: () => false);
    final demo = ref.watch(demoModeProvider);
    return Drawer(
      backgroundColor: AppColors.surface,
      width: MediaQuery.of(context).size.width.clamp(0, 360).toDouble(),
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('PROJECT', style: TextStyle(color: AppColors.textMuted, fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(projectName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            const Divider(height: 12),
            if (isTablet)
              _NavRow(
                icon: Icons.dashboard_outlined,
                label: 'Dashboard',
                trailing: const Text('here', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                onTap: () => _close(context),
              ),
            _NavRow(
              icon: Icons.work_outline,
              label: 'Jobs',
              onTap: () => _push(context, JobHistoryScreen(projectId: projectId)),
            ),
            if (isTablet)
              _NavRow(
                icon: Icons.bar_chart,
                label: 'Analytics',
                onTap: () => _push(context, _ScreenScaffold(title: 'Analytics', child: AnalyticsTab(projectId: projectId))),
              ),
            _NavRow(
              icon: Icons.settings_outlined,
              label: 'Settings',
              onTap: () => _push(context, const SettingsScreen()),
            ),
            // Desktop-only sidebar sections with no /v1 gateway route — shown
            // disabled-with-lock for faithful parity (honest, not hidden).
            const _LockedRow(icon: Icons.smart_toy_outlined, label: 'Agents'),
            const _LockedRow(icon: Icons.code, label: 'Code'),
            const _LockedRow(icon: Icons.extension_outlined, label: 'Integrations'),
            const Divider(height: 20),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: Text('PROJECT CONTROLS', style: TextStyle(color: AppColors.textMuted, fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
            ),
            ListTile(
              leading: Icon(paused ? Icons.pause_circle_outline : Icons.play_circle_outline, color: paused ? AppColors.warning : AppColors.success),
              title: const Text('Queue'),
              subtitle: Text(paused ? 'Paused' : 'Running', style: TextStyle(color: paused ? AppColors.warning : AppColors.success, fontSize: 12)),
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
                child: Text(paused ? 'Resume' : 'Pause'),
              ),
            ),
            if (!demo)
              ListTile(
                leading: const Icon(Icons.link_off, color: AppColors.danger),
                title: const Text('Unpair this Desktop', style: TextStyle(color: AppColors.danger)),
                onTap: () => _unpair(context, ref),
              ),
          ],
        ),
      ),
    );
  }

  void _close(BuildContext context) => Scaffold.of(context).closeEndDrawer();

  void _push(BuildContext context, Widget screen) {
    Scaffold.of(context).closeEndDrawer();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  Future<void> _unpair(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Unpair?'),
        content: const Text('This device will forget Specrails Desktop. You can pair again with a new QR.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(ctx, true), child: const Text('Unpair')),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(desktopProvider.notifier).unpair();
      if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }
}

class _NavRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget? trailing;
  final VoidCallback onTap;
  const _NavRow({required this.icon, required this.label, this.trailing, required this.onTap});
  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, color: AppColors.textPrimary),
        title: Text(label),
        trailing: trailing ?? const Icon(Icons.chevron_right, size: 18, color: AppColors.textMuted),
        onTap: onTap,
      );
}

class _LockedRow extends StatelessWidget {
  final IconData icon;
  final String label;
  const _LockedRow({required this.icon, required this.label});
  @override
  Widget build(BuildContext context) => ListTile(
        enabled: false,
        leading: Icon(icon, color: AppColors.textMuted.withValues(alpha: 0.5)),
        title: Text(label, style: const TextStyle(color: AppColors.textMuted)),
        subtitle: const Text('Not on mobile yet', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
        trailing: Icon(Icons.lock_outline, size: 16, color: AppColors.textMuted.withValues(alpha: 0.6)),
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
        appBar: AppBar(title: Text(title), actions: const [LinkPill()]),
        body: child,
      );
}
