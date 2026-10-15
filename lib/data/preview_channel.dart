import 'dart:async';
import 'dart:typed_data';

/// Label prefix of the per-session DataChannels Desktop opens for an app
/// preview (`preview:<sessionId>`), next to the main `mobile` channel.
const previewChannelPrefix = 'preview:';

/// Size of the binary fragment header: `u32 frameSeq | u16 index | u16 count`,
/// big-endian, followed by a slice of one JPEG frame.
const previewChunkHeaderBytes = 8;

/// A secondary DataChannel carrying one preview session: JSON control as text
/// and screencast frames as binary fragments.
abstract class PreviewPipe {
  String get label;
  bool get isOpen;

  /// Inbound messages: `String` (JSON control) or `Uint8List` (a fragment).
  Stream<Object> get messages;

  /// Emits `true` when the channel opens and `false` once it closes.
  Stream<bool> get openChanges;
  void sendText(String text);
  Future<void> close();
}

/// A transport that can surface the extra channels Desktop opens.
abstract class PreviewChannelHost {
  Stream<PreviewPipe> get previewChannels;
}

/// Reassembles fragmented screencast frames. Only complete frames come out,
/// and a newer frame sequence discards an incomplete older frame, so a slow
/// link shows the latest picture instead of a backlog.
class FrameReassembler {
  static const _maxChunks = 0xffff;
  int? _seq;
  int? _lastDelivered;
  List<Uint8List?> _parts = const [];
  int _got = 0;

  /// Returns the complete JPEG once its last fragment arrives, else null.
  Uint8List? push(Uint8List chunk) {
    if (chunk.length < previewChunkHeaderBytes) return null;
    final header = ByteData.sublistView(chunk, 0, previewChunkHeaderBytes);
    final seq = header.getUint32(0);
    final index = header.getUint16(4);
    final count = header.getUint16(6);
    if (count == 0 || count > _maxChunks || index >= count) return null;
    final delivered = _lastDelivered;
    if (delivered != null && !_isNewer(seq, delivered)) return null;
    final current = _seq;
    if (current != null && current != seq && !_isNewer(seq, current)) {
      return null;
    }
    if (current != seq || _parts.length != count) {
      _seq = seq;
      _parts = List<Uint8List?>.filled(count, null);
      _got = 0;
    }
    if (_parts[index] == null) {
      _parts[index] = Uint8List.sublistView(chunk, previewChunkHeaderBytes);
      _got++;
    }
    if (_got < count) return null;
    final builder = BytesBuilder(copy: false);
    for (final part in _parts) {
      builder.add(part!);
    }
    _seq = null;
    _parts = const [];
    _got = 0;
    _lastDelivered = seq;
    return builder.takeBytes();
  }

  /// Forget sequencing (a new channel restarts at 0 after a re-attach).
  void reset() {
    _seq = null;
    _lastDelivered = null;
    _parts = const [];
    _got = 0;
  }

  /// Serial-number comparison (RFC 1982 style) so the u32 sequence can wrap.
  static bool _isNewer(int seq, int than) {
    final diff = (seq - than) & 0xffffffff;
    return diff != 0 && diff < 0x80000000;
  }
}
