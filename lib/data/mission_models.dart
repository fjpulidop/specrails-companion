import 'mcp_client.dart' show McpOffer;

/// Additive mobile protocol v2. Unknown/missing fields stay unavailable rather
/// than implying control or success on an older Desktop.
class MobileCapabilities {
  final int version;
  final bool missions, control, processes, repositories;
  final String? reason;

  /// MCP v2 tool → actions Desktop runs for this phone (`POST /v1/mcp/:tool`).
  final Map<String, Set<String>> mcp;
  const MobileCapabilities({
    this.version = 1,
    this.missions = false,
    this.control = false,
    this.processes = false,
    this.repositories = false,
    this.reason,
    this.mcp = const {},
  });

  /// Whether this Desktop lets the phone run `tool(action)` through MCP.
  bool canMcp(String tool, String action) => mcp[tool]?.contains(action) ?? false;
  factory MobileCapabilities.fromJson(Map<String, dynamic> json) {
    final features = json['features'] is Map
        ? json['features'] as Map
        : const {};
    return MobileCapabilities(
      version: (json['protocolVersion'] as num?)?.toInt() ?? 1,
      missions: features['missions'] == true,
      control: features['missionControl'] == true,
      processes: features['missionProcesses'] == true,
      repositories: features['repositories'] == true,
      reason: json['missionsUnavailableReason']?.toString(),
      mcp: {
        if (features['mcp'] is Map)
          for (final e in (features['mcp'] as Map).entries)
            if (e.value is List) '${e.key}': {for (final a in e.value as List) '$a'},
      },
    );
  }
}

class ProjectRepositoryInfo {
  final String id, name, kind;
  final bool isPrimary;
  const ProjectRepositoryInfo({
    required this.id,
    required this.name,
    this.kind = 'git',
    this.isPrimary = false,
  });
  factory ProjectRepositoryInfo.fromJson(Map<String, dynamic> json) =>
      ProjectRepositoryInfo(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? 'Repository'}',
        kind: '${json['kind'] ?? 'git'}',
        isPrimary: json['isPrimary'] == true,
      );

  /// A `specrails_projects(repositories)` item.
  factory ProjectRepositoryInfo.fromMcp(Map<String, dynamic> json) =>
      ProjectRepositoryInfo.fromJson({...json, 'isPrimary': json['primary'] == true || json['isPrimary'] == true});
}

/// How full the mission's provider session is, as the provider reports it
/// (never estimated). Null fields: not known yet (right after a compaction).
class ContextUsage {
  final int? used, window;
  final double? percent;
  final bool compacted;
  const ContextUsage({this.used, this.window, this.percent, this.compacted = false});
  static ContextUsage? fromJson(Object? json) {
    if (json is! Map) return null;
    int? n(Object? v) => v is num ? v.round() : null;
    return ContextUsage(
      used: n(json['usedTokens']),
      window: n(json['windowTokens']),
      percent: json['percent'] is num ? (json['percent'] as num).toDouble() : null,
      compacted: json['compacted'] == true,
    );
  }

  bool get known => used != null && window != null && percent != null;
}

class Mission {
  final String id, title, provider;
  /// Model and reasoning effort; null = the provider's default.
  final String? model, effort, updatedAt;
  final int tier;
  final bool running;
  final ContextUsage? context;
  const Mission({
    required this.id,
    required this.title,
    this.provider = 'claude',
    this.model,
    this.effort,
    this.context,
    this.updatedAt,
    this.tier = 0,
    this.running = false,
  });
  factory Mission.fromJson(Map<String, dynamic> json) => Mission(
    id: '${json['id'] ?? ''}',
    title: json['title']?.toString() ?? 'New mission',
    provider: '${json['provider'] ?? 'claude'}',
    model: json['model']?.toString(),
    effort: json['reasoning_effort'] is String && (json['reasoning_effort'] as String).isNotEmpty ? json['reasoning_effort'] as String : null,
    updatedAt: json['updated_at']?.toString(),
    tier: (json['tier_level'] as num?)?.toInt() ?? 0,
    running: json['isStreaming'] == true,
    context: ContextUsage.fromJson(json['contextUsage']),
  );
}

/// A file a mission message carries (an image the agent made, a photo sent
/// from the phone). Desktop lists it without its stored path.
class MissionAttachment {
  final String id, name, mimeType;
  final int size;
  const MissionAttachment({required this.id, required this.name, required this.mimeType, this.size = 0});
  factory MissionAttachment.fromJson(Map<String, dynamic> json) => MissionAttachment(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    mimeType: '${json['mimeType'] ?? ''}',
    size: json['size'] is num ? (json['size'] as num).toInt() : 0,
  );

