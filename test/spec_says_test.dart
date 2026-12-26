import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/features/specs/intent_state.dart';
import 'package:specrails_companion/features/specs/spec_actions.dart';
import 'package:specrails_companion/features/specs/spec_panel.dart';
import 'package:specrails_companion/features/specs/spec_words.dart';
import 'spec_test_support.dart';

// What Desktop answers in names and codes is said in the app's own words, and one that it does not know is never shown.

typedef Json = Map<String, dynamic>;
Finder _by(String key) => find.byKey(ValueKey(key));

/// What [words] are on a screen.
Future<T> _on<T>(WidgetTester tester, T Function(BuildContext context) words) async {
  late T said;
  await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
    said = words(context);
    return const SizedBox();
  })));
  return said;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 7; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The panel of a Spec that stands like this, over a Desktop that answers what changes it with [answers].
Future<FakeSpecMcp> _panel(WidgetTester tester, Json standing, {Json Function(String op)? answers}) async {
  tester.view..physicalSize = const Size(430, 3000)..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final mcp = FakeSpecMcp((op, _) => op == 'state' ? standing : answers?.call(op!) ?? {});
  await tester.pumpWidget(specApp(mcp, const SpecPanel(projectId: 'p1', specId: 7)));
  await _settle(tester);
  return mcp;
}

Future<void> _press(WidgetTester tester, String key) async {
  await tester.tap(_by(key));
  await _settle(tester);
}

/// The lines under what [key] names, in their order.
List<String> _texts(WidgetTester tester, String key) => [for (final text in tester.widgetList<Text>(find.descendant(of: _by(key), matching: find.byType(Text)))) text.data ?? text.textSpan!.toPlainText()];

