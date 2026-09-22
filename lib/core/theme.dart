import 'package:flutter/material.dart';

/// Role-based tokens shared with specrails.dev. Every widget resolves its
/// palette through Theme, including overlays and independently mounted screens.
class AppPalette {
  final bool light;
  const AppPalette(this.light);
  Color get background =>
      light ? const Color(0xFFFCFCFD) : const Color(0xFF06070E);
  Color get surface => light ? Colors.white : const Color(0xFF0C0E18);
  Color get surfaceAlt =>
      light ? const Color(0xFFF2F4F7) : const Color(0xFF151929);
  Color get backgroundDeep =>
      light ? const Color(0xFFF2F4F7) : const Color(0xFF06070E);
  Color get primary =>
      light ? const Color(0xFF047D95) : const Color(0xFF25CAE4);
  Color get secondary =>
      light ? const Color(0xFF7132BC) : const Color(0xFFA578D9);
  Color get highlight => secondary;
  Color get info => primary;
  Color get success =>
      light ? const Color(0xFF178249) : const Color(0xFF29BC73);
  Color get warning =>
      light ? const Color(0xFFBA7008) : const Color(0xFFF6AA23);
  Color get danger => light ? const Color(0xFFC11F1F) : const Color(0xFFE14747);
  Color get textPrimary =>
      light ? const Color(0xFF181B25) : const Color(0xFFEFEFF6);
  Color get textMuted =>
      light ? const Color(0xFF575B6B) : const Color(0xFF9B9BAC);
  Color get border => light ? const Color(0xFFD6D8E1) : const Color(0xFF212432);
}

extension CompanionPalette on BuildContext {
  AppPalette get colors =>
      AppPalette(Theme.of(this).brightness == Brightness.light);
}

ThemeData buildAppTheme({Brightness brightness = Brightness.dark}) {
  final c = AppPalette(brightness == Brightness.light);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: c.primary,
        brightness: brightness,
      ).copyWith(
        primary: c.primary,
        secondary: c.secondary,
        surface: c.surface,
        onSurface: c.textPrimary,
        onSurfaceVariant: c.textMuted,
        error: c.danger,
        onPrimary: c.light ? Colors.white : c.background,
        outline: c.border,
        surfaceContainerHighest: c.surfaceAlt,
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
  );
  return base.copyWith(
    scaffoldBackgroundColor: c.background,
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.border),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.background,
      foregroundColor: c.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: c.textPrimary,
      displayColor: c.textPrimary,
    ),
    dividerColor: c.border,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceAlt,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.border),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surface,
      indicatorColor: c.primary.withValues(alpha: .12),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.background,
      indicatorColor: c.primary.withValues(alpha: .12),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.primary),
  );
}

Color statusColor(BuildContext context, String status) {
  final c = context.colors;
  return switch (status) {
    'completed' || 'done' => c.success,
    'running' || 'in_progress' => c.info,
    'failed' => c.danger,
    'canceled' || 'cancelled' => c.warning,
    _ => c.textMuted,
  };
}