  /// The images Desktop serves to the phone (`/attachments/:aid`, ≤ 6 MB).
  bool get isImage =>
      const {'image/png', 'image/jpeg', 'image/gif', 'image/webp'}.contains(mimeType) && size <= 6 * 1024 * 1024;
}

class MissionMessage {
  final String id, role, content, receipt;
  final String? status;
  final Map<String, dynamic>? card;
  final List<Map<String, dynamic>> intents;
  final List<MissionAttachment> attachments;

  /// A user turn Desktop wrote, not the person: `opening` (the Intent's first
  /// turn), `automatic` (Back to Intent), `network` (it continued once its
  /// provider could be reached again), `continued` (it continued on its own
  /// after a limit) or `briefing` (a run failed).
  final String? automatic;

  /// When it was written (local time); null when Desktop did not say.
  final DateTime? at;
  const MissionMessage({
    required this.id,
    required this.role,
    required this.content,
    this.receipt = 'sent',
    this.status,
    this.card,
    this.intents = const [],
    this.attachments = const [],
    this.at,
    this.automatic,
  });
  factory MissionMessage.fromJson(Map<String, dynamic> json) => MissionMessage(
    id: '${json['id'] ?? ''}',
    role: '${json['role'] ?? 'assistant'}',
    content: '${json['content'] ?? ''}',
    receipt: '${json['delivery_receipt'] ?? 'sent'}',
    status: json['delivery_status']?.toString(),
    intents: missionRows(json['intents']),
    attachments: missionRows(json['attachments']).map(MissionAttachment.fromJson).where((a) => a.id.isNotEmpty).toList(),
    at: parseDesktopTime(json['created_at']),
    automatic: json['automatic'] is String && (json['automatic'] as String).isNotEmpty ? json['automatic'] as String : null,
    card: json['card'] is Map
        ? Map<String, dynamic>.from(json['card'] as Map)
        : null,
  );
}

class PendingMissionMessage {
  final String id, text, mode;
  final bool truncated;
  const PendingMissionMessage({
    required this.id,
    required this.text,
    this.mode = 'queue',
    this.truncated = false,
  });
  factory PendingMissionMessage.fromJson(Map<String, dynamic> json) =>
      PendingMissionMessage(
        id: '${json['queueId'] ?? ''}',
        text: '${json['text'] ?? ''}',
        mode: '${json['deliveryMode'] ?? 'queue'}',
        truncated: json['textTruncated'] == true,
      );
}

/// `specrails_providers(models)` as the model pickers read it: `models`
/// (value, label), the `model` the efforts are for ([model] when the catalog
/// has it, else the provider's default) and that model's `efforts`.
Map<String, dynamic> modelCatalogOf(Map<String, dynamic> data, {String? model}) {
  final models = missionRows(data['models']).where((m) => m['value'] is String).toList();
  final effective = model != null && models.any((m) => m['value'] == model) ? model : data['defaultModel']?.toString();
  final entry = models.where((m) => m['value'] == effective).firstOrNull;
  return {
    'models': [for (final m in models) {'value': m['value'], 'label': '${m['label'] ?? m['value']}'}],
    'model': ?effective,
    'efforts': [for (final e in (entry?['efforts'] is List ? entry!['efforts'] as List : const [])) '$e'],
  };
}

List<Map<String, dynamic>> missionRows(dynamic value) => value is List
    ? value
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList()
    : [];

/// Where a branched mission came from: the original mission, its title when
/// branched, and the copied turn this conversation starts after.
class MissionOrigin {
  final String mission;
  final String? title;
  final String? after;
  const MissionOrigin({required this.mission, this.title, this.after});

  static MissionOrigin? fromJson(Object? raw) {
    if (raw is! Map || raw['mission'] is! String) return null;
    return MissionOrigin(
      mission: raw['mission'] as String,
      title: raw['title'] is String && (raw['title'] as String).trim().isNotEmpty ? raw['title'] as String : null,
      after: raw['after'] is String ? raw['after'] as String : null,
    );
  }
}

/// A card of the mission as Desktop stands by it: whether it waits for the
/// person, the decisions it takes and the facts to draw it from.
class MissionCardState {
  /// `<messageId>:<kind>:<index>` (what a decision names).
  final String id;
  final String kind, messageId;
  final bool pending;
  final List<String> decisions;

