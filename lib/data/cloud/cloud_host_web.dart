import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'cloud_door.dart';

/// The version of the script this app talks to (`web/cloud/README.md`).
const _contract = 1;

extension type _Script(JSObject _) implements JSObject {
  external JSAny? get contract;
  external JSPromise<_Door> open(_Options options);
}

extension type _Options._(JSObject _) implements JSObject {
  external factory _Options({String server, String redirectUri, _Phone device, String language, JSFunction onState, JSFunction onFrame});
}

extension type _Phone._(JSObject _) implements JSObject {
  external factory _Phone({String name, String platform});
}

extension type _Door(JSObject _) implements JSObject {
  external String state();
  external JSPromise<JSString> beginSignIn();
  external JSPromise<JSString> finishSignIn(String fragment);
  external JSPromise<JSString> confirm(String computerId, String letters);
  external JSPromise<JSAny?> refresh();
  external void send(String frame);
  external JSPromise<JSAny?> signOut();
  external void close();
}

class _WebDoor implements CloudDoor {
  final _Door _door;
  _WebDoor(this._door);

  @override
  CloudState get state => CloudState.parse(_door.state());
  @override
  Future<String> beginSignIn() async => (await _door.beginSignIn().toDart).toDart;
  @override
  Future<String> finishSignIn(String answer) async => (await _door.finishSignIn(answer).toDart).toDart;
  @override
  Future<String> confirm(String computerId, String letters) async => (await _door.confirm(computerId, letters).toDart).toDart;
  @override
  Future<void> refresh() => _door.refresh().toDart;
  @override
  void send(String frame) => _door.send(frame);
  @override
  Future<String?> signOut() async {
    final how = await _door.signOut().toDart;
    return how.isA<JSString>() ? (how! as JSString).toDart : null;
  }

  @override
  void close() => _door.close();
}

class _WebHost implements CloudHost {
  const _WebHost();

  _Script? get _script {
    final script = globalContext['specrailsCloud'];
    if (!script.isA<JSObject>()) return null;
    final found = _Script(script! as JSObject);
    return found.contract.dartify() == _contract ? found : null;
  }

  @override
  Uri get page {
    final location = web.window.location;
    return Uri.parse('${location.origin}${location.pathname}');
  }

  @override
  bool get ready => _script != null;

  @override
  Future<CloudDoor> open(CloudDoorOptions options) async {
    final script = _script;
    if (script == null) throw StateError('the page does not carry the cloud');
    return _WebDoor(
      await script
          .open(
            _Options(
              server: options.server,
              redirectUri: options.redirectUri,
              device: _Phone(name: options.phone.name, platform: options.phone.platform),
              language: options.language,
              onState: ((String state) => options.onState(CloudState.parse(state))).toJS,
              onFrame: ((String frame) => options.onFrame(frame)).toJS,
            ),
          )
          .toDart,
    );
  }

  @override
  void go(String address) => web.window.location.assign(address);

  @override
  void reload() => web.window.location.reload();
}

CloudHost? cloudHost() => const _WebHost();

/// What the page was opened with after `#` or `?`, once. The first script of
/// the page (`web/cloud/address.js`) kept it and cleaned the address before
/// anything else ran; a page without that script never has one.
String takeCloudAnswer() {
  final take = globalContext['specrailsAnswer'];
  if (!take.isA<JSFunction>()) return '';
  final answer = (take! as JSFunction).callAsFunction();
  return answer.isA<JSString>() ? (answer! as JSString).toDart : '';
}
