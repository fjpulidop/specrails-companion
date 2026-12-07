import 'dart:convert';
import 'dart:typed_data';
import 'mission_models.dart';
import 'rpc_channel.dart';

class MissionRequestException implements Exception {
  final int status;
  final String message;

  /// Desktop refused only this action: its MCP permission tier is off.
  final bool tierDisabled;
  MissionRequestException(this.status, this.message, {this.tierDisabled = false});

  /// The device lost access to missions (revoked, or no longer granted every
  /// project). A tier refusal is not that: the mission stays open.
  bool get revokesAccess => status == 401 || (status == 403 && !tierDisabled);
  @override
  String toString() => message;
}

class MissionRepository {
  final RpcChannel _rpc;
  MissionRepository(this._rpc);
  String _base(String pid) =>
      '/v1/projects/${Uri.encodeComponent(pid)}/missions';
  String _mission(String pid, String cid) =>
      '${_base(pid)}/${Uri.encodeComponent(cid)}';
  Future<Map<String, dynamic>> _call(
    String method,
    String path, [
    Object? body,
    Duration timeout = const Duration(seconds: 15),
  ]) async {
    // Mission transcripts/capabilities deliberately do not use the persistent
    // RPC cache: revoked grants and another paired Desktop must not reveal it.
    final result = await _rpc.request(method, path, body: body, timeout: timeout);
    if (!result.ok) {
      throw MissionRequestException(
        result.status,
        result.tierDisabled
            ? tierDisabledMessageFor(result.map['tier'])
            : '${result.map['error'] ?? 'Desktop request failed (${result.status})'}',
        tierDisabled: result.tierDisabled,
      );
    }
    return result.map;
  }

  Future<MobileCapabilities> capabilities() async {
    final result = await _rpc.request('GET', '/v1/capabilities');
    if (result.status == 404) {
      return const MobileCapabilities(
        reason:
            'Update Specrails Desktop to use Missions here. Specs and Rails are still available.',
      );
    }
    if (!result.ok) {
      throw Exception(
        result.map['error'] ?? 'Cannot check Desktop capabilities',
      );
    }
    return MobileCapabilities.fromJson(result.map);
  }

  Future<List<Mission>> missions(String pid) async => missionRows(
    (await _call('GET', _base(pid)))['conversations'],
  ).map(Mission.fromJson).toList();
  Future<MissionSnapshot> snapshot(String pid, String cid) async =>
      MissionSnapshot.fromJson(await _call('GET', _mission(pid, cid)));
  /// The bytes of an image a mission message carries.
  Future<Uint8List> attachmentImage(String pid, String cid, String aid) async {
    // Up to 6 MB arrives as ~8 MB of base64 in DataChannel chunks: give it time.
    final json = await _call('GET', '${_mission(pid, cid)}/attachments/${Uri.encodeComponent(aid)}', null, const Duration(seconds: 60));
    return base64Decode('${json['base64'] ?? ''}');
  }
  Future<List<ProjectRepositoryInfo>> repositories(String pid) async =>
      missionRows(
        (await _call(
          'GET',
          '/v1/projects/${Uri.encodeComponent(pid)}/repositories',
        ))['repositories'],
      ).map(ProjectRepositoryInfo.fromJson).toList();
  /// The provider's models, and the efforts [model] takes (the provider's
  /// default model when null): each model has its own range.
  Future<Map<String, dynamic>> models(String provider, {String? model}) => _call(
    'GET',
    '/v1/mission-models?provider=${Uri.encodeComponent(provider)}${model == null ? '' : '&model=${Uri.encodeComponent(model)}'}',
  );
  Future<String> create(
    String pid, {
    required String provider,
    String? model,
    int tier = 3,
    String? effort,
  }) async {
    final result = await _call('POST', _base(pid), {
      'provider': provider,
      'model': ?model,
      'tierLevel': tier,
      'reasoningEffort': ?effort,
    });
    final conversation = result['conversation'];
    if (conversation is! Map || conversation['id'] is! String) {
      throw Exception('Desktop did not return the new mission');
    }
    return conversation['id'] as String;
  }

  Future<void> send(
    String pid,
    String cid,
    String text,
    String queueId, {
    String mode = 'queue',
    List<String> attachmentIds = const [],
  }) async {
    await _call('POST', '${_mission(pid, cid)}/send', {
      'text': text,
      'queueId': queueId,
      'deliveryMode': mode,
      if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
    });
  }

  Future<void> abort(String pid, String cid) async {
    await _call('POST', '${_mission(pid, cid)}/abort', {});
  }

  Future<void> edit(String pid, String cid, String id, String text) async {
    await _call(
      'PATCH',
      '${_mission(pid, cid)}/queue/${Uri.encodeComponent(id)}',
      {'text': text},
    );
  }

  Future<void> steer(String pid, String cid, String id) async {
    await _call(
      'POST',
      '${_mission(pid, cid)}/queue/${Uri.encodeComponent(id)}/steer',
      {},
    );
  }

  Future<void> remove(String pid, String cid, String id) async {
    await _call(
      'DELETE',
      '${_mission(pid, cid)}/queue/${Uri.encodeComponent(id)}',
    );
  }

  Future<List<MissionProcess>> processes(String pid, String cid) async =>
      missionRows(
        (await _call('GET', '${_mission(pid, cid)}/processes'))['processes'],
      ).map(MissionProcess.fromJson).toList();
  Future<Map<String, dynamic>> logs(
    String pid,
    String cid,
    MissionProcess process,
  ) => _call(
    'GET',
    '${_mission(pid, cid)}/processes/${Uri.encodeComponent(process.id)}/logs?pid=${process.pid}',
  );
  Future<void> stopProcess(
    String pid,
    String cid,
    MissionProcess process,
  ) async {
    await _call(
      'DELETE',
      '${_mission(pid, cid)}/processes/${Uri.encodeComponent(process.id)}?pid=${process.pid}',
    );
  }
}

