import 'package:flutter/material.dart';

/// The desktop app's `specrails` theme (the default), faithfully ported: near-black
/// background with a saturated-cyan primary. Single source of colour truth.
class AppColors {
  static const background = Color(0xFF07070E); // near-black #06060c
  static const surface = Color(0xFF0E0E1B); // card
  static const surfaceAlt = Color(0xFF141524); // elevated surface
  static const backgroundDeep = Color(0xFF030307);
  static const primary = Color(0xFF00C6E0); // saturated cyan
  static const secondary = Color(0xFFAD72CA); // violet
  static const info = Color(0xFF1DD3FC); // electric cyan
  static const success = Color(0xFF1BDA81); // emerald
  static const warning = Color(0xFFF6BB31); // amber
  static const danger = Color(0xFFE85530);
  static const highlight = Color(0xFF7D6CEA); // indigo
  static const textPrimary = Color(0xFFF0F0F5);
  static const textMuted = Color(0xFF9292AB);
}

ThemeData buildAppTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: AppColors.background,
    colorScheme: const ColorScheme.dark(
      surface: AppColors.surface,
      primary: AppColors.primary,
      secondary: AppColors.highlight,
      error: AppColors.danger,
      onPrimary: Color(0xFF1A1B26),
      onSurface: AppColors.textPrimary,
    ),
    cardTheme: const CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      foregroundColor: AppColors.textPrimary,
      elevation: 0,
      centerTitle: false,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: AppColors.textPrimary,
      displayColor: AppColors.textPrimary,
    ),
    dividerColor: AppColors.surfaceAlt,
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.primary),
  );
}

/// Status → colour, shared across job/ticket chips.
Color statusColor(String status) {
  switch (status) {
    case 'completed':
    case 'done':
      return AppColors.success;
    case 'running':
    case 'in_progress':
      return AppColors.info;
    case 'failed':
      return AppColors.danger;
    case 'queued':
    case 'todo':
      return AppColors.textMuted;
    case 'canceled':
    case 'cancelled':
      return AppColors.warning;
    default:
      return AppColors.textMuted;
  }
}
