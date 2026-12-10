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
  double contrast(Color x, Color y) {
    final a = x.computeLuminance(), b = y.computeLuminance();
    return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
  }

  test('dark is graphite: hue-free chrome, white primary', () {
    const c = AppPalette(false);
    expect(c.background, const Color(0xFF1A1A1A));
    expect(c.backgroundDeep, const Color(0xFF141414));
    expect(c.surface, const Color(0xFF212121));
    expect(c.surfaceAlt, const Color(0xFF292929));
    expect(c.primary, const Color(0xFFEDEDED));
    expect(c.onPrimary, const Color(0xFF1A1A1A));
    expect(c.secondary, const Color(0xFFB3B3B3));
    expect(c.textPrimary, const Color(0xFFEDEDED));
    expect(c.textMuted, const Color(0xFFA3A3A3));
    for (final chrome in [
      c.background,
      c.backgroundDeep,
      c.surface,
      c.surfaceAlt,
      c.primary,
      c.onPrimary,
      c.secondary,
      c.textPrimary,
      c.textMuted,
      c.border,
    ]) {
      expect(chrome.r, chrome.g, reason: '$chrome has a hue');
      expect(chrome.g, chrome.b, reason: '$chrome has a hue');
    }
    expect(contrast(c.onPrimary, c.primary), greaterThanOrEqualTo(4.5));
    final scheme = buildAppTheme().colorScheme;
    expect(scheme.primary, c.primary);
    expect(scheme.onPrimary, c.onPrimary);
  });

  test('light is graphite-light: hue-free chrome, near-black primary', () {
    const c = AppPalette(true);
    expect(c.background, const Color(0xFFFCFCFC));
    expect(c.backgroundDeep, const Color(0xFFF5F5F5));
    expect(c.surface, const Color(0xFFFFFFFF));
    expect(c.primary, const Color(0xFF1C1C1C));
    expect(c.textPrimary, const Color(0xFF1C1C1C));
    for (final chrome in [
      c.background,
      c.backgroundDeep,
      c.surface,
      c.surfaceAlt,
      c.primary,
      c.onPrimary,
      c.secondary,
      c.textPrimary,
      c.textMuted,
      c.border,
    ]) {
      expect(chrome.r, chrome.g, reason: '$chrome has a hue');
      expect(chrome.g, chrome.b, reason: '$chrome has a hue');
    }
    expect(contrast(c.onPrimary, c.primary), greaterThanOrEqualTo(4.5));
  });

  for (final light in [true, false]) {
    test('${light ? 'graphite-light' : 'graphite'} state colours and muted text read on every surface', () {
      final c = AppPalette(light);
      for (final fg in [
        c.textPrimary,
        c.textMuted,
        c.secondary,
        c.info,
        c.success,
        c.warning,
        c.danger,
      ]) {
        for (final bg in [
          c.backgroundDeep,
          c.background,
          c.surface,
          c.surfaceAlt,
        ]) {
          expect(
            contrast(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$fg on $bg',
          );
        }
      }
    });
  }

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
