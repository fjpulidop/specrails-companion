import 'dart:math';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mission_models.dart' show MobileCapabilities;
import 'package:specrails_companion/data/mission_providers.dart' show canSpecProvider, mobileCapabilitiesProvider;
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/data/spec_repository.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/specs/spec_panel.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/features/specs/spec_merge.dart';
import 'package:specrails_companion/features/specs/spec_ui.dart' show SpecButton;

import 'package:specrails_companion/widgets/action_dock.dart';
import 'package:specrails_companion/widgets/common.dart' show FadesOut;
import 'intent_test_support.dart' show openOn;
import 'spec_test_support.dart';

const _url = 'https://github.com/acme/app/pull/28';
Map<String, dynamic> _pr(String state) => {'url': _url, 'number': 28, 'state': state, 'draft': true, 'headSha': 'a' * 40, 'base': 'main'};

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _DelayedDelivery extends FakeSpecMcp {
  final mergeRead = Completer<void>();
  final delivery = Completer<void>();
  int sends = 0;
  _DelayedDelivery() : super((op, _) => switch (op) {
    'merge_state' => {'merge': {'state': 'ready', 'pullRequests': [_pr('ready')]}},
    'deliver' => {'delivered': true},
    _ => {},
  });

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    final op = args['options']?['op'];
    if (op == 'merge_state') await mergeRead.future;
    if (op == 'deliver') {
      sends++;
      await delivery.future;
    }
    return super.call(tool, args, timeout: timeout);
  }
}

/// Answers each look at whether it can be merged when its turn in [looks] is completed.
class _Asked extends FakeSpecMcp {
  final List<Completer<Map<String, dynamic>>> looks;
  _Asked(this.looks) : super((_, _) => {});

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    if (args['options']?['op'] != 'merge_state') return super.call(tool, args, timeout: timeout);
    final data = await (looks..add(Completer())).last.future;
    return McpEnvelope.fromJson({'v': 2, 'ok': data['error'] == null, 'summary': '', 'data': data, 'error': ?data['error']}, tool: tool);
  }
}

/// It takes its time to say which chains there are.
class _LateChains extends FakeSpecMcp {
  final Completer<void> chains;
  _LateChains(this.chains, super.answer);

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    if (args['options']?['op'] == 'chains') await chains.future;
    return super.call(tool, args, timeout: timeout);
  }
}

