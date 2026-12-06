import '../today/today_screen.dart';
import '../../core/desktop_connection.dart';
import 'package:flutter/services.dart';
import '../../data/mission_providers.dart';
import '../missions/all_missions_screen.dart';
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../core/theme_preference.dart';
import '../../core/breakpoints.dart';
import '../../core/notifications.dart';
import '../../data/connection_manager.dart';
import '../../data/inbox_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/install_hint.dart';
import '../inbox/inbox_screen.dart';
import '../project/project_shell.dart';
import '../settings/settings_screen.dart';

/// Landing screen: a cross-project glance (running jobs + today's spend per
/// project). Tap a project to enter it.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  @override
  void initState() {
    super.initState();
    tappedInboxItem.addListener(_onNotificationTap);
    tappedProject.addListener(_onProjectTap);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onNotificationTap();
      _onProjectTap();
    });
  }

  @override
  void dispose() {
    tappedInboxItem.removeListener(_onNotificationTap);
    tappedProject.removeListener(_onProjectTap);
    super.dispose();
  }

  /// A tapped rail/loop outcome notification opens that project.
  Future<void> _onProjectTap() async {
    final id = tappedProject.value;
    if (id == null || !mounted) return;
    tappedProject.value = null;
    final projects = await ref.read(projectsProvider.future).catchError((_) => <Project>[]);
    final project = projects.where((p) => p.id == id).firstOrNull;
    if (project == null || !mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    ref.read(activeProjectProvider.notifier).set(project.id);
    Navigator.push(context, MaterialPageRoute(builder: (_) => ProjectShell(projectId: project.id, projectName: project.name)));
  }

  /// A tapped inbox notification lands on the Inbox with that row revealed.
  void _onNotificationTap() {
    final id = tappedInboxItem.value;
    if (id == null || !mounted) return;
    tappedInboxItem.value = null;
    Navigator.of(context).popUntil((route) => route.isFirst);
    ref.read(homeTabProvider.notifier).set(1);
    ref.read(inboxFocusProvider.notifier).focus(id);
  }

  Future<void> _switchDesktop(BuildContext context) async {
    final desktops = ref.read(pairedDesktopsProvider).value ?? const [];
    final active = ref.read(desktopProvider);
    final picked = await showModalBottomSheet<DesktopConnection>(
      context: context,
      backgroundColor: context.colors.surface,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final d in desktops)
            ListTile(
              leading: Icon(d.hubInstanceId == active?.hubInstanceId ? Icons.radio_button_checked : Icons.radio_button_off),
              title: Text(d.hubName),
              onTap: () => Navigator.pop(ctx, d),
            ),
        ]),
      ),
    );
    if (picked != null) await ref.read(desktopProvider.notifier).switchTo(picked);
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(homeTabProvider);
    final count = ref.watch(inboxCountProvider);
    final tablet = Breakpoints.isTablet(context);
    final desktop = ref.watch(desktopProvider);
    final demo = ref.watch(demoModeProvider);
    Widget badge(Widget icon) => count > 0
        ? Badge(key: const ValueKey('inbox-badge'), label: Text(count > 99 ? '99+' : '$count'), child: icon)
        : icon;
    void select(int i) => ref.read(homeTabProvider.notifier).set(i);
    // Missions across projects, where Desktop serves them to the phone (tab 2).
    final missions = ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_missions', 'list') ?? false;
    final shown = !missions && tab == 2 ? 0 : tab;
    final workspace = IndexedStack(
      index: shown,
      children: [const _ProjectsBody(), const InboxScreen(), if (missions) const AllMissionsScreen()],
    );
    // ⌘1 / ⌘2 / ⌘3 (Ctrl on Android) switch destinations from a hardware keyboard.
    final keys = <ShortcutActivator, VoidCallback>{
      for (final (i, key) in [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, if (missions) LogicalKeyboardKey.digit3].indexed) ...{
        SingleActivator(key, meta: true): () => select(i),
        SingleActivator(key, control: true): () => select(i),
      },
    };
    return CallbackShortcuts(bindings: keys, child: Focus(autofocus: true, child: Scaffold(
      appBar: AppBar(
        title: shown == 0 && !demo && (ref.watch(pairedDesktopsProvider).value?.length ?? 0) > 1
            // Several Desktops paired: the title switches between them.
            ? InkWell(
                key: const ValueKey('desktop-switcher'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => _switchDesktop(context),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: Text(desktop?.hubName ?? 'Specrails Desktop', overflow: TextOverflow.ellipsis)),
                  const Icon(Icons.arrow_drop_down),
                ]),
              )
            : Text(
                shown == 1
                    ? context.tr('Inbox')
                    : shown == 2
                    ? context.tr('Missions')
                    : demo ? context.tr('Specrails Demo') : (desktop?.hubName ?? 'Specrails Desktop'),
              ),
        actions: [
          const LinkPill(),
          const ThemeToggle(),
          IconButton(
            tooltip: context.tr('Settings'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Row(
        children: [
          if (tablet)
            NavigationRail(
              selectedIndex: shown,
              onDestinationSelected: select,
              labelType: NavigationRailLabelType.all,
              destinations: [
                NavigationRailDestination(icon: const Icon(Icons.folder_open), label: const AppText('Projects')),
                NavigationRailDestination(icon: badge(const Icon(Icons.inbox_outlined)), label: const AppText('Inbox')),
                if (missions) const NavigationRailDestination(icon: Icon(Icons.forum_outlined), label: AppText('Missions')),
              ],
            ),
          if (tablet) const VerticalDivider(width: 1),
          Expanded(child: workspace),
        ],
      ),
      bottomNavigationBar: tablet
          ? null
          : NavigationBar(
              selectedIndex: shown,
              onDestinationSelected: select,
              destinations: [
                NavigationDestination(icon: const Icon(Icons.folder_open), label: context.tr('Projects')),
                NavigationDestination(
                  icon: badge(const Icon(Icons.inbox_outlined)),
                  selectedIcon: badge(const Icon(Icons.inbox)),
                  label: context.tr('Inbox'),
                ),
                if (missions) NavigationDestination(icon: const Icon(Icons.forum_outlined), label: context.tr('Missions')),
              ],
            ),
    )));
  }
}

