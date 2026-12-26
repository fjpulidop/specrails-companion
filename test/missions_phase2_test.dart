import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart' show languageNames;
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/missions/all_missions_screen.dart';
import 'package:specrails_companion/features/missions/mission_actions.dart';
import 'package:specrails_companion/features/missions/mission_event_cards.dart' show cardTime;
import 'package:specrails_companion/features/missions/pending_cards.dart';

import 'connection_manager_test.dart' show FakeTransport;

const _caps = MobileCapabilities(
  version: 2,
  missions: true,
  control: true,
  mcp: {
    'specrails_missions': {'list', 'search', 'get', 'update', 'archive', 'unarchive', 'delete', 'restore', 'ask', 'limit_continue', 'network_wait', 'card_decide'},
    'specrails_specs': {'record'},
  },
);

class _FakeMcp extends McpClient {
  _FakeMcp() : super(RpcChannel((_) {}), language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  bool favorite = false, begun = false;
  String answer = '';

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    switch (args['action']) {
      case 'get':
        return McpEnvelope.fromJson({
          'v': 2, 'ok': true, 'summary': '',
          'data': {'ref': 'mission:m1', 'title': 'Checkout', 'project': 'shop', 'favorite': favorite},
          'state': {
            'offers': [
              {'id': 'send', 'label': 'Send', 'needs': ['message'], 'call': {'tool': 'specrails_missions', 'args': {'action': 'send', 'ref': 'mission:m1'}}},
              {'id': 'abort', 'label': 'Stop', 'call': {'tool': 'specrails_missions', 'args': {'action': 'abort', 'ref': 'mission:m1'}}},
              {'id': 'limit.continue', 'label': 'Continue at 2026-12-06T15:00:00Z', 'call': {'tool': 'specrails_missions', 'args': {'action': 'limit_continue', 'ref': 'mission:m1', 'options': {'at': '2026-12-06T15:00:00Z'}}}},
              {'id': 'network.wait', 'label': 'Wait for the network', 'call': {'tool': 'specrails_missions', 'args': {'action': 'network_wait', 'ref': 'mission:m1', 'options': {'op': 'wait'}}}},
              // A move this phone may not make.
              {'id': 'renew', 'label': 'Start fresh', 'call': {'tool': 'specrails_missions', 'args': {'action': 'renew', 'ref': 'mission:m1'}}},
            ],
          },
        });
      case 'list':
        final favoritesOnly = (args['filter'] as Map?)?['favorite'] == true;
        return McpEnvelope.fromJson({
          'v': 2, 'ok': true, 'summary': '',
          'data': {
            'items': [
              {'ref': 'mission:m1', 'title': 'Checkout totals', 'project': 'shop', 'status': 'running', 'favorite': true},
              if (!favoritesOnly) {'ref': 'mission:m2', 'title': 'Blog redesign', 'project': 'blog', 'status': 'idle'},
              if (begun) {'ref': 'mission:m3', 'title': 'A page for the authors', 'project': 'blog', 'status': 'running'},
            ],
          },
        });
      case 'ask':
        return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': '', 'data': {'answer': answer}});
      case 'search':
        return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': '', 'data': {'items': [{'ref': 'mission:m9', 'title': 'Tax rounding', 'snippet': 'round per line'}]}});
      default:
        return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'Done.', 'data': {}});
    }
  }
}

Widget _app(_FakeMcp mcp, Widget child, {ConnectionManager? link, String language = 'en'}) => ProviderScope(
  overrides: [
    if (link != null) connectionManagerProvider.overrideWithValue(link),
    mcpClientProvider.overrideWithValue(mcp),
    mobileCapabilitiesProvider.overrideWith((ref) async => _caps),
  ],
  child: MaterialApp(
    locale: Locale(language),
    supportedLocales: languageNames.keys.map(Locale.new),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: buildAppTheme(),
    home: Scaffold(body: child),
  ),
);

Widget _actionsButton() => Consumer(
  builder: (context, ref, _) => TextButton(
    onPressed: () => showMissionActions(context, ref, missionId: 'm1', title: 'Checkout'),
    child: const Text('actions'),
  ),
);

