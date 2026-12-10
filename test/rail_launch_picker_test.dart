import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/jobs/rails_zone.dart';

/// Serves the loop catalog instead of a desktop.
class _CaptureRepo extends DesktopRepository {
  _CaptureRepo() : super(RpcChannel((_) {}));

  List<Map<String, dynamic>> catalog = const [];
  @override
  Future<List<Map<String, dynamic>>> loops() async => catalog;
}

/// Records every rail launch (`specrails_runs(launch)`) and answers it as
/// Desktop does under the confirmation threshold: launched at once.
class _CaptureMcp extends McpClient {
  final launches = <Map<String, Object?>>[];
  _CaptureMcp() : super(RpcChannel((_) {}), language: () => 'en');

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    if (tool == 'specrails_runs' && args['action'] == 'launch') {
      final options = args['options'] as Map;
      launches.add({
        'pid': args['project'],
        'rail': (args['target'] as Map)['rail'],
        'mode': options['mode'],
        'model': args['model'],
        'loopId': options['loopId'],
      });
      return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'Launched 1 run.', 'data': {'launched': [{'runs': ['run:shop/r1']}]}});
    }
    return McpEnvelope.failure('demo', 'not here');
  }
}

List<Override> _overrides(_CaptureRepo repo, _CaptureMcp mcp) => [
      repoProvider.overrideWithValue(repo),
      mcpClientProvider.overrideWithValue(mcp),
      mobileCapabilitiesProvider.overrideWith((ref) async => null),
    ];

void main() {
  test('built-in launch modes match Desktop VALID_MODES (Freestyle is a loop now)', () {
    final values = kBuiltInRailLaunchModes.map((m) => m.$1).toList();
    expect(values, ['implement']);
    for (final v in values) {
      expect(const {'implement', 'loop'}.contains(v), isTrue);
    }
  });

  testWidgets('the picker never offers the retired Freestyle mode; Implement launches bare', (
    tester,
  ) async {
    final repo = _CaptureRepo();
    final mcp = _CaptureMcp();
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(repo, mcp),
        child: MaterialApp(
          theme: buildAppTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => confirmLaunchRail(context, ref, 'p1', 2),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Ultracode'), findsNothing);
    expect(find.text('Freestyle'), findsNothing);
    await tester.tap(find.text('Implement'));
    await tester.pumpAndSettle();

    expect(mcp.launches, [
      {
        'pid': 'p1',
        'rail': 2,
        'mode': 'implement',
        'model': null,
        'loopId': null,
      },
    ]);
    expect(find.text('Rail launched (implement)'), findsOneWidget);
  });
  testWidgets('built-in factory loops are not repeated as custom loops; gallery loops launch by id', (tester) async {
    final mcp = _CaptureMcp();
    final repo = _CaptureRepo()
      ..catalog = [
        {'id': 'factory:implement', 'name': 'Implement', 'status': 'published'},
        {'id': 'loop-freestyle', 'name': 'Freestyle', 'status': 'published'},
      ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(repo, mcp),
        child: MaterialApp(
          theme: buildAppTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => confirmLaunchRail(context, ref, 'p1', 0),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Implement'), findsOneWidget);
    await tester.tap(find.text('Freestyle'));
    await tester.pumpAndSettle();
    expect(mcp.launches.single['loopId'], 'loop-freestyle');
  });

  test('picker copy is translated in every locale', () {
    final keys = [
      for (final m in kBuiltInRailLaunchModes) m.$3,
      'Launch',
      'Custom loops',
      'Loop',
      'Rail launched',
      'Launch failed',
      'no connection',
    ];
    for (final language in languageNames.keys) {
      for (final key in keys) {
        expect(
          translations[language]?[key],
          isNotNull,
          reason: '$language is missing "$key"',
        );
      }
    }
  });

  testWidgets('picker subtitles render in the app language', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(_CaptureRepo(), _CaptureMcp()),
        child: MaterialApp(
          locale: const Locale('es'),
          supportedLocales: languageNames.keys.map(Locale.new).toList(),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: buildAppTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => confirmLaunchRail(context, ref, 'p1', 0),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Lanzar'), findsOneWidget);
    for (final (_, _, subtitle) in kBuiltInRailLaunchModes) {
      expect(find.text(translations['es']![subtitle]!), findsOneWidget);
      expect(find.text(subtitle), findsNothing);
    }
  });
}
