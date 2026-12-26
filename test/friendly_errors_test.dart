import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/friendly_errors.dart';

void main() {
  testWidgets('Desktop failures read as plain words with a way forward', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    FriendlyError f(Object e) => friendlyError(ctx, e);

    expect(f('Core sessions are unavailable for demo-parity (degraded)').message, contains('Restarting Specrails Desktop'));
    expect(f('specrails_missions(card_decide): Intent needs Core agent sessions: …').message, contains('Restarting Specrails Desktop'));
    expect(f(Exception('Response timed out')).message, 'Desktop took too long to answer. Try again.');
    expect(f('Desktop is unreachable. Retry when connected.').message, contains("Can't reach Desktop"));
    final demo = f(StateError('Demo is read-only'));
    expect(demo.retryable, isFalse);
    expect(f(Exception('Something specific from Desktop')).message, 'Something specific from Desktop', reason: 'unknown text keeps its words, without the wrapper');
    expect(f('specrails_specs(record): invalid-state: The Spec is discarded.').message, 'The Spec is discarded.');
  });
}
