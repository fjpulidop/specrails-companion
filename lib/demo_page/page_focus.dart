import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;

/// The app asks for the focus when it opens, and whenever the page walks it
/// somewhere. That is the keyboard of whoever is reading the page: nobody gets it
/// until the visitor touches the app, and then it goes to the last one who asked.
void waitForVisitorToFocus() {
  final elements = web.window.getProperty<JSObject>('HTMLElement'.toJS).getProperty<JSObject>('prototype'.toJS);
  final focus = elements['focus'];
  web.HTMLElement? asked;
  elements['focus'] = ((web.HTMLElement element, [JSAny? _]) {
    asked = element;
  }).toJSCaptureThis;
  late final JSFunction touched;
  touched = ((web.Event event) {
    if (!event.isTrusted) return;
    elements['focus'] = focus;
    web.window.removeEventListener('pointerdown', touched, true.toJS);
    web.window.removeEventListener('keydown', touched, true.toJS);
    asked?.focus(web.FocusOptions(preventScroll: true));
  }).toJS;
  web.window.addEventListener('pointerdown', touched, true.toJS);
  web.window.addEventListener('keydown', touched, true.toJS);
}
