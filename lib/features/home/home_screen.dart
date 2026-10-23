import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../core/theme_preference.dart';
import '../../data/connection_manager.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/install_hint.dart';
import '../project/project_shell.dart';
import '../settings/settings_screen.dart';

/// Landing screen: a cross-project glance (running jobs + today's spend per
/// project). Tap a project to enter it.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Re-fetch the project list whenever the link (re)connects. After an app or
    // desktop restart the first /v1/projects fetch can fail before the gateway
    // is reachable, leaving projectsProvider in a terminal AsyncError; without
    // this it would never reload even once the link comes back. Fires only on
    // the offline/connecting → online edge, so steady-state is untouched.
    ref.listen(linkStateProvider, (prev, next) {
      final was = prev?.asData?.value;
      if (next.asData?.value == LinkState.online && was != LinkState.online) {
        ref.invalidate(projectsProvider);
      }
    });
    final projects = ref.watch(projectsProvider);
    final desktop = ref.watch(desktopProvider);
    final demo = ref.watch(demoModeProvider);
    final link = ref.watch(linkStateProvider).asData?.value;
    final waiting = !demo && link != LinkState.online && !projects.hasValue;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          demo ? context.tr('Specrails Demo') : (desktop?.hubName ?? 'Specrails Desktop'),
        ),
        actions: [
          const LinkPill(),
          const ThemeToggle(),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const InstallHint(),
          Expanded(
            child: waiting
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (link == LinkState.reconnecting ||
                              link == LinkState.connecting)
                            const CircularProgressIndicator()
                          else
                            const Icon(Icons.wifi_off_outlined, size: 36),
                          const SizedBox(height: 20),
                          const AppText(
                            'Connecting to Desktop…',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const AppText(
                            'Keep Desktop open and both devices on the same network. We will reconnect automatically.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          OutlinedButton.icon(
                            onPressed: () => ref
                                .read(reconnectControllerProvider)
                                ?.retryNow(),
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
      ),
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
                              '$running running · $queued queued${q.paused ? ' · paused' : ''}',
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