/// The cross-project glance: running jobs per project, tap to enter one.
class _ProjectsBody extends ConsumerWidget {
  const _ProjectsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(linkStateProvider, (prev, next) {
      final was = prev?.asData?.value;
      if (next.asData?.value == LinkState.online && was != LinkState.online) {
        ref.invalidate(projectsProvider);
      }
    });
    final projects = ref.watch(projectsProvider);
    final demo = ref.watch(demoModeProvider);
    final link = ref.watch(linkStateProvider).asData?.value;
    final waiting = !demo && link != LinkState.online && !projects.hasValue;
    return Column(
      children: [
        const InstallHint(),
        // Today: what needs you, what runs, what landed, today's spend (Desktop's MCP).
        if (!waiting && !demo) const Padding(padding: EdgeInsets.fromLTRB(12, 8, 12, 0), child: TodayCard()),
        Expanded(
          child: waiting
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (link == LinkState.reconnecting || link == LinkState.connecting)
                          const CircularProgressIndicator()
                        else
                          const Icon(Icons.wifi_off_outlined, size: 36),
                        const SizedBox(height: 20),
                        const AppText(
                          'Connecting to Desktop…',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        const AppText(
                          'Keep Desktop open and both devices on the same network. We will reconnect automatically.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        AppText(
                          'Away from home? Put both devices on the same VPN, such as Tailscale, and the app reaches your Mac as if you were there.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: context.colors.textMuted),
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: () => ref.read(reconnectControllerProvider)?.retryNow(),
                          icon: const Icon(Icons.refresh),
                          label: const AppText('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : AsyncList<Project>(
                  value: projects,
                  onRefresh: () async => ref.invalidate(projectsProvider),
                  emptyIcon: Icons.folder_open,
                  emptyMessage: 'No projects on this desktop yet',
                  builder: (items) => ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: items.length,
                    itemBuilder: (_, i) => _ProjectCard(project: items[i]),
                  ),
                ),
        ),
      ],
    );
  }
}

class _ProjectCard extends ConsumerWidget {
  final Project project;
  const _ProjectCard({required this.project});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(queueProvider(project.id));
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          ref.read(activeProjectProvider.notifier).set(project.id);
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ProjectShell(
                projectId: project.id,
                projectName: project.name,
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    queue.when(
                      loading: () => Text(
                        '…',
                        style: TextStyle(
                          color: context.colors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      error: (_, _) => Text(
                        'offline',
                        style: TextStyle(
                          color: context.colors.danger,
                          fontSize: 12,
                        ),
                      ),
                      data: (q) {
                        final running = q.jobs
                            .where((j) => j.status == 'running')
                            .length;
                        final queued = q.jobs
                            .where((j) => j.status == 'queued')
                            .length;
                        return Row(
                          children: [
                            _Dot(
                              running > 0
                                  ? context.colors.info
                                  : context.colors.textMuted,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${context.trf('{running} running · {queued} queued', {'running': running, 'queued': queued})}${q.paused ? ' · ${context.tr('paused')}' : ''}',
                              style: TextStyle(
                                color: context.colors.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: context.colors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  const _Dot(this.color);
  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
