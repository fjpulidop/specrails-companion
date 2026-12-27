import 'dart:convert';
import 'dart:typed_data';
import 'mcp_client.dart';
import 'mission_models.dart';
import 'models.dart' show refId;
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

  /// No answer came: the link dropped, or Desktop took too long. Whether it
  /// got the call is unknown.
  bool get unreachable => status == 0 || status == 408;
  @override
  String toString() => message;
}

/// The longest message, in characters: Desktop shows no more of one.
const messageTextMax = 40000;

/// A mission's conversation screen and its controls through Desktop's MCP v2
/// tools (`POST /v1/mcp/:tool`): the transcript as the phone renders it
/// (`specrails_missions` get/list with `options.view: "mobile"`), sending,
/// stopping and the queue, new missions, models, repositories and a mission's
/// processes. Only the capabilities and an image's bytes stay on their own
/// routes (bytes are not text the MCP envelope carries).
class MissionRepository {
  final RpcChannel _rpc;
  final McpClient _mcp;

  /// The computer of the person that everything goes to; null: whichever has it.
  final String? computer;
  MissionRepository(this._rpc, {McpClient? mcp, this.computer}) : _mcp = mcp ?? McpClient(_rpc, language: () => 'en');

  /// The same, asked of one of the person's computers. Only through the cloud.
  MissionRepository on(String? computer) => computer == null ? this : MissionRepository(_rpc, mcp: _mcp, computer: computer);

  /// How long a screen read or a control waits for Desktop.
  static const _wait = Duration(seconds: 15);
  static String _ref(String cid) => 'mission:$cid';

