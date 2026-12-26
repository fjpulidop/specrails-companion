// The app on a web page, beside the Specrails Desktop demo and linked to it:
// the same screens, the same code and the same frames as a paired phone. Built
// by `scripts/build-web.mjs --channel demo`; the app itself never contains it.
import 'dart:async';
import 'dart:js_interop';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:web/web.dart' as web;
import 'core/theme_preference.dart';
import 'core/localization.dart';
import 'demo_page/page_app.dart';
import 'demo_page/page_focus.dart';
import 'demo_page/page_hands.dart';
import 'demo_page/page_links.dart';
import 'demo_page/page_transport.dart';
import 'main.dart';

const _frameType = 'specrails-demo:phone';

extension type _PageMessage._(JSObject _) implements JSObject {
  external factory _PageMessage({String type, String? frame, String? scene});
  external JSAny? get type;
  external JSAny? get frame;
  external JSAny? get theme;
}

/// How a page that plays the demo by itself finds things in it and writes: `window.specrailsDemo`.
extension type _PageHandle._(JSObject _) implements JSObject {
  external factory _PageHandle({JSFunction find, JSFunction reveal, JSFunction write, JSFunction start});
}

extension type _PageRect._(JSObject _) implements JSObject {
  external factory _PageRect({double x, double y, double w, double h});
}

extension type _PageTarget._(JSObject _) implements JSObject {
  external String? get key;
  external String? get text;
  external String? get match;
  external JSAny? get vars;
  external int? get nth;
}

@JS('specrailsDemo')
external set _handle(_PageHandle handle);

/// `window.open`, which every link of the app goes through.
@JS('open')
external set _open(JSFunction open);

PageTarget _target(_PageTarget target) => PageTarget(
      key: target.key,
      text: target.text,
      match: target.match ?? 'exact',
      nth: target.nth ?? 0,
      vars: {for (final MapEntry(:key, :value) in ((target.vars?.dartify() as Map?) ?? const {}).entries) '$key': '$value'},
    );

void _lendHands(ProviderContainer container) {
  Element? root() => WidgetsBinding.instance.rootElement;
  _handle = _PageHandle(
    find: ((_PageTarget target) {
      final place = switch (root()) { final root? => findOnScreen(root, _target(target), container.read(languageProvider)), _ => null };
      return place == null ? null : _PageRect(x: place.left, y: place.top, w: place.width, h: place.height);
    }).toJS,
    reveal: ((_PageTarget target) {
      if (root() case final root?) revealOnScreen(root, _target(target), container.read(languageProvider));
    }).toJS,
    write: ((String text) => writeInFocus(text)).toJS,
    start: (() {
      if (root() case final root?) backToStart(root);
    }).toJS,
  );
}

String? _text(JSAny? value) => value.isA<JSString>() ? (value as JSString).toDart : null;

void _post(_PageMessage message) => web.window.parent?.postMessage(message, '*'.toJS);

/// What the page says, and nobody else.
Stream<_PageMessage> _messages() {
  final messages = StreamController<_PageMessage>.broadcast();
  web.window.addEventListener('message', ((web.MessageEvent event) {
    if (event.source == web.window.parent && event.data.isA<JSObject>()) messages.add(event.data as _PageMessage);
  }).toJS);
  return messages.stream;
}

void main() {
  setUrlStrategy(null);
  if (web.window.parent != web.window) waitForVisitorToFocus();
  WidgetsFlutterBinding.ensureInitialized();
  // The page shares its storage with the visitor's own app: nothing of the demo goes there.
  SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final messages = _messages();
  final container = ProviderContainer(
    overrides: pageOverrides(
      address: Uri.base,
      browser: WidgetsBinding.instance.platformDispatcher.locales,
      connect: () => PagePeerTransport(
        (frame) => _post(_PageMessage(type: _frameType, frame: frame)),
        messages.where((message) => _text(message.type) == _frameType).map((message) => _text(message.frame) ?? ''),
      ),
    ),
  );
  // The page changed its theme: the app follows it, where the visitor left it.
  messages.where((message) => _text(message.type) == 'specrails-demo:theme').listen((message) {
    container.read(themeModeProvider.notifier).set(parseThemeMode(_text(message.theme)));
  });
  // The page under the app is of the same colour; it takes the theme from its own address.
  container.listen(themeModeProvider, (_, mode) {
    final address = Uri.base.replace(queryParameters: {...Uri.base.queryParameters, 'theme': mode.name});
    web.window.history.replaceState(null, '', '$address');
    web.window.dispatchEvent(web.Event('companion-theme'));
  });
  _lendHands(container);
  _open = (([JSAny? _, JSAny? _, JSAny? _]) {
    if (WidgetsBinding.instance.rootElement case final root?) sayNoOtherPages(root, container.read(languageProvider));
  }).toJS;
  runApp(UncontrolledProviderScope(container: container, child: const CompanionApp(surround: touchedByMouse)));
  // The page can uncover it.
  WidgetsBinding.instance.addPostFrameCallback((_) => _post(_PageMessage(type: 'specrails-demo:ready', scene: 'phone')));
}
