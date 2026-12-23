import 'dart:async';
import 'dart:convert';

import '../webrtc_transport.dart';

/// The cloud as one more way of reaching Specrails: the same frames a paired
/// Desktop exchanges, answered by the page's own script. Out of reach of the
/// server it stays open, because the script answers from its last copy.
class CloudTransport implements PeerTransport {
  final void Function(String frame) _send;

  /// When the copy was last in step.
  final DateTime? Function() _heard;
  CloudTransport(this._send, this._heard);

  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _state = StreamController<PeerState>.broadcast();
  bool _open = true;

  /// A frame from the script. What is not one is dropped, as from any peer.
  void receive(String frame) {
    if (!_open) return;
    try {
      if (jsonDecode(frame) case final Map<String, dynamic> message) _messages.add(message);
    } on FormatException {
      // Not JSON: nothing to do with it.
    }
  }

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;
  @override
  Stream<PeerState> get state => _state.stream;
  @override
  bool get isOpen => _open;
  @override
  DateTime? get lastHeard => _heard();
  @override
  void send(Map<String, dynamic> msg) {
    if (_open) _send(jsonEncode(msg));
  }

  @override
  Future<void> dispose() async {
    if (!_open) return;
    _open = false;
    _state.add(PeerState.closed);
    await Future.wait([_messages.close(), _state.close()]);
  }
}
