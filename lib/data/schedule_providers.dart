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

/// Through the cloud, which computer told what is on screen ([at]), and which ones said that they do not know of it: an earlier Specrails.
class ScheduleTold extends Notifier<({String? at, Set<String> older})> {
  @override
  ({String? at, Set<String> older}) build() => (at: null, older: const {});
  void by(String id, {required bool isOlder}) => state = isOlder
      ? (at: state.at == id ? null : state.at, older: {...state.older, id})
      : (at: id, older: {...state.older}..remove(id));
}

final scheduleToldProvider = NotifierProvider<ScheduleTold, ({String? at, Set<String> older})>(ScheduleTold.new);

/// The ones to ask, in order. The one that they chose, and no other. Until they do: one that is there and knows of this before one that does not,
/// and of those the one that told it last, then the one where their last mission began.
List<OrderPlace> _toAsk(List<OrderPlace> places, {String? chosen, String? last, required ({String? at, Set<String> older}) told}) {
  final one = places.where((place) => place.id == chosen);
  if (one.isNotEmpty) return one.toList();
  final now = DateTime.now();
  int after(OrderPlace place) => (told.older.contains(place.id) ? 8 : 0) + (place.isThere(now) ? 0 : 4) + (place.id == told.at ? 0 : 2) + (place.id == last ? 0 : 1);
  return [for (var turn = 0; turn < 16; turn++) ...places.where((place) => after(place) == turn)];
}

/// The one that is asked: what is pressed goes to the one that told what is on screen. Null: with one connected directly, or when none can be.
final schedulePlaceProvider = Provider.autoDispose<OrderPlace?>((ref) {
  final places = ref.watch(schedulePlacesProvider).value ?? const <OrderPlace>[], told = ref.watch(scheduleToldProvider), chosen = ref.watch(scheduleComputerProvider);
  return places.where((place) => place.id == (chosen ?? told.at)).firstOrNull ?? _toAsk(places, chosen: chosen, last: ref.watch(missionComputerProvider), told: told).firstOrNull;
});

/// What is scheduled could not be read. Without an [answer]: through the cloud, and no computer can be asked.
class ScheduleUnread implements Exception {
  final McpEnvelope? answer;
  const ScheduleUnread([this.answer]);

  /// That computer has an earlier Specrails. Connected directly it says that this stays there, and through the cloud, that it is about no project.
  bool get isOlder => _isOlder(answer);
}

bool _isOlder(McpEnvelope? answer) => const {'action_not_allowed_for_companion', 'project_not_allowed'}.contains(answer?.errorCode);

Future<Map<String, dynamic>> _read(Ref ref, String view) async {
  final client = ref.watch(mcpClientProvider), args = {'action': 'schedule', 'options': {'view': view}};
  if (ref.watch(sourceProvider) != DataSource.cloud) {
    if (client == null) throw const ScheduleUnread();
    // Of a computer out of reach, what it last said. The cloud keeps none of it.
    final env = await client.read(SpecRepository.tool, args);
    return env.ok ? env.data : throw ScheduleUnread(env);
  }
  final chosen = ref.watch(scheduleComputerProvider), last = ref.watch(missionComputerProvider), told = ref.read(scheduleToldProvider), tell = ref.read(scheduleToldProvider.notifier);
  final places = _toAsk(await ref.watch(schedulePlacesProvider.future), chosen: chosen, last: last, told: told);
  ScheduleUnread? unread;
  // One with an earlier Specrails does not know of this: the next one may.
  for (final place in client == null ? const <OrderPlace>[] : places) {
    final env = await client!.call(SpecRepository.tool, {...args, 'on': place.id}, timeout: const Duration(seconds: 30));
    if (env.ok || _isOlder(env)) tell.by(place.id, isOlder: !env.ok);
    if (env.ok) return env.data;
    unread = ScheduleUnread(env);
    if (!unread.isOlder) break;
  }
  throw unread ?? const ScheduleUnread();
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
