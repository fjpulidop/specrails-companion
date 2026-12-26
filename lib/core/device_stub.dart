import 'package:flutter/foundation.dart' show TargetPlatform, visibleForTesting;
import 'package:flutter/painting.dart' show EdgeInsets;

/// Native builds know their platform already.
TargetPlatform? browserPlatformImpl() => null;

// Native / non-web fallback: the desktop explainer landing is web-only, and
// there's no browser to open links into.
int browserTouchPoints() => 0;
void openUrl(String url) => openedUrl = url;

/// What was asked to be opened last, for the tests.
@visibleForTesting
String? openedUrl;

/// Native apps reach the camera through the OS, not a browser.
bool browserCameraAllowedImpl() => true;

/// Native apps get their safe area from the OS.
EdgeInsets browserSafeAreaImpl() => EdgeInsets.zero;
void onBrowserResizeImpl(void Function() onChange) {}

bool browserStandaloneImpl() => false;
