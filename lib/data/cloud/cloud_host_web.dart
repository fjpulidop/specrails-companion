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
  external factory _Options({String server, String redirectUri, _Phone device, String language, String worker, JSFunction onState, JSFunction onFrame});
}

extension type _Phone._(JSObject _) implements JSObject {
  external factory _Phone({String name, String platform});
}

extension type _Door(JSObject _) implements JSObject {
  external String state();
  external JSPromise<JSString> beginSignIn();
  external JSPromise<JSString> finishSignIn(String fragment);
  external JSPromise<JSString> confirm(String computerId, String letters);
  external JSPromise<JSString?> letters(String computerId);
  external JSPromise<JSAny?> refresh();
  external void send(String frame);
  external JSPromise<JSAny?> signOut();
  external JSPromise<JSString> setNotices(String change);
  external JSPromise<JSString> testNotices(String computerId);
  external JSAny? seen(String keys);
  external void speak(String language);
  external void close();
}

/// What `web/cloud/address.js` keeps of the notices that were tapped.
extension type _Openings(JSObject _) implements JSObject {
  external String take();
  external void listen(JSFunction hear);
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
  bool get spellsAgain => _door['letters'].isA<JSFunction>();
  @override
  Future<String?> letters(String computerId) async => spellsAgain ? (await _door.letters(computerId).toDart)?.toDart : null;
  @override
  Future<void> refresh() => _door.refresh().toDart;
  @override
  void send(String frame) => _door.send(frame);
  @override
  Future<String?> signOut() async {
    final how = await _door.signOut().toDart;
    return how.isA<JSString>() ? (how! as JSString).toDart : null;
  }

  // Neither waits for anything before it calls the script: the browser asks for its permission only inside the tap.
  @override
  Future<String> setNotices(String change) => _door['setNotices'].isA<JSFunction>() ? _door.setNotices(change).toDart.then((how) => how.toDart) : Future.value('failed');
  @override
  Future<String> testNotices(String computerId) => _door['testNotices'].isA<JSFunction>() ? _door.testNotices(computerId).toDart.then((how) => how.toDart) : Future.value('failed');

  @override
  bool get saysNews => _door['seen'].isA<JSFunction>();
  @override
  void seen(String keys) {
    if (saysNews) _door.seen(keys);
  }

  @override
  void speak(String language) {
    if (_door['speak'].isA<JSFunction>()) _door.speak(language);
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
              worker: options.worker,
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

  /// A page without the cloud has none.
  _Openings? get _openings {
    final openings = globalContext['specrailsOpen'];
    return openings.isA<JSObject>() ? _Openings(openings! as JSObject) : null;
  }

  @override
  String takeOpening() => _openings?.take() ?? '';

  @override
  void hearOpenings(void Function(String brought) hear) => _openings?.listen(((String brought) => hear(brought)).toJS);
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
