import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/preview_channel.dart';
import 'package:specrails_companion/data/preview_repository.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/preview/preview_session.dart';

import 'preview_channel_test.dart' show FakePipe, encode, bytes;

/// Answers preview RPCs like Desktop would.
class FakeDesktop {
  bool online = true;
  late final RpcChannel rpc = RpcChannel(_onFrame, connected: () => online);
  final calls = <String>[];
  int sessions = 0;
  Map<String, dynamic> Function(String method, String path)? override;

  void _onFrame(Map<String, dynamic> frame) {
    final method = frame['method'] as String, path = frame['path'] as String;
    calls.add('$method $path');
    final custom = override?.call(method, path);
    final (status, json) = custom != null
        ? (custom['status'] as int, custom['json'])
        : switch (method) {
            'POST' when path.endsWith('/preview-sessions') => (
              201,
              {
                'sessionId': 's${++sessions}',
                'channel': 'preview:s$sessions',
                'url': 'x',
              },
            ),
            'POST' when path.endsWith('/attach') => (
              200,
              {'sessionId': 's$sessions', 'channel': 'preview:s$sessions'},
            ),
            _ => (200, {'ok': true}),
          };
    scheduleMicrotask(
      () => rpc.complete({
        'type': 'rpc_result',
        'id': frame['id'],
        'status': status,
        'json': json,
      }),
    );
  }
}

const viewport = (width: 390.0, height: 844.0, deviceScaleFactor: 2.0);

