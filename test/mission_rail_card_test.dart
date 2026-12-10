import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_providers.dart';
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
    final body = frame['body'] is Map ? frame['body'] as Map : const {};
    Object json = {};
    var status = 200;
    Map<String, dynamic> mcp(Map<String, dynamic> data) => {'v': 2, 'ok': true, 'summary': '', 'data': data};
    if (path == '/v1/capabilities') {
      json = {
        'features': {'missionRailCards': true},
      };
    }
    if (path == '/v1/mcp/specrails_rails') {
      json = mcp(body['action'] == 'list'
          ? {
              'items': [
                {'ref': 'rail:p/0', 'index': 0, 'specs': ['spec:p/1'], 'mode': 'implement'},
              ],
            }
          : {'ref': 'rail:p/0', 'index': 0});
    }
    if (path == '/v1/mcp/specrails_specs') {
      json = mcp({
        'items': [
          {'ref': 'spec:p/1', 'id': 1, 'title': 'Animation', 'status': 'todo'},
        ],
      });
    }
    if (path == '/v1/mcp/specrails_projects') {
      json = mcp({
        'provider': 'claude',
        'providers': ['claude'],
      });
    }
    if (path == '/v1/mcp/specrails_integrations') json = mcp({'items': []});
    if (path == '/v1/mcp/specrails_providers') {
      json = mcp(body['action'] == 'models'
          ? {
              'provider': 'claude',
              'defaultModel': 'opus',
              'models': [
                {'value': 'opus', 'label': 'Opus', 'default': true, 'efforts': ['low', 'high', 'max']},
                {'value': 'sonnet', 'label': 'Sonnet', 'efforts': ['low', 'high']},
              ],
            }
          : {'items': []});
    }
    // The mission's own card: Desktop launches and records it in one call.
    if (path == '/v1/mcp/specrails_missions' && body['action'] == 'card_decide') {
      status = rejectLaunch ? 409 : launchStatus;
      json = rejectLaunch
          ? {'v': 2, 'ok': false, 'summary': 'Rail already running', 'error': {'code': 'conflict', 'message': 'Rail already running'}}
          : status >= 500
          ? {'error': 'mcp_call_failed'}
          : mcp({'mission': 'mission:mission', 'card': body['cardId'], 'decision': 'launch', 'rail': 'rail:p/0', 'runs': ['run:p/$currentRun']});
    }
    if (path == '/v1/mcp/specrails_runs' && body['action'] == 'launch') {
      status = rejectLaunch ? 409 : launchStatus;
      json = rejectLaunch
          ? {'v': 2, 'ok': false, 'summary': 'Rail already running', 'error': {'code': 'conflict', 'message': 'Rail already running'}}
          : status >= 500
          ? {'error': 'mcp_call_failed'}
          : mcp({
              'launched': [
                {
                  'runs': ['run:p/run-1'],
                  'rail': 'rail:p/0',
                },
              ],
            });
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

/// The app's MCP client and repository on [session], as a paired phone has them.
List<Override> pairedOn(ConnectionManager session) {
  final client = McpClient(session.rpc, language: () => 'en');
  return [
    desktopSessionProvider.overrideWithValue(session),
    mcpClientProvider.overrideWithValue(client),
    repoProvider.overrideWithValue(DesktopRepository(session.rpc, mcp: client)),
  ];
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
          overrides: pairedOn(session),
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
                      'baseBranch': 'release/2.0',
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
      // The model list is the provider's catalog (providers.models), not an empty `allowed`.
      expect(requests.where((r) => (r['path'] as String).contains('mission-models')), isEmpty);
      // One call launches the card and records it on the message (the mission's card_decide).
      final launches = requests
          .where((r) => r['path'] == '/v1/mcp/specrails_missions' && (r['body'] as Map)['action'] == 'card_decide')
          .toList();
      expect(launches, hasLength(1));
      final body = launches.single['body'] as Map;
      expect(body, containsPair('ref', 'mission:mission'));
      expect(body, containsPair('cardId', 'message:rail-launch:0'));
      expect(body, containsPair('decision', 'launch'));
      expect(body, containsPair('model', 'sonnet'));
      expect(body['options'], allOf(containsPair('rail', 0), containsPair('specIds', [1]), containsPair('mode', 'implement'), containsPair('baseBranch', 'release/2.0')));
      expect(find.text('View log'), findsOneWidget);
      // No separate launch, assignment or intent write: Desktop does them in that call.
      expect(requests.where((r) => r['path'] == '/v1/mcp/specrails_runs'), isEmpty);
      expect(requests.where((r) => (r['body'] as Map?)?['action'] == 'configure'), isEmpty);
      expect(requests.where((r) => (r['path'] as String).endsWith('/intent')), isEmpty);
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
          overrides: pairedOn(session),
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
        transport.sent.where((r) => r['path'] == '/v1/mcp/specrails_missions' && (r['body'] as Map?)?['action'] == 'card_decide'),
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
          overrides: pairedOn(session),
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
