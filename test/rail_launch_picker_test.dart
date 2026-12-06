import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/jobs/rails_zone.dart';

/// Records every rail launch instead of hitting a desktop.
class _CaptureRepo extends DesktopRepository {
  final launches = <Map<String, Object?>>[];
  _CaptureRepo() : super(RpcChannel((_) {}));

  List<Map<String, dynamic>> catalog = const [];
  @override
  Future<List<Map<String, dynamic>>> loops() async => catalog;

  @override
  Future<({bool ok, String? error})> launchRail(
    String pid,
    int railIndex, {
    required String mode,
    String? profileName,
    String? aiEngine,
    String? model,
    String? loopId,
    String? reasoningEffort,
  }) async {
    launches.add({
      'pid': pid,
      'rail': railIndex,
      'mode': mode,
      'model': model,
      'loopId': loopId,
    });
    return (ok: true, error: null);
  }
}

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
    await tester.pumpWidget(
      ProviderScope(
        overrides: [repoProvider.overrideWithValue(repo)],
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

    expect(repo.launches, [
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
    final repo = _CaptureRepo()
      ..catalog = [
        {'id': 'factory:implement', 'name': 'Implement', 'status': 'published'},
        {'id': 'loop-freestyle', 'name': 'Freestyle', 'status': 'published'},
      ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [repoProvider.overrideWithValue(repo)],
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
    expect(repo.launches.single['loopId'], 'loop-freestyle');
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
        overrides: [repoProvider.overrideWithValue(_CaptureRepo())],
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
