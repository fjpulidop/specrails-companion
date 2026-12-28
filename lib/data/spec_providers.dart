import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'mission_providers.dart';
import 'providers.dart';
import 'spec_models.dart';
import 'spec_repository.dart';

/// The Spec of a card through Desktop; null while unpaired, or when this
/// Desktop does not serve it to the phone yet (an older Desktop: the screens
/// then show what they showed before).
final specRepositoryProvider = Provider<SpecRepository?>((ref) {
  final mcp = ref.watch(mcpClientProvider);
  if (mcp == null) return null;
  final caps = ref.watch(mobileCapabilitiesProvider).value;
  if (caps == null || !caps.canMcp(SpecRepository.tool, 'record')) return null;
  return SpecRepository(mcp);
});

/// A Spec or a chain of a project changed. A chain says how each of its Specs stands.
bool _ofSpecs(String type) => type == 'spec_record_updated' || type == 'spec_chain_updated';

/// One summary per Spec of a project, by spec id. Empty when Desktop serves none.
final specSummariesProvider = FutureProvider.family<Map<int, SpecSummary>, String>((ref, pid) async {
  rereadOn(ref, pid, _ofSpecs);
  final repo = ref.watch(specRepositoryProvider);
  if (repo == null) return const {};
  return repo.summaries(pid);
});

/// The Spec a mission is defining, has saved or is building; null when none.
final missionSpecProvider = FutureProvider.autoDispose.family<SpecSummary?, ({String pid, String mission})>((ref, key) async {
  final repo = ref.watch(specRepositoryProvider);
  if (repo == null) return null;
  return repo.ofMission(key.pid, key.mission);
});

/// What a mission has built besides what it goes on with, or builds alone, and is not finished: Desktop says of a
/// mission what it builds, else what it is defining, and a delivery to merge would not be there.
final missionBuiltProvider = Provider.autoDispose.family<List<SpecSummary>, ({String pid, String mission})>((ref, key) {
  final own = ref.watch(missionSpecProvider(key)).value;
  if (own == null || own.planGone != null) return const [];
  return [
    for (final one in ref.watch(specSummariesProvider(key.pid)).value?.values ?? const <SpecSummary>[])
      if (one.id != own.id && one.conversationId == key.mission && const {'building', 'stopped', 'delivered'}.contains(one.state)) one,
  ];
});

/// Everything the panel shows of one Spec.
final specStandingProvider = FutureProvider.autoDispose.family<SpecStanding, ({String pid, int id})>((ref, key) async {
  final repo = ref.watch(specRepositoryProvider);
  if (repo == null) throw StateError('Desktop does not serve Specs to this phone');
  return repo.standing(key.pid, key.id);
});

/// The Specs of a project that the agent builds with nobody present.
final specRailsProvider = FutureProvider.family<SpecRails, String>((ref, pid) async {
  rereadOn(ref, pid, _ofSpecs);
  final repo = ref.watch(specRepositoryProvider);
  if (repo == null) return const SpecRails();
  return repo.rails(pid);
});

/// What is over on the rails of a project; null while its Desktop does not say it.
final archivedRailsProvider = FutureProvider.family<List<ArchivedRail>?, String>((ref, pid) async {
  rereadOn(ref, pid, _ofSpecs);
  return ref.watch(specRepositoryProvider)?.archivedRails(pid);
});

/// The chains of a project: several Specs in order, launched at once.
final specChainsProvider = FutureProvider.family<List<SpecChain>, String>((ref, pid) async {
  rereadOn(ref, pid, _ofSpecs);
  final repo = ref.watch(specRepositoryProvider);
  if (repo == null) return const [];
  return repo.chains(pid);
});

/// A Spec of [pid] changed (Desktop said so, or the person just changed it
/// here): everything that shows it reads again.
void refreshSpecs(WidgetRef ref, String pid) => refreshSpecsWith(ref.invalidate, pid);

/// The same from wherever there is no widget.
void refreshSpecsWith(void Function(ProviderOrFamily provider) invalidate, String pid) {
  invalidate(specSummariesProvider(pid));
  invalidate(specRailsProvider(pid));
  invalidate(archivedRailsProvider(pid));
  // A chain says how each of its Specs stands.
  invalidate(specChainsProvider(pid));
  // One project's Specs are few: every open panel and pill of it reads again.
  invalidate(specStandingProvider);
  invalidate(missionSpecProvider);
}
