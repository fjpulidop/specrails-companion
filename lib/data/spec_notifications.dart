import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/localization.dart';
import '../core/translations.dart';
import 'cloud/cloud_providers.dart';
import 'outcome_notifications.dart' show outcomeSinkProvider;
import 'providers.dart';
import 'spec_models.dart';
import 'spec_providers.dart';

/// What a change of a Spec is worth telling the person, given how it stood
/// before: a rail that delivered, a Spec that stopped (with the rule that
/// stopped it), or an amendment that now waits for their answer. Null:
/// nothing to tell. [tr] words it in the app's language.
({String title, String body})? specNews(SpecSummary? previous, SpecSummary summary, String projectName, String Function(String key) tr) {
  // The first time a Spec is seen says nothing about what just happened to it.
  if (previous == null) return null;
  final subject = summary.title.isEmpty ? '#${summary.id}' : summary.title;
  final body = projectName.isEmpty ? subject : '$projectName · $subject';
  final stop = summary.stop;
  if (summary.state == 'stopped' && previous.state != 'stopped' && stop != null) {
    final rule = tr(switch (stop.rule) {
      'budget' => 'Limit',
      'machine' => 'The machine',
      'keepTheBar' => 'Keep the bar',
      'personOnly' => 'What only a person has',
      'noProgress' => 'No progress',
      'specrailsFailure' => 'Failure of Specrails',
      _ => 'your own decision',
    });
    return (title: '⚠️ ${tr('Stopped by: {rule}').replaceAll('{rule}', rule)}', body: body);
  }
  // Delivered by a rail: with the person present they are the one who said "deliver".
  if (summary.state == 'delivered' && previous.state != 'delivered' && summary.alone) return (title: '✅ ${tr('Delivered|spec')}', body: body);
  if (summary.pendingAmendments > previous.pendingAmendments) return (title: tr('The agent asks to amend a criterion'), body: body);
  return null;
}

/// Tells the person what happened to a Spec while they were not looking at
/// it, in any project: Desktop says each change of a Spec on the `rails`
/// topic, which the app follows for every project.
final specNewsAnnouncerProvider = Provider<void>((ref) {
  final mgr = ref.watch(connectionManagerProvider);
  // A notification stays in the phone's own list, out of the app's reach: nothing of the cloud goes there.
  if (mgr == null || ref.watch(sourceProvider) == DataSource.cloud) return;
  // How each Spec last stood, by project and id: a change is news only against it.
  final known = <String, SpecSummary>{};
  String tr(String key) => translations[ref.read(languageProvider)]?[key] ?? key;
  // Every project's Specs are read once at the start (and again when the link or
  // what Desktop serves changes), so the first change heard is already news.
  final repo = ref.watch(specRepositoryProvider);
  final projects = ref.watch(projectsProvider).value ?? const [];
  var disposed = false;
  ref.onDispose(() => disposed = true);
  if (repo != null) {
    for (final project in projects) {
      repo.summaries(project.id).then((summaries) {
        if (disposed) return;
        for (final summary in summaries.values) {
          known.putIfAbsent('${project.id}:${summary.id}', () => summary);
        }
      }, onError: (_) {});
    }
  }
  final StreamSubscription<Map<String, dynamic>> sub = mgr.messages.listen((m) {
    if (m['type'] != 'spec_record_updated' || m['summary'] is! Map) return;
    final pid = '${m['projectId'] ?? ''}';
    final summary = SpecSummary.fromJson(m['summary']);
    final key = '$pid:${summary.id}';
    final previous = known[key];
    known[key] = summary;
    if (ref.read(demoModeProvider)) return;
    final news = specNews(previous, summary, projects.where((p) => p.id == pid).firstOrNull?.name ?? '', tr);
    if (news != null) ref.read(outcomeSinkProvider)(title: news.title, body: news.body, projectId: pid.isEmpty ? null : pid);
  });
  ref.onDispose(sub.cancel);
});
