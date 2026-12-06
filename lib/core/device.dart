import 'package:flutter/foundation.dart' show kIsWeb;
import 'device_stub.dart' if (dart.library.js_interop) 'device_web.dart';

/// True for a desktop browser (a mouse, no touch). Phones and tablets report
/// touch points → false. We use this to show the desktop explainer landing
/// instead of the companion app: pairing only makes sense from a phone/tablet.
bool get isDesktopWeb => kIsWeb && browserTouchPoints() == 0;

/// Opens [url] in a new browser tab (no-op off web).
void openExternal(String url) => openUrl(url);

/// False on a web page the browser will not give the camera to (not HTTPS).
bool get browserCameraAllowed => browserCameraAllowedImpl();
