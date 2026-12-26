import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, TargetPlatform, defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import 'build_info.dart';
import 'device_stub.dart' if (dart.library.js_interop) 'device_web.dart';

/// True when the web app runs installed (from the Home Screen), not in a tab.
/// The demo on a web page shows the installed app.
bool get isInstalledWebApp => BuildInfo.isPageDemo || (kIsWeb && browserStandaloneImpl());

/// True for a desktop browser (a mouse, no touch). Phones and tablets report
/// touch points → false. We use this to show the desktop explainer landing
/// instead of the companion app: pairing only makes sense from a phone/tablet.
bool get isDesktopWeb => !BuildInfo.isPageDemo && kIsWeb && browserTouchPoints() == 0;

/// True where a field in focus brings a keyboard over the bottom of the app: not
/// in a browser without a touch screen, nor in the demo on a web page, where it
/// comes over the page and the app keeps its whole height.
bool get hasScreenKeyboard => !BuildInfo.isPageDemo && (!kIsWeb || browserTouchPoints() > 0);

/// The system whose conventions the app follows: the device's own on native,
/// and on the web the phone or tablet the browser runs on. The demo on a web
/// page is drawn in an iPhone, whatever the visitor's computer.
TargetPlatform get appPlatform =>
    BuildInfo.isPageDemo ? TargetPlatform.iOS : (kIsWeb ? browserPlatformImpl() : null) ?? defaultTargetPlatform;

/// Opens [url] in a new browser tab (no-op off web). Some come written in a
/// project's documents: one that is not a web page is not opened.
void openExternal(String url) {
  if (isWebAddress(url)) openUrl(url);
}

bool isWebAddress(String url) {
  final uri = Uri.tryParse(url);
  return uri != null && (uri.isScheme('https') || uri.isScheme('http')) && uri.host.isNotEmpty;
}

/// False on a web page the browser will not give the camera to (not HTTPS).
bool get browserCameraAllowed => browserCameraAllowedImpl();

/// Gives a web build the device's safe area, as a native build has it: the
/// status bar, the home indicator and rounded corners stay clear, so
/// [SafeArea] and the system bars work the same on the web. With the
/// keyboard up the bottom inset gives way to it, as on iOS.
class WebSafeArea extends StatefulWidget {
  final Widget child;
  const WebSafeArea({super.key, required this.child});
  @override
  State<WebSafeArea> createState() => _WebSafeAreaState();
}

class _WebSafeAreaState extends State<WebSafeArea> {
  EdgeInsets _insets = EdgeInsets.zero;

  void _read() {
    final next = browserSafeAreaImpl();
    if (mounted && next != _insets) setState(() => _insets = next);
  }

  @override
  void initState() {
    super.initState();
    _insets = browserSafeAreaImpl();
    onBrowserResizeImpl(_read);
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || _insets == EdgeInsets.zero) return widget.child;
    final mq = MediaQuery.of(context);
    final view = EdgeInsets.fromLTRB(
      math.max(mq.viewPadding.left, _insets.left),
      math.max(mq.viewPadding.top, _insets.top),
      math.max(mq.viewPadding.right, _insets.right),
      math.max(mq.viewPadding.bottom, _insets.bottom),
    );
    final padding = view.copyWith(bottom: math.max(0.0, view.bottom - mq.viewInsets.bottom));
    return MediaQuery(data: mq.copyWith(viewPadding: view, padding: padding), child: widget.child);
  }
}
