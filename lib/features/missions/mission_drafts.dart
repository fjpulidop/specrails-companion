import '../../data/rpc_channel.dart';

/// What is written in each mission and was not sent. It is there when the
/// mission is opened again, also if the phone closed the page meanwhile: it is
/// kept where the app keeps the conversations, and forgotten with them. Where
/// it keeps none (the cloud's copy), only as long as the page is open.
class MissionDrafts {
  MissionDrafts([this._store]);
  final RpcReadCache? _store;
  final _written = <String, String>{}, _stored = <String, String>{};

  String of(String mission) => _written[mission] ??= _inStore(mission);

  /// [waiting]: messages that wait for the connection. The page has them; if
  /// it is closed before they leave, they are in the message box again.
  void keep(String mission, String text, {List<String> waiting = const []}) {
    _written[mission] = text;
    final whole = [...waiting, if (text.trim().isNotEmpty) text].join('\n');
    if (whole == _inStore(mission)) return;
    _stored[mission] = whole;
    _store?.write(_key(mission), whole);
  }

  String _inStore(String mission) => _stored[mission] ??= _store?.read(_key(mission)) ?? '';

  /// What the page has. What was stored goes with the rest of what the app keeps.
  void clear() {
    _written.clear();
    _stored.clear();
  }

  static String _key(String mission) => 'draft:$mission';
}
