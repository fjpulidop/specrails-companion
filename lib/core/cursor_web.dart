import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// The page has taken the cursor from a text box. With a screen reader on the
/// boxes are the page's own, and its engine does not tell the app: it goes on
/// believing that it writes there, and what is written next is lost.
Stream<void> cursorTaken() {
  late StreamController<void> controller;
  final listener = ((web.Event event) {
    if (!_isTextBox(event.target)) return;
    // The app may be taking it to another one itself.
    Timer.run(() {
      if (!controller.isClosed && !(web.document.hasFocus() && _isTextBox(web.document.activeElement))) controller.add(null);
    });
  }).toJS;
  controller = StreamController<void>(
    onListen: () => web.document.addEventListener('focusout', listener),
    onCancel: () => web.document.removeEventListener('focusout', listener),
  );
  return controller.stream;
}

bool _isTextBox(JSAny? one) => one.isA<web.Element>() && (one! as web.Element).getAttribute('data-semantics-role') == 'text-field';
