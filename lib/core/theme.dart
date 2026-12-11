import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// Role-based tokens shared with specrails.dev. Every widget resolves its
/// palette through Theme, including overlays and independently mounted screens.
///
/// Dark is "graphite" (the desktop app's default theme): hue-free neutral
/// greys, white text, white primary actions and selection. Colour is reserved
/// for functional state (info/running, success, warning, danger); there are no brand accents
/// in the chrome. Light is the desktop's "graphite-light": the same hue-free
/// ladder turned over, near-black type and actions on white.
class AppPalette {
  final bool light;
  const AppPalette(this.light);

  /// Work area (graphite 0 0% 10%).
  Color get background =>
      light ? const Color(0xFFFCFCFC) : const Color(0xFF1A1A1A);

  /// Cards (13%).
  Color get surface => light ? Colors.white : const Color(0xFF212121);

  /// Raised surfaces, inputs and secondary fills (16%).
  Color get surfaceAlt =>
      light ? const Color(0xFFF2F2F2) : const Color(0xFF292929);

  /// Sidebars and deeper chrome (8%).
  Color get backgroundDeep =>
      light ? const Color(0xFFF5F5F5) : const Color(0xFF141414);

  /// Buttons, links, selection, focus, active tab/nav.
  Color get primary =>
      light ? const Color(0xFF1C1C1C) : const Color(0xFFEDEDED);

  /// Text and icons drawn on [primary].
  Color get onPrimary => light ? Colors.white : const Color(0xFF1A1A1A);

  /// Quieter accent: a light grey on graphite, a mid grey on light.
  Color get secondary =>
      light ? const Color(0xFF575757) : const Color(0xFFB3B3B3);
  Color get highlight => secondary;

  /// Running / in-progress and informational notes: the desktop's
  /// `accent-info` (graphite hsl(205 80% 66%); graphite-light hsl(208 72% 38%)
  /// on light), so live work never reads as the white primary or a muted state.
  Color get info => light ? const Color(0xFF1B66A7) : const Color(0xFF63B4EE);
  Color get success =>
      light ? const Color(0xFF157944) : const Color(0xFF54C985);
  Color get warning =>
      light ? const Color(0xFF9D5707) : const Color(0xFFF0AF4C);
  Color get danger => light ? const Color(0xFFC12525) : const Color(0xFFE87373);

  /// A mission card's accent by kind, so each kind is told at a glance in the
  /// chat: muted hues that hold contrast on graphite and on white. States
  /// (failed, held, integrated) override it where the card shows one.
  /// Ask aside's light (the halo round a message a question is about).
  Color get aside => light ? const Color(0xFF6D4FD1) : const Color(0xFFB39DFA);

  Color cardAccent(String kind) => switch (kind) {
    'intent-draft' => light ? const Color(0xFF6D4FD1) : const Color(0xFFB39DFA),
    'problem-frame' => light ? const Color(0xFFB03A73) : const Color(0xFFF2A0C4),
    'flow-offer' => light ? const Color(0xFF3F4FC4) : const Color(0xFF8FA2F7),
    'workspace-plan' => light ? const Color(0xFF11807A) : const Color(0xFF4FD1C5),
    'spec-draft' => info,
    'rail-launch' => light ? const Color(0xFFB5531A) : const Color(0xFFF59E6B),
    'delivery' => info,
    _ => textMuted,
  };

  /// The halo's second light (the desktop's `accent-highlight`): the gold the
  /// comet round the message box turns into while the agent works.
  Color get glow => light ? const Color(0xFF896406) : const Color(0xFFF1D255);

  /// Text on a danger fill: white on the deep light-theme red, graphite on the
  /// soft dark-theme red (white there falls under 3:1).
  Color get onDanger => light ? Colors.white : const Color(0xFF1A1A1A);
  Color get textPrimary =>
      light ? const Color(0xFF1C1C1C) : const Color(0xFFEDEDED);
  Color get textMuted =>
      light ? const Color(0xFF616161) : const Color(0xFFA3A3A3);
  Color get border => light ? const Color(0xFFDEDEDE) : const Color(0xFF2E2E2E);
}

