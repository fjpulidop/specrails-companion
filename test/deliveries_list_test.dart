import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/delivery_models.dart';
import 'package:specrails_companion/features/deliveries/deliveries_screen.dart';

DeliverySummary _d(String ref, String spec, String created, {String? outcome, String label = 'Discarded'}) =>
    DeliverySummary.fromJson({'ref': ref, 'title': 'Simple page', 'label': label, 'status': 'x', 'specs': [spec], 'createdAt': created, 'outcome': ?outcome})!;

void main() {
  test('SQLite times are read as UTC; ISO times keep their zone', () {
    expect(parseDeskTime('2026-12-07 12:36:33')!.toUtc(), DateTime.utc(2026, 12, 7, 12, 36, 33));
    expect(parseDeskTime('2026-12-07T12:36:33.000Z')!.toUtc(), DateTime.utc(2026, 12, 7, 12, 36, 33));
    expect(parseDeskTime('2026-12-07T13:36:33+01:00')!.toUtc(), DateTime.utc(2026, 12, 7, 12, 36, 33));
    expect(parseDeskTime(null), isNull);
    expect(parseDeskTime(''), isNull);
  });

  test('deliveries of the same specs are numbered as attempts, oldest first', () {
    final items = [
      _d('c', 'spec:p/2', '2026-12-07 14:03:32', label: 'Integrated'),
      _d('b', 'spec:p/2', '2026-12-07 12:55:37', outcome: 'failed'),
      _d('a', 'spec:p/2', '2026-12-07 12:36:33', outcome: 'failed'),
      _d('solo', 'spec:p/9', '2026-12-06 10:00:00'),
    ];
    final out = {for (final (item, attempt) in withAttempts(items)) item.ref: attempt};
    expect(out['a'], (1, 3));
    expect(out['b'], (2, 3));
    expect(out['c'], (3, 3));
    expect(out['solo'], isNull);
    // The list keeps Desktop's order.
    expect([for (final (item, _) in withAttempts(items)) item.ref], ['c', 'b', 'a', 'solo']);
  });

  testWidgets('a tile says why it failed, which attempt it is and when', (tester) async {
    final item = _d('b', 'spec:p/2', '2026-12-07 12:55:37', outcome: 'failed');
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(body: DeliveryTile(item: item, attempt: (2, 3), onTap: () {})),
    ));
    expect(find.text('Discarded · Implementation failed'), findsOneWidget);
    final when = tester.widget<Text>(find.byKey(const ValueKey('delivery-when-b'))).data!;
    expect(when, startsWith('Attempt 2 of 3 · '));
    expect(when, contains(':'));
  });

  testWidgets('a delivery that is the only one of its specs shows just its date', (tester) async {
    final item = _d('solo', 'spec:p/9', '2026-12-06 10:00:00', label: 'Integrated');
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(body: DeliveryTile(item: item, onTap: () {})),
    ));
    expect(find.text('Integrated'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('delivery-when-solo'))).data, isNot(contains('Attempt')));
  });
}
