import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mcp_client.dart';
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
    'real RPC wiring: MCP calls keep retry queue keys and scoped process identities',
    () async {
      final sent = <Map<String, dynamic>>[];
      late RpcChannel rpc;
      rpc = RpcChannel((frame) {
        sent.add(frame);
        scheduleMicrotask(
          () => rpc.complete({
            'id': frame['id'],
            'status': 200,
            'json': {'v': 2, 'ok': true, 'summary': '', 'data': {}},
          }),
        );
      });
      final repository = MissionRepository(rpc);
      Map body() => sent.last['body'] as Map;
      await repository.send('project', 'mission', 'Implement #17', 'stable-key');
      await repository.send('project', 'mission', 'Implement #17', 'stable-key');
      expect(sent[0]['body'], sent[1]['body']);
      expect(sent[0]['path'], '/v1/mcp/specrails_missions');
      expect(sent[0]['method'], 'POST');
      expect(sent[0]['body'], {
        'action': 'send',
        'ref': 'mission:mission',
        'message': 'Implement #17',
        // Fire and forget: the reply streams in on the live channel.
        'options': {'queueId': 'stable-key', 'deliveryMode': 'queue', 'waitMs': 0},
        'lang': 'en',
      });
      await repository.send('project', 'mission', 'Now', 'k2', mode: 'steer', attachmentIds: ['a1']);
      expect(body()['options'], {'queueId': 'k2', 'deliveryMode': 'steer', 'attachmentIds': ['a1'], 'waitMs': 0});
      await repository.send('project', 'mission', 'Yes', 'k3', questionId: 'm9');
      expect(body()['options'], {'queueId': 'k3', 'deliveryMode': 'queue', 'questionId': 'm9', 'waitMs': 0});
      await repository.steer('project', 'mission', 'stable-key');
      expect(body(), containsPair('action', 'queue_steer'));
      expect(body()['options'], {'queueId': 'stable-key'});
      await repository.edit('project', 'mission', 'stable-key', 'Revised');
      expect(body(), allOf(containsPair('action', 'queue_edit'), containsPair('message', 'Revised')));
      await repository.remove('project', 'mission', 'stable-key');
      expect(body(), containsPair('action', 'queue_remove'));
      await repository.abort('project', 'mission');
      expect(body(), allOf(containsPair('action', 'abort'), containsPair('ref', 'mission:mission')));
      const process = MissionProcess(
        id: 'run-uuid',
        pid: 123,
        command: 'server',
        status: 'running',
      );
      await repository.logs('project', 'mission', process);
      expect(sent.last['path'], '/v1/mcp/specrails_system');
      expect(body(), allOf(containsPair('action', 'background'), containsPair('op', 'logs'), containsPair('id', '123'), containsPair('project', 'project')));
      expect(body()['options'], {'mission': 'mission:mission', 'processId': 'run-uuid', 'lines': 1000});
      expect(await repository.stopProcess('project', 'mission', process), isNull);
      expect(body(), allOf(containsPair('op', 'kill'), containsPair('id', '123')));
      expect(body()['options'], {'mission': 'mission:mission', 'processId': 'run-uuid'});
      await repository.processes('project', 'mission');
      expect(body(), allOf(containsPair('op', 'list'), containsPair('limit', 100)));
      expect(body()['options'], {'mission': 'mission:mission', 'includeFinished': true});
      // The image bytes keep their own route (base64 is not envelope text).
      await expectLater(repository.attachmentImage('project', 'mission', 'img'), completes);
      expect(sent.last['path'], '/v1/projects/project/missions/mission/attachments/img');
    },
  );
  test('a mission that is known is asked for what is new, and keeps the rest', () async {
    final sent = <Map<String, dynamic>>[];
    Map<String, dynamic> offer(String id) => {'id': id, 'label': id, 'call': {'tool': 'specrails_missions', 'args': {'action': id, 'ref': 'mission:c'}}};
    final answers = <Map<String, dynamic>>[
      {
        'data': {'snapshotId': 's1', 'conversation': {'id': 'c'}, 'messages': [{'id': 'm1', 'role': 'user', 'content': 'Hi'}], 'usage': {'costUsd': 1.5}, 'limitContinueAt': '2026-12-26T10:00:00.000Z'},
        'state': {'offers': [offer('retry')]},
      },
      {'data': {'snapshotId': 's2', 'base': 's1', 'drop': 0, 'messages': [{'id': 'm2', 'role': 'assistant', 'content': 'Hello'}]}},
      {'data': {'snapshotId': 's3', 'base': 's2', 'drop': 0, 'messages': const [], 'usage': null, 'limitContinueAt': null}, 'state': {'offers': const []}},
      // What it had is not what Desktop had: all of it is read again.
      {'data': {'snapshotId': 's9', 'base': 'other', 'drop': 0, 'messages': const []}},
      {'data': {'snapshotId': 's5', 'conversation': {'id': 'c'}, 'messages': const []}, 'state': {'offers': [offer('open')]}},
    ];
    late RpcChannel rpc;
    rpc = RpcChannel((frame) {
      sent.add(Map<String, dynamic>.from((frame['body'] as Map)['options'] as Map));
      scheduleMicrotask(() => rpc.complete({'id': frame['id'], 'status': 200, 'json': {'v': 2, 'ok': true, 'summary': '', ...answers.removeAt(0)}}));
    });
    final repository = MissionRepository(rpc);
    final first = await repository.snapshot('p', 'c');
    expect(sent.single, {'view': 'mobile', 'cards': 'all'});
    final second = await repository.snapshot('p', 'c', known: first);
    expect(sent.last, {'view': 'mobile', 'cards': 'all', 'base': 's1', 'state': 'changed'});
    expect([for (final m in second.messages) m.id], ['m1', 'm2']);
    expect([for (final o in second.offers) o.id], ['retry'], reason: 'they are as they were');
    expect((second.usage?.costUsd, second.source['limitContinueAt']), (1.5, '2026-12-26T10:00:00.000Z'));
    final third = await repository.snapshot('p', 'c', known: second);
    expect(third.offers, isEmpty, reason: 'there is nothing to do any more');
    expect((third.usage, third.source['limitContinueAt']), (null, null));
    final last = await repository.snapshot('p', 'c', known: third);
    expect(sent.last, {'view': 'mobile', 'cards': 'all'});
    expect([for (final o in last.offers) o.id], ['open']);
  });
  test('the conversation screen reads Desktop\'s mobile view and maps every row', () async {
    final sent = <Map<String, dynamic>>[];
    late RpcChannel rpc;
    Object data(Map body) => switch ('${body['action']}') {
          'get' => {
              'conversation': {'id': 'c1', 'title': 'Checkout', 'provider': 'codex', 'contextUsage': {'usedTokens': 10, 'windowTokens': 100, 'percent': 10}},
              'messages': [
                {'id': 'm1', 'role': 'user', 'content': 'Hi', 'delivery_receipt': 'read', 'automatic': 'opening'},
              ],
              'pendingMessages': [
                {'queueId': 'q1', 'text': 'Next', 'deliveryMode': 'steer'},
                {'queueId': 'q2', 'text': 'The checks failed: lint', 'deliveryMode': 'queue', 'automatic': 'checks'},
              ],
              'live': {'isStreaming': true, 'streamingText': 'Work'},
              'truncated': false,
            },
          'list' => {
              'items': [
                {'ref': 'mission:c1', 'id': 'c1', 'title': 'Checkout', 'provider': 'codex', 'isStreaming': true, 'contextUsage': {'usedTokens': 10, 'windowTokens': 100, 'percent': 10}},
              ],
              'truncated': false,
            },
          'create' => {'ref': 'mission:new-1'},
          'repositories' => {
              'items': [
                {'ref': 'repository:shop/r1', 'id': 'r1', 'name': 'web', 'kind': 'git', 'primary': true, 'path': '[path]'},
                {'ref': 'repository:shop/r2', 'id': 'r2', 'name': 'api', 'kind': 'git', 'primary': false},
              ],
            },
          'models' => {
              'defaultModel': 'gpt-6',
              'models': [
                {'value': 'gpt-6', 'label': 'GPT-6', 'default': true, 'efforts': ['low', 'high', 'max']},
                {'value': 'gpt-6-mini', 'label': 'GPT-6 mini', 'efforts': ['low']},
              ],
            },
          _ => {},
        };
    rpc = RpcChannel((frame) {
      sent.add(frame);
      scheduleMicrotask(() => rpc.complete({
            'id': frame['id'],
            'status': 200,
            'json': {'v': 2, 'ok': true, 'summary': '', 'data': data(frame['body'] as Map)},
          }));
    });
    final repository = MissionRepository(rpc);
    final snapshot = await repository.snapshot('p1', 'c1');
    expect(sent.last['body'], {'action': 'get', 'ref': 'mission:c1', 'project': 'p1', 'options': {'view': 'mobile', 'cards': 'all'}, 'lang': 'en'});
    expect(snapshot.mission.context?.percent, 10);
    expect(snapshot.messages.single.receipt, 'read');
    expect(snapshot.messages.single.automatic, 'opening');
    expect([for (final one in snapshot.pending) (one.mode, one.automatic)], [('steer', null), ('queue', 'checks')]);
    expect(snapshot.running, isTrue);
    expect(snapshot.streamingText, 'Work');
    final missions = await repository.missions('p1');
    expect(sent.last['body'], containsPair('filter', {'project': 'p1'}));
    expect(sent.last['body'], containsPair('options', {'view': 'mobile'}));
    expect(missions.single.id, 'c1');
    expect(missions.single.running, isTrue);
    expect(await repository.create('p1', provider: 'codex', effort: 'high'), 'new-1');
    // No permission level: whether the agent works live or alone is the person's, on the Spec.
    expect(sent.last['body'], {'action': 'create', 'project': 'p1', 'provider': 'codex', 'effort': 'high', 'lang': 'en'});
    final repositories = await repository.repositories('p1');
    expect(repositories.map((r) => (r.id, r.name, r.isPrimary)), [('r1', 'web', true), ('r2', 'api', false)]);
    final catalog = await repository.models('codex', model: 'gpt-6-mini');
    expect(catalog['models'], [
      {'value': 'gpt-6', 'label': 'GPT-6'},
      {'value': 'gpt-6-mini', 'label': 'GPT-6 mini'},
    ]);
    expect(catalog['efforts'], ['low']);
    // No model (or one the catalog lacks): the provider's default model's range.
    expect((await repository.models('codex'))['efforts'], ['low', 'high', 'max']);
    expect((await repository.models('codex', model: 'custom'))['efforts'], ['low', 'high', 'max']);
  });
  test('refusals keep their meaning: revoked access, a tier switched off, a held stop', () async {
    expect(missionFailureOf(McpEnvelope.failure('http_401', 'Unauthorized', status: 401)).revokesAccess, isTrue);
    expect(missionFailureOf(McpEnvelope.failure('missions_unavailable', 'Missions require an all-projects device grant', status: 403)).revokesAccess, isTrue);
    final tier = missionFailureOf(McpEnvelope.fromJson({
      'v': 2,
      'ok': false,
      'summary': '',
      'error': {
        'code': 'unauthorized',
        'message': 'AI-spawn tier is off',
        'next': [
          {'tool': 'specrails_settings', 'args': {'action': 'set', 'section': 'mcp', 'values': {'aiSpawn': true}}},
        ],
      },
    }));
    expect(tier.tierDisabled, isTrue);
    expect(tier.revokesAccess, isFalse);
    expect(tier.message, tierDisabledMessageFor('ai-spawn'));
    final missing = missionFailureOf(McpEnvelope.fromJson({'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'not_found', 'message': 'No mission'}}));
    expect((missing.status, missing.message, missing.revokesAccess), (404, 'No mission', false));
    expect(missionFailureOf(McpEnvelope.failure('offline', 'Desktop is unreachable.', status: 0)).revokesAccess, isFalse);

    // Stopping a process: Desktop holds it for the person's yes, then the token runs it.
    final sent = <Map<String, dynamic>>[];
    late RpcChannel rpc;
    rpc = RpcChannel((frame) {
      sent.add(frame);
      final body = frame['body'] as Map;
      scheduleMicrotask(() => rpc.complete({
            'id': frame['id'],
            'status': 200,
            'json': body['confirm'] == null
                ? {
                    'v': 2,
                    'ok': false,
                    'summary': '',
                    'error': {
                      'code': 'confirmation_required',
                      'confirmToken': 'tok-1',
                      'preview': {'effect': 'Stops npm run dev (pid 7).', 'class': 'irreversible', 'reversible': false},
                      'resend': {'tool': 'specrails_system', 'args': {...body, 'confirm': 'tok-1'}},
                    },
                  }
                : {'v': 2, 'ok': true, 'summary': 'Stopped.', 'data': {'status': 'stopping'}},
          }));
    });
    final repository = MissionRepository(rpc);
    final held = await repository.stopProcess('p', 'c', const MissionProcess(id: 'e1', pid: 7, command: 'npm run dev', status: 'running'));
    expect(held?.irreversible, isTrue);
    expect(held?.effect, contains('npm run dev'));
    await repository.confirm(held!);
    expect((sent.last['body'] as Map)['confirm'], 'tok-1');
    expect((sent.last['body'] as Map)['op'], 'kill');
  });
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
