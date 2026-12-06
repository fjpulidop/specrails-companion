import 'package:web/web.dart' as web;

int browserTouchPoints() => web.window.navigator.maxTouchPoints;

/// Browsers expose the camera only to secure pages (HTTPS or localhost):
/// over plain http on the LAN, Safari has no `navigator.mediaDevices` at all.
bool browserCameraAllowedImpl() => web.window.isSecureContext;

void openUrl(String url) {
  web.window.open(url, '_blank');
}