  /// What was decided (`created`, `launched`, `dismissed`…); null while open.
  final String? decided;
  final Map<String, dynamic> data;
  const MissionCardState({required this.id, required this.kind, required this.messageId, this.pending = false, this.decisions = const [], this.decided, this.data = const {}});

  static MissionCardState? fromJson(Map<String, dynamic> json) {
    if (json['id'] is! String || json['kind'] is! String) return null;
    final id = json['id'] as String, kind = json['kind'] as String;
    return MissionCardState(
      id: id,
      kind: kind,
      messageId: json['messageId'] is String ? json['messageId'] as String : id.split(':$kind:').first,
      pending: json['pending'] == true,
      decisions: [for (final d in (json['decisions'] is List ? json['decisions'] as List : const [])) '$d'],
      decided: json['decided']?.toString(),
      data: json['data'] is Map ? Map<String, dynamic>.from(json['data'] as Map) : const {},
    );
  }

  /// Which of its message's cards of this kind it is.
  int get index => int.tryParse(id.split(':').last) ?? 0;
}

/// Who works on a plan step for the agent: a sub-agent or a delegated step.
class MissionPlanHelper {
  /// `subagent` or `step`.
  final String kind;
  final String label;

  /// `running`, `done`, `failed`, `blocked` or `cancelled`.
  final String state;
  const MissionPlanHelper(this.kind, this.label, this.state);
  bool get running => state == 'running';
  bool get stuck => state == 'failed' || state == 'blocked';

  static MissionPlanHelper? fromJson(Object? raw) {
    if (raw is! Map || raw['label'] is! String || (raw['label'] as String).isEmpty) return null;
    return MissionPlanHelper('${raw['kind'] ?? 'subagent'}', raw['label'] as String, '${raw['state'] ?? 'running'}');
  }
}

/// One step of the agent's plan of work.
class MissionPlanStep {
  final String text;

  /// `pending`, `in_progress` (several may run at once), `review` (its helpers
  /// finished, the agent has not verified it yet), `blocked` or `completed`.
  /// An older Desktop sends only pending, in progress and completed.
  final String status;

  /// The agent's own status, when Specrails sees the step differently.
  final String? agentStatus;
  final List<MissionPlanHelper> helpers;
  const MissionPlanStep(this.text, this.status, {this.agentStatus, this.helpers = const []});
  bool get done => status == 'completed';
  bool get now => status == 'in_progress';
  bool get review => status == 'review';
  bool get blocked => status == 'blocked';
}

/// The agent's plan of work, as Desktop's Plan pill shows it.
class MissionPlan {
  final String? title;
  final List<MissionPlanStep> steps;

  /// The plan stopped following the work (Desktop reminds the agent).
  final bool stale;
  const MissionPlan({this.title, required this.steps, this.stale = false});

  static MissionPlan? fromJson(Object? raw) {
    if (raw is! Map || raw['steps'] is! List) return null;
    final steps = [
      for (final s in raw['steps'] as List)
        if (s is Map && s['content'] is String)
          MissionPlanStep(
            s['content'] as String,
            '${s['status'] ?? 'pending'}',
            agentStatus: s['agentStatus'] is String ? s['agentStatus'] as String : null,
            helpers: [for (final h in (s['helpers'] is List ? s['helpers'] as List : const [])) ?MissionPlanHelper.fromJson(h)],
          ),
    ];
    return steps.isEmpty ? null : MissionPlan(title: raw['title'] is String ? raw['title'] as String : null, steps: steps, stale: raw['stale'] == true);
  }

  int get done => steps.where((s) => s.done).length;
  bool get finished => done == steps.length;
  MissionPlanStep? get current => steps.where((s) => s.now).firstOrNull;

  /// Steps under way at the same time.
  int get running => steps.where((s) => s.now).length;
  int get blocked => steps.where((s) => s.blocked).length;
  int get inReview => steps.where((s) => s.review).length;
}

/// The mission waits for its provider's network: its turn could not reach the
/// provider's API, so Desktop probes it and continues when it answers
/// (Desktop's mission-network-wait). Null when the mission does not wait.
class MissionNetworkWait {
  /// One outage: its `mission-network-wait` card in the conversation has the same key.
  final String key;
  final String provider, reason;

  /// `auto` (continues by itself), `retry_once` (retries once when the
  /// network is back) or `manual` (stopped waiting: the person decides).
  final String mode;
  final bool paused;
  final DateTime? since, deadline, nextProbeAt;