void main() {
  testWidgets('C5 a late merge status cannot unlock an in-flight redelivery', (tester) async {
    final mcp = _DelayedDelivery();
    final pending = SpecStanding.fromJson(standingJson(recordJson(state: 'delivered'), over: {'undelivered': true}));
    final controller = DockController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(specApp(mcp, SpecMergeRow(projectId: 'p1', specId: 7, controller: controller, pending: pending)));
    await _settle(tester);
    final send = find.byKey(const ValueKey('spec-redeliver'));
    await tester.tap(send);
    await _settle(tester);
    expect(mcp.sends, 1);
    mcp.mergeRead.complete();
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-merge-action')), findsOneWidget);
    final button = find.descendant(of: send, matching: find.byType(FilledButton));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(find.descendant(of: send, matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    await tester.tap(send);
    expect(mcp.sends, 1);
    mcp.delivery.complete();
    await _settle(tester);
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  });

  testWidgets('says why its pull request could not be opened, and has only that done again', (tester) async {
    Map<String, dynamic> held([String? why]) => {'state': 'waiting', 'reason': 'not-opened', 'pullRequests': <Object>[], 'unopened': [{'repositoryId': 'app', 'branch': 'feat/7', 'why': ?why}]};
    var tries = 0;
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'merge_state' => {'merge': held()},
      'open_pr' => {'merge': ++tries == 1 ? held('signed-out') : {'state': 'ready', 'pullRequests': [_pr('ready')]}},
      _ => {},
    });
    await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', chainId: 'K2')));
    await _settle(tester);
    String detail() => tester.widget<Text>(find.byKey(const ValueKey('spec-merge-detail'))).data!;
    final action = find.byKey(const ValueKey('spec-merge-action'));
    expect(find.text('The pull request of feat/7 could not be opened'), findsOneWidget);
    expect(detail(), startsWith('It was not noted why.'));
    expect(find.descendant(of: action, matching: find.text('Try again')), findsOneWidget);
    await tester.tap(action);
    await _settle(tester);
    expect(detail(), contains('gh auth login'));
    await tester.tap(action);
    await _settle(tester);
    expect(find.text('#28 can be merged into main'), findsOneWidget);
    expect([for (final change in mcp.changes) (change['op'], change['chain'])], [('open_pr', 'K2'), ('open_pr', 'K2')]);
  });

  testWidgets('one that could not be read says so, and is read again', (tester) async {
    var answers = false;
    final mcp = FakeSpecMcp((op, _) => answers ? {'merge': {'state': 'ready', 'pullRequests': [_pr('ready')]}} : {'error': {'code': 'offline', 'message': 'x'}});
    await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-merge-unread')), findsOneWidget);
    answers = true;
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-merge-unread')), findsNothing);
    expect(find.text('#28 can be merged into main'), findsOneWidget);
  });

  group('while the dock is looked at, and may become another one, the halo runs round it', () {
    final halo = find.byKey(const ValueKey('running-halo')), asking = find.byKey(const ValueKey('spec-merge-asking')), dock = find.byKey(const ValueKey('spec-merge-dock'));
    final merge = find.byKey(const ValueKey('spec-merge-action'));
    const says = 'Looking at whether it can be merged…';
    final ready = <String, dynamic>{'merge': {'state': 'ready', 'pullRequests': [_pr('ready')]}};

    /// A Desktop that answers each look at the merge when it is told to.
    Future<List<Completer<Map<String, dynamic>>>> open(WidgetTester tester, {Widget? tools = const Text('Attach'), bool settling = false}) async {
      final looks = <Completer<Map<String, dynamic>>>[], controller = DockController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(specApp(_Asked(looks), SpecMergeRow(projectId: 'p1', specId: 7, controller: controller, toolsAlone: tools, settling: settling)));
      await _settle(tester);
      return looks;
    }

    Future<void> goBy(WidgetTester tester) async {
      await _settle(tester);
      await _settle(tester);
    }

    testWidgets('from when it opens until it is known, and then the same dock says that it can be merged', (tester) async {
      final looks = await open(tester);
      expect([find.text('Delivered'), halo, asking, dock], everyElement(findsOneWidget));
      expect(merge, findsNothing);
      final element = tester.element(dock);
      // Folded, its only line says it too.
      await tester.tap(find.text('Delivered'));
      await _settle(tester);
      expect([asking, find.text('Delivered')], everyElement(findsNothing));
      await tester.tap(find.text(says));
      await _settle(tester);
      looks.single.complete(ready);
      await goBy(tester);
      expect([find.text('#28 can be merged into main'), merge], everyElement(findsOneWidget));
      expect([halo, asking], everyElement(findsNothing));
      expect(identical(tester.element(dock), element), isTrue, reason: 'it turns into it, and is not another one in its place');
      // What is known is made sure of from time to time, and nobody is told.
      await tester.pump(mergeRefreshEvery);
      await _settle(tester);
      expect(looks.length, 2);
      expect(halo, findsNothing);
    });

    testWidgets('with nothing to merge it says delivered and is still', (tester) async {
      final looks = await open(tester, tools: const Wrap(children: [Text('Attach')]));
      final side = tester.getTopLeft(asking).dx;
      expect(halo, findsOneWidget);
      expect(tester.getTopLeft(find.text('Attach')).dx, side);
      looks.single.complete({'merge': {'state': 'none', 'pullRequests': <Object>[]}});
      await goBy(tester);
      expect(find.text('Delivered'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Attach')).dx, side, reason: 'it stays where it was');
      expect([halo, asking], everyElement(findsNothing));
    });

    testWidgets('with nothing else to do in it, it is there only while it is looked at', (tester) async {
      final looks = await open(tester, tools: null);
      expect([halo, asking], everyElement(findsOneWidget));
      looks.single.complete({'merge': {'state': 'none', 'pullRequests': <Object>[]}});
      await goBy(tester);
      expect(dock, findsNothing);
    });

    testWidgets('one that was not read stands still, and runs again when it is tried again', (tester) async {
      final looks = await open(tester), unread = find.byKey(const ValueKey('spec-merge-unread'));
      looks.single.complete({'error': {'code': 'offline', 'message': 'x'}});
      await goBy(tester);
      expect(unread, findsOneWidget);
      expect(halo, findsNothing);
      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect([halo, asking], everyElement(findsOneWidget));
      expect(unread, findsNothing);
      looks.last.complete(ready);
      await goBy(tester);
      expect(merge, findsOneWidget);
      expect(halo, findsNothing);
    });

    testWidgets('as long as GitHub is at it, and not when something else holds it back', (tester) async {
      for (final (reason, runs) in [('checks-pending', true), ('checking', true), ('needs-review', false), ('conflict', false)]) {
        await tester.pumpWidget(const SizedBox());
        final looks = await open(tester);
        looks.single.complete({'merge': {'state': 'waiting', 'reason': reason, 'pullRequests': [_pr(reason)]}});
        await goBy(tester);
        expect(find.text('#28 cannot be merged yet'), findsOneWidget);
        expect(halo, runs ? findsOneWidget : findsNothing, reason: reason);
      }
    });

    testWidgets('until it is known whether a chain has it', (tester) async {
      final looks = await open(tester, settling: true);
      looks.single.complete({'merge': {'state': 'none', 'reason': 'in-chain', 'pullRequests': <Object>[]}});
      await goBy(tester);
      expect([halo, asking], everyElement(findsOneWidget));
    });

    testWidgets('on the page of a Spec, until its chains are read', (tester) async {
      final chains = Completer<void>();
      final record = recordJson(state: 'delivered', over: {'mode': 'alone', 'delivery': {'prUrl': _url, 'pullRequests': [{'repositoryId': 'app', 'branch': 'feat/7', 'prUrl': _url}]}});
      final mcp = _LateChains(chains, (op, _) => switch (op) {
        'state' => standingJson(record, over: {'standing': 'delivered'}),
        'merge_state' => {'merge': {'state': 'none', 'reason': 'in-chain', 'pullRequests': <Object>[]}},
        'chains' => {'chains': <Object>[]},
        _ => {},
      });
      await openOn(tester, mcp, const SpecScreen(projectId: 'p1', specId: 7), size: const Size(390, 844));
      await goBy(tester);
      expect(halo, findsOneWidget);
      chains.complete();
      await goBy(tester);
      expect(halo, findsNothing);
    });
  });

  for (final blocked in [false, true]) {
    testWidgets('C5 C6 pending changes share one dock with merge, findings=$blocked', (tester) async {
      tester.view.physicalSize = const Size(390, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var pending = true;
      var delivering = false;
      final record = recordJson(state: 'delivered', over: {
        'mode': 'live',
        'problem': 'A long description. ' * 120,
        'delivery': {'prUrl': _url, 'deliveredAt': '2026-12-20T08:00:00Z'},
        if (blocked) 'reviews': [
          {'kind': 'full'},
          {'kind': 'check'},
          {'kind': 'check', 'at': '2026-12-20T09:00:00Z'},
        ],
      });
      final mcp = FakeSpecMcp((op, args) {
        if (op == 'state') {
          return standingJson(record, over: {
            'undelivered': pending,
            'delivering': delivering,
            if (blocked && pending) 'gaps': [
              {'kind': 'findings', 'refs': ['R11']},
            ],
          });
        }
        if (op == 'merge_state') return {'merge': {'state': 'ready', 'pullRequests': [_pr('ready')]}};
        if (op == 'deliver') {
          pending = false;
          return {'delivered': true};
        }
        if (op == 'merge') {
          return {
            'error': {
              'code': 'confirmation_required',
              'message': 'Confirm',
              'confirmToken': 'tok-2',
              'preview': {'effect': 'Merge the published version.', 'class': 'irreversible', 'reversible': false},
              'resend': {'tool': 'specrails_specs', 'args': args},
            },
          };
        }
        return {};
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [specRepositoryProvider.overrideWithValue(SpecRepository(mcp))],
        child: MaterialApp(theme: buildAppTheme(), home: const SpecScreen(projectId: 'p1', specId: 7)),
      ));
      await _settle(tester);
      Finder key(String value) => find.byKey(ValueKey(value));
      final deliver = key(blocked ? 'spec-deliver-findings' : 'spec-redeliver');
      final merge = key('spec-merge-action');
      expect(find.byType(ActionDock), findsOneWidget);
      expect(tester.getTopLeft(deliver).dy, lessThan(tester.getTopLeft(merge).dy));
      expect(find.text('Merging now leaves out pending changes.'), findsOneWidget);
      if (!blocked) {
        delivering = true;
        await tester.pump(const Duration(seconds: 16));
        await _settle(tester);
        expect(find.descendant(of: deliver, matching: find.text('Delivering')), findsOneWidget);
        expect(find.textContaining('Delivering… 0 s'), findsNothing);
        expect(tester.widget<OutlinedButton>(find.descendant(of: merge, matching: find.byType(OutlinedButton))).onPressed, isNull);
        expect(tester.widget<FilledButton>(find.descendant(of: deliver, matching: find.byType(FilledButton))).onPressed, isNull);
        delivering = false;
        await tester.pump(const Duration(seconds: 16));
        await _settle(tester);
      }
      await tester.drag(key('spec-screen'), const Offset(0, -350));
      await _settle(tester);
      expect(find.text('Pending changes · PR #28'), findsOneWidget);
      expect(merge, findsNothing);
      await tester.tap(key('dock-summary'));
      await _settle(tester);
      expect(mcp.changes, isEmpty);
      if (!blocked) {
        await tester.ensureVisible(merge);
        await tester.tap(merge);
        await _settle(tester);
        expect(key('mcp-confirm-sheet'), findsOneWidget);
        Navigator.of(tester.element(key('mcp-confirm-sheet'))).pop(false);
        await _settle(tester);
        expect(mcp.changes.single, {'op': 'merge', 'ref': '7'});
        mcp.calls.clear();
      }
      await tester.ensureVisible(deliver);
      await tester.tap(deliver);
      await _settle(tester);
      if (blocked) {
        expect(mcp.changes, isEmpty);
        await tester.tap(key('spec-confirm'));
        await _settle(tester);
      }
      expect(mcp.changes.single, {'op': 'deliver', 'ref': '7', if (blocked) 'accept': true});
      expect(deliver, findsNothing);
      expect(find.text('Pending changes · PR #28'), findsNothing);
      expect(merge, findsOneWidget);
    });
  }

  test('reads what Desktop says about merging, and only asks to merge as a change', () {
    final view = MergeView.fromJson({'state': 'waiting', 'reason': 'conflict', 'chain': 'K1', 'pullRequests': [_pr('conflict'), {..._pr('merged'), 'url': 'u2', 'number': 3}]});
    expect((view.state, view.reason, view.chain, view.ready, view.settled), ('waiting', 'conflict', 'K1', false, false));
    expect(view.names, '#28');
    expect(view.base, 'main');
    expect(MergeView.fromJson(const {}).settled, isTrue);
    expect(isMcpRead({'action': 'record', 'options': {'op': 'merge_state'}}), isTrue);
    expect(isMcpRead({'action': 'record', 'options': {'op': 'merge'}}), isFalse);
  });

  testWidgets('says why it cannot be merged yet, with the button off', (tester) async {
    final mcp = FakeSpecMcp((op, _) => op == 'merge_state' ? {'merge': {'state': 'waiting', 'reason': 'checks-pending', 'pullRequests': [_pr('checks-pending')]}} : {});
    await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(find.text('#28 cannot be merged yet'), findsOneWidget);
    expect(find.text('Its checks are still running.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.descendant(of: find.byKey(const ValueKey('spec-merge-action')), matching: find.byType(FilledButton))).onPressed, isNull);
    expect(mcp.changes, isEmpty);
  });

  testWidgets('says a pull request closed without being merged is final, and offers nothing to merge', (tester) async {
    final mcp = FakeSpecMcp((op, _) => op == 'merge_state' ? {'merge': {'state': 'waiting', 'reason': 'closed', 'pullRequests': [_pr('closed')]}} : {});
    await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(find.text('#28 was closed without being merged'), findsOneWidget);
    expect(find.textContaining('In a few minutes its Specs stop'), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-merge-action')), findsNothing);
  });

  testWidgets('says that a pull request is not of this project, whole and with nothing to press, also at the foot of the screen', (tester) async {
    final mcp = FakeSpecMcp((op, _) => op == 'merge_state' ? {'merge': {'state': 'waiting', 'reason': 'foreign', 'resolver': 7, 'pullRequests': [_pr('foreign')]}} : {});
    for (final controller in [null, DockController()]) {
      await tester.pumpWidget(specApp(mcp, SpecMergeRow(key: ValueKey(controller), projectId: 'p1', specId: 7, controller: controller)));
      await _settle(tester);
      expect(find.text('#28 is not from this project'), findsOneWidget);
      final detail = tester.widget<Text>(find.byKey(const ValueKey('spec-merge-detail')));
      expect(detail.data, contains('Specrails does not read it, merge it or close it.'));
      expect(detail.maxLines, isNull);
      expect(find.textContaining('GitHub could not be asked'), findsNothing);
      expect(find.byKey(const ValueKey('spec-merge-action')), findsNothing);
    }
    expect(mcp.changes, isEmpty);
  });

  testWidgets('asks its agent to put right what it can, and says it is at it', (tester) async {
    var asked = false;
    Map<String, dynamic> merge() => {'state': 'waiting', 'reason': 'conflict', 'resolver': 7, if (asked) 'resolving': {'reason': 'conflict', 'spec': 7}, 'pullRequests': [_pr('conflict')]};
    final mcp = FakeSpecMcp((op, _) {
      if (op == 'resolve') asked = true;
      return op == 'merge_state' || op == 'resolve' ? {'merge': merge()} : {};
    });
    await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(find.text('It conflicts with main.'), findsOneWidget);
    expect(find.text('Resolve conflicts'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-merge-action')));
    await _settle(tester);
    expect(mcp.changes, [{'op': 'resolve', 'ref': '7'}]);
    expect(find.text('Asked its agent: you can follow it in its mission.'), findsOneWidget);
    expect(find.text('Resolving conflicts…'), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-merge-resolving')), findsOneWidget);
    // At it: tapping again asks nothing more.
    await tester.tap(find.byKey(const ValueKey('spec-merge-action')));
    await _settle(tester);
    expect(mcp.changes, hasLength(1));
  });

  testWidgets('names what its agent will do for failing checks and a branch behind, and asks nothing for an approval', (tester) async {
    for (final (reason, label, resolver) in [('checks-failing', 'Fix the checks', 7), ('behind', 'Bring up to date', 7), ('needs-review', 'Merge', null)]) {
      final mcp = FakeSpecMcp((op, _) => op == 'merge_state' ? {'merge': {'state': 'waiting', 'reason': reason, 'resolver': ?resolver, 'pullRequests': [_pr(reason)]}} : {});
      await tester.pumpWidget(specApp(mcp, SpecMergeRow(key: ValueKey(reason), projectId: 'p1', specId: 7)));
      await _settle(tester);
      expect(find.text(label), findsOneWidget, reason: reason);
      final pressable = tester.widget<FilledButton>(find.descendant(of: find.byKey(const ValueKey('spec-merge-action')), matching: find.byType(FilledButton))).onPressed != null;
      expect(pressable, resolver != null, reason: reason);
    }
  });

  testWidgets('merges after the person says yes to what Desktop will do, and says so', (tester) async {
    var merged = false;
    final mcp = FakeSpecMcp((op, args) {
      if (op == 'merge_state') return {'merge': merged ? {'state': 'merged', 'pullRequests': [_pr('merged')]} : {'state': 'ready', 'pullRequests': [_pr('ready')]}};
      if (op != 'merge') return {};
      if (args['confirm'] == null) {
        return {
          'error': {
            'code': 'confirmation_required',
            'message': 'Confirm',
            'confirmToken': 'tok-1',
            'preview': {'effect': 'Merges $_url into main for spec:proj/7, exactly as their checks passed.', 'class': 'irreversible', 'reversible': false},
            'resend': {'tool': 'specrails_specs', 'args': args},
          },
        };
      }
      merged = true;
      return {'ref': 'spec:proj/7', 'merged': [_url], 'queued': [], 'closed': [7], 'merge': {'state': 'merged', 'pullRequests': [_pr('merged')]}};
    });
    await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', specId: 7)));
    await _settle(tester);
    expect(find.text('#28 can be merged into main'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-merge-action')));
    await _settle(tester);
    // What it will do, as the window says it, on a button with its name; and that it cannot be undone.
    expect(find.byKey(const ValueKey('mcp-confirm-sheet')), findsOneWidget);
    expect(find.text('Merge #28 into main?'), findsOneWidget);
    expect(find.text('Specrails merges #28 into main exactly as its checks passed.'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mcp-confirm-yes')), matching: find.text('Merge')), findsOneWidget);
    expect(find.text('This cannot be undone.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
    await _settle(tester);
    expect(mcp.changes, [
      {'op': 'merge', 'ref': '7'},
      {'op': 'merge', 'ref': '7'},
    ]);
    // The second is the same call with the person's yes.
    expect([for (final c in mcp.calls) if ((c['options'] as Map?)?['op'] == 'merge') c['confirm']], [null, 'tok-1']);
    expect(find.text('#28 merged into main.'), findsOneWidget);
    // Merged: the row is gone.
    expect(find.byKey(const ValueKey('spec-merge-action')), findsNothing);
  });

  group('a branch that stayed on the computer, with no remote,', () {
    Map<String, dynamic> branch(String state, {String repository = 'app', List<String> files = const []}) => {'repository': repository, 'branch': 'feat/7', 'base': 'main', 'state': state, 'files': files};
    Map<String, dynamic> merge(String state, List<Map<String, dynamic>> branches, {String? reason}) => {'state': state, 'reason': ?reason, 'pullRequests': [], 'branches': branches};

    testWidgets('is merged there, and what is said before their yes is where that is', (tester) async {
      var merged = false;
      final mcp = FakeSpecMcp((op, args) {
        if (op == 'merge_state') return {'merge': merge(merged ? 'merged' : 'ready', [branch(merged ? 'merged' : 'ready')])};
        if (op != 'merge') return {};
        if (args['confirm'] == null) {
          return {
            'error': {
              'code': 'confirmation_required',
              'message': 'Confirm',
              'confirmToken': 'tok-1',
              'preview': {'effect': 'Merges feat/7 into main on this computer, exactly as it was delivered. Nothing is published.', 'class': 'irreversible', 'reversible': false},
              'resend': {'tool': 'specrails_specs', 'args': args},
            },
          };
        }
        merged = true;
        return {'ref': 'spec:proj/7', 'merged': ['feat/7'], 'queued': []};
      });
      await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', specId: 7)));
      await _settle(tester);
      expect(find.text('feat/7 can be merged into main'), findsOneWidget);
      expect(find.text('This repository has no remote, so it goes in on the computer. What you have not committed there stays as it is.'), findsOneWidget);
      expect(find.textContaining('GitHub'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('spec-merge-action')));
      await _settle(tester);
      // Nobody reads on their phone that something is done "on this computer".
      expect([find.text('Merge feat/7 into main?'), find.text('Specrails merges feat/7 into main on the computer, exactly as it was delivered. Nothing is published.')], everyElement(findsOneWidget));
      expect(find.textContaining('this computer'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mcp-confirm-yes')));
      await _settle(tester);
      expect(find.text('feat/7 merged into main.'), findsOneWidget);
      expect(find.byKey(const ValueKey('spec-merge-action')), findsNothing);
    });

    testWidgets('says what holds it back, by its name', (tester) async {
      for (final (held, says) in [
        (branch('conflict', files: ['src/a.ts', 'src/b.ts', 'src/c.ts', 'src/d.ts']), 'It conflicts with main in src/a.ts, src/b.ts, src/c.ts +1.'),
        (branch('undelivered'), 'The branch has commits made after the delivery. Ask its agent to deliver them too.'),
        (branch('uncommitted', files: ['src/a.ts']), 'You have uncommitted changes in files it changes too: src/a.ts. Commit them or put them aside first.'),
        (branch('busy'), 'A merge or a rebase is halfway in that repository. Finish it first.'),
        (branch('gone'), 'One of the two branches is not there any more. If the work is already in, close the Spec from its menu.'),
        (branch('unknown'), 'Git could not say whether it goes in without conflicts.'),
      ]) {
        final mcp = FakeSpecMcp((op, _) => op == 'merge_state' ? {'merge': merge('waiting', [held], reason: '${held['state']}')} : {});
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', specId: 7)));
        await _settle(tester);
        expect([find.text('feat/7 cannot be merged yet'), find.text(says)], everyElement(findsOneWidget), reason: says);
        expect(tester.widget<SpecButton>(find.byKey(const ValueKey('spec-merge-action'))).onPressed, isNull);
      }
      // With several, which of them.
      final mcp = FakeSpecMcp((op, _) => op == 'merge_state' ? {'merge': merge('waiting', [branch('ready'), branch('busy', repository: 'The guide')], reason: 'busy')} : {});
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(specApp(mcp, const SpecMergeRow(projectId: 'p1', specId: 7)));
      await _settle(tester);
      expect(find.text('The guide: A merge or a rebase is halfway in that repository. Finish it first.'), findsOneWidget);
    });

    test('is read beside the pull requests: which holds the rest back, and what goes in', () {
      MergeView view(String reason, {String pr = 'ready', String local = 'ready'}) => MergeView.fromJson({'state': 'waiting', 'reason': reason, 'pullRequests': [_pr(pr)], 'branches': [branch(local)]});
      expect((view('conflict', local: 'conflict').held?.branch, view('conflict', pr: 'conflict', local: 'conflict').held, view('checks-pending', pr: 'checks-pending').held), ('feat/7', null, null));
      expect([view('conflict', local: 'conflict').names, view('conflict', pr: 'merged', local: 'conflict').names], ['#28, feat/7', 'feat/7']);
    });
  });

  testWidgets('what another computer delivered is merged there: it says which, and there is nothing to press', (tester) async {
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'merge_state' => {'merge': {'state': 'none', 'elsewhere': 'Studio', 'pullRequests': [_pr('ready')]}},
      _ => {},
    });
    final controller = DockController();
    addTearDown(controller.dispose);
    for (final docked in [false, true]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(specApp(mcp, SpecMergeRow(projectId: 'p1', specId: 7, controller: docked ? controller : null)));
      await _settle(tester);
      expect(find.text('It was delivered from Studio, and it is merged there.'), findsOneWidget, reason: 'docked: $docked');
      expect(find.byKey(const ValueKey('spec-merge-action')), findsNothing);
    }
    SpecStanding standing({String? elsewhere}) => SpecStanding.fromJson(standingJson(recordJson(state: 'delivered', over: {'delivery': {'prUrl': _url}})), elsewhere: elsewhere);
    expect([mergeTargetOf(standing(), const [])?.specId, mergeTargetOf(standing(elsewhere: 'Studio has it.'), const [])], [7, null]);
    // It is left to merge all the same, there.
    expect(leftToMerge(standing(elsewhere: 'Studio has it.'), const [])?.specId, 7);
  });

  testWidgets('what the Specs of a chain have still empty is said before it goes in, and holds nothing back', (tester) async {
    final mcp = FakeSpecMcp((op, _) => op == 'merge_state' ? {'merge': {'state': 'ready', 'chain': 'K1', 'pullRequests': [_pr('ready')], 'toFillIn': [{'spec': 7, 'text': 'The phone of the shop.'}, {'spec': 8, 'text': 'Its address.'}]}} : {});
    for (final chain in ['K1', null]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(specApp(mcp, SpecMergeRow(projectId: 'p1', specId: chain == null ? 7 : null, chainId: chain)));
      await _settle(tester);
      // A Spec asks it of them in its own place.
      expect([find.text('The phone of the shop.'), find.text('Its address.')], everyElement(chain == null ? findsNothing : findsOneWidget));
      expect(find.byKey(const ValueKey('spec-merge-ready')), findsOneWidget);
    }
  });

  testWidgets('a chain is merged by its own id, and nothing shows while there is nothing to merge', (tester) async {
    final mcp = FakeSpecMcp((op, args) => op == 'merge_state' ? {'merge': (args['options'] as Map)['chain'] == 'K1' ? {'state': 'ready', 'chain': 'K1', 'pullRequests': [_pr('ready')]} : {'state': 'none', 'reason': 'in-chain', 'pullRequests': []}} : {});
    await tester.pumpWidget(specApp(mcp, const Column(children: [SpecMergeRow(projectId: 'p1', chainId: 'K1'), SpecMergeRow(projectId: 'p1', specId: 7)])));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-merge-ready')), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-merge-action')), findsOneWidget);
  });

  testWidgets('on the Spec screen the merge stays at the foot while the Spec scrolls above it', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final record = recordJson(state: 'delivered', over: {
      'mode': 'alone',
      'decisions': [for (var i = 1; i <= 12; i++) {'id': 'D$i', 'text': 'Decision $i, long enough to take a line of its own on a phone.', 'reason': 'Because.', 'by': 'agent', 'at': ''}],
      'delivery': {'prUrl': _url, 'pullRequests': [{'repositoryId': 'app', 'branch': 'feat/7', 'prUrl': _url}]},
    });
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'state' => standingJson(record, over: {'standing': 'delivered'}),
      'merge_state' => {'merge': {'state': 'ready', 'pullRequests': [_pr('ready')]}},
      'chains' => {'chains': []},
      _ => {},
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [specRepositoryProvider.overrideWithValue(SpecRepository(mcp))],
      child: MaterialApp(theme: buildAppTheme(), home: const SpecScreen(projectId: 'p1', specId: 7)),
    ));
    await _settle(tester);
    final dock = find.byKey(const ValueKey('spec-merge-dock'));
    expect(dock, findsOneWidget);
    // Held outside the list that scrolls, and only once.
    expect(find.descendant(of: find.byKey(const ValueKey('spec-screen')), matching: find.byKey(const ValueKey('spec-merge-action'))), findsNothing);
    expect(find.byKey(const ValueKey('spec-merge-action')), findsOneWidget);
    final visual = find.descendant(of: dock, matching: find.byType(AnimatedContainer)).first;
    final expanded = tester.getSize(visual).height;
    expect(find.descendant(of: dock, matching: find.byKey(const ValueKey('spec-merge-action'))), findsOneWidget);
    expect(tester.getBottomLeft(dock).dy, 900);
    expect(tester.getBottomLeft(visual).dy, 894);
    // A band at the foot, not a screen of its own.
    expect(tester.getSize(dock).height, lessThan(200));
    await tester.drag(find.byKey(const ValueKey('spec-screen')), const Offset(0, -600));
    await _settle(tester);
    expect([tester.getBottomLeft(dock).dy, tester.getBottomLeft(visual).dy], [900, 894]);
    expect(tester.getSize(visual).height, lessThan(expanded));
    expect(find.descendant(of: dock, matching: find.text('#28 can be merged into main')), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-merge-action')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('dock-summary')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-merge-action')), findsOneWidget);
    expect(mcp.changes, isEmpty, reason: 'expanding is never consent');
    expect(find.text('#28 can be merged into main'), findsOneWidget);

    final list = find.byKey(const ValueKey('spec-screen'));
    await tester.drag(list, const Offset(0, -5000));
    await tester.pumpAndSettle();
    final scroll = tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first);
    expect(scroll.position.extentAfter, 0);
    // The entire panel, including the last rule, must clear the expanded overlay.
    await tester.tap(find.byKey(const ValueKey('dock-summary')));
    await tester.pumpAndSettle();
    expect(tester.getSize(visual).height, expanded);
    expect(tester.getBottomLeft(find.byType(SpecPanel)).dy, lessThanOrEqualTo(tester.getTopLeft(visual).dy));
  });

  testWidgets('what was left empty for them is on its page, also where there is something to merge', (tester) async {
    for (final merges in [true, false]) {
      final record = recordJson(state: 'delivered', over: {
        'mode': 'alone',
        'delivery': {'pullRequests': [if (merges) {'repositoryId': 'app', 'branch': 'feat/7', 'prUrl': _url}]},
        'decisions': [{'id': 'D3', 'text': 'The phone of the shop is left empty.', 'reason': '', 'by': 'agent', 'beforePublishing': true}],
      });
      final mcp = FakeSpecMcp((op, _) => switch (op) {
        'state' => standingJson(record, over: {'standing': 'delivered'}),
        'merge_state' => {'merge': {'state': 'ready', 'pullRequests': [_pr('ready')]}},
        'chains' => {'chains': []},
        _ => {},
      });
      await tester.pumpWidget(const SizedBox());
      await openOn(tester, mcp, const SpecScreen(projectId: 'p1', specId: 7), size: const Size(390, 844), overrides: [canSpecProvider.overrideWith((ref, op) => true)]);
      final asks = find.byKey(const ValueKey('spec-task-fill-in-D3'));
      expect([asks, find.descendant(of: find.byKey(const ValueKey('spec-screen')), matching: asks)], everyElement(findsOneWidget), reason: '$merges');
      expect(tester.any(find.byKey(const ValueKey('spec-merge-action'))), merges);
      await tester.tap(find.byKey(const ValueKey('spec-filled-in-D3')));
      await _settle(tester);
      expect(mcp.changes, [{'op': 'filled_in', 'decision': 'D3', 'ref': '7'}]);
    }
  });

  testWidgets('the yes of a merge names what is still empty for them, over buttons that are whole on every phone', (tester) async {
    final empty = [for (var i = 1; i <= 6; i++) {'spec': 7, 'id': 'D$i', 'text': 'The phone of shop $i is left empty, in the file where the shops say how to reach them.'}];
    final mcp = FakeSpecMcp((op, args) => switch (op) {
      'merge_state' => {'merge': {'state': 'ready', 'pullRequests': [_pr('ready')], 'toFillIn': empty}},
      'merge' => {'error': {'code': 'confirmation_required', 'message': 'Confirm', 'confirmToken': 'tok-1', 'preview': {'effect': 'Merges it.', 'class': 'irreversible', 'reversible': false}, 'resend': {'tool': 'specrails_specs', 'args': args}}},
      _ => {},
    });
    for (final (chain, size, letters) in [(null, const Size(390, 1400), 1.0), (null, const Size(320, 568), 1.6), ('K1', const Size(844, 390), 1.3)]) {
      await tester.pumpWidget(const SizedBox());
      await openOn(tester, mcp, Scaffold(body: SingleChildScrollView(child: SpecMergeRow(projectId: 'p1', specId: chain == null ? 7 : null, chainId: chain))), size: size, letters: letters);
      final says = find.byKey(const ValueKey('spec-merge-fill-in')), sheet = find.byKey(const ValueKey('mcp-confirm-sheet'));
      // What a Spec has empty is asked for on its page; what a chain has, in its row.
      expect(says, chain == null ? findsNothing : findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('spec-merge-action')));
      await tester.tap(find.byKey(const ValueKey('spec-merge-action')));
      await _settle(tester);
      expect(find.descendant(of: sheet, matching: says), findsOneWidget);
      for (final one in empty) {
        expect(find.descendant(of: sheet, matching: find.text(one['text']! as String)), findsOneWidget, reason: '$size');
      }
      for (final stays in [find.text('This cannot be undone.'), find.byKey(const ValueKey('mcp-confirm-yes')), find.widgetWithText(TextButton, 'Cancel')]) {
        final seen = tester.getRect(stays);
        expect(seen.top >= 0 && seen.bottom <= size.height, isTrue, reason: '$size: $seen');
      }
      // What does not fit fades where it is cut, until it is read to its end.
      final fades = find.descendant(of: sheet, matching: find.byWidgetPredicate((widget) => widget is CustomPaint && widget.painter is FadesOut));
      expect(fades, size.height > 1000 ? findsNothing : findsOneWidget, reason: '$size');
      await tester.drag(find.descendant(of: sheet, matching: find.byType(SingleChildScrollView)), const Offset(0, -2000));
      await _settle(tester);
      expect(fades, findsNothing, reason: '$size');
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(sheet)).pop(false);
      await _settle(tester);
    }
    // Closing it is no yes.
    expect([for (final call in mcp.calls) call['confirm']], everyElement(isNull));
  });

  testWidgets('its button is seen whole on every phone, over the bar of the home and with large letters', (tester) async {
    final delivered = recordJson(state: 'delivered', over: {'mode': 'alone', 'delivery': {'pullRequests': [{'repositoryId': 'app', 'branch': 'feat/7-points-for-each-purchase', 'prUrl': null, 'local': true}]}});
    final mcp = FakeSpecMcp((op, _) => switch (op) {
      'state' => standingJson(delivered, over: {'standing': 'delivered'}),
      'merge_state' => {'merge': {'state': 'ready', 'pullRequests': [], 'branches': [{'repositoryId': 'app', 'repository': 'shop', 'branch': 'feat/7-points-for-each-purchase', 'base': 'main', 'state': 'ready'}]}},
      'chains' => {'chains': []},
      _ => {},
    });
    addTearDown(tester.view.resetPadding);
    for (final (size, bar, letters) in [(const Size(390, 844), 34.0, 1.0), (const Size(320, 568), 0.0, 1.0), (const Size(390, 844), 34.0, 2.0), (const Size(844, 390), 21.0, 1.0)]) {
      tester.view.padding = FakeViewPadding(bottom: bar);
      await tester.pumpWidget(const SizedBox());
      await openOn(tester, mcp, const SpecScreen(projectId: 'p1', specId: 7), language: 'es', size: size, letters: letters, overrides: [
        canSpecProvider.overrideWith((ref, op) => true),
        mobileCapabilitiesProvider.overrideWith((ref) async => const MobileCapabilities(mcp: {'specrails_specs': {'attach', 'record'}})),
      ]);
      final dock = tester.getRect(find.descendant(of: find.byKey(const ValueKey('spec-merge-dock')), matching: find.byType(AnimatedContainer)).first);
      final button = tester.getRect(find.byKey(const ValueKey('spec-merge-action'))), summary = tester.getRect(find.byKey(const ValueKey('dock-summary'))), words = tester.getRect(find.byKey(const ValueKey('spec-merge-ready')));
      expect([summary.top >= dock.top, words.top >= summary.bottom, words.top < button.top, button.bottom <= dock.bottom - 8, dock.bottom == size.height - max(6, bar - 12)], everyElement(isTrue), reason: '$size $letters: $words, $button and $summary in $dock');
      expect(button.height, greaterThanOrEqualTo(44));
      // Beside it, what else there is has only its icon.
      expect(tester.getCenter(find.byKey(const ValueKey('dock-attach'))).dy, closeTo(button.center.dy, 1));
      expect(tester.takeException(), isNull);
    }
  });
}