  Future<Map<String, dynamic>> _rest(
    String method,
    String path, [
    Object? body,
    Duration timeout = _wait,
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

  /// One MCP call: its data, or the failure as a [MissionRequestException]
  /// (never through the offline cache, like the transcript always was).
  Future<McpEnvelope> _envelope(String tool, Map<String, dynamic> args, {bool allowConfirmation = false}) async {
    final env = await _mcp.call(tool, {...args, 'on': ?computer}, timeout: _wait);
    if (!env.ok && !(allowConfirmation && env.needsConfirmation)) throw missionFailureOf(env);
    return env;
  }

  Future<Map<String, dynamic>> _call(String tool, Map<String, dynamic> args) async => (await _envelope(tool, args)).data;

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

  /// The project's active missions, newest first.
  Future<List<Mission>> missions(String pid) async => missionRows(
    (await _call('specrails_missions', {
      'action': 'list',
      'filter': {'project': pid},
      'limit': 100,
      'options': {'view': 'mobile'},
    }))['items'],
  ).map(Mission.fromJson).toList();

  /// The conversation screen in one call: the transcript, its cards, what the
  /// agent is doing and the next steps. [known] is the one on screen: a
  /// Desktop that remembers sending it answers with only what changed since
  /// (it is re-read on every live hint, and a long mission is large).
  Future<MissionSnapshot> snapshot(String pid, String cid, {MissionSnapshot? known}) async {
    final base = known?.id;
    final env = await _envelope('specrails_missions', {
      'action': 'get',
      'ref': _ref(cid),
      'project': pid,
      'options': {'view': 'mobile', 'cards': 'all', if (base != null) ...{'base': base, 'state': 'changed'}},
    });
    if (env.data['base'] == null) return MissionSnapshot.fromJson(env.data, offers: env.offers);
    // With its next steps only when they are others.
    return known!.updatedBy(env.data, offers: env.hasState ? env.offers : known.offers) ?? await snapshot(pid, cid);
  }

  /// Consumption by agent of mission [cid]: totals, every agent (the main
  /// one, Intents', sub-agents, what was not itemized) and the main agent's
  /// memory. A Desktop without it answers with an error.
  Future<MissionUsageDetail> usage(String pid, String cid) async => MissionUsageDetail.fromJson(
    await _call('specrails_missions', {'action': 'usage', 'ref': _ref(cid), 'project': pid}),
  );

  /// The bytes of an image a mission message carries (its own route: base64
  /// is not text, and the MCP envelope's redaction would change it).
  /// [size] only through the cloud: `small` to be seen in its place, `large` when it is opened.
  Future<Uint8List> attachmentImage(String pid, String cid, String aid, {String? size}) async {
    // Up to 6 MB arrives as ~8 MB of base64 in DataChannel chunks: give it time.
    final json = await _rest('GET', '/v1/projects/${Uri.encodeComponent(pid)}/missions/${Uri.encodeComponent(cid)}/attachments/${Uri.encodeComponent(aid)}${size == null ? '' : '?size=$size'}', null, const Duration(seconds: 60));
    return base64Decode('${json['base64'] ?? ''}');
  }

  Future<List<ProjectRepositoryInfo>> repositories(String pid) async => missionRows(
    (await _call('specrails_projects', {'action': 'repositories', 'project': pid}))['items'],
  ).map(ProjectRepositoryInfo.fromMcp).toList();

  /// The provider's models, and the efforts [model] takes (the provider's
  /// default model when null or not in the catalog): each model has its own range.
  Future<Map<String, dynamic>> models(String provider, {String? model}) async =>
      modelCatalogOf(await _call('specrails_providers', {'action': 'models', 'provider': provider}), model: model);

  /// A new mission pinned to [pid], at the permission level [tier] (0–3) the
  /// person picked. Its id.
  Future<String> create(
    String pid, {
    required String provider,
    String? model,
    String? effort,
  }) async {
    final data = await _call('specrails_missions', {
      'action': 'create',
      'project': pid,
      'provider': provider,
      'model': ?model,
      'effort': ?effort,
    });
    final ref = data['ref'];
    if (ref is! String || !ref.startsWith('mission:')) {
      throw Exception('Desktop did not return the new mission');
    }
    return refId(ref);
  }

  /// Sends (or queues, while a turn runs) the person's message without waiting
  /// for the reply: the reply streams in on the live channel. [queueId] makes a
  /// retry idempotent. [mode]: whether it waits for the turn to end (`queue`) or
  /// reaches the one that runs (`steer`); without it, as Desktop does it there.
  Future<void> send(
    String pid,
    String cid,
    String text,
    String queueId, {
    String? mode,
    List<String> attachmentIds = const [],
    String? questionId,
  }) async {
    await _call('specrails_missions', {
      'action': 'send',
      'ref': _ref(cid),
      'message': text,
      'options': {
        'queueId': queueId,
        'deliveryMode': ?mode,
        if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
        'questionId': ?questionId,
        'waitMs': 0,
      },
    });
  }

  Future<void> abort(String pid, String cid) async {
    await _call('specrails_missions', {'action': 'abort', 'ref': _ref(cid)});
  }

  Future<void> edit(String pid, String cid, String id, String text) async {
    await _call('specrails_missions', {'action': 'queue_edit', 'ref': _ref(cid), 'message': text, 'options': {'queueId': id}});
  }

  Future<void> steer(String pid, String cid, String id) async {
    await _call('specrails_missions', {'action': 'queue_steer', 'ref': _ref(cid), 'options': {'queueId': id}});
  }

  Future<void> remove(String pid, String cid, String id) async {
    await _call('specrails_missions', {'action': 'queue_remove', 'ref': _ref(cid), 'options': {'queueId': id}});
  }

  Map<String, dynamic> _background(String pid, String cid, String op, [Map<String, dynamic> options = const {}]) => {
        'action': 'background',
        'project': pid,
        'op': op,
        'options': {'mission': _ref(cid), ...options},
      };

  /// The mission's apps and processes, finished ones included.
  Future<List<MissionProcess>> processes(String pid, String cid) async {
    final out = <MissionProcess>[];
    String? cursor;
    for (var page = 0; page < 10; page++) {
      final env = await _envelope('specrails_system', {..._background(pid, cid, 'list', {'includeFinished': true}), 'limit': 100, 'cursor': ?cursor});
      out.addAll(missionRows(env.data['items']).map(MissionProcess.fromJson));
      cursor = env.cursor;
      if (cursor == null) break;
    }
    return out;
  }

  /// A process's output (its last 1000 lines): `lines`, `truncated`.
  Future<Map<String, dynamic>> logs(
    String pid,
    String cid,
    MissionProcess process,
  ) => _call('specrails_system', {
        ..._background(pid, cid, 'logs', {'processId': process.id, 'lines': 1000}),
        'id': '${process.pid}',
      });

  /// Stops a process. Desktop asks first (stopping cannot be undone): the
  /// confirmation to show, or null when it stopped without asking.
  Future<McpConfirmation?> stopProcess(
    String pid,
    String cid,
    MissionProcess process,
  ) async {
    final env = await _envelope('specrails_system', {
      ..._background(pid, cid, 'kill', {'processId': process.id}),
      'id': '${process.pid}',
    }, allowConfirmation: true);
    return env.needsConfirmation ? env.confirmation : null;
  }

  /// This [computer] goes on with the mission, wherever it is. What it asks first, if it does.
  Future<McpConfirmation?> bring(String pid, String cid) async {
    final env = await _envelope('specrails_projects', {
      'action': 'profiles',
      'project': pid,
      'ref': _ref(cid),
      'options': {'op': 'continue_mission'},
    }, allowConfirmation: true);
    final held = env.needsConfirmation ? env.confirmation : null;
    return held == null
        ? null
        : McpConfirmation(effect: held.effect, irreversible: held.irreversible, token: held.token, tool: held.tool, resendArgs: {...held.resendArgs, 'project': pid, 'on': ?computer}, forecastUsd: held.forecastUsd, version: held.version);
  }

  /// Runs a held action after the person said yes.
  Future<void> confirm(McpConfirmation confirmation) async {
    final env = await _mcp.confirm(confirmation);
    if (!env.ok) throw missionFailureOf(env);
  }
}

/// A refused or failed MCP call as the mission screens handle it: a gateway
/// 401/403 (unpaired, or the device no longer holds every project) revokes
/// access; a tier switched off on Desktop names the switch.
MissionRequestException missionFailureOf(McpEnvelope env) {
  // The pipeline's own tier refusal (a route's 401/403 carries its HTTP status instead).
  if (env.tierDisabled && env.httpStatus == null) {
    return MissionRequestException(403, tierDisabledMessageFor(_tierOf(env.error)), tierDisabled: true);
  }
  final status = env.gatewayStatus ?? env.httpStatus ?? switch (env.errorCode) {
    'not_found' => 404,
    'conflict' || 'stale' => 409,
    'invalid_input' => 400,
    'rate_limited' => 429,
    _ => 500,
  };
  return MissionRequestException(status, env.errorMessage ?? (env.summary.isEmpty ? 'Desktop request failed ($status)' : env.summary));
}

/// The tier an `unauthorized` refusal names (its `next` turns it on).
String? _tierOf(Map<String, dynamic> error) {
  final next = error['next'] is List && (error['next'] as List).isNotEmpty ? (error['next'] as List).first : null;
  final args = next is Map && next['args'] is Map ? next['args'] as Map : const {};
  final values = args['values'] is Map ? (args['values'] as Map).keys.map((k) => '$k').toSet() : const <String>{};
  if (values.contains('aiSpawn')) return 'ai-spawn';
  if (values.contains('destructive')) return 'destructive';
  if (values.contains('write')) return 'write';
  return null;
}

/// A populated, observational tour. No method can dispatch a real mutation.
class DemoMissionRepository extends MissionRepository {
  DemoMissionRepository() : super(RpcChannel((_) {}));
  static const _demoMission = Mission(
    id: 'demo-mission',
    title: 'Checkout across web and API',
    provider: 'claude',
    model: 'Sonnet',
    running: true,
    context: ContextUsage(used: 118400, window: 200000, percent: 59.2),
  );
  @override
  Future<MobileCapabilities> capabilities() async => const MobileCapabilities(
    version: 3,
    missions: true,
    control: false,
    processes: true,
    repositories: true,
    reason:
        'Demo · observation only. Pair Desktop to send messages or run actions.',
    // What the demo shows the way a paired Desktop offers it; running any of
    // it answers the demo notice (DemoMcpClient).
    mcp: {
      'specrails_missions': {'branch', 'update', 'archive', 'delete', 'trash', 'restore', 'network_wait', 'card_decide'},
      'specrails_specs': {'get', 'trash', 'restore', 'record'},
      'specrails_inbox': {'list', 'open', 'snooze', 'done'},
      'specrails_overview': {'app', 'project'},
      'specrails_insights': {'spend', 'usage', 'quota', 'limits', 'limits_set'},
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
  static const _demoUsage = MissionUsageSummary(
    processedTokens: 412300,
    costUsd: 6.84,
    onPlan: true,
    plan: 'Max',
    shares: {'main': .31, 'subagent': .58, 'unitemized': .11},
    context: UsageContext(used: 118400, window: 200000, percent: 59, level: 'normal'),
    subagents: 3,
    running: 1,
  );
  @override
  Future<MissionUsageDetail> usage(String pid, String cid) async => MissionUsageDetail.fromJson({
    'headline': 'tokens',
    'totals': {'processedTokens': 412300, 'allTokens': 3920000, 'tokens': {'input': 2100, 'cacheRead': 3507700, 'cacheWrite': 391800, 'output': 18400}, 'costUsd': 6.84},
    'mainContext': {'usedTokens': 118400, 'windowTokens': 200000, 'percent': 59, 'level': 'normal'},
    'billing': [{'provider': 'claude', 'billing': 'plan', 'plan': 'Max'}],
    'agents': [
      {'id': 'main', 'role': 'main', 'state': 'running', 'model': 'claude-sonnet-4-5', 'processedTokens': 127800, 'tokens': {'input': 900, 'cacheRead': 1620000, 'cacheWrite': 121400, 'output': 5500}, 'itemized': 'full', 'usd': 2.1, 'estimated': true},
      {'id': 'api', 'role': 'subagent', 'state': 'running', 'description': 'Checkout API handler', 'model': 'claude-sonnet-4-5', 'processedTokens': 151200, 'tokens': {'input': 700, 'cacheRead': 1190000, 'cacheWrite': 150500}, 'itemized': 'prompt-only', 'usd': 2.9, 'estimated': true, 'context': {'usedTokens': 96000, 'windowTokens': 200000, 'percent': 48, 'level': 'normal'}},
      {'id': 'web', 'role': 'subagent', 'state': 'done', 'description': 'Storefront payment form', 'model': 'claude-sonnet-4-5', 'processedTokens': 88300, 'tokens': {'input': 500, 'cacheRead': 697700, 'cacheWrite': 87800}, 'itemized': 'prompt-only', 'usd': 1.84, 'estimated': true},
      {'id': 'unitemized', 'role': 'unitemized', 'state': 'done', 'processedTokens': 45000, 'tokens': {'input': 0, 'cacheRead': 0, 'cacheWrite': 32100, 'output': 12900}, 'itemized': 'full'},
    ],
    'counts': {'subagents': 2, 'running': 1, 'listed': 2},
    'coverage': {'tokens': 'complete'},
  });
  @override
  Future<MissionSnapshot> snapshot(
    String pid,
    String cid, {
    MissionSnapshot? known,
  }) async => cid == 'demo-review' ? const MissionSnapshot(
    mission: Mission(id: 'demo-review', title: 'Review the accessibility spec', provider: 'codex'),
    messages: [MissionMessage(id: 'review-reply', role: 'assistant', content: 'The accessibility spec is ready for discussion. Start with keyboard navigation, focus visibility and form error announcements.')],
  ) : MissionSnapshot(
    mission: _demoMission,
    usage: _demoUsage,
    running: true,
    messages: const [
      MissionMessage(
        id: 'one',
        role: 'user',
        content: 'Fix the cart badge after checkout (#15) across Storefront and Checkout API.',
        receipt: 'read',
      ),
      MissionMessage(
        id: 'two',
        role: 'assistant',
        content:
            'The shared spec covers both repositories. The API changes are ready for verification; I am checking the checkout interaction before proposing a delivery.\n\nTo try the API changes locally:\n\n```bash\nnpm run test -- checkout/payment.test.ts\n```\n\nThe new handler lives in `src/checkout/payment.ts`.',
      ),
      MissionMessage(
        id: 'tests',
        role: 'system',
        content: '',
        card: {
          'kind': 'mobile-tests',
          'state': 'passed',
          'suites': [
            {'label': 'Storefront', 'platform': 'web', 'status': 'passed', 'total': 42, 'passed': 42, 'failed': 0},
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
    live: const MissionLive(tool: 'Bash'),
    plan: const MissionPlan(title: 'Checkout across web and API', steps: [
      MissionPlanStep('Read the payment flow in both repositories', 'completed'),
      MissionPlanStep('Update the Checkout API handler', 'completed'),
      MissionPlanStep('Check the checkout interaction and error states', 'in_progress'),
      MissionPlanStep('Deliver the Spec', 'pending'),
    ]),
    subagents: [
      MissionSubagent(id: 'demo-agent', description: 'Review the payment error states', phase: 'running', type: 'Explore', startedAt: DateTime.now().subtract(const Duration(seconds: 74))),
      MissionSubagent(id: 'demo-agent-2', description: 'List the API contracts the checkout uses', phase: 'idle', type: 'Explore', startedAt: DateTime.now().subtract(const Duration(minutes: 4)), endedAt: DateTime.now().subtract(const Duration(minutes: 2))),
    ],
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
    String? effort,
  }) async => _readOnly();
  @override
  Future<void> send(
    String pid,
    String cid,
    String text,
    String queueId, {
    String? mode,
    List<String> attachmentIds = const [],
    String? questionId,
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
  Future<McpConfirmation?> stopProcess(
    String pid,
    String cid,
    MissionProcess process,
  ) async => _readOnly();
  @override
  Future<void> confirm(McpConfirmation confirmation) async => _readOnly();
}