void main() {
  testWidgets('what is answered aside is written as in the mission, and asks the internet for nothing', (tester) async {
    final mcp = _FakeMcp()..answer = 'They are **two**.\n\n![A chart](https://example.com/chart.png)';
    await tester.pumpWidget(_app(mcp, Consumer(builder: (context, ref, _) => TextButton(onPressed: () => askAside(context, ref, missionId: 'm1', quote: 'The rules'), child: const Text('ask')))));
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('mission-ask-field')), 'How many are there?');
    await tester.tap(find.byKey(const ValueKey('mission-ask-send')));
    await tester.pumpAndSettle();
    expect(mcp.calls.last['message'], '> The rules\n\nHow many are there?');
    final answer = find.byKey(const ValueKey('mission-ask-answer'));
    expect(find.descendant(of: answer, matching: find.textContaining('They are two.', findRichText: true)), findsOneWidget);
    expect(find.descendant(of: answer, matching: find.textContaining('A chart', findRichText: true)), findsOneWidget);
    expect(find.descendant(of: answer, matching: find.byType(Image)), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rename sends the new title; an empty name goes back to the automatic title', (tester) async {
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(mcp, _actionsButton()));
    await tester.pump();
    await tester.tap(find.text('actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mission-action-rename')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('mission-rename-field')), 'Checkout taxes');
    await tester.tap(find.byKey(const ValueKey('mission-rename-save')));
    await tester.pumpAndSettle();
    expect(mcp.calls.last, allOf(containsPair('action', 'update'), containsPair('title', 'Checkout taxes'), containsPair('ref', 'mission:m1')));
    await tester.tap(find.text('actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mission-action-rename')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('mission-rename-field')), '');
    await tester.tap(find.byKey(const ValueKey('mission-rename-save')));
    await tester.pumpAndSettle();
    expect(mcp.calls.last['title'], isNull);
    expect(mcp.calls.last.containsKey('title'), isTrue);
  });

  testWidgets('favorite flips the server mark; trash offers an Undo that restores', (tester) async {
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(mcp, _actionsButton()));
    await tester.pump();
    await tester.tap(find.text('actions'));
    await tester.pumpAndSettle();
    expect(find.text('Add to favorites'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mission-action-favorite')));
    await tester.pumpAndSettle();
    expect(mcp.calls.last, containsPair('options', {'favorite': true}));
    await tester.tap(find.text('actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mission-action-trash')));
    await tester.pumpAndSettle();
    expect(mcp.calls.last, containsPair('action', 'delete'));
    // The toast with Undo goes on its own after a few seconds.
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    await tester.tap(find.text('actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mission-action-trash')));
    await tester.pumpAndSettle();
    final before = mcp.calls.length;
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    // Desktop archived it on the way to the trash: Undo restores it and brings
    // it back out of the archive, to the list it left.
    expect([for (final c in mcp.calls.skip(before)) c['action']], ['restore', 'unarchive']);
  });

  testWidgets('"Open its Spec" among the next steps opens the Spec, and calls nothing', (tester) async {
    final mcp = _FakeMcp();
    final opened = <int>[];
    const offer = McpOffer(id: 'spec', label: 'Open its Spec', tool: 'specrails_specs', tier: 'read', args: {'action': 'record', 'ref': 'spec:tetris/6', 'options': {'op': 'state'}});
    await tester.pumpWidget(_app(mcp, PendingCardsPanel(missionId: 'm1', revision: 1, offers: const [offer], onOpenSpec: opened.add)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open its Spec'));
    await tester.pumpAndSettle();
    expect(opened, [6]);
    expect(mcp.calls.where((c) => c['tool'] == 'specrails_specs'), isEmpty);
  });

  testWidgets('the mission panel offers Desktop\'s next steps, never send or stop', (tester) async {
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(mcp, const PendingCardsPanel(missionId: 'm1', revision: 1)));
    await tester.pumpAndSettle();
    // Desktop keeps the moment: here it is the hour of this phone.
    final goesOn = find.text('Continue at ${cardTime(tester.element(find.byType(PendingCardsPanel)), DateTime.utc(2026, 12, 6, 15).toLocal())}');
    expect(goesOn, findsOneWidget);
    expect(find.text('Wait for the network'), findsOneWidget);
    expect(find.text('Start fresh'), findsNothing, reason: 'renew is not on this phone\'s list');
    expect(mcp.calls.map((c) => c['action']).toSet(), {'get'}, reason: 'the moves come with get: nothing else is asked');
    expect(find.text('Send'), findsNothing);
    expect(find.text('Stop'), findsNothing);
    await tester.tap(goesOn);
    await tester.pumpAndSettle();
    expect(mcp.calls.where((c) => c['action'] == 'limit_continue'), hasLength(1));
  });

  testWidgets('all missions: running first, favorites filter, search', (tester) async {
    final mcp = _FakeMcp();
    await tester.pumpWidget(_app(mcp, const AllMissionsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Checkout totals'), findsOneWidget);
    expect(find.text('Blog redesign'), findsOneWidget);
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(mcp.calls.last['filter'], containsPair('favorite', true));
    expect(find.text('Blog redesign'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('all-missions-search')), 'tax');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(mcp.calls.last, allOf(containsPair('action', 'search'), containsPair('query', 'tax')));
    expect(find.text('Tax rounding'), findsOneWidget);
  });

  testWidgets('all missions: the filter agrees with what it filters', (tester) async {
    await tester.pumpWidget(_app(_FakeMcp(), const AllMissionsScreen(), language: 'es'));
    await tester.pumpAndSettle();
    expect([for (final one in ['Todas', 'Favoritas', 'Archivadas']) find.text(one).evaluate().length], [1, 1, 1]);
  });

  testWidgets('all missions: one that begins on the computer comes into the list', (tester) async {
    final mcp = _FakeMcp(), computer = FakeTransport(open: true), link = ConnectionManager()..adopt(computer);
    addTearDown(link.dispose);
    await tester.pumpWidget(_app(mcp, const AllMissionsScreen(), link: link));
    await tester.pumpAndSettle();
    mcp.begun = true;
    computer.emit({'type': 'mission.updated', 'projectId': 'blog', 'conversationId': 'm3', 'event': 'agent_live'});
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('A page for the authors'), findsOneWidget);
  });

  test('a message carries the uploaded attachment ids', () async {
    final sent = <Map<String, dynamic>>[];
    late RpcChannel rpc;
    rpc = RpcChannel((frame) {
      sent.add(frame);
      Future.microtask(() => rpc.complete({'type': 'rpc_result', 'id': frame['id'], 'status': 200, 'json': {'v': 2, 'ok': true, 'summary': '', 'data': {'accepted': true}}}));
    });
    await MissionRepository(rpc).send('p1', 'm1', 'See the photo', 'q1', attachmentIds: ['att-1']);
    expect(sent.single['path'], '/v1/mcp/specrails_missions');
    expect(((sent.single['body'] as Map)['options'] as Map)['attachmentIds'], ['att-1']);
  });
}
