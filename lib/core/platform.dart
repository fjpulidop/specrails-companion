import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;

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
  if (kIsWeb) return 'Web browser';
  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
      return 'iPhone';
    case TargetPlatform.android:
      return 'Android device';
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
