import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

void main() {
  test(
    'capabilities are opt-in and tolerate older Desktop without enabling mutations',
    () async {
      expect(MobileCapabilities.fromJson({}).missions, isFalse);
      expect(
        MobileCapabilities.fromJson({
          'features': {'missionControl': 'true'},
        }).control,
        isFalse,
      );
      late RpcChannel rpc;
      rpc = RpcChannel(
        (frame) => scheduleMicrotask(
          () => rpc.complete({
            'id': frame['id'],
            'status': 404,
            'json': {'error': 'Not found'},
          }),
        ),
      );
      final caps = await MissionRepository(rpc).capabilities();
      expect(caps.missions, isFalse);
      expect(caps.reason, contains('Update Specrails Desktop'));
    },
  );
  test(
    'snapshot retains receipts/repository cards, deduplicates identities and never invents work',
    () {
      final snapshot = MissionSnapshot.fromJson({
        'conversation': {'id': 'c'},
        'messages': [
          {
            'id': 'm',
            'role': 'user',
            'content': 'first',
            'delivery_receipt': 'sent',
          },
          {
            'id': 'm',
            'role': 'user',
            'content': 'latest',
            'delivery_receipt': 'read',
          },
          {
            'id': 'card',
            'role': 'system',
            'card': {
              'decision': 'on_review',
              'repositoryDeliveries': [
                {'repositoryId': 'api'},
              ],
            },
          },
        ],
        'pendingMessages': [
          {'queueId': 'q', 'text': 'Follow up', 'deliveryMode': 'steer'},
        ],
        'live': {'isStreaming': true, 'streamingText': 'Working'},
        'truncated': true,
      });
      expect(snapshot.messages.length, 2);
      expect(snapshot.messages.first.receipt, 'read');
      expect(snapshot.messages.first.content, 'latest');
      expect(snapshot.messages.last.card?['decision'], 'on_review');
      expect(snapshot.pending.single.mode, 'steer');
      expect(snapshot.running, isTrue);
      expect(snapshot.truncated, isTrue);
      expect(MissionSnapshot.fromJson({}).running, isFalse);
      expect(
        const MissionProcess(
          id: 'p',
          pid: 1,
          command: 'server',
          status: 'interrupted',
        ).canStop,
        isFalse,
      );
      final exposed = MissionProcess.fromJson({
        'processId': 'vite',
        'pid': 7,
        'command': 'npm run dev -- --host',
        'status': 'running',
        'appUrls': {
          'local': ['http://localhost:5173/'],
          'network': [
            'http://192.168.1.20:5173/',
            'javascript:alert(1)',
            42,
            'http://100.101.1.2:5173/',
          ],
        },
      });
      expect(exposed.networkUrls, [
        'http://192.168.1.20:5173/',
        'http://100.101.1.2:5173/',
      ]);
      expect(exposed.appUrl, 'http://192.168.1.20:5173/');
      expect(
        MissionProcess.fromJson({
          'status': 'exited',
          'appUrls': {
            'network': ['http://192.168.1.20:5173/'],
          },
        }).appUrl,
        isNull,
      );
      expect(MissionProcess.fromJson({'status': 'running'}).appUrl, isNull);
      expect(
        MissionProcess.fromJson({
          'status': 'running',
          'appUrls': {
            'local': ['http://localhost:5173/'],
          },
        }).appUrl,
        isNull,
      );
    },
  );
  test(
    'real RPC wiring preserves retry queue keys and scoped process identities',
    () async {
      final sent = <Map<String, dynamic>>[];
      late RpcChannel rpc;
      rpc = RpcChannel((frame) {
        sent.add(frame);
        scheduleMicrotask(
          () => rpc.complete({
            'id': frame['id'],
            'status': 200,
            'json': {'ok': true},
          }),
        );
      });
      final repository = MissionRepository(rpc);
      await repository.send(
        'project',
        'mission',
        'Implement #17',
        'stable-key',
      );
      await repository.send(
        'project',
        'mission',
        'Implement #17',
        'stable-key',
      );
      expect(sent[0]['body'], sent[1]['body']);
      expect(sent[0]['body'], {
        'text': 'Implement #17',
        'queueId': 'stable-key',
        'deliveryMode': 'queue',
      });
      await repository.steer('project', 'mission', 'stable-key');
      expect(sent.last['method'], 'POST');
      expect(sent.last['path'], endsWith('/queue/stable-key/steer'));
      await repository.edit('project', 'mission', 'stable-key', 'Revised');
      expect(sent.last['method'], 'PATCH');
      await repository.remove('project', 'mission', 'stable-key');
      expect(sent.last['method'], 'DELETE');
      const process = MissionProcess(
        id: 'run-uuid',
        pid: 123,
        command: 'server',
        status: 'running',
      );
      await repository.logs('project', 'mission', process);
      expect(
        sent.last['path'],
        '/v1/projects/project/missions/mission/processes/run-uuid/logs?pid=123',
      );
      await repository.stopProcess('project', 'mission', process);
      expect(sent.last['method'], 'DELETE');
      expect(sent.last['path'], endsWith('/processes/run-uuid?pid=123'));
    },
  );
  test('all demo actions reject and cannot dispatch real mutations', () async {
    final repository = DemoMissionRepository();
    expect((await repository.capabilities()).control, isFalse);
    expect(await repository.missions('p'), hasLength(2));
    expect(await repository.repositories('p'), hasLength(2));
    expect((await repository.snapshot('p', 'demo-review')).mission.id, 'demo-review');
    expect((await repository.snapshot('p', 'demo-review')).running, isFalse);
    expect(await repository.processes('p', 'demo-review'), isEmpty);
    expect((await repository.snapshot('p', 'c')).messages, isNotEmpty);
    for (final action in <Future<dynamic> Function()>[
      () => repository.create('p', provider: 'claude'),
      () => repository.send('p', 'c', 'Hello', 'q'),
      () => repository.edit('p', 'c', 'q', 'Change'),
      () => repository.steer('p', 'c', 'q'),
      () => repository.remove('p', 'c', 'q'),
      () => repository.abort('p', 'c'),
      () => repository.stopProcess(
        'p',
        'c',
        const MissionProcess(
          id: 'r',
          pid: 1,
          command: 'server',
          status: 'running',
        ),
      ),
    ]) {
      await expectLater(action(), throwsStateError);
    }
  });
}
