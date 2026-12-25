import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/missions/mission_content.dart' show CopyTurnButton;
import 'package:specrails_companion/features/missions/missions_screen.dart';
import 'package:specrails_companion/features/missions/turn_lines.dart';
import 'package:specrails_companion/main.dart';

import '../cloud/fake_cloud.dart';

const _turn = 'turn-9';

/// One thing its agent said or did, in the computer that has the mission.
Map<String, Object> _said(int id, String text) => {'id': 'said-$id', 'role': 'assistant', 'content': text, 'core_turn_id': _turn};
Map<String, Object> _did(int id) => {
  'id': 'did-$id', 'role': 'system', 'content': '', 'core_turn_id': _turn,
  'card': {'kind': 'turn-work', 'turnId': _turn, 'startedAt': '2026-12-25T10:00:00.000Z', 'endedAt': '2026-12-25T10:00:04.000Z', 'calls': 2, 'running': 0, 'failed': 0, 'asked': 0, 'did': [{'do': 'read', 'n': 2}]},
};

Future<void> _wait(WidgetTester tester, [int times = 8]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  // The script of the cloud says what is live as a computer does, or only that nothing is.
  for (final live in const [{'isStreaming': false}, {'isStreaming': false, 'turn': null}]) {
    testWidgets('a turn that goes on in another computer grows one thing at a time, and its time is there once it is over (${live.length})', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final cloud = FakeCloud(state: FakeCloud.inside(), carries: true);

      void there(List<Map<String, Object>> rows, {required bool works}) {
        cloud.answer = (frame) {
          final usual = '${frame['path']}'.startsWith('/v1/orders') ? null : cloud.usual(frame);
          if (usual?.json case {'data': {'conversation': {'id': 'm-export'}, 'messages': final List messages}}) {
            final json = usual!.json as Map, data = json['data'] as Map, at = DateTime.now().toUtc().toIso8601String();
            return (
              status: 200,
              json: {
                ...json,
                'data': {
                  ...data,
                  'conversation': {...data['conversation'] as Map, 'elsewhere': {'name': 'Studio', if (works) 'workingSince': at}},
                  'messages': [...messages, for (final row in rows) {'created_at': at, ...row}],
                  'live': live,
                },
              },
            );
          }
          return null;
        };
        if (cloud.options != null) cloud.push({'type': 'mission.updated', 'projectId': 'p-shop', 'conversationId': 'm-export', 'event': 'message'});
      }

      there([_said(1, 'I look at the list first.')], works: true);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          cloudHostProvider.overrideWithValue(cloud),
          cloudAnswerProvider.overrideWithValue(''),
          cloudOfferedProvider.overrideWithValue(true),
          reconnectControllerProvider.overrideWithValue(null),
        ],
        child: const CompanionApp(),
      ));
      await _wait(tester, 14);
      const screen = MissionsScreen(projectId: 'p-shop', projectName: 'Shop', initialMissionId: 'm-export', detailOnly: true, asPage: true);
      Navigator.of(tester.element(find.byKey(const ValueKey('cloud-home')))).push(MaterialPageRoute<void>(builder: (_) => screen));
      await _wait(tester, 14);

      final first = find.text('I look at the list first.'), copies = find.byType(CopyTurnButton);
      expect(first, findsOneWidget);
      // Under what was said in the turn before, and nothing else.
      expect(copies, findsOneWidget);
      final apart = <double>[];
      double top(Finder what) => tester.getTopLeft(what).dy;

      there([_said(1, 'I look at the list first.'), _did(1)], works: true);
      await _wait(tester, 12);
      expect(find.byType(WorkLine), findsOneWidget);
      apart.add(top(find.byType(WorkLine)) - top(first));
      expect(copies, findsOneWidget);

      there([_said(1, 'I look at the list first.'), _did(1), _said(2, 'The columns are there.')], works: true);
      await _wait(tester, 12);
      expect(find.text('The columns are there.'), findsOneWidget);
      apart.add(top(find.byType(WorkLine)) - top(first));
      expect(copies, findsOneWidget, reason: 'the turn goes on');

      there([_said(1, 'I look at the list first.'), _did(1), _said(2, 'The columns are there.')], works: false);
      await _wait(tester, 12);
      apart.add(top(find.byType(WorkLine)) - top(first));
      expect(copies, findsNWidgets(2));
      expect(apart.toSet(), hasLength(1), reason: 'nothing that was said moves from the rest');
      await tester.pumpWidget(const SizedBox());
      await _wait(tester);
    });
  }
}
