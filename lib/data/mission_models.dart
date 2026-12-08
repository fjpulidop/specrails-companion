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
  /// turn), `automatic` (Back to Intent) or `briefing` (a run failed).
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

class MissionSnapshot {
  final Mission mission;

  /// A branch: the mission it came from (null otherwise).
  final MissionOrigin? forkedFrom;
  final List<MissionMessage> messages;
  final List<PendingMissionMessage> pending;
  final bool running, truncated;
  final String streamingText;
  const MissionSnapshot({
    required this.mission,
    this.messages = const [],
    this.pending = const [],
    this.running = false,
    this.truncated = false,
    this.streamingText = '',
    this.forkedFrom,
  });
  factory MissionSnapshot.fromJson(Map<String, dynamic> json) {
    final live = json['live'] is Map ? json['live'] as Map : const {};
    final unique = <String, MissionMessage>{};
    for (final row in missionRows(json['messages'])) {
      final message = MissionMessage.fromJson(row);
      if (message.id.isNotEmpty) unique[message.id] = message;
    }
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
      running: live['isStreaming'] == true,
      streamingText: '${live['streamingText'] ?? ''}',
      truncated: json['truncated'] == true,
      forkedFrom: MissionOrigin.fromJson(json['forkedFrom']),
    );
  }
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
