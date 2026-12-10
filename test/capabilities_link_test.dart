import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

class _Repo extends MissionRepository {
  _Repo() : super(RpcChannel((_) {}));
  bool online = false;
  @override
  Future<MobileCapabilities> capabilities() async {
    if (!online) throw MissionRequestException(0, 'offline');
    return const MobileCapabilities(version: 2, missions: true, mcp: {'specrails_missions': {'intent_hand_off'}});
  }
}

void main() {
  test('a capabilities read made before the link opened is read again once it does', () async {
    final repo = _Repo();
    final link = StreamController<LinkState>.broadcast();
    final container = ProviderContainer(overrides: [
      missionRepositoryProvider.overrideWithValue(repo),
      linkStateProvider.overrideWith((ref) => link.stream),
    ]);
    addTearDown(container.dispose);
    final sub = container.listen(mobileCapabilitiesProvider, (_, _) {});
    addTearDown(sub.close);
    expect(await container.read(mobileCapabilitiesProvider.future), isNull, reason: 'offline at start');
    repo.online = true;
    link.add(LinkState.online);
    await Future<void>.delayed(Duration.zero);
    final caps = await container.read(mobileCapabilitiesProvider.future);
    expect(caps?.canMcp('specrails_missions', 'intent_hand_off'), isTrue);
  });
}
