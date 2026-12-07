import 'package:flutter/foundation.dart' show TargetPlatform;

/// Native builds know their platform already.
TargetPlatform? browserPlatformImpl() => null;

// Native / non-web fallback: the desktop explainer landing is web-only, and
// there's no browser to open links into.
int browserTouchPoints() => 0;
void openUrl(String url) {}

/// Native apps reach the camera through the OS, not a browser.
bool browserCameraAllowedImpl() => true;
