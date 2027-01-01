import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'cloud/cloud_order_providers.dart';
import 'cloud/cloud_orders.dart' show OrderPlace;
import 'cloud/cloud_providers.dart' show DataSource, sourceProvider;
import 'mcp_client.dart';
import 'mission_providers.dart';
import 'providers.dart';
import 'schedule_models.dart';
import 'spec_repository.dart' show SpecRepository;

/// Whether what starts by itself at an hour can be seen and changed from here: an earlier Desktop does not tell it to a phone.
final schedulesProvider = Provider<bool>((ref) => ref.watch(mobileCapabilitiesProvider).value?.canMcp(SpecRepository.tool, 'schedule') ?? false);

/// Through the cloud, the computers that can be asked. What has an hour is of each computer, and of no project.
final schedulePlacesProvider = FutureProvider.autoDispose<List<OrderPlace>>((ref) async {
  if (ref.watch(sourceProvider) != DataSource.cloud) return const [];
  final projects = await ref.watch(projectsProvider.future);
  final places = await Future.wait([for (final project in projects) ref.watch(missionPlacesProvider(project.id).future)]);
  return {for (final place in places.expand((all) => all)) if (place.why == null) place.id: place}.values.toList();
});

/// The computer that they chose here; until they do, the one where their last mission began.
class ScheduleComputer extends Notifier<String?> {
  @override
  String? build() => null;
  void choose(String id) => state = id;
}

final scheduleComputerProvider = NotifierProvider<ScheduleComputer, String?>(ScheduleComputer.new);

/// The one that is asked. Null: with one connected directly, or when none can be.
final schedulePlaceProvider = Provider.autoDispose<OrderPlace?>((ref) => missionPlaceOf(ref.watch(schedulePlacesProvider).value ?? const [], ref.watch(scheduleComputerProvider) ?? ref.watch(missionComputerProvider)));

/// What is scheduled could not be read. Without an [answer]: through the cloud, and no computer can be asked.
class ScheduleUnread implements Exception {
  final McpEnvelope? answer;
  const ScheduleUnread([this.answer]);
}

Future<Map<String, dynamic>> _read(Ref ref, String view) async {
  final client = ref.watch(mcpClientProvider), isCloud = ref.watch(sourceProvider) == DataSource.cloud;
  if (isCloud) await ref.watch(schedulePlacesProvider.future);
  final on = isCloud ? ref.watch(schedulePlaceProvider)?.id : null;
  if (client == null || (isCloud && on == null)) throw const ScheduleUnread();
  final args = {'action': 'schedule', 'options': {'view': view}, 'on': ?on};
  // Of a computer out of reach, what it last said. The cloud keeps none of it.
  final env = isCloud ? await client.call(SpecRepository.tool, args, timeout: const Duration(seconds: 30)) : await client.read(SpecRepository.tool, args);
  if (!env.ok) throw ScheduleUnread(env);
  return env.data;
}

/// What starts by itself, what works now and how last night went. Null: this Desktop does not tell it.
final scheduleProvider = FutureProvider.autoDispose<SchedulePage?>((ref) async {
  if (!ref.watch(schedulesProvider)) return null;
  final frames = ref.watch(connectionManagerProvider)?.messages.listen((m) {
    if (const {'desktop.schedule', 'spec_record_updated', 'spec_chain_updated'}.contains(m['type'])) ref.invalidateSelf();
  });
  ref.onDispose(() => frames?.cancel());
  return SchedulePage.fromJson(await _read(ref, 'mobile'));
}, retry: (_, _) => null);

/// What can be given an hour now, and the hours and limits to choose.
final scheduleChoicesProvider = FutureProvider.autoDispose<ScheduleChoices>((ref) async => ScheduleChoices.fromJson(await _read(ref, 'mobile_new')), retry: (_, _) => null);
