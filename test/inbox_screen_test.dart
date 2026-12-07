import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/inbox_providers.dart';
import 'package:specrails_companion/features/inbox/inbox_screen.dart';

import 'inbox_test_support.dart';

Future<ProviderContainer> pumpInbox(WidgetTester tester, FakeInboxRepo repo, {String language = 'en', Size? size}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(inboxApp(repo: repo, home: const InboxScreen(), language: language, size: size));
  await tester.pump();
  await tester.pump();
  final container = ProviderScope.containerOf(tester.element(find.byType(InboxScreen)));
  addTearDown(() async => tester.pumpWidget(const SizedBox()));
  return container;
}

void main() {
  testWidgets('shows a spinner, then the empty state "Nothing needs you"', (tester) async {
    final repo = FakeInboxRepo();
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(inboxApp(repo: repo, home: const InboxScreen()));
    expect(find.byKey(const ValueKey('inbox-loading')), findsOneWidget);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('inbox-empty')), findsOneWidget);
    expect(find.text('Nothing needs you'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an unreadable inbox is an error with Retry, not an empty list', (tester) async {
    final repo = FakeInboxRepo()..inboxError = Exception('down');
    await pumpInbox(tester, repo);
    expect(find.byKey(const ValueKey('inbox-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox-empty')), findsNothing);
    repo
      ..inboxError = null
      ..items = [inboxItem('p1:question:r1')];
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('inbox-row-p1:question:r1')), findsOneWidget);
  });

  testWidgets('when a refresh fails the last inbox stays, marked offline', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1')];
    final container = await pumpInbox(tester, repo);
    expect(find.byKey(const ValueKey('inbox-offline-banner')), findsNothing);
    repo.inboxError = Exception('down');
    await container.read(inboxProvider.notifier).refresh();
    await tester.pump();
    expect(find.byKey(const ValueKey('inbox-offline-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox-row-p1:question:r1')), findsOneWidget);
  });

  testWidgets('rows are grouped by project and show kind, age, headline and primary action', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [
        inboxItem('p1:question:r1', title: 'Add dark mode · #12'),
        inboxItem('p2:failed:r2',
            projectId: 'p2',
            projectName: 'Project Two',
            kind: InboxKind.failed,
            title: 'Implement · #4',
            age: const Duration(hours: 3),
            diagnosis: const InboxDiagnosis(kind: 'provider_limit', confident: true),
            actions: const [InboxAction(InboxActionId.retry)],
            subject: 'run:two/r2'),
        inboxItem('p2:review:d9',
            projectId: 'p2', projectName: 'Project Two', kind: InboxKind.review, title: 'Rate limit · #14', actions: const [InboxAction(InboxActionId.createPr)], subject: 'delivery:two/d9'),
        inboxItem('p2:budget:cap-day', projectId: 'p2', projectName: 'Project Two', kind: InboxKind.budget, title: 'Project daily budget reached', actions: const []),
      ];
    await pumpInbox(tester, repo);
    expect(find.byKey(const ValueKey('inbox-group-p1')), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox-group-p2')), findsOneWidget);
    expect(find.textContaining('Agent question', findRichText: true), findsOneWidget);
    expect(find.textContaining('· 7 min ago', findRichText: true), findsWidgets);
    expect(find.textContaining('· 3 h ago', findRichText: true), findsOneWidget);
    expect(find.text("The AI provider's usage limit was reached"), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('inbox-primary-p1:question:r1')), matching: find.text('Answer')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('inbox-primary-p2:failed:r2')), matching: find.text('Retry')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('inbox-primary-p2:review:d9')), matching: find.text('Create draft PR')), findsOneWidget);
    // A row with no safe action says where to decide, and never offers merge/discard.
    expect(find.byKey(const ValueKey('inbox-desktop-only-p2:budget:cap-day')), findsOneWidget);
    expect(find.text('Merge'), findsNothing);
    expect(find.text('Discard'), findsNothing);
  });

  testWidgets('Answer opens the question, sends the answer and refreshes', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1')];
    await pumpInbox(tester, repo);
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:question:r1')));
    await tester.pumpAndSettle();
    expect(find.text('Which database should this use?'), findsOneWidget);
    final send = find.byKey(const ValueKey('answer-send'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull, reason: 'empty answer cannot be sent');
    await tester.enterText(find.byKey(const ValueKey('answer-field')), '  SQLite ');
    await tester.pump();
    repo.items = [];
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(repo.calls, contains('answer p1:question:r1 SQLite'));
    expect(find.text('Answer sent'), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox-empty')), findsOneWidget);
  });

  testWidgets('the Answer sheet explains a question that is no longer pending', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [inboxItem('p1:question:r1')]
      ..question = null;
    await pumpInbox(tester, repo);
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:question:r1')));
    await tester.pumpAndSettle();
    expect(find.text('Nothing is waiting for an answer any more.'), findsOneWidget);
    expect(find.byKey(const ValueKey('answer-send')), findsNothing);
  });

  testWidgets('a failed answer stays in the sheet with its text intact', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [inboxItem('p1:question:r1')]
      ..nextOutcome = const InboxFailed('offline');
    await pumpInbox(tester, repo);
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:question:r1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('answer-field')), 'yes');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('answer-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('answer-error')), findsOneWidget);
    expect(find.text('yes'), findsOneWidget);
  });

  group('Resume', () {
    final paused = inboxItem('p1:budget:r5', kind: InboxKind.budget, actions: const [InboxAction(InboxActionId.resume)], subject: 'run:one/r5');

    testWidgets('resumes in place', (tester) async {
      final repo = FakeInboxRepo()..items = [paused];
      await pumpInbox(tester, repo);
      await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:budget:r5')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('resume p1:budget:r5 ignore=false raise=null'));
      expect(find.text('Resumed'), findsOneWidget);
    });

    testWidgets('a run held at its cost cap asks Continue / Raise, then resumes with the choice', (tester) async {
      final repo = FakeInboxRepo()
        ..items = [paused]
        ..queuedOutcomes.add(const InboxOverBudget(period: 'run', budgetUsd: 5, spentUsd: 5.4));
      await pumpInbox(tester, repo);
      await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:budget:r5')));
      await tester.pumpAndSettle();
      expect(find.text(r'$5.40 spent of a $5.00 cap.'), findsOneWidget);
      // Suggested raise = spent + one more cap's worth.
      expect(tester.widget<TextField>(find.byKey(const ValueKey('runcap-amount'))).controller!.text, '10.40');
      await tester.tap(find.byKey(const ValueKey('runcap-ignore')));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('resume')).toList(), ['resume p1:budget:r5 ignore=false raise=null', 'resume p1:budget:r5 ignore=true raise=null']);
    });

    testWidgets('Raise needs an amount above what the run already spent', (tester) async {
      final repo = FakeInboxRepo()
        ..items = [paused]
        ..queuedOutcomes.add(const InboxOverBudget(period: 'run', budgetUsd: 5, spentUsd: 5.4));
      await pumpInbox(tester, repo);
      await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:budget:r5')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('runcap-amount')), '5.40');
      await tester.pump();
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('runcap-raise'))).onPressed, isNull);
      await tester.enterText(find.byKey(const ValueKey('runcap-amount')), '8');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('runcap-raise')));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('resume')).last, 'resume p1:budget:r5 ignore=false raise=8.0');
    });

    testWidgets('a resume Desktop holds for a yes shows its cost preview, then the cap choice still works', (tester) async {
      final repo = FakeInboxRepo()
        ..items = [paused]
        ..queuedOutcomes.addAll([
          heldFor('Continues Implement · #7. It starts AI work that costs money.', token: 'r-1'),
          const InboxOverBudget(period: 'run', budgetUsd: 5, spentUsd: 5.4),
          heldFor('Continues Implement · #7 without its cap.', token: 'r-2'),
          const InboxDone(),
        ]);
      await pumpInbox(tester, repo);
      await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:budget:r5')));
      await tester.pumpAndSettle();
      expect(find.text('Continues Implement · #7. It starts AI work that costs money.'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mcp-confirm-sheet')), matching: find.text('Resume')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('runcap-ignore')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('resume') || c.startsWith('confirm')).toList(),
          ['resume p1:budget:r5 ignore=false raise=null', 'confirm r-1', 'resume p1:budget:r5 ignore=true raise=null', 'confirm r-2']);
      expect(find.text('Resumed'), findsOneWidget);
    });

    testWidgets('backing out of Desktop\'s preview runs nothing', (tester) async {
      final repo = FakeInboxRepo()
        ..items = [paused]
        ..queuedOutcomes.add(heldFor('Continues Implement · #7.'));
      await pumpInbox(tester, repo);
      await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:budget:r5')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('confirm')), isEmpty);
      expect(find.text('Resumed'), findsNothing);
    });

    testWidgets('a daily budget that still holds points to Desktop instead of looping', (tester) async {
      final repo = FakeInboxRepo()
        ..items = [paused]
        ..nextOutcome = const InboxOverBudget(period: 'day', budgetUsd: 10, spentUsd: 11);
      await pumpInbox(tester, repo);
      await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:budget:r5')));
      await tester.pumpAndSettle();
      expect(find.text('A budget is still reached. Raise it on Desktop or wait for the reset.'), findsOneWidget);
      expect(find.byKey(const ValueKey('runcap-ignore')), findsNothing);
    });
  });

  testWidgets('Retry relaunches the exact source on its rail', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [inboxItem('p1:failed:r2', kind: InboxKind.failed, actions: const [InboxAction(InboxActionId.retry)], subject: 'run:one/r2')];
    await pumpInbox(tester, repo);
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:failed:r2')));
    await tester.pumpAndSettle();
    expect(repo.calls, contains('retry p1:failed:r2'));
    expect(find.text('Retry started'), findsOneWidget);
  });

  group('Create draft PR', () {
    final review = inboxItem('p1:review:d9', kind: InboxKind.review, actions: const [InboxAction(InboxActionId.createPr)], subject: 'delivery:one/d9', decision: 'on_review');

    testWidgets('Desktop asks first (its own preview), and Cancel does nothing', (tester) async {
      final repo = FakeInboxRepo()
        ..items = [review]
        ..queuedOutcomes.add(heldFor('Create the pull request: pushes the branch. It changes an external system.'));
      await pumpInbox(tester, repo);
      await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:review:d9')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mcp-confirm-sheet')), findsOneWidget);
      expect(find.text('Create a draft PR?'), findsOneWidget);
      expect(find.text('Create the pull request: pushes the branch. It changes an external system.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('confirm')), isEmpty);
      expect(find.text('Draft PR created'), findsNothing);
    });

    testWidgets('confirming creates it once', (tester) async {
      final repo = FakeInboxRepo()
        ..items = [review]
        ..queuedOutcomes.add(heldFor('Create the pull request.', token: 'pr-1'));
      await pumpInbox(tester, repo);
      await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:review:d9')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('create-pr') || c.startsWith('confirm')), ['create-pr p1:review:d9', 'confirm pr-1']);
      expect(find.text('Draft PR created'), findsOneWidget);
    });
  });

  testWidgets('a turned-off permission tier disables the button and says why', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [inboxItem('p1:question:r1', actions: const [InboxAction(InboxActionId.answer, enabled: false)])];
    await pumpInbox(tester, repo);
    final button = tester.widget<FilledButton>(find.byKey(const ValueKey('inbox-primary-p1:question:r1')));
    expect(button.onPressed, isNull);
    expect(find.byTooltip('Turned off in Desktop settings (Settings ▸ MCP)'), findsOneWidget);
  });

  testWidgets('a tier switched off after the list loaded is reported, not retried', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [inboxItem('p1:failed:r2', kind: InboxKind.failed, actions: const [InboxAction(InboxActionId.retry)], subject: 'run:one/r2')]
      ..nextOutcome = const InboxTierOff();
    await pumpInbox(tester, repo);
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:failed:r2')));
    await tester.pumpAndSettle();
    expect(find.text('This action is turned off in Desktop settings (Settings ▸ MCP).'), findsOneWidget);
  });

  testWidgets('state that moved on Desktop refreshes the list with a note', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [inboxItem('p1:failed:r2', kind: InboxKind.failed, actions: const [InboxAction(InboxActionId.retry)], subject: 'run:one/r2')]
      ..nextOutcome = const InboxStale();
    await pumpInbox(tester, repo);
    repo.items = [];
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:failed:r2')));
    await tester.pumpAndSettle();
    expect(find.text('That changed on Desktop. Refreshing.'), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox-empty')), findsOneWidget);
  });

  testWidgets('Snooze hides the row at once, records it on Desktop, and Undo restores it there', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1'), inboxItem('p1:question:r2', title: 'Other')];
    final container = await pumpInbox(tester, repo);
    await tester.tap(find.byKey(const ValueKey('inbox-more-p1:question:r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snooze for 1 hour'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox-row-p1:question:r1')), findsNothing);
    expect(find.byKey(const ValueKey('inbox-row-p1:question:r2')), findsOneWidget);
    expect(container.read(inboxCountProvider), 1);
    expect(repo.calls.where((c) => c.startsWith('answer')), isEmpty, reason: 'snooze is not a decision');
    expect(repo.calls, contains('snooze p1:question:r1 v1'), reason: 'shared with Desktop and MCP');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox-row-p1:question:r1')), findsOneWidget);
    expect(container.read(inboxCountProvider), 2);
    expect(repo.calls, contains('restore p1:question:r1'));
  });

  testWidgets('Mark as done hides the row and records Done on Desktop', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1'), inboxItem('p1:question:r2', title: 'Other')];
    final container = await pumpInbox(tester, repo);
    await tester.tap(find.byKey(const ValueKey('inbox-more-p1:question:r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as done'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox-row-p1:question:r1')), findsNothing);
    expect(container.read(inboxCountProvider), 1);
    expect(repo.calls, contains('done p1:question:r1 v1'));
    expect(find.text('Marked as done'), findsOneWidget);
  });

  testWidgets('against a Desktop without shared dismissals the snooze still holds on the phone', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [inboxItem('p1:question:r1')]
      ..dismissalsSupported = false;
    final container = await pumpInbox(tester, repo);
    final ok = await container.read(inboxSnoozeProvider.notifier).snooze(repo.items.first, DateTime.now().add(const Duration(hours: 1)));
    await tester.pump();
    expect(ok, isFalse);
    expect(find.byKey(const ValueKey('inbox-row-p1:question:r1')), findsNothing);
  });

  testWidgets('a snoozed row returns when its state version changes', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1', version: 'a')];
    final container = await pumpInbox(tester, repo);
    container.read(inboxSnoozeProvider.notifier).snooze(repo.items.first, DateTime.now().add(const Duration(hours: 1)));
    await tester.pump();
    expect(find.byKey(const ValueKey('inbox-row-p1:question:r1')), findsNothing);
    repo.items = [inboxItem('p1:question:r1', version: 'b')];
    await container.read(inboxProvider.notifier).refresh();
    await tester.pump();
    expect(find.byKey(const ValueKey('inbox-row-p1:question:r1')), findsOneWidget);
  });

  testWidgets('pull to refresh re-reads the inbox', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1')];
    await pumpInbox(tester, repo);
    final before = repo.calls.where((c) => c == 'inbox').length;
    await tester.fling(find.byType(ListView).first, const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(repo.calls.where((c) => c == 'inbox').length, greaterThan(before));
  });

  testWidgets('a focus request (notification tap) highlights that row', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1'), inboxItem('p1:question:r2', title: 'Other')];
    final container = await pumpInbox(tester, repo);
    container.read(inboxFocusProvider.notifier).focus('p1:question:r2');
    await tester.pump();
    await tester.pump();
    final row = tester.widget<AnimatedContainer>(find.byKey(const ValueKey('inbox-row-p1:question:r2')));
    expect((row.decoration as BoxDecoration).border!.top.color, isNot(equals(Theme.of(tester.element(find.byType(InboxScreen))).colorScheme.outline)));
    await tester.pump(const Duration(seconds: 2));
    expect(container.read(inboxFocusProvider), isNull);
  });

  for (final language in languageNames.keys) {
    testWidgets('the inbox renders in $language', (tester) async {
      final repo = FakeInboxRepo()..items = [inboxItem('p1:question:r1')];
      await pumpInbox(tester, repo, language: language);
      expect(find.text(translations[language]!['Answer']!), findsOneWidget);
      expect(find.textContaining(translations[language]!['Agent question']!, findRichText: true), findsOneWidget);
    });
  }

  testWidgets('the layout holds on a narrow phone in light theme without overflow', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [
        inboxItem('p1:failed:r2',
            kind: InboxKind.failed,
            title: 'A very long spec title that has to wrap onto a second line without breaking the layout · #4321',
            diagnosis: const InboxDiagnosis(kind: 'tests_failed', confident: true),
            actions: const [InboxAction(InboxActionId.retry)],
            subject: 'run:one/r2'),
      ];
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(inboxApp(repo: repo, home: const InboxScreen(), brightness: Brightness.light));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('inbox-row-p1:failed:r2')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