void main() {
  late FakeDesktop desktop;
  late StreamController<LinkState> link;
  late Map<String, FakePipe> pipes;
  late PreviewSessionController session;

  setUp(() {
    desktop = FakeDesktop();
    link = StreamController<LinkState>.broadcast();
    pipes = {};
    session = PreviewSessionController(
      repository: PreviewRepository(desktop.rpc),
      takeChannel: (label) async =>
          pipes.putIfAbsent(label, () => FakePipe(label)),
      linkStates: link.stream,
      projectId: 'p1',
      missionId: 'c1',
      processId: 'proc',
      initialUrl: 'http://localhost:5173/',
    );
  });
  tearDown(() async {
    session.dispose();
    await link.close();
  });

  test(
    'opens a session, sends the viewport and goes live on the first frame',
    () async {
      await session.start(viewport);
      expect(desktop.calls, ['POST /v1/projects/p1/preview-sessions']);
      expect(session.sessionId, 's1');
      expect(session.phase, PreviewPhase.connecting);
      final pipe = pipes['preview:s1']!;
      expect(jsonDecode(pipe.sent.single), {
        'type': 'input',
        'event': {
          'type': 'resize',
          'width': 390.0,
          'height': 844.0,
          'deviceScaleFactor': 2.0,
        },
      });
      pipe.emit(
        jsonEncode({
          'type': 'ready',
          'viewport': {'width': 390, 'height': 844},
          'url': 'http://localhost:5173/',
          'title': 'Shop',
        }),
      );
      for (final chunk in encode(0, bytes(30000))) {
        pipe.emit(chunk);
      }
      await Future<void>.delayed(Duration.zero);
      expect(session.phase, PreviewPhase.live);
      expect(session.frame, bytes(30000));
      expect(session.title, 'Shop');
    },
  );

  test('forwards input and navigation only while live', () async {
    await session.start(viewport);
    final pipe = pipes['preview:s1']!..sent.clear();
    session.sendInput({'type': 'mouse', 'action': 'down', 'x': 1, 'y': 2});
    expect(pipe.sent, isEmpty);
    pipe.emit(encode(0, bytes(4)).single);
    await Future<void>.delayed(Duration.zero);
    session.sendInput({'type': 'mouse', 'action': 'down', 'x': 1, 'y': 2});
    session.navigate('goto', 'http://localhost:5173/admin');
    expect(pipe.sent.map((s) => jsonDecode(s)['type']), ['input', 'navigate']);
    pipe.emit(jsonEncode({'type': 'nav_rejected'}));
    await Future<void>.delayed(Duration.zero);
    expect(session.navRejections, 1);
  });

  test('reports an ended session and can open it again', () async {
    await session.start(viewport);
    pipes['preview:s1']!.emit(
      jsonEncode({'type': 'closed', 'reason': 'session_closed'}),
    );
    await Future<void>.delayed(Duration.zero);
    expect(session.phase, PreviewPhase.closed);
    expect(session.sessionId, isNull);
    await session.reopen();
    expect(session.sessionId, 's2');
  });

  test('re-attaches to the same session after the link comes back', () async {
    await session.start(viewport);
    pipes['preview:s1']!.emit(encode(0, bytes(4)).single);
    await Future<void>.delayed(Duration.zero);
    link.add(LinkState.offline);
    await Future<void>.delayed(Duration.zero);
    expect(session.phase, PreviewPhase.reconnecting);
    await pipes.remove('preview:s1')!.close();
    link.add(LinkState.online);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(
      desktop.calls.last,
      'POST /v1/projects/p1/preview-sessions/s1/attach',
    );
    expect(
      pipes.containsKey('preview:s1'),
      isTrue,
      reason: 'a fresh channel was adopted',
    );
    pipes['preview:s1']!.emit(encode(0, bytes(6)).single);
    await Future<void>.delayed(Duration.zero);
    expect(
      session.phase,
      PreviewPhase.live,
      reason: 'a new channel restarts frame sequencing',
    );
  });

  test(
    'a session that ended while offline is reported, not silently reopened',
    () async {
      await session.start(viewport);
      desktop.override = (method, path) => path.endsWith('/attach')
          ? {
              'status': 404,
              'json': {'error': 'ended', 'code': 'preview_session_closed'},
            }
          : null as dynamic;
      link.add(LinkState.offline);
      link.add(LinkState.online);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(session.phase, PreviewPhase.closed);
      expect(
        desktop.calls.where((c) => c.endsWith('/preview-sessions')),
        hasLength(1),
      );
    },
  );

  test('maps Desktop errors to honest states', () async {
    desktop.override = (method, path) => {
      'status': 404,
      'json': {'error': 'gone', 'code': 'preview_target_gone'},
    };
    await session.start(viewport);
    expect(session.phase, PreviewPhase.targetGone);
    desktop.override = (method, path) => {
      'status': 429,
      'json': {'error': 'limit', 'code': 'preview_limit'},
    };
    await session.reopen();
    expect(session.phase, PreviewPhase.failed);
    expect(session.errorCode, 'preview_limit');
  });

  test('ending the viewer closes the Desktop session', () async {
    await session.start(viewport);
    await session.end();
    expect(desktop.calls.last, 'DELETE /v1/projects/p1/preview-sessions/s1');
    expect(pipes['preview:s1']!.closed, isTrue);
  });

  test('a stream that never arrives keeps the session for a retry', () async {
    final missing = PreviewSessionController(
      repository: PreviewRepository(desktop.rpc),
      takeChannel: (_) async => null,
      linkStates: link.stream,
      projectId: 'p1',
      missionId: 'c1',
      processId: 'proc',
      initialUrl: 'http://localhost:5173/',
    );
    await missing.start(viewport);
    expect(missing.phase, PreviewPhase.failed);
    expect(missing.errorCode, 'preview_stream_unavailable');
    await missing.retry();
    expect(
      desktop.calls.last,
      'POST /v1/projects/p1/preview-sessions/s1/attach',
    );
    missing.dispose();
  });

  test('ignores binary data that is not a frame fragment', () async {
    await session.start(viewport);
    pipes['preview:s1']!.emit(Uint8List(2));
    await Future<void>.delayed(Duration.zero);
    expect(session.frame, isNull);
  });

  test('opens the session once the link returns if it was offline', () async {
    desktop.online = false;
    await session.start(viewport);
    expect(session.phase, PreviewPhase.reconnecting);
    expect(session.sessionId, isNull);
    expect(desktop.calls, isEmpty);
    desktop.online = true;
    link.add(LinkState.online);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(session.sessionId, 's1');
    expect(pipes.containsKey('preview:s1'), isTrue);
  });

  test('preview channels are labelled per session', () {
    expect('preview:s1'.startsWith(previewChannelPrefix), isTrue);
  });
}