/// Commands, paths and code: Roboto Mono, bundled so the web app shows a real
/// monospace face (the browser engine has none of its own).
const monoFont = 'RobotoMono';
const monoFallback = ['Menlo', 'monospace'];

extension CompanionPalette on BuildContext {
  AppPalette get colors =>
      AppPalette(Theme.of(this).brightness == Brightness.light);
}

/// Whether the app follows Apple's conventions here (iPhone, iPad, Mac —
/// native or the web app on them); elsewhere it follows Material.
bool isApple(BuildContext context) {
  final p = Theme.of(context).platform;
  return p == TargetPlatform.iOS || p == TargetPlatform.macOS;
}

ThemeData buildAppTheme({Brightness brightness = Brightness.dark, TargetPlatform? platform}) {
  final c = AppPalette(brightness == Brightness.light);
  final apple = platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: c.primary,
        brightness: brightness,
        // Hue-free tonal palette: no tinted containers or surface tints.
        dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
      ).copyWith(
        primary: c.primary,
        onPrimary: c.onPrimary,
        secondary: c.secondary,
        onSecondary: c.onPrimary,
        surface: c.surface,
        onSurface: c.textPrimary,
        onSurfaceVariant: c.textMuted,
        error: c.danger,
        onError: c.onDanger,
        outline: c.border,
        outlineVariant: c.border,
        surfaceTint: Colors.transparent,
        surfaceContainerHighest: c.surfaceAlt,
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    platform: platform,
    // Apple devices: San Francisco natively; the web app (which cannot use
    // it) sets Inter, its closest open face. Android keeps Roboto.
    fontFamily: apple && kIsWeb ? 'Inter' : null,
    // iOS: no Material ink ripple; taps highlight like UIKit cells.
    splashFactory: apple ? NoSplash.splashFactory : null,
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
      scrolledUnderElevation: apple ? 0 : null,
      // iOS centres the title in a 17 pt semibold bar.
      centerTitle: apple,
      titleTextStyle: apple
          ? TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c.textPrimary, letterSpacing: -0.4)
          : null,
    ),
    // Every Material app bar's back button is the iOS chevron on Apple devices.
    actionIconTheme: apple
        ? ActionIconThemeData(backButtonIconBuilder: (_) => const Icon(CupertinoIcons.back, size: 26))
        : null,
    cupertinoOverrideTheme: CupertinoThemeData(
      brightness: brightness,
      primaryColor: c.primary,
      primaryContrastingColor: c.onPrimary,
      barBackgroundColor: c.background.withValues(alpha: .86),
      scaffoldBackgroundColor: c.background,
      // Cupertino controls (action sheets, segmented controls) in the same face.
      textTheme: apple && kIsWeb ? _interCupertinoText(c) : null,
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


/// Cupertino's text styles in Inter, for the web app on Apple devices.
CupertinoTextThemeData _interCupertinoText(AppPalette c) {
  const base = CupertinoTextThemeData();
  TextStyle inter(TextStyle s) => s.copyWith(fontFamily: 'Inter', inherit: false);
  return CupertinoTextThemeData(
    primaryColor: c.primary,
    textStyle: inter(base.textStyle).copyWith(color: c.textPrimary),
    actionTextStyle: inter(base.actionTextStyle).copyWith(color: c.primary),
    actionSmallTextStyle: inter(base.actionSmallTextStyle).copyWith(color: c.primary),
    tabLabelTextStyle: inter(base.tabLabelTextStyle),
    navTitleTextStyle: inter(base.navTitleTextStyle).copyWith(color: c.textPrimary),
    navLargeTitleTextStyle: inter(base.navLargeTitleTextStyle).copyWith(color: c.textPrimary),
    navActionTextStyle: inter(base.navActionTextStyle).copyWith(color: c.primary),
    pickerTextStyle: inter(base.pickerTextStyle).copyWith(color: c.textPrimary),
    dateTimePickerTextStyle: inter(base.dateTimePickerTextStyle).copyWith(color: c.textPrimary),
  );
}
