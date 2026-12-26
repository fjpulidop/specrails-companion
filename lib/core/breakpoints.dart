import 'package:flutter/widgets.dart';

/// Responsive breakpoints for the tablet/iPad adaptive layout.
///
/// `shortestSide` is used (not width) so a PORTRAIT iPad still gets the tablet
/// shell — the desktop-like two-zone experience — while phones (and a phone in
/// landscape) keep the bottom-tab layout.
class Breakpoints {
  Breakpoints._();

  /// iPad threshold. ≥ this on the shortest side → tablet shell.
  static const double tabletShortestSide = 600;

  /// Above this available width the SPECS and RAILS zones sit side-by-side;
  /// below it (portrait iPad, Split View slide-over) they share one pane via a
  /// Specs|Rails segmented selector.
  static const double specsRailsSideBySide = 820;

  /// True when the device should use the tablet shell.
  static bool isTablet(BuildContext context) =>
      MediaQuery.of(context).size.shortestSide >= tabletShortestSide;

  /// A phone on its side: much width and little height, which is for what is read.
  static bool isLow(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width > size.height && size.height < 480;
  }

  /// What a phone on its side keeps free at its left and its right, for its notch.
  static EdgeInsets sides(BuildContext context) => MediaQuery.paddingOf(context).copyWith(top: 0, bottom: 0);
}
