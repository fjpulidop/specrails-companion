import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

void main() {
  test('a tier refusal reads as the Settings ▸ MCP hint, other failures keep their error', () {
    final tier = RpcResult(403, {'error': 'tier_disabled', 'tier': 'ai-spawn'});
    expect(tier.tierDisabled, isTrue);
    expect(tier.errorText, tierDisabledMessage);
    expect(RpcResult(403, {'error': 'Forbidden: project not allowed'}).errorText, 'Forbidden: project not allowed');
    expect(RpcResult(500, null).errorText, 'HTTP 500');
  });

  test('the hint is translated in every locale', () {
    for (final entry in translations.entries) {
      expect(entry.value[tierDisabledMessage], isNotNull, reason: entry.key);
    }
  });

  test('a tier refusal never reads as lost mission access', () {
    expect(MissionRequestException(403, tierDisabledMessage, tierDisabled: true).revokesAccess, isFalse);
    expect(MissionRequestException(403, 'Forbidden').revokesAccess, isTrue);
    expect(MissionRequestException(401, 'Unauthorized').revokesAccess, isTrue);
    expect(MissionRequestException(409, 'busy').revokesAccess, isFalse);
  });
}
