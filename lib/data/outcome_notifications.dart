import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/localization.dart';
import '../core/notifications.dart';
import '../core/translations.dart';
import 'providers.dart';

/// How a finished rail or loop is shown to the person (a local notification).
/// A provider so tests can observe it.
final jobOutcomeSinkProvider = Provider<void Function({required String title, required String body, String? projectId})>(
  (ref) => NotificationService.instance.jobOutcome,
);

/// Announces every finished or failed rail and loop, in any project, while the
/// link is up — not only for the project a screen happens to show. The rail
/// topic for every project comes from `ConnectionManager.appWideTopics`.
///
/// `loop.run_completed` counts `success` and `max-iterations` as a success
/// (`blocked` / `stalled` / errors are not), as the rails-as-loops contract says.
final jobOutcomeAnnouncerProvider = Provider<void>((ref) {
  final mgr = ref.watch(connectionManagerProvider);
  if (mgr == null) return;
  String tr(String key) => translations[ref.read(languageProvider)]?[key] ?? key;
  String projectName(Object? pid) {
    final projects = ref.read(projectsProvider).value ?? const [];
    for (final p in projects) {
      if (p.id == pid) return p.name;
    }
    return '$pid';
  }

  final StreamSubscription<Map<String, dynamic>> sub = mgr.messages.listen((m) {
    if (ref.read(demoModeProvider)) return;
    final type = '${m['type'] ?? ''}';
    final status = '${m['status'] ?? ''}';
    final notify = ref.read(jobOutcomeSinkProvider);
    if (type == 'rail.job_completed') {
      final ok = status == 'completed';
      notify(
        title: ok ? '✅ ${tr('Rail finished')}' : '⚠️ ${tr('Rail ended')}${status.isEmpty ? '' : ' · ${tr(status)}'}',
        body: '${projectName(m['projectId'])} · ${tr('Job')} ${m['jobId'] ?? ''}',
        projectId: m['projectId'] is String ? m['projectId'] as String : null,
      );
    } else if (type == 'loop.run_completed') {
      final ok = status == 'success' || status == 'max-iterations';
      notify(
        title: ok ? '✅ ${tr('Loop finished')}' : '⚠️ ${tr('Loop ended')}${status.isEmpty ? '' : ' · ${tr(status)}'}',
        body: '${projectName(m['projectId'])} · ${m['loopName'] ?? m['loopRunId'] ?? ''}',
        projectId: m['projectId'] is String ? m['projectId'] as String : null,
      );
    }
  });
  ref.onDispose(sub.cancel);
});
