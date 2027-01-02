import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/inbox_providers.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/inbox/inbox_screen.dart';
import 'package:specrails_companion/features/specs/spec_chain.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';

import 'inbox_test_support.dart';

/// Paired with a computer called Studio.
class _Paired extends DesktopNotifier {
  @override
  DesktopConnection? build() => const DesktopConnection(token: 't', hubName: 'Studio', hubInstanceId: 'h', deviceId: 'd');
}

Future<ProviderContainer> pumpInbox(WidgetTester tester, FakeInboxRepo repo, {String language = 'en', Size? size, FakeInboxMcp? mcp, MobileCapabilities caps = phoneCaps, InboxScreen home = const InboxScreen(), List<Override> overrides = const []}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(inboxApp(repo: repo, home: home, language: language, size: size, mcp: mcp ?? FakeInboxMcp(), caps: caps, overrides: overrides));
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
    await tester.pumpWidget(inboxApp(repo: repo, home: const InboxScreen(), caps: phoneCaps));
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
      ..items = [inboxItem('p1:stopped:12')];
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('inbox-row-p1:stopped:12')), findsOneWidget);
  });

  testWidgets('when a refresh fails the last inbox stays, marked offline', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:stopped:12')];
    final container = await pumpInbox(tester, repo);
    expect(find.byKey(const ValueKey('inbox-offline-banner')), findsNothing);
    repo.inboxError = Exception('down');
    await container.read(inboxProvider.notifier).refresh();
    await tester.pump();
    expect(find.byKey(const ValueKey('inbox-offline-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox-row-p1:stopped:12')), findsOneWidget);
  });

  testWidgets('rows are grouped by project and show kind, age, why and Desktop\'s recommended move', (tester) async {
    final network = [
      offerOf('network.resume', 'Retry now', 'specrails_missions', {'action': 'network_wait', 'ref': 'mission:m1', 'options': {'op': 'resume'}}, tier: 'ai-spawn'),
      offerOf('open', 'Open the mission', 'specrails_missions', {'action': 'get', 'ref': 'mission:m1'}, tier: 'read'),
    ];
    final repo = FakeInboxRepo()
      ..items = [
        inboxItem('p1:stopped:12', title: 'Add dark mode'),
        inboxItem('p2:mission:m1', projectId: 'p2', projectName: 'Project Two', kind: InboxKind.mission, title: 'Checkout', why: 'Codex could not be reached.', age: const Duration(hours: 3), subject: 'mission:m1', offers: network, recommended: 'network.resume'),
        inboxItem('p2:limit:day', projectId: 'p2', projectName: 'Project Two', kind: InboxKind.limit, title: 'Daily limit reached', why: 'The project spent \$20.00 of \$20.00 today.', subject: null, offers: const []),
      ];
    await pumpInbox(tester, repo);
    expect(find.byKey(const ValueKey('inbox-group-p1')), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox-group-p2')), findsOneWidget);
    expect(find.textContaining('Spec stopped', findRichText: true), findsOneWidget);
    expect(find.textContaining('Connection lost', findRichText: true), findsOneWidget);
    expect(find.textContaining('Work paused', findRichText: true), findsOneWidget);
    expect(find.textContaining('3 h ago', findRichText: true), findsOneWidget);
    expect(find.text('Waiting ended. Retry when the network is back.'), findsOneWidget, reason: 'what to do, in the words of its mission');
    // Desktop recommends no move for a stopped Spec: no one-tap button, its options instead.
    expect(find.byKey(const ValueKey('inbox-primary-p1:stopped:12')), findsNothing);
    expect(find.byKey(const ValueKey('inbox-options-p1:stopped:12')), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Retry now'), findsOneWidget);
  });

  testWidgets('the recommended move runs its own call, then the inbox is read again', (tester) async {
    final mcp = FakeInboxMcp();
    final repo = FakeInboxRepo()
      ..items = [
        inboxItem('p1:mission:m1', kind: InboxKind.mission, subject: 'mission:m1', recommended: 'network.resume', offers: [
          offerOf('network.resume', 'Retry now', 'specrails_missions', {'action': 'network_wait', 'ref': 'mission:m1', 'options': {'op': 'resume'}}, tier: 'ai-spawn'),
        ]),
      ];
    await pumpInbox(tester, repo, mcp: mcp);
    final reads = repo.calls.where((c) => c == 'inbox').length;
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:mission:m1')));
    await tester.pumpAndSettle();
    expect(mcp.ran.single.$1, 'specrails_missions');
    expect(mcp.ran.single.$2, containsPair('action', 'network_wait'));
    expect(mcp.ran.single.$2['options'], {'op': 'resume'});
    expect(repo.calls.where((c) => c == 'inbox').length, greaterThan(reads));
  });

  testWidgets('a move Desktop holds for a yes shows its preview, then runs once with the token; backing out runs nothing', (tester) async {
    McpEnvelope held() => McpEnvelope.fromJson({
      'v': 2,
      'ok': false,
      'summary': 'Confirm.',
      'error': {
        'code': 'confirmation_required',
        'confirmToken': 'tok-1',
        'preview': {'effect': 'Delivers the Spec: a commit, a push and a draft pull request.', 'reversible': false},
        'resend': {'tool': 'specrails_specs', 'args': {'action': 'record', 'ref': 'spec:one/12', 'options': {'op': 'deliver'}}},
      },
    });
    final mcp = FakeInboxMcp()..queued.add(held());
    final repo = FakeInboxRepo()
      ..items = [
        inboxItem('p1:delivery:12', kind: InboxKind.delivery, recommended: 'deliver', offers: [
          offerOf('deliver', 'Deliver', 'specrails_specs', {'action': 'record', 'ref': 'spec:one/12', 'options': {'op': 'deliver'}}, needsConfirm: true),
        ]),
      ];
    await pumpInbox(tester, repo, mcp: mcp);
    // The row's spinner turns while the sheet asks: pump, do not settle.
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:delivery:12')));
    await settle();
    expect(find.text('Delivers the Spec: a commit, a push and a draft pull request.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle();
    expect(mcp.ran.length, 1, reason: 'only the first, held call');

    mcp.queued.addAll([held(), const McpEnvelope(ok: true, summary: 'Delivered.')]);
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:delivery:12')));
    await settle();
    await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
    await settle();
    expect(mcp.ran.last.$2['confirm'], 'tok-1');
    expect(mcp.ran.where((c) => c.$2['confirm'] != null).length, 1);
  });

  testWidgets('a move whose permission tier is off is disabled; one the phone may not make is left to the options', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [
        inboxItem('p1:delivery:12', kind: InboxKind.delivery, recommended: 'deliver', offers: [
          offerOf('deliver', 'Deliver', 'specrails_specs', {'action': 'record', 'ref': 'spec:one/12', 'options': {'op': 'deliver'}}, off: true),
        ]),
        inboxItem('p1:later:o1', kind: InboxKind.other, subject: null, recommended: 'webhook.test', offers: [
          offerOf('webhook.test', 'Try the webhook', 'specrails_integrations', {'action': 'webhook_test', 'id': 'o1'}),
        ]),
      ];
    await pumpInbox(tester, repo);
    expect(tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('inbox-primary-p1:delivery:12'))).onPressed, isNull);
    expect(find.byKey(const ValueKey('inbox-primary-p1:later:o1')), findsNothing, reason: 'webhook_test stays on Desktop');
    expect(find.byKey(const ValueKey('inbox-options-p1:later:o1')), findsOneWidget);
  });

  testWidgets('a move refused because a spend limit is used up says why and what to do', (tester) async {
    final mcp = FakeInboxMcp()
      ..next = McpEnvelope.fromJson({
        'v': 2,
        'ok': false,
        'summary': 'The daily spend limit of the project is used up.',
        'error': {
          'code': 'budget_exceeded',
          'message': 'The daily spend limit of the project is used up.',
          'budget': {'scope': 'project', 'period': 'day', 'budgetUsd': 20, 'spentUsd': 21, 'action': 'Raise it in the spend limits, or wait until tomorrow.'},
        },
      });
    final repo = FakeInboxRepo()
      ..items = [
        inboxItem('p1:stopped:12', recommended: 'build.alone', offers: stoppedOffers('spec:one/12')),
      ];
    await pumpInbox(tester, repo, mcp: mcp);
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:stopped:12')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('The daily spend limit of the project is used up. Raise it in the spend limits, or wait until tomorrow.'), findsOneWidget);
  });

  testWidgets('a row opens what it is about: its mission', (tester) async {
    String? opened;
    final repo = FakeInboxRepo()..items = [inboxItem('p1:mission:m1', kind: InboxKind.mission, subject: 'mission:m1', offers: const [])];
    await pumpInbox(tester, repo, home: InboxScreen(onOpenMission: (pid, name, mission) => opened = '$pid/$name/$mission'));
    await tester.tap(find.byKey(const ValueKey('inbox-open-p1:mission:m1')));
    await tester.pumpAndSettle();
    expect(opened, 'p1/Project One/m1');
  });

  testWidgets('an engine to be signed in says where, with nothing to press: it is put right on its computer', (tester) async {
    const said = 'API Error: 401 The token of this session is over. Whoever has the account has to sign in again before anything else can be asked, and this answer says it at length.';
    final retry = [offerOf('engine.retry', 'Retry', 'specrails_specs', {'action': 'record', 'ref': 'spec:one/7', 'options': {'op': 'retry'}})];
    InboxItem row(String id, String title, InboxEngine engine) => inboxItem('p1:engine:$id', kind: InboxKind.engine, title: title, detail: said, why: 'Run it in a terminal on this computer, then press “Retry”.', subject: 'spec:one/7', offers: retry, recommended: 'engine.retry', engine: engine);
    final repo = FakeInboxRepo()
      ..items = [
        row('claude', 'Claude', const InboxEngine(of: 'claude', why: 'signin', command: 'claude auth login')),
        row('local-2', 'Workstation', const InboxEngine(of: 'local-2', why: 'signin')),
        row('git', 'Git', const InboxEngine(of: 'git', why: 'signin', command: 'gh auth login')),
        row('git-key', 'Git', const InboxEngine(of: 'git', why: 'signin')),
        row('codex', 'Codex', const InboxEngine(of: 'codex', why: 'engine')),
      ];
    await pumpInbox(tester, repo, home: const InboxScreen(), overrides: [desktopProvider.overrideWith(_Paired.new)], size: const Size(390, 2400));
    Text words(String id) => tester.widget<Text>(find.byKey(ValueKey('inbox-headline-p1:engine:$id')));
    expect(words('claude').data, 'Sign in to Claude on Studio. The Specs that wait for it go on by themselves.');
    expect(words('local-2').data, 'Sign in to Workstation on Studio. The Specs that wait for it go on by themselves.');
    // It is GitHub that asks when its own program can sign in. A key of git, and an engine that fails, say it better themselves.
    expect(words('git').data, 'Sign in to GitHub on Studio. The Specs that wait for it go on by themselves.');
    expect((words('git-key').data, words('codex').data), (said, said));
    expect(words('codex').maxLines, isNull);
    for (final (needs, times) in [('Sign-in needed', 2), ('Git needs you', 2), ('The agent keeps failing', 1)]) {
      expect(find.text('$needs · 7 min ago'), findsNWidgets(times));
    }
    for (final key in ['inbox-primary-', 'inbox-options-', 'inbox-desktop-only-']) {
      expect(find.byWidgetPredicate((widget) => '${widget.key}'.contains(key)), findsNothing, reason: key);
    }
    // It can be put aside, and it opens a Spec that waits for it.
    expect(find.byKey(const ValueKey('inbox-more-p1:engine:claude')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inbox-open-p1:engine:claude')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byWidgetPredicate((widget) => widget is SpecScreen && widget.specId == 7), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('an Intent that waits says what for and opens its card: nobody agrees to it from the list', (tester) async {
    final yes = [offerOf('agree.live', 'Build it with me', 'specrails_specs', {'action': 'record', 'ref': 'spec:one/7', 'options': {'op': 'agree', 'then': 'live'}}, tier: 'ai-spawn')];
    final repo = FakeInboxRepo()
      ..items = [
        inboxItem('p1:intent:7', kind: InboxKind.intent, title: 'Cancel a booking', detail: 'Who else is told?', why: 'One question only you can answer holds it back.', subject: 'spec:one/7', offers: yes, recommended: 'agree.live'),
        // What Desktop says of it is what the row says already, in fewer words.
        inboxItem('p1:intent:K1', kind: InboxKind.intent, title: 'Points', why: 'The plan is ready and waits for your yes.', subject: 'chain:one/K1', offers: yes, recommended: 'agree.live'),
      ];
    for (final (id, says, shows) in [('p1:intent:7', 'Who else is told?', (Widget widget) => widget is SpecScreen && widget.specId == 7), ('p1:intent:K1', 'A plan waits for your word', (Widget widget) => widget is ChainScreen && widget.chainId == 'K1')]) {
      final mcp = FakeInboxMcp();
      await pumpInbox(tester, repo, mcp: mcp);
      expect(find.textContaining(says, findRichText: true), findsOneWidget);
      expect(find.textContaining('waits for your yes'), findsNothing);
      for (final key in ['inbox-primary-$id', 'inbox-options-$id']) {
        expect(find.byKey(ValueKey(key)), findsNothing);
      }
      await tester.tap(find.byKey(ValueKey('inbox-open-$id')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byWidgetPredicate(shows), findsOneWidget);
      expect(mcp.ran, isEmpty);
      // What its card was reading gives up.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 31));
    }
  });

  testWidgets('what was saved and could not start says why, and is built from there', (tester) async {
    final build = offerOf('build.alone', 'Build it alone', 'specrails_specs', {'action': 'record', 'ref': 'spec:one/7', 'options': {'op': 'start', 'mode': 'alone'}}, tier: 'ai-spawn');
    final repo = FakeInboxRepo()..items = [inboxItem('p1:start:7', kind: InboxKind.start, title: 'Cancel a booking', why: 'It is saved, but it could not start: every rail is busy.', subject: 'spec:one/7', offers: [build], recommended: 'build.alone')];
    final mcp = FakeInboxMcp();
    await pumpInbox(tester, repo, mcp: mcp);
    expect([find.textContaining('It could not start'), find.text('It is saved, but it could not start: every rail is busy.')], [findsOneWidget, findsOneWidget]);
    await tester.tap(find.byKey(const ValueKey('inbox-primary-p1:start:7')));
    await tester.pump();
    await tester.pump();
    expect(mcp.ran, hasLength(1));
  });

  testWidgets('what a computer that left was building says so whole, and is continued on the one the phone is linked to', (tester) async {
    const why = 'Studio had the whole chain K1 and is not in the account any more: it can only be read until another computer continues it.';
    final goOn = {'action': 'profiles', 'ref': 'chain:one/K1', 'options': {'op': 'take_over'}};
    final offers = [offerOf('take_over', 'Continue on this computer', 'specrails_projects', goOn)];
    final mcp = FakeInboxMcp()..opened['inbox:p1:abandoned:K1'] = McpEnvelope(ok: true, summary: why, offers: offers);
    final repo = FakeInboxRepo()..items = [inboxItem('p1:abandoned:K1', kind: InboxKind.abandoned, title: 'Points', why: why, subject: 'chain:one/K1', offers: offers, recommended: 'take_over')];
    await pumpInbox(tester, repo, mcp: mcp, overrides: [desktopProvider.overrideWith(_Laptop.new)], caps: const MobileCapabilities(version: 3, missions: true, control: true, mcp: {'specrails_inbox': {'list', 'open'}, 'specrails_projects': {'profiles'}}));
    expect(find.textContaining('Nobody is building it any more'), findsOneWidget);
    expect(tester.widget<Text>(find.text(why)).maxLines, isNull);
    expect(find.text('Continue on Laptop'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inbox-open-p1:abandoned:K1')));
    await tester.pumpAndSettle();
    expect(find.text('Continue on this computer'), findsNothing, reason: 'read on the phone, that would be the phone');
    await tester.tap(find.text('Continue on Laptop').last);
    await tester.pumpAndSettle();
    expect(mcp.ran.single.$1, 'specrails_projects');
    expect(mcp.ran.single.$2, goOn);
  });

  testWidgets('See options opens the item and runs the move picked there', (tester) async {
    final mcp = FakeInboxMcp();
    final offers = stoppedOffers('spec:one/12');
    mcp.opened['inbox:p1:stopped:12'] = McpEnvelope(ok: true, summary: 'Stopped by its limit.', offers: offers);
    final repo = FakeInboxRepo()..items = [inboxItem('p1:stopped:12', offers: offers)];
    await pumpInbox(tester, repo, mcp: mcp);
    await tester.tap(find.byKey(const ValueKey('inbox-options-p1:stopped:12')));
    await tester.pumpAndSettle();
    expect(find.text('Stopped by its limit.'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('inbox-offer-build.alone')));
    await tester.pumpAndSettle();
    expect(mcp.ran.single.$2, {'action': 'record', 'ref': 'spec:one/12', 'options': {'op': 'start', 'mode': 'alone'}});
    expect(find.byKey(const ValueKey('inbox-offer-build.alone')), findsNothing, reason: 'the sheet closes once the move ran');
  });

  testWidgets('Snooze hides the row at once, records it on Desktop, and Undo restores it there', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:stopped:12'), inboxItem('p1:stopped:14', title: 'Other', subject: 'spec:one/14')];
    final container = await pumpInbox(tester, repo);
    await tester.tap(find.byKey(const ValueKey('inbox-more-p1:stopped:12')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snooze for 1 hour'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox-row-p1:stopped:12')), findsNothing);
    expect(find.byKey(const ValueKey('inbox-row-p1:stopped:14')), findsOneWidget);
    expect(container.read(inboxCountProvider), 1);
    expect(repo.calls, contains('snooze p1:stopped:12 v1'), reason: 'shared with Desktop and MCP');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox-row-p1:stopped:12')), findsOneWidget);
    expect(container.read(inboxCountProvider), 2);
    expect(repo.calls, contains('restore p1:stopped:12'));
  });

  testWidgets('Mark as done hides the row and records Done on Desktop', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:stopped:12'), inboxItem('p1:stopped:14', title: 'Other', subject: 'spec:one/14')];
    final container = await pumpInbox(tester, repo);
    await tester.tap(find.byKey(const ValueKey('inbox-more-p1:stopped:12')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as done'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox-row-p1:stopped:12')), findsNothing);
    expect(container.read(inboxCountProvider), 1);
    expect(repo.calls, contains('done p1:stopped:12 v1'));
    expect(find.text('Marked as done'), findsOneWidget);
  });

  testWidgets('against a Desktop without shared dismissals the snooze still holds on the phone', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [inboxItem('p1:stopped:12')]
      ..dismissalsSupported = false;
    final container = await pumpInbox(tester, repo);
    final ok = await container.read(inboxSnoozeProvider.notifier).snooze(repo.items.first, DateTime.now().add(const Duration(hours: 1)));
    await tester.pump();
    expect(ok, isFalse);
    expect(find.byKey(const ValueKey('inbox-row-p1:stopped:12')), findsNothing);
  });

  testWidgets('a snoozed row returns when its state version changes', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:stopped:12', version: 'a')];
    final container = await pumpInbox(tester, repo);
    container.read(inboxSnoozeProvider.notifier).snooze(repo.items.first, DateTime.now().add(const Duration(hours: 1)));
    await tester.pump();
    expect(find.byKey(const ValueKey('inbox-row-p1:stopped:12')), findsNothing);
    repo.items = [inboxItem('p1:stopped:12', version: 'b')];
    await container.read(inboxProvider.notifier).refresh();
    await tester.pump();
    expect(find.byKey(const ValueKey('inbox-row-p1:stopped:12')), findsOneWidget);
  });

  testWidgets('pull to refresh re-reads the inbox', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:stopped:12')];
    await pumpInbox(tester, repo);
    final before = repo.calls.where((c) => c == 'inbox').length;
    await tester.fling(find.byType(ListView).first, const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(repo.calls.where((c) => c == 'inbox').length, greaterThan(before));
  });

  testWidgets('a focus request (notification tap) highlights that row', (tester) async {
    final repo = FakeInboxRepo()..items = [inboxItem('p1:stopped:12'), inboxItem('p1:stopped:14', title: 'Other', subject: 'spec:one/14')];
    final container = await pumpInbox(tester, repo);
    container.read(inboxFocusProvider.notifier).focus('p1:stopped:14');
    await tester.pump();
    await tester.pump();
    final row = tester.widget<AnimatedContainer>(find.byKey(const ValueKey('inbox-row-p1:stopped:14')));
    expect((row.decoration as BoxDecoration).border!.top.color, isNot(equals(Theme.of(tester.element(find.byType(InboxScreen))).colorScheme.outline)));
    await tester.pump(const Duration(seconds: 2));
    expect(container.read(inboxFocusProvider), isNull);
  });

  for (final language in languageNames.keys) {
    testWidgets('the inbox renders in $language', (tester) async {
      final repo = FakeInboxRepo()..items = [inboxItem('p1:stopped:12')];
      await pumpInbox(tester, repo, language: language);
      expect(find.text(translations[language]!['See options']!), findsOneWidget);
      expect(find.textContaining(translations[language]!['Spec stopped']!, findRichText: true), findsOneWidget);
    });
  }

  testWidgets('the layout holds on a narrow phone in light theme without overflow', (tester) async {
    final repo = FakeInboxRepo()
      ..items = [
        inboxItem('p1:mission:m2',
            kind: InboxKind.mission,
            title: 'A very long mission title that has to wrap onto a second line without breaking the layout · #4321',
            why: 'Waiting for the network ended: the provider could not be reached for thirty minutes.',
            subject: 'mission:m2',
            recommended: 'network.resume',
            offers: [offerOf('network.resume', 'Retry now and continue where it stopped', 'specrails_missions', {'action': 'network_wait', 'ref': 'mission:m2', 'options': {'op': 'resume'}})]),
      ];
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(inboxApp(repo: repo, home: const InboxScreen(), brightness: Brightness.light, caps: phoneCaps));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('inbox-row-p1:mission:m2')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

class _Laptop extends DesktopNotifier {
  @override
  DesktopConnection? build() => const DesktopConnection(token: 't', hubName: 'Laptop', hubInstanceId: 'h1', deviceId: 'd1');
}
