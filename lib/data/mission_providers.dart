import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers.dart';
import 'mission_repository.dart';
import 'mission_models.dart';
import 'mcp_client.dart';
import 'demo_mcp_client.dart';
import '../core/localization.dart';

final missionRepositoryProvider = Provider<MissionRepository?>((ref) {
  if (ref.watch(demoModeProvider)) return DemoMissionRepository();
  if (ref.watch(desktopProvider) == null) return null;
  return MissionRepository(ref.watch(desktopSessionProvider).rpc, mcp: ref.watch(mcpClientProvider));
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

/// What this Desktop serves the phone (missions, MCP actions…), re-read when
/// the pairing changes. Null while unpaired.
final mobileCapabilitiesProvider = FutureProvider<MobileCapabilities?>((ref) async {
  final repository = ref.watch(missionRepositoryProvider);
  if (repository == null) return null;
  // Read again whenever the link changes: a read made before the DataChannel
  // opened (app start, a reconnect) fails, and must not hide features for good.
  ref.watch(linkStateProvider);
  try {
    return _lastCapabilities[repository] = await repository.capabilities();
  } catch (_) {
    // Out of reach for now is not "cannot": what this Desktop last said holds.
    return _lastCapabilities[repository];
  }
});

/// What each paired Desktop (its repository) last said it serves.
final _lastCapabilities = Expando<MobileCapabilities>();

/// Desktop's MCP v2 tools through the gateway, answering in the app language.
final mcpClientProvider = Provider<McpClient?>((ref) {
  if (ref.watch(demoModeProvider)) {
    return DemoMcpClient(language: () => ref.read(languageProvider));
  }
  if (ref.watch(desktopProvider) == null) return null;
  return McpClient(ref.watch(desktopSessionProvider).rpc, language: () => ref.read(languageProvider));
});
