import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers.dart';
import 'mission_repository.dart';
import 'mission_models.dart';
import 'preview_repository.dart';

final missionRepositoryProvider = Provider<MissionRepository?>((ref) {
  if (ref.watch(demoModeProvider)) return DemoMissionRepository();
  if (ref.watch(desktopProvider) == null) return null;
  return MissionRepository(ref.watch(desktopSessionProvider).rpc);
});

final missionRepositoriesProvider = FutureProvider.autoDispose
    .family<List<ProjectRepositoryInfo>, String>((ref, pid) async {
      final repository = ref.watch(missionRepositoryProvider);
      if (repository == null) return [];
      try {
        return await repository.repositories(pid);
      } catch (_) {
        return [];
      }
    });

/// App preview routes. Unavailable in demo mode (nothing runs on a Desktop).
final previewRepositoryProvider = Provider<PreviewRepository?>((ref) {
  if (ref.watch(demoModeProvider)) return null;
  if (ref.watch(desktopProvider) == null) return null;
  return PreviewRepository(ref.watch(desktopSessionProvider).rpc);
});
