import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('running has its own colour on $brightness', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(brightness: brightness),
        home: Builder(builder: (c) {
          ctx = c;
          return const SizedBox();
        }),
      ));
      final c = ctx.colors;
      final running = statusColor(ctx, 'running');
      expect(running, c.info);
      expect(running, isNot(c.primary));
      expect(running, isNot(c.secondary));
      expect(running, isNot(statusColor(ctx, 'unknown')));
      expect(statusColor(ctx, 'in_progress'), running);
    });
  }
}
