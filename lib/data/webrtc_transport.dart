import 'dart:async';
import 'dart:convert';
import 'package:flutter_webrtc/flutter_webrtc.dart';

enum PeerState { connecting, connected, closed, failed }

/// The transport surface [ConnectionManager] depends on. Abstracted so the
/// session logic can be unit-tested with a fake (the real one needs a browser /
/// native WebRTC stack).
abstract class PeerTransport {
  Stream<Map<String, dynamic>> get messages;
  Stream<PeerState> get state;
  bool get isOpen;
  void send(Map<String, dynamic> msg);
  Future<void> dispose();
}

/// Companion-side WebRTC peer — the *answerer*. Given the desktop's offer SDP it
/// produces an answer SDP (for the second QR), then surfaces the established
/// DataChannel as a JSON message stream. No signaling server: every SDP travels
/// by QR. On the same LAN, host ICE candidates connect directly — no STUN/TURN.
class WebRtcTransport implements PeerTransport {
  RTCPeerConnection? _pc;
  RTCDataChannel? _dc;
  bool _open = false;

  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _state = StreamController<PeerState>.broadcast();
  PeerState _current = PeerState.connecting;

  /// Decoded JSON frames arriving over the DataChannel (push frames + rpc
  /// results — the caller demultiplexes by `type`).
  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;
  @override
  Stream<PeerState> get state => _state.stream;
  PeerState get currentState => _current;
  @override
  bool get isOpen => _open;

  void _setState(PeerState s) {
    if (_current == s || _state.isClosed) return;
    _current = s;
    _state.add(s);
  }

  /// Builds the answer SDP for the desktop's [offerSdp]. The desktop is the
  /// offerer and creates the DataChannel, so we adopt it via onDataChannel.
  /// Returns the gathered answer SDP to encode into the second QR.
  Future<String> accept(String offerSdp) async {
    final pc = await createPeerConnection(<String, dynamic>{'iceServers': const []});
    _pc = pc;

    pc.onDataChannel = _wire;
    // NOTE: we deliberately do NOT flip to `connected` on the peer-connection
    // state — only on the DataChannel opening (below). Otherwise the peer can
    // report "connected" a beat before the channel is usable, the hello send is
    // skipped (isOpen still false), and the later channel-open never re-emits.
    pc.onConnectionState = (s) {
      switch (s) {
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _setState(PeerState.failed);
        case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          _setState(PeerState.closed);
        default:
          break;
      }
    };

    await pc.setRemoteDescription(RTCSessionDescription(offerSdp, 'offer'));
    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    await _waitIceComplete(pc);
    final local = await pc.getLocalDescription();
    final sdp = local?.sdp;
    if (sdp == null) throw StateError('no local description after ICE gathering');
    return sdp;
  }

  void _wire(RTCDataChannel channel) {
    _dc = channel;
    channel.onDataChannelState = (s) {
      if (s == RTCDataChannelState.RTCDataChannelOpen) {
        _open = true;
        _setState(PeerState.connected);
      }
      if (s == RTCDataChannelState.RTCDataChannelClosed) {
        _open = false;
        _setState(PeerState.closed);
      }
    };
    channel.onMessage = (msg) {
      if (msg.isBinary || _messages.isClosed) return;
      try {
        _messages.add(jsonDecode(msg.text) as Map<String, dynamic>);
      } catch (_) {/* ignore non-JSON */}
    };
  }

  /// Sends a JSON frame. No-op if the channel isn't open (the caller resubscribes
  /// on (re)connect, mirroring the old WebSocket behaviour).
  @override
  void send(Map<String, dynamic> msg) {
    final dc = _dc;
    if (dc == null || !_open) return;
    dc.send(RTCDataChannelMessage(jsonEncode(msg)));
  }

  /// Vanilla ICE: wait for gathering to complete so the answer SDP carries all
  /// candidates (no trickle channel exists). Ships what's gathered after a grace
  /// period if the device is slow.
  Future<void> _waitIceComplete(RTCPeerConnection pc) async {
    if (pc.iceGatheringState == RTCIceGatheringState.RTCIceGatheringStateComplete) return;
    final done = Completer<void>();
    Timer? grace;
    pc.onIceGatheringState = (s) {
      if (s == RTCIceGatheringState.RTCIceGatheringStateComplete && !done.isCompleted) {
        grace?.cancel();
        done.complete();
      }
    };
    grace = Timer(const Duration(milliseconds: 2500), () {
      if (!done.isCompleted) done.complete();
    });
    return done.future;
  }

  @override
  Future<void> dispose() async {
    _setState(PeerState.closed);
    try {
      await _dc?.close();
    } catch (_) {}
    try {
      await _pc?.close();
    } catch (_) {}
    if (!_messages.isClosed) await _messages.close();
    if (!_state.isClosed) await _state.close();
  }
}
