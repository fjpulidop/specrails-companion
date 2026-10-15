import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/preview_channel.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';

/// Mirrors Desktop's `encodeFrameChunks` (server/mobile/mobile-preview-channel.ts).
List<Uint8List> encode(int seq, Uint8List frame, {int maxMessage = 16000}) {
  final payload = maxMessage - previewChunkHeaderBytes;
  final count = frame.isEmpty ? 1 : (frame.length / payload).ceil();
  return [
    for (var i = 0; i < count; i++)
      () {
        final part = frame.sublist(
          i * payload,
          ((i + 1) * payload).clamp(0, frame.length),
        );
        final chunk = Uint8List(previewChunkHeaderBytes + part.length);
        ByteData.sublistView(chunk)
          ..setUint32(0, seq & 0xffffffff)
          ..setUint16(4, i)
          ..setUint16(6, count);
        chunk.setRange(previewChunkHeaderBytes, chunk.length, part);
        return chunk;
      }(),
  ];
}

Uint8List bytes(int length, [int seed = 0]) =>
    Uint8List.fromList(List.generate(length, (i) => (i + seed) % 256));

class FakePipe implements PreviewPipe {
  FakePipe(this.label, {this.isOpen = true});
  @override
  final String label;
  @override
  bool isOpen;
  bool closed = false;
  final sent = <String>[];
  final _messages = StreamController<Object>.broadcast();
  final _open = StreamController<bool>.broadcast();
  @override
  Stream<Object> get messages => _messages.stream;
  @override
  Stream<bool> get openChanges => _open.stream;
  @override
  void sendText(String text) => sent.add(text);
  @override
  Future<void> close() async {
    closed = true;
    isOpen = false;
    if (!_open.isClosed) {
      _open.add(false);
      await _open.close();
    }
  }

  void emit(Object data) => _messages.add(data);
  void emitOpen() {
    isOpen = true;
    _open.add(true);
  }
}

class PreviewTransport implements PeerTransport, PreviewChannelHost {
  final _msg = StreamController<Map<String, dynamic>>.broadcast();
  final _state = StreamController<PeerState>.broadcast();
  final _pipes = StreamController<PreviewPipe>.broadcast();
  @override
  Stream<Map<String, dynamic>> get messages => _msg.stream;
  @override
  Stream<PeerState> get state => _state.stream;
  @override
  Stream<PreviewPipe> get previewChannels => _pipes.stream;
  @override
  bool get isOpen => true;
  @override
  void send(Map<String, dynamic> msg) {}
  @override
  Future<void> dispose() async {
    await _msg.close();
    await _state.close();
    await _pipes.close();
  }

  void open(PreviewPipe pipe) => _pipes.add(pipe);
}

void main() {
  group('FrameReassembler', () {
    test('reassembles a fragmented frame byte-exact', () {
      final frame = bytes(100000);
      final reasm = FrameReassembler();
      final chunks = encode(0, frame);
      for (final chunk in chunks.take(chunks.length - 1)) {
        expect(reasm.push(chunk), isNull);
      }
      expect(reasm.push(chunks.last), frame);
    });

    test(
      'a newer frame discards an incomplete older one; stragglers are dropped',
      () {
        final reasm = FrameReassembler();
        final old = encode(1, bytes(40000));
        final next = encode(2, bytes(20, 7));
        expect(reasm.push(old.first), isNull);
        expect(reasm.push(next.single), bytes(20, 7));
        expect(reasm.push(old[1]), isNull);
        expect(
          reasm.push(encode(2, bytes(5)).single),
          isNull,
          reason: 'same sequence twice',
        );
        expect(reasm.push(encode(3, bytes(5)).single), bytes(5));
      },
    );

    test('handles u32 sequence wrap and reset', () {
      final reasm = FrameReassembler();
      expect(reasm.push(encode(0xffffffff, bytes(3)).single), isNotNull);
      expect(reasm.push(encode(0, bytes(4)).single), bytes(4));
      reasm.reset();
      expect(reasm.push(encode(0, bytes(2)).single), bytes(2));
    });

    test('ignores malformed fragments', () {
      final reasm = FrameReassembler();
      expect(reasm.push(Uint8List(3)), isNull);
      final bad = encode(1, bytes(10)).single;
      ByteData.sublistView(bad).setUint16(6, 0);
      expect(reasm.push(bad), isNull);
      final outOfRange = encode(1, bytes(10)).single;
      ByteData.sublistView(outOfRange).setUint16(4, 5);
      expect(reasm.push(outOfRange), isNull);
    });
  });

  group('ConnectionManager preview channels', () {
    test(
      'hands out a channel that arrived before or after the request',
      () async {
        final mgr = ConnectionManager();
        final t = PreviewTransport();
        mgr.adopt(t);
        final early = FakePipe('preview:a');
        t.open(early);
        await Future<void>.delayed(Duration.zero);
        expect(await mgr.takePreviewChannel('preview:a'), same(early));

        final pending = mgr.takePreviewChannel('preview:b');
        final late = FakePipe('preview:b');
        t.open(late);
        expect(await pending, same(late));
        mgr.dispose();
      },
    );

    test('resolves null on timeout and when the link is torn down', () async {
      final mgr = ConnectionManager();
      final t = PreviewTransport();
      mgr.adopt(t);
      expect(
        await mgr.takePreviewChannel(
          'preview:x',
          timeout: const Duration(milliseconds: 10),
        ),
        isNull,
      );
      final waiting = mgr.takePreviewChannel('preview:y');
      final unclaimed = FakePipe('preview:z');
      t.open(unclaimed);
      await Future<void>.delayed(Duration.zero);
      mgr.reset();
      expect(await waiting, isNull);
      expect(unclaimed.closed, isTrue);
      mgr.dispose();
    });
  });
}
