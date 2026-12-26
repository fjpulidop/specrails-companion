import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

void main() {
  test('a tier refusal reads as the Settings ▸ MCP hint, other failures keep their error', () {
    final tier = RpcResult(403, {'error': 'tier_disabled', 'tier': 'ai-spawn'});
    expect(tier.tierDisabled, isTrue);
    expect(tier.errorText, 'AI runs are turned off in Desktop settings (Settings ▸ MCP ▸ AI spawn)');
    expect(RpcResult(403, {'error': 'tier_disabled', 'tier': 'write'}).errorText, contains('▸ Write'));
    expect(RpcResult(403, {'error': 'tier_disabled', 'tier': 'destructive'}).errorText, contains('▸ Destructive'));
    expect(RpcResult(403, {'error': 'tier_disabled'}).errorText, tierDisabledMessage);
    expect(RpcResult(403, {'error': 'Forbidden: project not allowed'}).errorText, 'Forbidden: project not allowed');
    expect(RpcResult(500, null).errorText, 'HTTP 500');
  });

  test('the hint is translated in every locale', () {
    for (final entry in translations.entries) {
      for (final key in [tierDisabledMessage, for (final t in ['ai-spawn', 'write', 'destructive']) tierDisabledMessageFor(t)]) {
        expect(entry.value[key], isNotNull, reason: '${entry.key}: $key');
      }
    }
  });

  test('a tier refusal never reads as lost mission access', () {
    expect(MissionRequestException(403, tierDisabledMessage, tierDisabled: true).revokesAccess, isFalse);
    expect(MissionRequestException(403, 'Forbidden').revokesAccess, isTrue);
    expect(MissionRequestException(401, 'Unauthorized').revokesAccess, isTrue);
    expect(MissionRequestException(409, 'busy').revokesAccess, isFalse);
  });
}