  /// The person's messages held until it continues.
  final int queued;
  const MissionNetworkWait({required this.key, this.provider = '', this.reason = '', this.mode = 'manual', this.paused = false, this.since, this.deadline, this.nextProbeAt, this.queued = 0});

  /// Nothing continues until the person acts.
  bool get asksPerson => mode == 'manual' || paused;

  static MissionNetworkWait? fromJson(Object? raw) {
    if (raw is! Map || raw['key'] is! String) return null;
    DateTime? time(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
    return MissionNetworkWait(
      key: raw['key'] as String,
      provider: '${raw['provider'] ?? ''}',
      reason: '${raw['reason'] ?? ''}',
      mode: raw['mode'] == 'auto' || raw['mode'] == 'retry_once' ? raw['mode'] as String : 'manual',
      paused: raw['paused'] == true,
      since: time(raw['since']),
      deadline: time(raw['deadline']),
      nextProbeAt: time(raw['nextProbeAt']),
      queued: raw['queued'] is num ? (raw['queued'] as num).toInt() : 0,
    );
  }
}

/// A sub-agent of the mission: what it was asked and how it is going.
class MissionSubagent {
  final String id, description;

  /// `running`, `idle` (finished), `failed`, `stopped`, `killed` or `interrupted`.
  final String phase;
  final String? parentId, type, reason, provider, model;
  final DateTime? startedAt, endedAt;
  const MissionSubagent({required this.id, required this.description, required this.phase, this.parentId, this.type, this.reason, this.provider, this.model, this.startedAt, this.endedAt});

  static MissionSubagent? fromJson(Map<String, dynamic> json) {
    if (json['id'] is! String) return null;
    return MissionSubagent(
      id: json['id'] as String,
      description: '${json['description'] ?? ''}',
      phase: '${json['phase'] ?? 'idle'}',
      parentId: json['parentId']?.toString(),
      type: json['type']?.toString(),
      reason: json['reason']?.toString(),
      provider: json['provider']?.toString(),
      model: json['model']?.toString(),
      startedAt: parseDesktopTime(json['startedAt']),
      endedAt: parseDesktopTime(json['endedAt']),
    );
  }

  bool get running => phase == 'running';
}

/// What the agent is doing as the snapshot was read.
class MissionLive {
  /// The tool the running turn called last (the provider's own name).
  final String? tool;

  /// A turn the agent started on its own (its sub-agents finished): its words
  /// so far; null when none runs.
  final String? background;
  const MissionLive({this.tool, this.background});
}

class MissionSnapshot {
  final Mission mission;

  /// A branch: the mission it came from (null otherwise).
  final MissionOrigin? forkedFrom;
  final List<MissionMessage> messages;
  final List<PendingMissionMessage> pending;
  final bool running, truncated;
  final String streamingText;

  /// This read's identity, when Desktop sent one: the next read asks only
  /// for what changed since. Such a Desktop also sends everything below.
  final String? id;
  final List<MissionCardState> cards;
  final MissionPlan? plan;

  /// The mission waits for its provider's network (null: it does not).
  final MissionNetworkWait? networkWait;
  final List<MissionSubagent> subagents;
  final MissionLive live;

  /// The open Intent's state (`active`, `paused`…); null without one.
  final String? intent;

  /// Desktop's own next steps for the mission, in the app language.
  final List<McpOffer> offers;

  /// The answer it came from, to apply the next difference to.
  final Map<String, dynamic> source;
  const MissionSnapshot({
    required this.mission,
    this.messages = const [],
    this.pending = const [],
    this.running = false,
    this.truncated = false,
    this.streamingText = '',
    this.forkedFrom,
    this.id,
    this.cards = const [],
    this.plan,
    this.networkWait,
    this.subagents = const [],
    this.live = const MissionLive(),
    this.intent,
    this.offers = const [],
    this.source = const {},
  });

  /// Whether this Desktop draws the whole screen in one read (cards, next
  /// steps, plan…); an older one is asked for its cards apart.
  bool get whole => id != null;

