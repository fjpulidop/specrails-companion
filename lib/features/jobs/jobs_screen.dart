import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/providers.dart';
import 'job_history_screen.dart';
import 'rails_zone.dart';
import '../../widgets/swipe_back_route.dart';

/// Phone RAILS surface: the reusable [RailsZone] under a pull-to-refresh
/// ListView with the "Execution history" button. The tablet shell embeds
/// [RailsZone] directly (history lives in the zone header there).
class JobsScreen extends ConsumerWidget {
  final String projectId;
  const JobsScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(queueProvider(projectId));
        ref.invalidate(railsProvider(projectId));
        ref.invalidate(jobsProvider(projectId));
      },
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          RailsZone(projectId: projectId),
          // Execution history lives on its own screen so the Rails surface stays
          // focused on the live rails.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.history, size: 18),
              label: const AppText('Execution history'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () => Navigator.of(context).push(
                AppPageRoute(builder: (_) => JobHistoryScreen(projectId: projectId)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
