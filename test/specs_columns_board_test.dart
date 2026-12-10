import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/board/specs_columns_board.dart';

Ticket _t(int id, String status) => Ticket(id: id, title: 'Spec $id', description: '', status: status, labels: const []);

void main() {
  testWidgets('every status is a column holding its specs', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(2000, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [ticketsProvider('p1').overrideWith((ref) async => [_t(1, 'todo'), _t(2, 'on_review'), _t(3, 'todo'), _t(4, 'done')])],
      child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: SpecsColumnsBoard(projectId: 'p1'))),
    ));
    await tester.pumpAndSettle();
    for (final s in ['draft', 'todo', 'in_progress', 'on_review', 'done', 'cancelled']) {
      expect(find.byKey(ValueKey('column-$s')), findsOneWidget, reason: s);
    }
    expect(find.descendant(of: find.byKey(const ValueKey('column-todo')), matching: find.textContaining('Spec 3')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('column-on_review')), matching: find.textContaining('Spec 2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
