import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/core/theme_preference.dart';
import 'package:specrails_companion/core/theme_store.dart';

class _App extends ConsumerWidget {
  const _App();
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    theme: buildAppTheme(brightness: Brightness.light),
    darkTheme: buildAppTheme(),
    themeMode: ref.watch(themeModeProvider),
    home: Scaffold(
      appBar: AppBar(actions: const [ThemeToggle()]),
      body: Builder(
        builder: (context) => Text(
          'Mission',
          style: TextStyle(color: context.colors.textPrimary),
        ),
      ),
    ),
  );
}

void main() {
  test('preference tolerates absent and invalid stored values', () {
    expect(parseThemeMode(null), ThemeMode.system);
    expect(parseThemeMode('invalid'), ThemeMode.system);
    expect(parseThemeMode('light'), ThemeMode.light);
    expect(parseThemeMode('dark'), ThemeMode.dark);
  });
  test('both palettes keep normal text readable on page and cards', () {
    for (final light in [true, false]) {
      final c = AppPalette(light);
      for (final text in [c.textPrimary, c.textMuted, c.primary, c.secondary]) {
        for (final surface in [c.background, c.surface]) {
          final a = text.computeLuminance(), b = surface.computeLuminance();
          final ratio = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
          expect(ratio, greaterThanOrEqualTo(4.5));
        }
      }
    }
  });
  testWidgets('theme toggles recolor the workspace, persist and restore', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [initialThemeModeProvider.overrideWithValue(ThemeMode.dark)],
        child: const _App(),
      ),
    );
    await tester.tap(find.byTooltip('Switch to light mode'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Mission'))).brightness,
      Brightness.light,
    );
    expect(
      tester.widget<Text>(find.text('Mission')).style?.color,
      const AppPalette(true).textPrimary,
    );
    expect(await readThemePreference(), 'light');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialThemeModeProvider.overrideWithValue(
            parseThemeMode(await readThemePreference()),
          ),
        ],
        child: const _App(),
      ),
    );
    expect(find.byTooltip('Switch to dark mode'), findsOneWidget);
    await tester.tap(find.byTooltip('Switch to dark mode'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Mission'))).brightness,
      Brightness.dark,
    );
    expect(await readThemePreference(), 'dark');
  });
}
