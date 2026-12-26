import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// The device got a network back (Wi-Fi rejoined, flight mode off).
Stream<void> networkBack() => _told('online');

/// It has none any more.
Stream<void> networkGone() => _told('offline');

Stream<void> _told(String event) {
  late StreamController<void> controller;
  final listener = ((web.Event _) {
    controller.add(null);
  }).toJS;
  controller = StreamController<void>(
    onListen: () => web.window.addEventListener(event, listener),
    onCancel: () => web.window.removeEventListener(event, listener),
  );
  return controller.stream;
}
