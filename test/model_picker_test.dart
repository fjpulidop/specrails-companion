import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/missions/model_picker.dart';

class _Catalog extends MissionRepository {
  _Catalog() : super(RpcChannel((_) {}));
  @override
  Future<Map<String, dynamic>> models(String provider) async => provider == 'claude'
      ? {
          'models': [
            {'value': 'claude-opus', 'label': 'Opus'},
            {'value': 'claude-sonnet', 'label': 'Sonnet'},
          ],
          'efforts': ['low', 'high'],
        }
      : {
          'models': [
            {'value': 'gpt-6', 'label': 'GPT-6'},
          ],
        };
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('picks provider, model and effort from Desktop\'s catalog ($platform)', (tester) async {
      ModelChoice? picked;
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(platform: platform),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showModelPicker(
                context,
                repository: _Catalog(),
                providers: const ['claude', 'codex'],
                current: const ModelChoice('claude'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // Model and effort are rows that open a menu of their options.
      expect(find.text('Opus'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('model-select')));
      await tester.pumpAndSettle();
      expect(find.text('Opus'), findsOneWidget);
      await tester.tap(find.text('Sonnet'));
      await tester.pumpAndSettle();
      expect(find.text('Sonnet'), findsOneWidget); // the row now reads it
      await tester.tap(find.byKey(const ValueKey('effort-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('effort-option-high')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('model-done')));
      await tester.pumpAndSettle();
      expect(picked, const ModelChoice('claude', model: 'claude-sonnet', effort: 'high'));

      // Switching provider starts from its default and lists its own models.
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Codex'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('effort-select')), findsNothing); // Codex lists no efforts
      await tester.tap(find.byKey(const ValueKey('model-select')));
      await tester.pumpAndSettle();
      expect(find.text('GPT-6'), findsOneWidget);
      expect(find.text('Opus'), findsNothing);
      await tester.tap(find.text('GPT-6'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('model-done')));
      await tester.pumpAndSettle();
      expect(picked, const ModelChoice('codex', model: 'gpt-6'));
    });
  }
}
