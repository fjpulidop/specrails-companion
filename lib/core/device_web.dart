import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/painting.dart' show EdgeInsets;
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
  // What it opens cannot reach this page, nor learn its address.
  web.window.open(url, '_blank', 'noopener,noreferrer');
}

web.HTMLElement? _safeAreaProbe;

/// The page's safe-area insets (status bar, home indicator, rounded corners),
/// read from CSS `env(safe-area-inset-*)`: Flutter's web engine does not pass
/// them to the app, so an installed web app would draw under the home
/// indicator. Needs `viewport-fit=cover` in index.html. A page that draws the
/// phone around the app says how tall its home indicator is.
EdgeInsets browserSafeAreaImpl() {
  final probe = _safeAreaProbe ??= () {
    final el = web.document.createElement('div') as web.HTMLElement;
    el.style.cssText = 'position:fixed;left:0;top:0;width:0;height:0;visibility:hidden;pointer-events:none;'
        'padding:env(safe-area-inset-top) env(safe-area-inset-right) var(--companion-home-indicator, env(safe-area-inset-bottom)) env(safe-area-inset-left)';
    web.document.body?.append(el);
    return el;
  }();
  final s = web.window.getComputedStyle(probe);
  double px(String v) => double.tryParse(v.replaceAll('px', '')) ?? 0;
  return EdgeInsets.fromLTRB(px(s.paddingLeft), px(s.paddingTop), px(s.paddingRight), px(s.paddingBottom));
}

/// Calls [onChange] when the insets may have changed (rotation, resize).
void onBrowserResizeImpl(void Function() onChange) {
  web.window.addEventListener('resize', ((web.Event _) => onChange()).toJS);
}

/// True when the page runs as an installed app (opened from the Home Screen),
/// not in a browser tab.
bool browserStandaloneImpl() {
  if (web.window.matchMedia('(display-mode: standalone)').matches) return true;
  final nav = web.window.navigator as JSObject;
  return nav.getProperty<JSAny?>('standalone'.toJS)?.dartify() == true;
}
