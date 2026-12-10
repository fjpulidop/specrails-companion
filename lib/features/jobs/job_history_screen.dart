import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import 'job_detail_screen.dart';
import '../../widgets/swipe_back_route.dart';
import '../../widgets/adaptive.dart';

/// Full-screen list of every rail execution (running / completed / failed).
/// Reached from the "Execution history" button on the Rails tab so the Rails
/// tab itself stays focused on the live rails.
class JobHistoryScreen extends ConsumerWidget {
  final String projectId;
  const JobHistoryScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(jobsProvider(projectId));
    final queue = ref.watch(queueProvider(projectId));
    final activeId = queue.maybeWhen(data: (q) => q.activeJobId, orElse: () => null);
    return Scaffold(
      appBar: AppNavBar(floating: true, title: const AppText('Execution history')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(jobsProvider(projectId));
          ref.invalidate(queueProvider(projectId));
        },
        child: jobs.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: EmptyState(icon: Icons.cloud_off, message: '$e'))]),
          data: (list) => list.isEmpty
              ? ListView(children: const [Padding(padding: EdgeInsets.all(40), child: EmptyState(icon: Icons.inbox_outlined, message: 'No executions yet'))])
              : ListView(
                  padding: const EdgeInsets.only(top: 8, bottom: 24),
                  children: [for (final j in list) _JobTile(projectId: projectId, job: j, active: j.id == activeId)],
                ),
        ),
      ),
    );
  }
}

class _JobTile extends StatelessWidget {
  final String projectId;
  final Job job;
  final bool active;
  const _JobTile({required this.projectId, required this.job, required this.active});
  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: active ? Icon(Icons.bolt, color: context.colors.info) : null,
        title: Text(job.command, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(shortCost(job.costUsd), style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
        trailing: StatusPill(job.status),
        onTap: () => Navigator.push(context, AppPageRoute(builder: (_) => JobDetailScreen(projectId: projectId, jobId: job.id))),
      ),
    );
  }
}
