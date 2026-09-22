import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/demo_repository.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/board/spec_status_control.dart';

class Repo extends DemoRepository {
  String? status;
  bool succeed = true;
  @override
  Future<bool> patchTicket(
    String pid,
    int tid, {
    String? status,
    String? priority,
    String? title,
  }) async {
    this.status = status;
    return succeed;
  }
}

void main() {
  for (final success in [true, false]) {
    testWidgets('review to done only updates display after success=$success', (
      tester,
    ) async {
      final repo = Repo()..succeed = success;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [repoProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: Scaffold(
              body: SpecStatusControl(
                projectId: 'p',
                ticketId: 1,
                status: 'on_review',
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('On Review'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(repo.status, 'done');
      expect(
        find.widgetWithText(OutlinedButton, success ? 'Done' : 'On Review'),
        findsOneWidget,
      );
      expect(
        find.text(
          success ? 'Status updated' : 'Could not update status. Try again.',
        ),
        findsOneWidget,
      );
    });
  }
}
