import 'dart:async';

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

/// Mission news that only adds to what is on screen (the conversation already
/// says which tool).
const minorMissionNews = {'agent_tool', 'agent_tool_result', 'agent_context_usage', 'agent_usage', 'agent_input_receipt', 'agent_resident_state'};

/// What is only said or done in a conversation changes nothing in a list of missions.
bool movesMissions(Object? news) => news != 'agent_stream' && !minorMissionNews.contains(news);

/// The projects whose missions moved, for the lists with those of several: they
/// read them again. Said at most once each second and a half, all together.
final missionsMovedProvider = NotifierProvider.autoDispose<MissionsMoved, Set<String>>(MissionsMoved.new);

class MissionsMoved extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    var moved = <String>{};
    Timer? soon;
    final frames = ref.watch(connectionManagerProvider)?.messages.listen((m) {
      if (m['type'] != 'mission.updated' || !movesMissions(m['event'])) return;
      moved.add('${m['projectId']}');
      soon ??= Timer(const Duration(milliseconds: 1500), () {
        soon = null;
        state = moved;
        moved = {};
      });
    });
    ref.onDispose(() {
      soon?.cancel();
      frames?.cancel();
    });
    return const {};
  }
}

/// What this Desktop serves the phone (missions, MCP actions…), re-read when
/// the pairing changes. Null while unpaired.
final mobileCapabilitiesProvider = FutureProvider<MobileCapabilities?>((ref) async {
  final repository = ref.watch(missionRepositoryProvider);
  if (repository == null) return null;
  // Read again whenever the link changes: a read made before the DataChannel
  // opened (app start, a reconnect) fails, and must not hide features for good.
  ref.watch(linkStateProvider);
  // A computer that does what is asked from here appeared, or is not there any more.
  final frames = ref.watch(connectionManagerProvider)?.messages.listen((m) {
    if (m['type'] == 'cloud.capabilities') ref.invalidateSelf();
  });
  ref.onDispose(() => frames?.cancel());
  try {
    return _lastCapabilities[repository] = await repository.capabilities();
  } catch (_) {
    // Out of reach for now is not "cannot": what this Desktop last said holds.
    return _lastCapabilities[repository];
  }
});

/// What each paired Desktop (its repository) last said it serves.
final _lastCapabilities = Expando<MobileCapabilities>();

/// What the source in use serves, or null until it says so: what the one
/// before served stays at hand while this one is asked, and says nothing of it.
final _servedProvider = Provider<MobileCapabilities?>((ref) {
  final caps = ref.watch(mobileCapabilitiesProvider).value;
  return caps?.fromCloud == (ref.watch(sourceProvider) == DataSource.cloud) ? caps : null;
});

/// What can be done from here, all of it at once: what is on screen asks for different parts of it, and none is told before the others.
final _reachProvider = Provider<({bool onlyReads, bool specsOnlyRead, bool starts, bool organizes})>((ref) {
  // Of a computer at hand nothing is asked: it does all of it.
  if (ref.watch(sourceProvider) != DataSource.cloud) return (onlyReads: false, specsOnlyRead: false, starts: true, organizes: true);
  final caps = ref.watch(_servedProvider), onlyReads = caps?.control != true;
  bool does(String action) => !onlyReads || (caps?.canMcp('specrails_missions', action) ?? false);
  return (onlyReads: onlyReads, specsOnlyRead: onlyReads && caps?.calls != true, starts: does('create'), organizes: does('update'));
});

/// The cloud's copy, while nothing can be sent through it: what writes,
/// starts or decides in a mission is not shown, but for what is asked of its computer.
final onlyReadsProvider = _reachProvider.select((reach) => reach.onlyReads);

/// The Specs and the chains are only read: the cloud's copy, while no computer does what is asked from here.
final specsOnlyReadProvider = _reachProvider.select((reach) => reach.specsOnlyRead);

/// Whether a mission can be started from here.
final startsMissionsProvider = _reachProvider.select((reach) => reach.starts);

/// Whether the missions can be renamed, put away or thrown away from here.
final organizesMissionsProvider = _reachProvider.select((reach) => reach.organizes);

/// Whether the source in use may be asked for `tool(action)` (see
/// [MobileCapabilities.offers]). Not known yet: a computer may, the cloud may not.
final offersProvider = Provider.family<bool, ({String tool, String action})>(
  (ref, what) => ref.watch(_servedProvider)?.offers(what.tool, what.action) ?? ref.watch(sourceProvider) != DataSource.cloud,
);

/// Whether [op] of a Spec can be done from here (see [MobileCapabilities.canSpec]).
final canSpecProvider = Provider.family<bool, String>((ref, op) => ref.watch(_servedProvider)?.canSpec(op) ?? ref.watch(sourceProvider) != DataSource.cloud);

/// What can be asked of a computer through the cloud, by kind of order: none with a
/// computer connected directly, and none while the cloud does not say it.
final orderKindsProvider = Provider<Set<String>>((ref) => ref.watch(sourceProvider) == DataSource.cloud ? ref.watch(_servedProvider)?.orders ?? const {} : const {});

/// Whether something of the cloud cannot be read here yet: a profile whose key
/// no computer has given to this phone, or one that is still being prepared.
class CloudMisses extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    final ref = this.ref, mcp = ref.watch(mcpClientProvider);
    if (mcp == null || ref.watch(sourceProvider) != DataSource.cloud) return false;
    // The list is told again when a profile opens; one that is new and has not opened, only by a look. Most of them find the same.
    ref.watch(projectsProvider);
    ref.listen(cloudProvider.select((view) => view.state.syncedAt), (_, at) async {
      // Signed out: there is nobody to ask.
      final misses = at == null ? null : await cloudMisses(mcp);
      if (misses != null && ref.mounted && misses != state.value) state = AsyncData(misses);
    });
    return await cloudMisses(mcp) ?? false;
  }
}

final cloudMissesProvider = AsyncNotifierProvider.autoDispose<CloudMisses, bool>(CloudMisses.new);

/// The same, asked once. Null: there was no answer.
Future<bool?> cloudMisses(McpClient mcp) async {
  final list = await mcp.read('specrails_projects', {'action': 'list', 'limit': 1});
  return list.ok ? list.warnings.any(RegExp('still being prepared|brought up to date|cannot be read').hasMatch) : null;
}

/// Desktop's MCP v2 tools through the gateway, answering in the app language.
final mcpClientProvider = Provider<McpClient?>((ref) {
  if (ref.watch(demoModeProvider)) {
    return DemoMcpClient(language: () => ref.read(languageProvider));
  }
  final session = watchSession(ref);
  if (session == null) return null;
  return McpClient(session.rpc, language: () => ref.read(languageProvider), fromCloud: ref.watch(sourceProvider) == DataSource.cloud);
});
