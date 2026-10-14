import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'preview_channel.dart';

enum PeerState { connecting, connected, closed, failed }

// A WebRTC DataChannel caps per-message size (oversized sends throw / are
// dropped). A large rpc_result — e.g. a JIRA-backed project's full ticket list —
// exceeds it, which previously surfaced as a timeout and an empty "0 tickets"
// list. Frames over this size are split into ordered `__chunk` envelopes and
// reassembled on arrival. The channel is ordered+reliable, so chunks come in
// order; `g` (group id) keeps concurrent large messages from interleaving.
const _chunkSize = 16000;

/// Buffers inbound `__chunk` frames and yields the reassembled payload once a
/// group is complete. Non-chunk frames pass straight through.
class _ChunkReassembler {
  final _groups = <int, _ChunkGroup>{};

  /// Returns the JSON string to handle (the frame itself, or a completed
  /// reassembly), or null while more chunks of the group are still pending.
  String? push(String data) {
    if (!data.startsWith('{"type":"__chunk"')) return data;
    Map<String, dynamic> p;
    try {
      p = jsonDecode(data) as Map<String, dynamic>;
    } catch (_) {
      return data;
    }
    if (p['type'] != '__chunk') return data;
    final g = p['g'] as int;
    final i = p['i'] as int;
    final n = p['n'] as int;
    final grp = _groups.putIfAbsent(g, () => _ChunkGroup(n));
    if (grp.parts[i] == null) {
      grp.parts[i] = p['d'] as String;
      grp.got++;
    }
    if (grp.got < grp.n) return null;
    _groups.remove(g);
    return grp.parts.join();
  }
}

class _ChunkGroup {
  _ChunkGroup(this.n) : parts = List<String?>.filled(n, null);
  final int n;
  int got = 0;
  final List<String?> parts;
}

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
class WebRtcTransport implements PeerTransport, PreviewChannelHost {
  RTCPeerConnection? _pc;
  RTCDataChannel? _dc;
  bool _open = false;
  bool _disposed = false;
  int _chunkGroup = 0;
  final _reasm = _ChunkReassembler();

  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _previews = StreamController<PreviewPipe>.broadcast();
  final _openPreviews = <_RtcPreviewPipe>[];

  /// Extra channels Desktop opened on this connection (app previews).
  @override
  Stream<PreviewPipe> get previewChannels => _previews.stream;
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
    final pc = await createPeerConnection(<String, dynamic>{
      'iceServers': const [],
    });
    _pc = pc;

    pc.onDataChannel = _adopt;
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
    if (sdp == null) {
      throw StateError('no local description after ICE gathering');
    }
    return sdp;
  }

  /// Desktop opens `mobile` first and may later add `preview:<id>` channels on
  /// the same connection. Route by label so a preview never replaces the main
  /// RPC/push channel.
  void _adopt(RTCDataChannel channel) {
    final label = channel.label ?? '';
    if (label.startsWith(previewChannelPrefix)) {
      if (_disposed || _previews.isClosed) {
        channel.close();
        return;
      }
      final pipe = _RtcPreviewPipe(channel);
      _openPreviews.add(pipe);
      pipe.openChanges
          .where((open) => !open)
          .first
          .then((_) => _openPreviews.remove(pipe))
          .ignore();
      _previews.add(pipe);
      return;
    }
    _wire(channel);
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
      final full = _reasm.push(msg.text);
      if (full == null) return; // chunk buffered; await the rest
      try {
        _messages.add(jsonDecode(full) as Map<String, dynamic>);
      } catch (_) {
        /* ignore non-JSON */
      }
    };
  }

  /// Sends a JSON frame. No-op if the channel isn't open (the caller resubscribes
  /// on (re)connect, mirroring the old WebSocket behaviour).
  @override
  void send(Map<String, dynamic> msg) {
    final dc = _dc;
    if (dc == null || !_open) return;
    final data = jsonEncode(msg);
    if (data.length <= _chunkSize) {
      dc.send(RTCDataChannelMessage(data));
      return;
    }
    final g = _chunkGroup++;
    final n = (data.length / _chunkSize).ceil();
    for (var i = 0; i < n; i++) {
      final start = i * _chunkSize;
      final end = start + _chunkSize < data.length
          ? start + _chunkSize
          : data.length;
      dc.send(
        RTCDataChannelMessage(
          jsonEncode({
            'type': '__chunk',
            'g': g,
            'i': i,
            'n': n,
            'd': data.substring(start, end),
          }),
        ),
      );
    }
  }

  /// Vanilla ICE: wait for gathering to complete so the answer SDP carries all
  /// candidates (no trickle channel exists). Ships what's gathered after a grace
  /// period if the device is slow.
  Future<void> _waitIceComplete(RTCPeerConnection pc) async {
    if (pc.iceGatheringState ==
        RTCIceGatheringState.RTCIceGatheringStateComplete) {
      return;
    }
    final done = Completer<void>();
    Timer? grace;
    pc.onIceGatheringState = (s) {
      if (s == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !done.isCompleted) {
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
    if (_disposed) return;
    _disposed = true;
    _open = false;
    _setState(PeerState.closed);
    for (final pipe in List.of(_openPreviews)) {
      await pipe.close();
    }
    if (!_previews.isClosed) await _previews.close();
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

/// flutter_webrtc-backed [PreviewPipe] (native and web builds).
class _RtcPreviewPipe implements PreviewPipe {
  _RtcPreviewPipe(this._channel) {
    _open = _channel.state == RTCDataChannelState.RTCDataChannelOpen;
    _channel.onDataChannelState = (s) {
      if (s == RTCDataChannelState.RTCDataChannelOpen && !_open) {
        _open = true;
        if (!_openChanges.isClosed) _openChanges.add(true);
      }
      if (s == RTCDataChannelState.RTCDataChannelClosed) _closed();
    };
    _channel.onMessage = (msg) {
      if (_messages.isClosed) return;
      if (msg.isBinary) {
        _messages.add(Uint8List.fromList(msg.binary));
      } else {
        _messages.add(msg.text);
      }
    };
  }

  final RTCDataChannel _channel;
  final _messages = StreamController<Object>.broadcast();
  final _openChanges = StreamController<bool>.broadcast();
  bool _open = false;

  @override
  String get label => _channel.label ?? '';
  @override
  bool get isOpen => _open;
  @override
  Stream<Object> get messages => _messages.stream;
  @override
  Stream<bool> get openChanges => _openChanges.stream;

  @override
  void sendText(String text) {
    if (!_open) return;
    try {
      _channel.send(RTCDataChannelMessage(text));
    } catch (_) {
      /* channel went away mid-send */
    }
  }

  void _closed() {
    _open = false;
    if (!_openChanges.isClosed) {
      _openChanges.add(false);
      _openChanges.close();
    }
    if (!_messages.isClosed) _messages.close();
  }

  @override
  Future<void> close() async {
    try {
      await _channel.close();
    } catch (_) {}
    _closed();
  }
}
