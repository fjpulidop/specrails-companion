import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'dart:ui' show PlatformDispatcher;

import 'build_info.dart';

/// Web-safe platform helpers. Avoids `dart:io` (`Platform`) so the app compiles
/// and runs on Flutter web as well as native.

/// Short platform tag sent to the desktop at pairing.
String platformName() {
  if (kIsWeb) return 'web';
  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
      return 'ios';
    case TargetPlatform.android:
      return 'android';
    case TargetPlatform.macOS:
      return 'macos';
    case TargetPlatform.windows:
      return 'windows';
    case TargetPlatform.linux:
      return 'linux';
    default:
      return 'other';
  }
}

/// Human-readable device label shown in the desktop's paired-devices list.
String deviceLabel() {
  if (kIsWeb) return BuildInfo.isStaging ? 'Web browser (staging)' : 'Web browser';
  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
      return _isTabletScreen() ? 'iPad' : 'iPhone';
    case TargetPlatform.android:
      return _isTabletScreen() ? 'Android tablet' : 'Android device';
    case TargetPlatform.macOS:
      return 'Mac';
    default:
      return 'Mobile device';
  }
}

/// True where a live camera QR scan is available (native iOS/Android, or web via
/// the browser camera). Elsewhere the UI falls back to manual paste.
bool get cameraScanSupported =>
    kIsWeb || defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android;

/// Tablet by the same rule as the layout (shortest side ≥ 600 logical px),
/// read without a BuildContext from the first view.
bool _isTabletScreen() {
  final views = PlatformDispatcher.instance.views;
  if (views.isEmpty) return false;
  final view = views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  return size.shortestSide >= 600;
}
