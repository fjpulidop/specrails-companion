import 'dart:async';
import 'dart:convert';
import '../data/webrtc_transport.dart';

/// The link between the app and a Specrails Desktop demo shown on the same web
/// page: the frames a paired phone exchanges over WebRTC, handed to the page,
/// which passes them on as they are.
///
/// The Desktop may open after the phone, so the phone says hello until it is
/// answered; from there it is a link like any other.
class PagePeerTransport implements PeerTransport {
  PagePeerTransport(this._post, Stream<String> frames, {Duration every = const Duration(milliseconds: 300)}) {
    _frames = frames.listen(_onFrame);
    _greeting = Timer.periodic(every, (_) => _post(_hello));
    _post(_hello);
  }

  static final _hello = jsonEncode({'type': 'hello'});
  final void Function(String frame) _post;
  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _state = StreamController<PeerState>.broadcast();
  late final StreamSubscription<String> _frames;
  Timer? _greeting;
  bool _open = false;
  DateTime? _lastHeard;

  void _onFrame(String frame) {
    final Object? message;
    try {
      message = jsonDecode(frame);
    } on FormatException {
      return;
    }
    if (message is! Map<String, dynamic>) return;
    _lastHeard = DateTime.now();
    if (message['type'] != 'hello') return _messages.add(message);
    if (_open) return;
    _open = true;
    _greeting?.cancel();
    _state.add(PeerState.connected);
  }

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;
  @override
  Stream<PeerState> get state => _state.stream;
  @override
  bool get isOpen => _open;
  @override
  DateTime? get lastHeard => _lastHeard;

  @override
  void send(Map<String, dynamic> msg) {
    if (_open) _post(jsonEncode(msg));
  }

  @override
  Future<void> dispose() async {
    _greeting?.cancel();
    _open = false;
    await _frames.cancel();
    await _messages.close();
    await _state.close();
  }
}
