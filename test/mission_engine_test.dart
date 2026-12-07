import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mission_models.dart';

void main() {
  test("a mission reads its effort, so the model sheet opens on it", () {
    final set = Mission.fromJson({'id': 'm', 'provider': 'claude', 'model': 'claude-opus', 'reasoning_effort': 'high'});
    expect((set.model, set.effort), ('claude-opus', 'high'));
    final plain = Mission.fromJson({'id': 'm', 'reasoning_effort': null});
    expect((plain.model, plain.effort), (null, null));
  });
}
