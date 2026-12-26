import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/clock.dart';

/// The time of the conversation goes by with the frames of the test.
void useTestClock(WidgetTester tester) {
  final began = DateTime.now(), from = tester.binding.clock.now();
  timeSource = () => began.add(tester.binding.clock.now().difference(from));
  addTearDown(() => timeSource = DateTime.now);
}