/// A populated, observational tour. No method can dispatch a real mutation.
class DemoMissionRepository extends MissionRepository {
  DemoMissionRepository() : super(RpcChannel((_) {}));
  static const _demoMission = Mission(
    id: 'demo-mission',
    title: 'Checkout across web and API',
    provider: 'claude',
    model: 'Sonnet',
    tier: 2,
    running: true,
    context: ContextUsage(used: 118400, window: 200000, percent: 59.2),
  );
  @override
  Future<MobileCapabilities> capabilities() async => const MobileCapabilities(
    version: 2,
    missions: true,
    control: false,
    processes: true,
    repositories: true,
    reason:
        'Demo · observation only. Pair Desktop to send messages or run actions.',
    mcp: {
      'specrails_deliveries': {'list', 'get', 'decide'},
    },
  );
  @override
  Future<List<Mission>> missions(String pid) async => [
    _demoMission,
    const Mission(
      id: 'demo-review',
      title: 'Review the accessibility spec',
      provider: 'codex',
    ),
  ];
  @override
  Future<List<ProjectRepositoryInfo>> repositories(String pid) async => const [
    ProjectRepositoryInfo(id: 'web', name: 'Storefront', isPrimary: true),
    ProjectRepositoryInfo(id: 'api', name: 'Checkout API'),
  ];
  @override
  Future<MissionSnapshot> snapshot(
    String pid,
    String cid,
  ) async => cid == 'demo-review' ? const MissionSnapshot(
    mission: Mission(id: 'demo-review', title: 'Review the accessibility spec', provider: 'codex'),
    messages: [MissionMessage(id: 'review-reply', role: 'assistant', content: 'The accessibility spec is ready for discussion. Start with keyboard navigation, focus visibility and form error announcements.')],
  ) : MissionSnapshot(
    mission: _demoMission,
    running: true,
    messages: const [
      MissionMessage(
        id: 'one',
        role: 'user',
        content: 'Implement #16 across Storefront and Checkout API.',
        receipt: 'read',
      ),
      MissionMessage(
        id: 'two',
        role: 'assistant',
        content:
            'The shared spec covers both repositories. The API changes are ready for verification; I am checking the checkout interaction before proposing a delivery.\n\nTo try the API changes locally:\n\n```bash\nnpm run test -- checkout/payment.test.ts\n```\n\nThe new handler lives in `src/checkout/payment.ts`.',
      ),
      MissionMessage(
        id: 'delivery',
        role: 'system',
        content: '',
        card: {
          'kind': 'pr_decision',
          'ticketIds': [16],
          'decision': 'building',
          'repositoryDeliveries': [
            {'repositoryName': 'Storefront', 'decision': 'building'},
            {'repositoryName': 'Checkout API', 'decision': 'on_review'},
          ],
        },
      ),
    ],
    pending: const [
      PendingMissionMessage(
        id: 'queued',
        text: 'Also check keyboard navigation on the payment step.',
      ),
    ],
    streamingText: 'Checking the checkout interaction and error states…',
  );
  @override
  Future<List<MissionProcess>> processes(String pid, String cid) async =>
      cid == 'demo-review' ? [] : const [
        MissionProcess(
          id: 'demo-web',
          pid: 101,
          command: 'npm run dev -- --host',
          status: 'running',
          repositoryName: 'Storefront',
          networkUrls: ['http://192.168.1.20:5173/'],
        ),
      ];
  @override
  Future<Map<String, dynamic>> logs(
    String pid,
    String cid,
    MissionProcess process,
  ) async => {
    'lines': [
      {
        'sequence': 1,
        'source': 'stdout',
        'text': 'Preview ready for interaction checks.',
      },
    ],
    'truncated': false,
  };
  @override
  // Sample catalogs, so the demo shows the model picker as it is with a Desktop.
  Future<Map<String, dynamic>> models(String provider, {String? model}) async => provider == 'codex'
      ? {
          'models': [
            {'value': 'gpt-6', 'label': 'GPT-6'},
            {'value': 'gpt-6-mini', 'label': 'GPT-6 mini'},
          ],
          // Like Desktop's catalog, each model has its own range.
          'efforts': model == 'gpt-6-mini' ? ['low', 'medium', 'high'] : ['low', 'medium', 'high', 'xhigh', 'max', 'ultra'],
        }
      : {
          'models': [
            {'value': 'claude-opus', 'label': 'Opus'},
            {'value': 'claude-sonnet', 'label': 'Sonnet'},
            {'value': 'claude-haiku', 'label': 'Haiku'},
          ],
          'efforts': ['low', 'medium', 'high'],
        };
  Never _readOnly() => throw StateError('Demo is read-only');
  @override
  Future<String> create(
    String pid, {
    required String provider,
    String? model,
    int tier = 3,
    String? effort,
  }) async => _readOnly();
  @override
  Future<void> send(
    String pid,
    String cid,
    String text,
    String queueId, {
    String mode = 'queue',
    List<String> attachmentIds = const [],
  }) async => _readOnly();
  @override
  Future<void> abort(String pid, String cid) async => _readOnly();
  @override
  Future<void> edit(String pid, String cid, String id, String text) async =>
      _readOnly();
  @override
  Future<void> steer(String pid, String cid, String id) async => _readOnly();
  @override
  Future<void> remove(String pid, String cid, String id) async => _readOnly();
  @override
  Future<void> stopProcess(
    String pid,
    String cid,
    MissionProcess process,
  ) async => _readOnly();
}
