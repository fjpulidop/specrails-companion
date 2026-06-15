import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/notifications.dart';
import '../../data/connection_manager.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../board/board_screen.dart';
import '../jobs/jobs_screen.dart';
import '../analytics/analytics_tab.dart';

/// Per-project container: subscribes the live WS link to this project's topics
/// and invalidates the relevant data providers as events arrive, so every tab
/// stays fresh without polling.
class ProjectShell extends ConsumerStatefulWidget {
  final String projectId;
  final String projectName;
  const ProjectShell({super.key, required this.projectId, required this.projectName});

  @override
  ConsumerState<ProjectShell> createState() => _ProjectShellState();
}

class _ProjectShellState extends ConsumerState<ProjectShell> {
  StreamSubscription? _sub;
  StreamSubscription? _linkSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(projectTabProvider.notifier).set(0); // start on Specs
      _wireLiveUpdates();
    });
  }

  void _wireLiveUpdates() {
    final mgr = ref.read(connectionManagerProvider);
    if (mgr == null) return;
    mgr.subscribe({widget.projectId}, {'queue', 'tickets', 'rails', 'phase', 'spending', 'activity', 'alerts', 'chat'});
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
      if (pid != null && pid != widget.projectId && !type.startsWith('hub.')) return;
      if (type == 'queue') {
        ref.invalidate(queueProvider(widget.projectId));
        ref.invalidate(jobsProvider(widget.projectId));
      } else if (type.startsWith('ticket_')) {
        ref.invalidate(ticketsProvider(widget.projectId));
      } else if (type.startsWith('rail.')) {
        ref.invalidate(railsProvider(widget.projectId));
        ref.invalidate(jobsProvider(widget.projectId));
        if (type == 'rail.job_completed') {
          final status = (m['status'] ?? '').toString();
          final ok = status == 'completed';
          NotificationService.instance.jobOutcome(
            title: ok ? '✅ Rail finished' : '⚠️ Rail ${status.isEmpty ? 'ended' : status}',
            body: '${widget.projectName} · job ${(m['jobId'] ?? '').toString()}',
          );
        }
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
    final tabs = [
      BoardScreen(projectId: widget.projectId, projectName: widget.projectName),
      JobsScreen(projectId: widget.projectId),
      AnalyticsTab(projectId: widget.projectId),
    ];
    final index = ref.watch(projectTabProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.projectName),
        actions: const [LinkPill()],
      ),
      body: IndexedStack(index: index, children: tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => ref.read(projectTabProvider.notifier).set(i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.assignment_outlined), selectedIcon: Icon(Icons.assignment), label: 'Specs'),
          NavigationDestination(icon: Icon(Icons.play_circle_outline), selectedIcon: Icon(Icons.play_circle), label: 'Rails'),
          NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: 'Analytics'),
        ],
      ),
    );
  }
}
