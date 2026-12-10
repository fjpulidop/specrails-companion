import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/context_ring.dart';

void main() {
  test('a mission reads its context usage as the provider reported it', () {
    final m = Mission.fromJson({'id': 'm', 'contextUsage': {'usedTokens': 18612, 'windowTokens': 200000, 'percent': 9.3, 'compacted': true}});
    expect((m.context!.used, m.context!.window, m.context!.percent, m.context!.compacted, m.context!.known), (18612, 200000, 9.3, true, true));
    expect(Mission.fromJson({'id': 'm'}).context, isNull);
    expect(Mission.fromJson({'id': 'm', 'contextUsage': {'usedTokens': null, 'windowTokens': 200000, 'percent': null}}).context!.known, isFalse);
  });

  test('token counts read short', () {
    expect(compactTokens(18612), '18.6k');
    expect(compactTokens(200000), '200k');
    expect(compactTokens(1000000), '1M');
    expect(compactTokens(950), '950');
  });
}
