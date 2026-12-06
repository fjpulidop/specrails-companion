import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/missions/mission_rail_card.dart';
import 'package:specrails_companion/features/missions/mission_protocol.dart';
import 'connection_manager_test.dart' show FakeTransport;

class ReplyTransport extends FakeTransport {
  String currentRun = 'run-1';
  bool rejectLaunch = false;
  int launchStatus = 200;
  @override
  void send(Map<String, dynamic> frame) {
    super.send(frame);
    if (frame['type'] != 'rpc') return;
    final path = frame['path'] as String;
    Object json = {};
    var status = 200;
    if (path == '/v1/capabilities') {
      json = {
        'features': {'missionRailCards': true},
      };
    }
    if (path.endsWith('/rails')) {
      json = {
        'rails': [
          {
            'railIndex': 0,
            'ticketIds': [1],
          },
        ],
        'activeLoopRuns': {},
      };
    }
    if (path.endsWith('/tickets')) {
      json = {
        'tickets': [
          {'id': 1, 'title': 'Animation'},
        ],
      };
    }
    if (path.contains('default-spec-model')) {
      json = {
        'providers': ['claude'],
      };
    }
    if (path.contains('mission-models')) {
      json = {
        'allowed': [
          {'value': 'sonnet', 'label': 'Sonnet'},
        ],
        'efforts': ['low', 'high'],
      };
    }
    if (path.contains('/profiles?')) json = {'profiles': []};
    if (path.endsWith('/launch')) {
      status = rejectLaunch ? 409 : launchStatus;
      json = rejectLaunch
          ? {'error': 'Rail already running'}
          : {
              'loopRunIds': ['run-1'],
            };
    }
    scheduleMicrotask(
      () => emit({
        'type': 'rpc_result',
        'id': frame['id'],
        'status': status,
        'json': json,
      }),
    );
  }
}

void main() {
  testWidgets(
    'editor loads actual catalogs, launches once and preserves run IDs',
    (tester) async {
      final transport = ReplyTransport();
      final session = ConnectionManager()..adopt(transport);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [desktopSessionProvider.overrideWithValue(session)],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: MissionRailCard(
                  projectId: 'p',
                  conversationId: 'mission',
                  messageId: 'message',
                  enabled: true,
                  canLaunch: true,
                  part: const MissionPart(
                    'rail-launch',
                    data: {
                      'railIndex': 0,
                      'ticketIds': [1],
                      'mode': 'implement',
                      'aiEngine': 'claude',
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mode'), findsOneWidget);
      expect(find.text('Configure rail'), findsNothing);
      final model = find.byWidgetPredicate(
        (w) =>
            w is DropdownButtonFormField<String> &&
            w.decoration.labelText == 'Model',
      );
      await tester.ensureVisible(model);
      await tester.tap(model);
      await tester.pumpAndSettle();
      await tester.tap(find.text('sonnet').last);
      await tester.pumpAndSettle();
      final launch = find.text('Launch rail');
      await tester.scrollUntilVisible(
        launch,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(launch);
      await tester.pumpAndSettle();
      final requests = transport.sent.where((f) => f['type'] == 'rpc').toList();
      final launches = requests
          .where((r) => (r['path'] as String).endsWith('/launch'))
          .toList();
      expect(launches, hasLength(1));
      expect(launches.single['body'], containsPair('model', 'sonnet'));
      expect(find.text('View log'), findsOneWidget);
      expect(
        launches.single['body'],
        containsPair('originConversationId', 'mission'),
      );
      final intent = requests.singleWhere(
        (r) => (r['path'] as String).endsWith('/intent'),
      );
      expect(intent['body'], containsPair('runIds', ['run-1']));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'a lost launch reply blocks replay and explains the uncertain result',
    (tester) async {
      final transport = ReplyTransport()..launchStatus = 502;
      final session = ConnectionManager()..adopt(transport);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [desktopSessionProvider.overrideWithValue(session)],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: MissionRailCard(
                  projectId: 'p',
                  conversationId: 'mission',
                  messageId: 'message',
                  enabled: true,
                  canLaunch: true,
                  part: MissionPart(
                    'rail-launch',
                    data: {
                      'railIndex': 0,
                      'ticketIds': [1],
                      'mode': 'implement',
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Launch rail'));
      await tester.tap(find.text('Launch rail'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Launch confirmation was lost'),
        findsOneWidget,
      );
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Launch rail'),
      );
      expect(button.onPressed, isNull);
      expect(
        transport.sent.where((r) => '${r['path']}'.endsWith('/launch')),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'historical cards offer logs but cannot stop a different execution',
    (tester) async {
      final transport = ReplyTransport();
      final session = ConnectionManager()..adopt(transport);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [desktopSessionProvider.overrideWithValue(session)],
          child: const MaterialApp(
            home: Scaffold(
              body: MissionRailCard(
                part: MissionPart(
                  'delivery',
                  data: {
                    'railIndex': 0,
                    'decision': 'completed',
                    'ticketIds': [1],
                    'runIds': ['old-run'],
                  },
                ),
                projectId: 'p',
                conversationId: 'mission',
                enabled: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('View log'), findsOneWidget);
      expect(find.text('Stop'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test('legacy Batch launch modes open as Implement', () {
    for (final mode in ['batch', 'batch-implement', 'batch_implement']) {
      expect(normalizeRailLaunchMode(mode), 'implement');
    }
    // Freestyle (formerly Ultracode) is a gallery loop; Desktop refuses the mode.
    expect(normalizeRailLaunchMode('freestyle'), 'implement');
    expect(normalizeRailLaunchMode('ultracode'), 'implement');
    expect(normalizeRailLaunchMode('loop'), 'loop');
    expect(normalizeRailLaunchMode(null), 'implement');
    expect(normalizeRailLaunchMode('unknown'), 'implement');
  });
}
