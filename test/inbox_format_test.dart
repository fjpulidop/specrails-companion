import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/spec_models.dart' show ruleNames;
import 'package:specrails_companion/features/inbox/inbox_format.dart';

// What a row of what waits says: what it is, what for and why, in the app's own words.

typedef Json = Map<String, dynamic>;

/// The rows that Desktop sends, as the phone words them: what each one waits for, its title and why.
Future<List<(String, String, String?)>> _said(WidgetTester tester, List<Json> rows) async {
  final said = <(String, String, String?)>[];
  await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
    said
      ..clear()
      ..addAll([
        for (final row in rows)
          if (InboxItem.fromMcp({'ref': 'inbox:p1:x', 'title': 'Cancel a booking', 'subject': 'spec:shop/7', ...row}) case final item?) (inboxKindLabel(context, item), inboxTitle(context, item), inboxHeadline(context, item)),
      ]);
    return const SizedBox();
  })));
  return said;
}

void main() {
  testWidgets('a yes that did not go ahead is told as that, with why and what to do', (tester) async {
    Json lapsed(String why, [Json more = const {}]) => {'kind': 'intent', 'detail': 'Who else is told?', 'intent': {'asks': 1, 'lapsed': {'then': 'live', 'at': '2030-01-01T10:00:00Z', 'why': why, ...more}}};
    final said = await _said(tester, [
      lapsed('changed'), lapsed('marks'), lapsed('unread'), lapsed('asks'), lapsed('a-new-one'), //
      lapsed('refused', {'code': 'to-decide', 'reason': 'As the agent is told.'}),
      lapsed('refused', {'code': 'being-built', 'reason': 'As the agent is told.'}),
      lapsed('refused', {'code': 'no-repository', 'reason': 'no-repository', 'details': ['7']}),
    ]);
    expect({for (final row in said) row.$1}, {'Your yes did not go ahead'});
    expect([for (final row in said) row.$3], [
      'It has changed since. Read it again and decide',
      'Auto Check would still change something in it',
      'It could not be read. Say yes again to have it read once more',
      'Who else is told?',
      'It has changed since. Read it again and decide',
      'There is something to decide before it can start',
      'Its mission is building another Spec',
      '#7 does not say which repositories it is built in. Choose them on the Spec.',
    ]);
  });

  testWidgets('what an hour waits for says what it is, and it is done where the whole night is', (tester) async {
    Json of(String kind, String why, [int count = 1]) => {'kind': kind, 'subject': 'schedule:g1', 'schedule': {'why': why, 'count': count}, 'state': {'hold': {'reason': 'Sign in to Codex.'}}};
    final said = await _said(tester, [of('missing', 'missing'), of('left', 'over'), of('left', 'over', 3), of('left', 'spend', 2)]);
    expect([for (final row in said) row.$1], ['Something is missing before it starts', 'It did not start and waits for you', '3 Specs did not start', 'Work paused']);
    expect({for (final row in said) row.$3}, {'Sign in to Codex.'});
    final item = InboxItem.fromMcp({'ref': 'inbox:p1:x', 'title': 'Cancel a booking', ...of('left', 'over')})!;
    expect((isOfSchedule(item), inboxOpens(tester.element(find.byType(SizedBox)), item)), (true, 'Open Scheduled'));
  });

  testWidgets('a row says which screen it opens, as Desktop calls it, and nothing where it has none', (tester) async {
    final opens = <String?>[];
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      opens
        ..clear()
        ..addAll([
          for (final (kind, subject) in [('intent', 'spec:shop/7'), ('intent', 'chain:shop/K1'), ('finished', 'chain:shop/K1'), ('chain', 'chain:shop/K1'), ('stopped', 'spec:shop/7'), ('mission', 'mission:m1'), ('limit', '')])
            inboxOpens(context, InboxItem.fromMcp({'ref': 'inbox:p1:x', 'title': 'Cancel a booking', 'kind': kind, 'subject': subject})!),
        ]);
      return const SizedBox();
    })));
    expect(opens, ['Open Intent', 'Open plan', 'Open plan', 'Open chain', 'Open Spec', 'Open mission', null]);
  });

  testWidgets('an Intent and a plan say what they wait for', (tester) async {
    expect(await _said(tester, [
      {'kind': 'intent', 'intent': {'asks': 0}},
      {'kind': 'intent', 'intent': {'asks': 0}, 'subject': 'chain:shop/K1'},
      {'kind': 'intent', 'detail': 'Who else is told?', 'intent': {'asks': 1}},
      {'kind': 'intent', 'detail': 'Who else is told?', 'intent': {'asks': 3}},
      {'kind': 'start', 'start': {'reason': 'fatal: HEAD', 'code': 'repository_has_no_commits'}},
    ]), [
      ('An Intent waits for your word', 'Cancel a booking', null),
      ('A plan waits for your word', 'Cancel a booking', null),
      ('One question waits for you', 'Cancel a booking', 'Who else is told?'),
      ('3 questions wait for you', 'Cancel a booking', 'Who else is told?'),
      ('It could not start', 'Cancel a booking', 'This project’s repository has no commits yet. Make the first one, and build it again.'),
    ]);
  });

  testWidgets('a chain says how it is and how far, and a finished plan that something of it is not merged', (tester) async {
    Json chain(String kind, String standing, int done) => {'kind': kind, 'title': 'Reports', 'subject': 'chain:shop/K1', 'chain': {'id': 'K1', 'standing': standing, 'done': done, 'total': 3}, 'state': {'hold': {'kind': 'chain', 'reason': 'As Desktop says it.'}}};
    expect(await _said(tester, [chain('chain', 'held', 1), chain('chain', 'stopped', 1), chain('finished', 'done', 3)]), [
      ('Chain held', 'Reports', '1 of 3 Specs done'),
      ('Chain waiting on a stopped Spec', 'Reports', '1 of 3 Specs done'),
      ('Plan finished', 'Reports', '3 of 3 Specs done · not merged yet'),
    ]);
  });

  testWidgets('a plan that is held because one of its Specs could not start says which one, and why in the app’s words', (tester) async {
    Json held(Json start) => {'kind': 'chain', 'title': 'Reports', 'subject': 'chain:shop/K1', 'detail': 'Spec #4 could not be started: as it is written down.', 'chain': {'id': 'K1', 'standing': 'held', 'heldStart': {'spec': 4, 'reason': 'As it came.', ...start}, 'done': 0, 'total': 2}};
    expect([for (final row in await _said(tester, [held({'code': 'repository_has_no_commits'}), held({'code': 'no-repository', 'details': ['4']}), held({})])) row.$3], [
      '#4 could not start. This project’s repository has no commits yet. Make the first one, and build it again.',
      '#4 could not start. #4 does not say which repositories it is built in. Choose them on the Spec.',
      '#4 could not start. As it came.',
    ]);
  });

  testWidgets('a limit is named in the app’s words, and says how much of it is spent', (tester) async {
    final said = await _said(tester, [
      for (final scope in ['project', 'desktop'])
        for (final period in ['day', 'week', 'month']) {'kind': 'limit', 'title': 'As Desktop calls it', 'limit': {'scope': scope, 'period': period, 'limitUsd': 20, 'spentUsd': 21.5}},
    ]);
    expect([for (final row in said) row.$2], ['Project daily limit reached', 'Project weekly limit reached', 'Project monthly limit reached', 'App-wide daily limit reached', 'App-wide weekly limit reached', 'App-wide monthly limit reached']);
    expect({for (final row in said) (row.$1, row.$3)}, {('Work paused', '\$21.50 of \$20.00 spent')});
  });

  testWidgets('what a computer that left was building names it, and a mission without a name says so', (tester) async {
    final said = await _said(tester, [
      {'kind': 'abandoned', 'computer': 'Studio', 'why': 'As Desktop says it.'},
      {'kind': 'mission', 'title': 'Untitled mission', 'untitled': true, 'subject': 'mission:m1', 'detail': "API Error: Can't reach the API server"},
    ]);
    expect(said.first, ('Nobody is building it any more', 'Cancel a booking', 'Studio was building it and is no longer one of your computers. You can continue it on the computer.'));
    // The error of its provider is in the mission: here, what to do.
    expect(said.last, ('Connection lost · waiting for you', 'Untitled mission', 'Waiting ended. Retry when the network is back.'));
  });

  testWidgets('no rule is shown as it is written in the code, nor one this app does not know', (tester) async {
    final said = await _said(tester, [
      for (final rule in [...ruleNames.keys, 'tooManyCooks']) {'kind': 'stopped', 'stop': {'rule': rule, 'reason': rule == 'tooManyCooks' ? 'Three agents were at it.' : ''}},
      {'kind': 'stopped', 'detail': 'budget', 'rule': 'budget'},
    ]);
    for (final rule in [...ruleNames.keys, 'tooManyCooks']) {
      expect([for (final row in said) row.$3 ?? ''].where((why) => why.contains(RegExp('\\b$rule\\b')) && rule.contains(RegExp('[A-Z]'))), isEmpty, reason: rule);
    }
    expect(said[ruleNames.length].$3, 'Three agents were at it.');
    expect({for (final row in said) row.$1}, {'Spec stopped'});
  });

  testWidgets('why the person is asked comes from Desktop only when this app has nothing better to say', (tester) async {
    Json hold(String kind, Json row) => {...row, 'kind': kind, 'state': {'hold': {'kind': kind, 'reason': 'As Desktop says it.'}}};
    expect([for (final row in await _said(tester, [hold('delivery', {'delivery': {'waits': 'word'}}), hold('delivery', {'delivery': {'waits': 'findings'}}), hold('intent', {}), hold('later', {}), {'kind': 'delivery', 'state': {'hold': {'kind': 'elsewhere', 'reason': 'Studio has it.'}}}])) (row.$1, row.$3)], [
      ('Ready: waits for your word', null),
      ('Review findings still block it', null),
      ('An Intent waits for your word', null),
      ('Needs you', 'As Desktop says it.'),
      ('Ready: waits for your word', 'Studio has it.'),
    ]);
  });
}
