import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'cloud/cloud_providers.dart';
import 'providers.dart';
import 'mission_repository.dart';
import 'mission_models.dart';
import 'mcp_client.dart';
import 'demo_mcp_client.dart';
import '../core/localization.dart';

final missionRepositoryProvider = Provider<MissionRepository?>((ref) {
  if (ref.watch(demoModeProvider)) return DemoMissionRepository();
  final session = watchSession(ref);
  if (session == null) return null;
  return MissionRepository(session.rpc, mcp: ref.watch(mcpClientProvider));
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

/// The cloud's copy, while nothing can be sent through it: what writes,
/// starts or decides is not shown.
final onlyReadsProvider = Provider<bool>((ref) => ref.watch(sourceProvider) == DataSource.cloud && ref.watch(mobileCapabilitiesProvider).value?.control != true);

/// Whether the source in use may be asked for `tool(action)` (see [MobileCapabilities.offers]).
final offersProvider = Provider.family<bool, ({String tool, String action})>((ref, what) => ref.watch(mobileCapabilitiesProvider).value?.offers(what.tool, what.action) ?? true);

/// Whether [op] of a Spec can be done from here (see [MobileCapabilities.canSpec]).
final canSpecProvider = Provider.family<bool, String>((ref, op) => ref.watch(mobileCapabilitiesProvider).value?.canSpec(op) ?? true);

/// Desktop's MCP v2 tools through the gateway, answering in the app language.
final mcpClientProvider = Provider<McpClient?>((ref) {
  if (ref.watch(demoModeProvider)) {
    return DemoMcpClient(language: () => ref.read(languageProvider));
  }
  final session = watchSession(ref);
  if (session == null) return null;
  return McpClient(session.rpc, language: () => ref.read(languageProvider));
});