void main() {
  group('why a delivery did not go out', () {
    testWidgets('is said by its name, with what it is about', (tester) async {
      const said = {
        'amendments': '',
        'no-proof': 'C1, C2 have no proof yet.',
        'not-accepted': 'The proofs of C1, C2 run commands written elsewhere that have not been accepted on the computer.',
        'asked-since': 'C1, C2 were added or changed while it was being checked: they still have to be built and shown.',
        'not-shown': 'What ran does not show that C1, C2 are met.',
        'checks-fail': 'Something fails because of this change. The last verification says what.',
        'cannot-run': 'The checks could not run: something is missing on the computer. The last verification says what.',
        'not-finished': 'The checks did not finish.',
        'changed-meanwhile': 'The work changed while it was being checked. Deliver it again once nobody is writing in it.',
      };
      for (final MapEntry(key: why, value: words) in said.entries) {
        final (one, all) = await _on(tester, (context) => (notDeliveredText(context, {'why': why, 'refs': ['A1'], 'reason': 'As the agent is told.'}), notDeliveredText(context, {'why': why, 'refs': ['C1', 'C2'], 'reason': 'As the agent is told.'})));
        expect(one, isNot(contains('As the agent')), reason: why);
        if (words.isNotEmpty) expect(all, words);
      }
      final about = await _on(tester, (context) => [
        for (final (why, list) in [('findings', 'findings'), ('no-reviews-left', 'findings'), ('remarks', 'remarks')])
          for (final ids in [['R1'], ['R1', 'R4']]) notDeliveredText(context, {'why': why, list: [for (final id in ids) {'id': id, 'text': 'It loses the date.'}]}),
      ]);
      expect(about, [
        'R1 is a review finding that blocks.',
        'R1, R4 are review findings that block.',
        'The reviews ran out and R1 still blocks.',
        'The reviews ran out and R1, R4 still block.',
        'The review approves. R1 takes a minute to put right: its agent does it before delivering.',
        'The review approves. R1, R4 take a minute to put right: its agent does it before delivering.',
      ]);
      // One this app has no words for is told as it came.
      expect(await _on(tester, (context) => (notDeliveredText(context, {'why': 'a-new-one', 'reason': 'Its licence is missing. '}), notDeliveredText(context, {}))), ('Its licence is missing.', ''));
    });

    final passes = standingJson(recordJson(state: 'building', over: {'mode': 'live'}));
    testWidgets('is told where they asked for it, as what it is', (tester) async {
      var answer = <String, dynamic>{'delivered': false, 'step': 'review', 'why': 'findings', 'findings': [{'id': 'R1'}], 'reason': 'As the agent is told.'};
      await _panel(tester, passes, answers: (op) => op == 'deliver' ? answer : {});
      await _press(tester, 'spec-deliver');
      expect(find.text('It was not delivered: R1 is a review finding that blocks.'), findsOneWidget);
      // It is approved, and its agent is at the little that is left: nothing went wrong.
      answer = {'delivered': false, 'step': 'review', 'why': 'remarks', 'remarks': [{'id': 'R2'}]};
      ScaffoldMessenger.of(tester.element(find.byType(SpecPanel))).removeCurrentSnackBar();
      await _settle(tester);
      await _press(tester, 'spec-deliver');
      expect(find.text('The review approves. R2 takes a minute to put right: its agent does it before delivering.'), findsOneWidget);
    });
  });

  testWidgets('given out, how it stands says it and nothing goes over what comes next; not given out, they are told wherever they went', (tester) async {
    final passes = standingJson(recordJson(state: 'building', over: {'mode': 'live'}));
    var answer = <String, dynamic>{'delivered': true};
    final mcp = await _panel(tester, passes, answers: (op) => op == 'deliver' ? answer : {});
    tester.takeAnnouncements();
    await _press(tester, 'spec-deliver');
    expect([for (final one in tester.takeAnnouncements()) one.message], ['Delivered.']);
    expect(find.byType(SnackBar), findsNothing);
    answer = {'delivered': false, 'step': 'review', 'why': 'findings', 'findings': [{'id': 'R1'}]};
    final answers = mcp.busy = Completer<void>();
    await tester.tap(_by('spec-deliver'));
    // On another screen by the time it answers.
    tester.state<NavigatorState>(find.byType(Navigator)).pushReplacement(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: SizedBox()))).ignore();
    await _settle(tester);
    expect([tester.any(find.byType(SpecPanel)), tester.any(find.byType(SnackBar))], [false, false]);
    answers.complete();
    await _settle(tester);
    expect(find.text('#7 · It was not delivered: R1 is a review finding that blocks.'), findsOneWidget);
  });

  group('why it stopped', () {
    Future<(String, String)> said(WidgetTester tester, Json stop) => _on(tester, (context) => (stopHeadline(context, SpecStop.fromJson(stop)!), stopDetail(context, SpecStop.fromJson(stop)!)));

    testWidgets('is said by its rule, and in the words of whoever wrote it when somebody did', (tester) async {
      expect(await said(tester, {'rule': 'missionElsewhere', 'reason': 'mission-elsewhere'}), ('Stopped by: Its mission is on another computer', 'Another computer goes on with its mission, so nobody was building it. Its work is where it was: launch the Spec again and a new mission builds it.'));
      expect((await said(tester, {'rule': 'missionArchived', 'reason': 'x'})).$2, startsWith('Its mission was archived or deleted'));
      expect((await said(tester, {'rule': 'cardDeleted', 'reason': 'x'})).$2, startsWith('It was deleted while it was being built.'));
      expect((await said(tester, {'rule': 'personOnly', 'reason': 'It needs the key of the shop. '})).$2, 'It needs the key of the shop.');
      // The rule of a newer Desktop has no name here: neither is it shown as it is written in the code.
      expect(await said(tester, {'rule': 'tooManyCooks', 'reason': 'Three agents were at it.'}), ('Stopped', 'Three agents were at it.'));
    });

    testWidgets('comes after why its agent could not work, when that was it, and then it is launched as it was', (tester) async {
      for (final (code, begins) in [('signin', 'Its agent could not work: your AI provider asks you to sign in.'), ('notStarted', 'Its agent did not even start'), ('silent', 'Its agent ended time after time'), ('failed', 'Its agent failed time after time before doing anything. This is what it said: “Overloaded.”')]) {
        expect((await said(tester, {'rule': 'noProgress', 'code': code, 'reason': 'Overloaded.'})).$2, startsWith(begins));
      }
      Json stopped(Json stop) => standingJson(recordJson(state: 'stopped', over: {'mode': 'alone', 'conversationId': 'conv-1', 'stop': stop}));
      List<(String, bool)> offers() => [for (final key in ['spec-stopped-resume', 'spec-stopped-relaunch']) (_texts(tester, key).single, tester.any(find.descendant(of: _by(key), matching: find.byType(FilledButton))))];
      await _panel(tester, stopped({'rule': 'noProgress', 'code': 'signin', 'reason': ''}));
      expect(offers(), [('Take it up live', false), ('Relaunch…', true)]);
      await _press(tester, 'spec-stopped-relaunch');
      expect(find.text('Leave it to build alone, on a rail'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await _panel(tester, stopped({'rule': 'budget', 'reason': ''}));
      expect(offers(), [('Take it up live', true), ('Relaunch with more margin…', false)]);
    });
  });

  group('on a rail', () {
    testWidgets('what its supervisor did is said, and nothing of what this app has no words for', (tester) async {
      await _panel(tester, standingJson(recordJson(state: 'delivered', over: {'mode': 'alone'}), over: {
        'supervisor': {'log': [{'code': 'started'}, {'code': 'ended-mission'}, {'code': 'called-the-moon'}, {'code': 'finished', 'checks': 'none'}]},
      }));
      expect(find.text('It gave the agent its first turn.'), findsOneWidget);
      expect(find.textContaining('its mission is archived or no longer on the computer that built it'), findsOneWidget);
      expect(find.text('Delivered, and there are no checks to wait for: the rail is over.'), findsOneWidget);
      expect(find.textContaining('called-the-moon'), findsNothing);
    });

    testWidgets('how it stands and what it did last are never a code', (tester) async {
      final (standing, last) = await _on(tester, (context) => (railStandingLabel(context, 'on-the-moon'), railLastText(context, RailRow.fromJson({'id': 7, 'last': {'code': 'called-the-moon'}}))));
      expect((standing, last), ('On a rail', 'Working alone'));
    });
  });

  testWidgets('a finding that is open says whom it harms, and what is to become of it', (tester) async {
    Json finding(String id, [Json over = const {}]) => {'id': id, 'text': 'What it is.', 'state': 'open', ...over};
    await _panel(tester, standingJson(recordJson(state: 'building', over: {
      'reviews': [{'round': 1, 'kind': 'full', 'approved': false}],
      'findings': [
        finding('R1', {'blocking': true, 'harm': 'twice', 'file': 'src/pay.ts', 'line': 4}),
        finding('R2', {'blocking': true, 'harm': 'boredom'}),
        finding('R3', {'blocking': false, 'quick': true}),
        finding('R4', {'blocking': false, 'quick': true, 'left': 'The old printer needs it.'}),
      ],
    })));
    expect([for (final id in ['R1', 'R2', 'R3', 'R4']) _texts(tester, 'spec-finding-$id').skip(1).toList()], [
      ['Blocks: something would happen twice', 'src/pay.ts:4'],
      ['Blocks'],
      ['Note · takes a minute to put right'],
      ['Note', 'Left as it is: The old printer needs it.'],
    ]);
  });

  testWidgets('a decision that another took the place of is struck, and what is still empty is said', (tester) async {
    Json decision(String id, String text, [Json over = const {}]) => {'id': id, 'text': text, 'reason': 'Why.', 'by': 'agent', ...over};
    await _panel(tester, standingJson(recordJson(state: 'building', over: {
      'decisions': [
        decision('D1', 'In euros.', {'replacedBy': 'D2'}),
        decision('D2', 'In the currency of the shop.', {'replaces': ['D1']}),
        decision('D3', 'The phone of the shop is left empty.', {'beforePublishing': true}),
        decision('D4', 'So is its address.', {'beforePublishing': true, 'filledIn': {'at': '2030-01-01T10:00:00Z', 'by': 'person'}}),
      ],
    })));
    TextDecoration? struck(String text) => tester.widget<Text>(find.text(text)).style?.decoration;
    expect([struck('D1  In euros.'), struck('D2  In the currency of the shop.')], [TextDecoration.lineThrough, isNot(TextDecoration.lineThrough)]);
    for (final said in ['replaced by D2', 'the agent · instead of D1', 'the agent · still empty: you fill it in', 'the agent · filled in']) {
      expect(find.text(said), findsOneWidget, reason: said);
    }
  });

  group('what only they can give', () {
    final empty = [{'id': 'D3', 'text': 'The phone of the shop is left empty.', 'reason': '', 'by': 'agent', 'beforePublishing': true}];
    testWidgets('waits for them once it can be delivered, and saying that it is there is one press', (tester) async {
      final record = recordJson(state: 'delivered', over: {'mode': 'alone', 'delivery': {'pullRequests': []}, 'decisions': empty});
      final mcp = await _panel(tester, standingJson(record));
      expect(_texts(tester, 'spec-task-fill-in-D3'), ['The phone of the shop is left empty.', 'Only you can give it. Tell its agent what it is, or write it in yourself, before anybody else sees this.', 'It is filled in']);
      await _press(tester, 'spec-filled-in-D3');
      expect(mcp.changes, [{'op': 'filled_in', 'decision': 'D3', 'ref': '7'}]);
      final standing = SpecStanding.fromJson(standingJson(record, over: {'summary': {...summaryJson(record), 'toFillIn': 1}}));
      expect((standing.summary.needsPerson, standing.record.toFillIn.single.id), (true, 'D3'));
    });

    test('does not while something else is left: it holds nothing back', () {
      List<String> tasks(String state, List<Json> gaps) => [for (final task in SpecStanding.fromJson(standingJson(recordJson(state: state, over: {'mode': 'live', 'decisions': empty}), over: {'gaps': gaps})).personTasks) task.key];
      expect([tasks('building', [{'kind': 'review'}]), tasks('building', []), tasks('delivered', [])], [isEmpty, ['deliver', 'D3'], ['D3']]);
    });
  });

  testWidgets('where it can be seen is beside the question about delivering it, and only what the phone can open', (tester) async {
    await _panel(tester, standingJson(recordJson(state: 'building', over: {'mode': 'live'}), over: {'seeAt': {'local': 'http://localhost:3000', 'network': ['http://192.168.1.20:3000']}}));
    expect(find.descendant(of: _by('spec-task-deliver'), matching: _by('spec-see-at-http://192.168.1.20:3000')), findsOneWidget);
    expect(find.textContaining('localhost'), findsNothing);
  });

  testWidgets('a command written on another computer proves nothing until it is accepted on the one that runs it', (tester) async {
    await _panel(tester, standingJson(recordJson(state: 'building', over: {'mode': 'alone', 'proofs': [{'criterionId': 'C1', 'kind': 'test', 'command': {'command': 'npm', 'args': ['test']}, 'passedOn': 'h1'}]}), over: {
      'candidateHash': 'h1',
      'gaps': [{'kind': 'proof', 'refs': ['C1'], 'notAccepted': true}],
    }));
    expect(find.descendant(of: _by('spec-criterion-C1'), matching: find.text('Nothing shows it yet')), findsOneWidget);
    expect(find.text('The proof of C1 runs a command written elsewhere that has not been accepted on the computer.'), findsOneWidget);
  });

  testWidgets('one that is being built is stopped from its menu, once they say yes', (tester) async {
    final mcp = await _panel(tester, standingJson(recordJson(state: 'building', over: {'mode': 'live'}), over: {'gaps': [{'kind': 'review'}]}));
    await _press(tester, 'spec-panel-more');
    await _press(tester, 'spec-more-stop');
    expect(mcp.changes, isEmpty);
    await _press(tester, 'spec-confirm');
    expect(mcp.changes, [{'op': 'stop', 'ref': '7'}]);
  });

  testWidgets('a refusal that has to do with their other computers is said in the app’s words, and who has it as Desktop says it', (tester) async {
    Future<String?> said(String code, String message) => _on(tester, (context) => specRefusalText(context, McpEnvelope.fromJson({'ok': false, 'error': {'code': 'conflict', 'message': message, 'backendCode': code}}, tool: 'specrails_specs')));
    expect(await said('cloud-offline', 'The cloud cannot be reached. Look for no way around it.'), 'The computer has no connection with the cloud, and this project needs it to start. Try again when it is back.');
    expect(await said('cloud-slow-down', 'Too much has been asked.'), 'Too much has been asked of Specrails Cloud in a short time. Try again in a moment.');
    expect(await said('foreign-pull-request', 'The pull request x does not belong here: tell the person.'), 'Its pull request does not belong to any repository of this project, so nothing was done to it.');
    expect(await said('earlier-work-elsewhere', 'Spec #12, which goes before it, is not merged yet.'), 'The work of Spec #12 is not on the computer yet. Merge its pull request and try again.');
    // Only Desktop names the computer: its sentence is left as it is.
    expect(await said('built-elsewhere', 'Tower #2 is building it.'), isNull);
  });

  testWidgets('why an assistant could not do its part is said only when this app has words for it', (tester) async {
    final said = await _on(tester, (context) => [for (final why in ['quota', 'network', 'provider', 'signin', 'ECONNRESET', null]) awayReason(context, why)]);
    expect(said, ['The provider’s usage limit is used up.', 'There is no connection to the provider.', 'The provider’s service is not working.', 'The provider asks you to sign in.', null, null]);
  });
}
