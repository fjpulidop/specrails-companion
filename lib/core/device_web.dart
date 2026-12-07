import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:web/web.dart' as web;

/// The phone or tablet's own system, from the browser: an iPhone or iPad
/// (iPadOS reports a Mac with touch) gets iOS conventions, Android Material.
TargetPlatform? browserPlatformImpl() {
  final ua = web.window.navigator.userAgent;
  if (RegExp('iPhone|iPad|iPod').hasMatch(ua)) return TargetPlatform.iOS;
  if (ua.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1) return TargetPlatform.iOS;
  if (ua.contains('Android')) return TargetPlatform.android;
  if (ua.contains('Macintosh')) return TargetPlatform.macOS;
  return null;
}

int browserTouchPoints() => web.window.navigator.maxTouchPoints;

/// Browsers expose the camera only to secure pages (HTTPS or localhost):
/// over plain http on the LAN, Safari has no `navigator.mediaDevices` at all.
bool browserCameraAllowedImpl() => web.window.isSecureContext;

void openUrl(String url) {
  web.window.open(url, '_blank');
}