  factory MissionSnapshot.fromJson(Map<String, dynamic> json, {List<McpOffer> offers = const []}) {
    final live = json['live'] is Map ? json['live'] as Map : const {};
    final background = live['background'] is Map ? live['background'] as Map : null;
    final unique = <String, MissionMessage>{};
    for (final row in missionRows(json['messages'])) {
      final message = MissionMessage.fromJson(row);
      if (message.id.isNotEmpty) unique[message.id] = message;
    }
    final running = live['isStreaming'] == true;
    return MissionSnapshot(
      mission: Mission.fromJson(
        Map<String, dynamic>.from(
          json['conversation'] is Map ? json['conversation'] as Map : const {},
        ),
      ),
      messages: unique.values.toList(),
      pending: missionRows(
        json['pendingMessages'],
      ).map(PendingMissionMessage.fromJson).toList(),
      running: running,
      streamingText: '${live['streamingText'] ?? ''}',
      truncated: json['truncated'] == true,
      forkedFrom: MissionOrigin.fromJson(json['forkedFrom']),
      id: json['snapshotId'] is String ? json['snapshotId'] as String : null,
      cards: [for (final c in missionRows(json['cards'])) ?MissionCardState.fromJson(c)],
      plan: MissionPlan.fromJson(json['plan']),
      networkWait: MissionNetworkWait.fromJson(json['networkWait']),
      subagents: [for (final a in missionRows(json['subagents'])) ?MissionSubagent.fromJson(a)],
      live: MissionLive(
        tool: (running ? live['tool'] : background?['tool'])?.toString(),
        background: background == null ? null : '${background['text'] ?? ''}',
      ),
      intent: json['intent'] is Map ? (json['intent'] as Map)['state']?.toString() : null,
      offers: offers,
      source: json['snapshotId'] is String ? json : const {},
    );
  }

  /// This snapshot brought up to date by [json], a difference from it
  /// (`base` names it, `drop` messages left its front); null when it is not
  /// one that fits, and the whole must be read again.
  MissionSnapshot? updatedBy(Map<String, dynamic> json, {List<McpOffer> offers = const []}) {
    if (id == null || json['base'] != id) return null;
    final before = missionRows(source['messages']);
    final drop = json['drop'] is num ? (json['drop'] as num).toInt() : 0;
    if (drop < 0 || drop > before.length) return null;
    final changed = {for (final m in missionRows(json['messages'])) '${m['id']}': m};
    final messages = [
      for (final m in before.skip(drop)) changed.remove('${m['id']}') ?? m,
      ...changed.values,
    ];
    return MissionSnapshot.fromJson({
      ...source,
      ...json,
      'messages': messages,
    }, offers: offers);
  }

  /// The card [kind] number [index] of message [messageId], as Desktop stands by it.
  MissionCardState? card(String messageId, String kind, [int index = 0]) =>
      cards.where((c) => c.messageId == messageId && c.kind == kind && c.index == index).firstOrNull;
}

class MissionProcess {
  final String id, command, status;
  final int pid;
  final String? repositoryName, error;

  /// LAN/VPN addresses the running app announced (Desktop `appUrls.network`):
  /// what this phone can open in its own browser on the same Wi-Fi.
  final List<String> networkUrls;
  const MissionProcess({
    required this.id,
    required this.pid,
    required this.command,
    required this.status,
    this.repositoryName,
    this.error,
    this.networkUrls = const [],
  });
  bool get canStop => status == 'running' || status == 'stopping';

  /// The address "Open app" uses, while the process still serves it.
  String? get appUrl =>
      status == 'running' && networkUrls.isNotEmpty ? networkUrls.first : null;
  factory MissionProcess.fromJson(Map<String, dynamic> json) => MissionProcess(
    id: '${json['processId'] ?? ''}',
    pid: (json['pid'] as num?)?.toInt() ?? 0,
    command: '${json['command'] ?? 'Process'}',
    status: '${json['status'] ?? 'unknown'}',
    repositoryName: json['repositoryName']?.toString(),
    error: (json['persistenceError'] ?? json['error'])?.toString(),
    networkUrls: _httpUrls(
      json['appUrls'] is Map ? (json['appUrls'] as Map)['network'] : null,
    ),
  );
}

List<String> _httpUrls(Object? value) => [
  if (value is List)
    for (final item in value)
      if (item is String &&
          ['http', 'https'].contains(Uri.tryParse(item)?.scheme) &&
          (Uri.tryParse(item)?.host.isNotEmpty ?? false))
        item,
];


/// Desktop's timestamps: SQLite "YYYY-MM-DD HH:MM:SS" in UTC, or ISO-8601.
/// Returned in local time; null when absent or unreadable.
DateTime? parseDesktopTime(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  var text = raw.trim();
  if (RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}').hasMatch(text)) text = '${text.replaceFirst(' ', 'T')}Z';
  return DateTime.tryParse(text)?.toLocal();
}
