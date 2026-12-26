import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

bool get showsSketches => true;

/// A page that somebody else wrote, closed in a frame where it can run
/// nothing and reach nothing. [still]: it is a picture of it, and touching it is touching the app.
Widget sketchFrame(String html, {required String title, bool still = false}) => HtmlElementView.fromTagName(
  tagName: 'div',
  onElementCreated: (element) {
    final frame = web.HTMLIFrameElement()
      ..setAttribute('sandbox', '')
      ..setAttribute('referrerpolicy', 'no-referrer')
      ..setAttribute('srcdoc', html)
      ..setAttribute('title', title)
      ..style.border = '0'
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.background = 'white'
      ..style.colorScheme = 'light';
    (element as web.HTMLElement)
      ..style.width = '100%'
      ..style.height = '100%'
      ..append(frame);
    if (!still) return;
    frame
      ..setAttribute('tabindex', '-1')
      ..setAttribute('aria-hidden', 'true')
      ..style.pointerEvents = 'none';
    // Not every browser lets a touch through a frame that says it takes none.
    element.append(
      web.HTMLDivElement()
        ..style.position = 'absolute'
        ..style.inset = '0',
    );
  },
);
