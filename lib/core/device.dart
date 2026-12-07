import 'package:flutter/foundation.dart' show kIsWeb, TargetPlatform, defaultTargetPlatform;
import 'device_stub.dart' if (dart.library.js_interop) 'device_web.dart';

/// True for a desktop browser (a mouse, no touch). Phones and tablets report
/// touch points → false. We use this to show the desktop explainer landing
/// instead of the companion app: pairing only makes sense from a phone/tablet.
bool get isDesktopWeb => kIsWeb && browserTouchPoints() == 0;

/// The system whose conventions the app follows: the device's own on native,
/// and on the web the phone or tablet the browser runs on.
TargetPlatform get appPlatform => (kIsWeb ? browserPlatformImpl() : null) ?? defaultTargetPlatform;

/// Opens [url] in a new browser tab (no-op off web).
void openExternal(String url) => openUrl(url);

/// False on a web page the browser will not give the camera to (not HTTPS).
bool get browserCameraAllowed => browserCameraAllowedImpl();
