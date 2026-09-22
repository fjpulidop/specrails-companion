import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

Future<String?> readSitePreference(String key) async =>
    web.window.localStorage.getItem(key);
Future<void> writeSitePreference(String key, String value) async {
  web.window.localStorage.setItem(key, value);
}

Stream<void> sitePreferenceChanges() {
  late StreamController<void> controller;
  final listener = ((web.Event event) {
    controller.add(null);
  }).toJS;
  controller = StreamController<void>(
    onListen: () {
      web.window.addEventListener('storage', listener);
      web.window.addEventListener('focus', listener);
    },
    onCancel: () {
      web.window.removeEventListener('storage', listener);
      web.window.removeEventListener('focus', listener);
    },
  );
  return controller.stream;
}
