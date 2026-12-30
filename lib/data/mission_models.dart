import 'mcp_client.dart' show McpOffer;

/// Additive mobile protocol v2. Unknown/missing fields stay unavailable rather
/// than implying control or success on an older Desktop.
class MobileCapabilities {
  final int version;
  final bool missions, control, processes, repositories;
  final String? reason;

  /// MCP v2 tool → actions Desktop runs for this phone (`POST /v1/mcp/:tool`).
  final Map<String, Set<String>> mcp;

  /// The copy of the cloud answers, not a computer at hand.
  final bool fromCloud;

  /// The changes of a Spec (`record` operations) this source runs, when it says them.
  final Set<String>? specOps;

  /// What the cloud can carry to a computer from here, by kind of order. A paired Desktop is asked directly.
  final Set<String> orders;

  /// The cloud takes what is done here to the computer that has it, which answers as one connected directly does.
  final bool calls;
  const MobileCapabilities({
    this.version = 1,
    this.missions = false,
    this.control = false,
    this.processes = false,
    this.repositories = false,
    this.reason,
    this.mcp = const {},
    this.fromCloud = false,
    this.specOps,
    this.orders = const {},
    this.calls = false,
  });

  /// Whether this Desktop lets the phone run `tool(action)` through MCP.
  bool canMcp(String tool, String action) => mcp[tool]?.contains(action) ?? false;

  /// Whether what is on screen may offer `tool(action)`. A paired Desktop is
  /// asked and answers for itself; the cloud's copy only has what it names.
  bool offers(String tool, String action) => !fromCloud || canMcp(tool, action);

  /// Whether [op] of a Spec can be done from here. A paired Desktop does them
  /// all and does not list them; the cloud does only the ones it names, or all
  /// of them when a computer does what is asked from here ([calls]).
  bool canSpec(String op) => calls || (specOps?.contains(op) ?? !fromCloud);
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
      fromCloud: features['source'] == 'cloud',
      specOps: features['specOps'] is List ? {for (final op in features['specOps'] as List) '$op'} : null,
      orders: features['source'] == 'cloud' && features['orders'] is List ? {for (final kind in features['orders'] as List) if (kind is String) kind} : const {},
      calls: features['source'] == 'cloud' && features['calls'] == true,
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

/// A window's fill as the usage view reports it: the main agent's, or a
/// running sub-agent's own. `level` is Desktop's: normal, warning (75%),
/// danger (90%) or unknown.
class UsageContext {
  final int? used, window;
  final double? percent;
  final String level;
  final bool compacted;
  const UsageContext({this.used, this.window, this.percent, this.level = 'unknown', this.compacted = false});
  static UsageContext? fromJson(Object? json) {
    if (json is! Map) return null;
    int? n(Object? v) => v is num ? v.round() : null;
    return UsageContext(
      used: n(json['usedTokens']),
      window: n(json['windowTokens']),
      percent: json['percent'] is num ? (json['percent'] as num).toDouble() : null,
      level: json['level'] is String ? json['level'] as String : 'unknown',
      compacted: json['compacted'] == true,
    );
  }

  bool get known => used != null && window != null && percent != null;
  bool get high => level == 'warning' || level == 'danger';
}

/// The header's usage pill, as Desktop sends it with the mission (`usage`):
/// what the agents processed or cost, who did it, and the main agent's memory.
class MissionUsageSummary {
  /// `cost` when a provider bills per token, else `tokens`.
  final String headline;
  final int? processedTokens;
  final double? costUsd;
  final bool costEstimated;

  /// Every provider that worked runs on a plan (its name when known).
  final bool onPlan;
  final String? plan;

  /// Share of the work per kind of agent (`main`, `subagent`, `unitemized`…).
  final Map<String, double> shares;
  final UsageContext? context;

  /// Whose conversation [context] measures: the id of that agent in the sheet's
  /// list, and its kind (`main`, `intent`). Null on a Desktop that does not say.
  final String? contextAgent, contextRole;
  final int subagents, running;
  const MissionUsageSummary({
    this.headline = 'tokens',
    this.processedTokens,
    this.costUsd,
    this.costEstimated = false,
    this.onPlan = false,
    this.plan,
    this.shares = const {},
    this.context,
    this.contextAgent,
    this.contextRole,
    this.subagents = 0,
    this.running = 0,
  });
  static MissionUsageSummary? fromJson(Object? json) {
    if (json is! Map) return null;
    final counts = json['counts'] is Map ? json['counts'] as Map : const {};
    final shares = json['shares'] is Map ? json['shares'] as Map : const {};
    return MissionUsageSummary(
      headline: json['headline'] == 'cost' ? 'cost' : 'tokens',
      processedTokens: json['processedTokens'] is num ? (json['processedTokens'] as num).round() : null,
      costUsd: json['costUsd'] is num ? (json['costUsd'] as num).toDouble() : null,
      costEstimated: json['costEstimated'] == true,
      onPlan: json.containsKey('plan'),
      plan: json['plan'] is String ? json['plan'] as String : null,
      shares: {for (final e in shares.entries) if (e.value is num && (e.value as num) > 0) '${e.key}': (e.value as num).toDouble()},
      context: UsageContext.fromJson(json['context']),
      contextRole: json['contextRole'] is String ? json['contextRole'] as String : null,
      subagents: counts['subagents'] is num ? (counts['subagents'] as num).toInt() : 0,
      running: counts['running'] is num ? (counts['running'] as num).toInt() : 0,
    );
  }

  /// Something to show: work done, or the main agent's window.
  bool get shown => (processedTokens ?? 0) > 0 || (costUsd ?? 0) > 0 || context != null;
}

/// One agent of the usage sheet (`specrails_missions(usage)`): the main agent,
/// an Intent's, a sub-agent (native or delegated), the folded others or what
/// the provider never itemized.
class AgentUsage {
  final String id, role, state;
  final String? description, provider, model, step;

  /// The Intent it belongs to (`intent:<project>/<id>`); null for the mission's own agents.
  final String? intent;
  final int? processedTokens, input, cacheRead, cacheWrite, output, count;
  final String itemized;
  final double? usd;
  final bool estimated;
  final UsageContext? context;
  const AgentUsage({
    required this.id,
    required this.role,
    this.state = 'done',
    this.description,
    this.provider,
    this.model,
    this.step,
    this.intent,
    this.processedTokens,
    this.input,
    this.cacheRead,
    this.cacheWrite,
    this.output,
    this.count,
    this.itemized = 'none',
    this.usd,
    this.estimated = false,
    this.context,
  });
  factory AgentUsage.fromJson(Map<String, dynamic> json) {
    final tokens = json['tokens'] is Map ? json['tokens'] as Map : const {};
    int? n(Object? v) => v is num ? v.round() : null;
    return AgentUsage(
      id: '${json['id'] ?? ''}',
      role: '${json['role'] ?? 'subagent'}',
      state: '${json['state'] ?? 'done'}',
      description: json['description']?.toString(),
      provider: json['provider']?.toString(),
      model: json['model']?.toString(),
      step: json['step']?.toString(),
      intent: json['intent']?.toString(),
      processedTokens: n(json['processedTokens']),
      input: n(tokens['input']),
      cacheRead: n(tokens['cacheRead']),
      cacheWrite: n(tokens['cacheWrite']),
      output: n(tokens['output']),
      count: n(json['count']),
      itemized: '${json['itemized'] ?? 'none'}',
      usd: json['usd'] is num ? (json['usd'] as num).toDouble() : null,
      estimated: json['estimated'] == true,
      context: UsageContext.fromJson(json['context']),
    );
  }

  bool get live => state == 'running' || state == 'background';
}

/// The usage sheet: totals, every agent listed and what the view could not cover.
class MissionUsageDetail {
  final MissionUsageSummary summary;
  final int? allTokens, input, cacheRead, cacheWrite, output;
  final List<AgentUsage> agents;
  final List<String> notes;
  const MissionUsageDetail({required this.summary, this.allTokens, this.input, this.cacheRead, this.cacheWrite, this.output, this.agents = const [], this.notes = const []});
  factory MissionUsageDetail.fromJson(Map<String, dynamic> json) {
    final totals = json['totals'] is Map ? json['totals'] as Map : const {};
    final tokens = totals['tokens'] is Map ? totals['tokens'] as Map : const {};
    final billing = missionRows(json['billing']);
    final onPlan = billing.isNotEmpty && billing.every((b) => b['billing'] == 'plan');
    int? n(Object? v) => v is num ? v.round() : null;
    final agents = missionRows(json['agents']).map(AgentUsage.fromJson).toList();
    final processed = n(totals['processedTokens']) ?? 0;
    final shares = <String, double>{};
    if (processed > 0) {
      for (final a in agents) {
        if ((a.processedTokens ?? 0) > 0) shares[a.role] = (shares[a.role] ?? 0) + a.processedTokens! / processed;
      }
    }
    final counts = json['counts'] is Map ? json['counts'] as Map : const {};
    final coverage = json['coverage'] is Map ? json['coverage'] as Map : const {};
    return MissionUsageDetail(
      summary: MissionUsageSummary(
        headline: json['headline'] == 'cost' ? 'cost' : 'tokens',
        processedTokens: n(totals['processedTokens']),
        costUsd: totals['costUsd'] is num ? (totals['costUsd'] as num).toDouble() : null,
        costEstimated: totals['costEstimated'] == true,
        onPlan: onPlan,
        plan: onPlan ? billing.map((b) => b['plan']).whereType<String>().firstOrNull : null,
        shares: shares,
        context: UsageContext.fromJson(json['mainContext']),
        contextAgent: json['mainContextAgent'] is String ? json['mainContextAgent'] as String : null,
        contextRole: json['mainContextAgent'] is String ? agents.where((a) => a.id == json['mainContextAgent']).firstOrNull?.role : null,
        subagents: counts['subagents'] is num ? (counts['subagents'] as num).toInt() : 0,
        running: counts['running'] is num ? (counts['running'] as num).toInt() : 0,
      ),
      allTokens: n(totals['allTokens']),
      input: n(tokens['input']),
      cacheRead: n(tokens['cacheRead']),
      cacheWrite: n(tokens['cacheWrite']),
      output: n(tokens['output']),
      agents: agents,
      notes: [for (final note in (coverage['notes'] is List ? coverage['notes'] as List : const [])) '$note'],
    );
  }
}

/// Another of the person's computers has the mission: here it is only read.
class MissionElsewhere {
  /// Its name; empty when nobody knows it any more.
  final String computer;

  /// Its id in the cloud; null from a Desktop that does not say it.
  final String? id;

  /// Since when its agent works there; null when it does not, or that computer is not being seen.
  final DateTime? workingSince;

  /// It is on its way to the computer the phone is talking to, which is then the one named.
  final bool coming;
  const MissionElsewhere(this.computer, {this.id, this.workingSince, this.coming = false});
  static MissionElsewhere? fromJson(Object? json) {
    if (json is! Map || json['name'] is! String) return null;
    return MissionElsewhere(json['name'] as String, id: json['computerId'] is String ? json['computerId'] as String : null, workingSince: DateTime.tryParse('${json['workingSince'] ?? ''}'), coming: json['coming'] == true);
  }
}

class Mission {
  final String id, title;
  /// Absent until Desktop has assigned an engine. Model pickers default to Claude.
  final String? activeProvider;
  String get provider => activeProvider ?? 'claude';
  /// Model and reasoning effort; null = the provider's default.
  final String? model, effort, updatedAt;
  final bool running;
  final ContextUsage? context;
  final MissionElsewhere? elsewhere;
  const Mission({
    required this.id,
    required this.title,
    String? provider,
    this.model,
    this.effort,
    this.context,
    this.updatedAt,
    this.running = false,
    this.elsewhere,
  }) : activeProvider = provider;
  factory Mission.fromJson(Map<String, dynamic> json) => Mission(
    id: '${json['id'] ?? ''}',
    title: json['title']?.toString() ?? 'New mission',
    provider: json['provider']?.toString().trim(),
    model: json['model']?.toString(),
    effort: json['reasoning_effort'] is String && (json['reasoning_effort'] as String).isNotEmpty ? json['reasoning_effort'] as String : null,
    updatedAt: json['updated_at']?.toString(),
    running: json['isStreaming'] == true,
    context: ContextUsage.fromJson(json['contextUsage']),
    elsewhere: MissionElsewhere.fromJson(json['elsewhere']),
  );
}

/// A file a mission message carries (an image the agent made, a photo sent
/// from the phone). Desktop lists it without its stored path.
class MissionAttachment {
  final String id, name, mimeType;
  final int size;

  /// The path that the text of its message says it by, if it is shown there.
  final String? writtenAs;
  const MissionAttachment({required this.id, required this.name, required this.mimeType, this.size = 0, this.writtenAs});
  factory MissionAttachment.fromJson(Map<String, dynamic> json) => MissionAttachment(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    mimeType: '${json['mimeType'] ?? ''}',
    size: json['size'] is num ? (json['size'] as num).toInt() : 0,
    writtenAs: json['writtenAs'] is String ? json['writtenAs'] as String : null,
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

  /// A user turn Desktop wrote, not the person, and what it is about: `opening`
  /// (the Intent's first turn), `build` (a build starts), `checks` (those of its
  /// pull request failed)… (`automaticTurnLabel` has them all.)
  final String? automatic;

  /// When it was written (local time); null when Desktop did not say.
  final DateTime? at;

  /// The turn it is of. A Desktop that does not tell a turn apart keeps all of
  /// it in one message.
  final String? turnId;

  /// What it was while it waited for its turn, when the person sent it.
  final String? queueId;

  /// The calls the agent made between two things it said (`turn-work`).
  final TurnWork? work;

  /// How a turn that did not end by itself ended (`turn-end`).
  final TurnEnd? end;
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
    this.turnId,
    this.queueId,
    this.work,
    this.end,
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
    turnId: _turnIdOf(json),
    queueId: json['queue_id']?.toString(),
    work: TurnWork.fromJson(json['card']),
    end: TurnEnd.fromJson(json['card']),
    card: json['card'] is Map
        ? Map<String, dynamic>.from(json['card'] as Map)
        : null,
  );

  /// The same message with [content]: what was heard of it word by word.
  MissionMessage saying(String content) => _with(content: content);

  /// The same message, that has reached the agent (`received`) or been read by it (`read`).
  MissionMessage reached(String receipt) => _with(receipt: receipt);

  MissionMessage _with({String? content, String? receipt}) => MissionMessage(
    id: id,
    role: role,
    content: content ?? this.content,
    receipt: receipt ?? this.receipt,
    status: status,
    card: card,
    intents: intents,
    attachments: attachments,
    at: at,
    automatic: automatic,
    turnId: turnId,
    queueId: queueId,
    work: work,
    end: end,
  );

  static String? _turnIdOf(Map<String, dynamic> json) {
    final turn = json['core_turn_id'] ?? (json['card'] is Map ? (json['card'] as Map)['turnId'] : null);
    return turn is String && turn.isNotEmpty ? turn : null;
  }
}

/// One kind of work and how much of it: `read` 4, `edit` 2 with its lines.
typedef WorkDone = ({String kind, int n, int added, int removed});

/// The calls that followed one another between two things the agent said, and
/// what they did. Never which command, path or output: Desktop keeps those.
class TurnWork {
  final DateTime? startedAt, endedAt;
  final int calls, running, failed, asked;

  /// What is over, each kind in the order it was first done.
  final List<WorkDone> did;
  const TurnWork({this.startedAt, this.endedAt, this.calls = 0, this.running = 0, this.failed = 0, this.asked = 0, this.did = const []});

  static TurnWork? fromJson(Object? json) {
    if (json is! Map || json['kind'] != 'turn-work') return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    return TurnWork(
      startedAt: parseDesktopTime(json['startedAt']),
      endedAt: parseDesktopTime(json['endedAt']),
      calls: n(json['calls']),
      running: n(json['running']),
      failed: n(json['failed']),
      asked: n(json['asked']),
      did: [
        for (final one in missionRows(json['did']))
          if (n(one['n']) > 0) (kind: '${one['do'] ?? 'tool'}', n: n(one['n']), added: n(one['added']), removed: n(one['removed'])),
      ],
    );
  }

  /// Calls begin and end, and neither is undone: what tells more is the later of two.
  int get _told => calls + (calls - running) + (endedAt == null ? 0 : 1);
  bool isLaterThan(TurnWork other) => _told > other._told;
}

/// How a turn ended when it did not by itself: the person stopped it,
/// Specrails was closed, its provider failed…
class TurnEnd {
  /// `stopped`, `interrupted` or `failed`.
  final String status;

  /// `stopped`, `closed`, `not_started`, `limit`… (`turnEndWords` has them all); `other` when Desktop does not know why.
  final String code;
  final String? provider;

  /// The provider's own words.
  final String? detail;
  final DateTime? startedAt, endedAt;
  const TurnEnd({required this.status, required this.code, this.provider, this.detail, this.startedAt, this.endedAt});

  static TurnEnd? fromJson(Object? json) {
    if (json is! Map || json['kind'] != 'turn-end') return null;
    String? words(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    return TurnEnd(
      status: words(json['status']) ?? 'failed',
      code: words(json['code']) ?? 'other',
      provider: words(json['provider']),
      detail: words(json['detail']),
      startedAt: parseDesktopTime(json['startedAt']),
      endedAt: parseDesktopTime(json['endedAt']),
    );
  }

  bool get failed => status == 'failed';
  Duration? get lasted => startedAt == null || endedAt == null ? null : endedAt!.difference(startedAt!);
}

class PendingMissionMessage {
  final String id, text, mode;
  final bool truncated;

  /// It is Specrails who says it to the agent, and what it is about: as [MissionMessage.automatic].
  final String? automatic;
  const PendingMissionMessage({
    required this.id,
    required this.text,
    this.mode = 'queue',
    this.truncated = false,
    this.automatic,
  });
  factory PendingMissionMessage.fromJson(Map<String, dynamic> json) =>
      PendingMissionMessage(
        id: '${json['queueId'] ?? ''}',
        text: '${json['text'] ?? ''}',
        mode: '${json['deliveryMode'] ?? 'queue'}',
        truncated: json['textTruncated'] == true,
        automatic: json['automatic'] is String && (json['automatic'] as String).isNotEmpty ? json['automatic'] as String : null,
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

  /// A command of the agent's own shell, left running: Desktop tells it among the agents.
  bool get isCommand => type == 'shell';
}

/// A call that runs: its tool (the provider's own name) and since when, by the
/// computer's clock and, if this phone heard it begin, by its own.
class MissionCall {
  final String tool;

  /// What it does (`read`, `run`…); null from a Desktop that does not say it.
  final String? kind;
  final DateTime? startedAt, heardAt;
  const MissionCall(this.tool, {this.kind, this.startedAt, this.heardAt});

  static MissionCall? fromJson(Object? json, {DateTime? heardAt}) =>
      json is! Map || json['tool'] is! String ? null : MissionCall(json['tool'] as String, kind: json['do'] as String?, startedAt: parseDesktopTime(json['startedAt']), heardAt: heardAt);

  DateTime? get since => heardAt ?? startedAt;
  bool isTheSame(MissionCall? other) => other != null && other.tool == tool && other.startedAt == startedAt;
}

/// What a turn has open: something it is saying, or calls it is making. Its id
/// is the one its message will have.
class MissionPiece {
  final String id;
  final DateTime? startedAt;

  /// The words so far; null for calls.
  final String? text;
  final TurnWork? work;

  /// The call that runs now, the newest.
  final MissionCall? now;
  const MissionPiece({required this.id, this.startedAt, this.text, this.work, this.now});

  static MissionPiece? fromJson(Object? json, String text) {
    if (json is! Map || json['id'] is! String) return null;
    final work = TurnWork.fromJson(json['work']);
    return MissionPiece(id: json['id'] as String, startedAt: parseDesktopTime(json['startedAt']), text: work == null ? text : null, work: work, now: MissionCall.fromJson(json['now']));
  }
}

/// A turn under way.
class MissionTurn {
  final String id;

  /// The person's message began it, and not the agent on its own (its sub-agents finished).
  final bool mine;
  final DateTime? startedAt;
  final MissionPiece? piece;

  /// The provider lost its connection and tries again.
  final bool isRetrying;
  const MissionTurn({required this.id, this.mine = true, this.startedAt, this.piece, this.isRetrying = false});

  static MissionTurn? fromJson(Object? json, String text) => json is! Map || json['id'] is! String
      ? null
      : MissionTurn(id: json['id'] as String, mine: json['origin'] == null || json['origin'] == 'user', startedAt: parseDesktopTime(json['startedAt']), piece: MissionPiece.fromJson(json['piece'], text), isRetrying: json['isRetrying'] == true);
}

/// What the agent is doing as the snapshot was read.
class MissionLive {
  /// The tool the running turn called last (the provider's own name).
  final String? tool;

  /// A turn the agent started on its own (its sub-agents finished): its words
  /// so far; null when none runs.
  final String? background;

  /// When what runs began.
  final DateTime? startedAt;

  /// This Desktop tells apart what the agent says and does along a turn. An
  /// older one gives the words of the whole turn, without saying where they go.
  final bool inPieces;

  /// The turns under way, on such a Desktop: the person's and the agent's own.
  final List<MissionTurn> turns;

  /// What is being said is longer than what a read tells.
  final bool cut;
  const MissionLive({this.tool, this.background, this.startedAt, this.inPieces = false, this.turns = const [], this.cut = false});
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

  /// Desktop's own next steps for the mission, in the app language.
  final List<McpOffer> offers;

  /// The header's usage pill (a Desktop with consumption by agent); null otherwise.
  final MissionUsageSummary? usage;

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
    this.offers = const [],
    this.usage,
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
        startedAt: parseDesktopTime(running ? live['startedAt'] : background?['startedAt']),
        inPieces: live.containsKey('turn'),
        cut: live['textTruncated'] == true,
        turns: [
          ?MissionTurn.fromJson(live['turn'], '${live['streamingText'] ?? ''}'),
          ?MissionTurn.fromJson(background?['turn'], '${background?['text'] ?? ''}'),
        ],
      ),
      offers: offers,
      usage: MissionUsageSummary.fromJson(json['usage']),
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

  /// The same with the plan of work that came in the news.
  MissionSnapshot withPlan(Object? plan) => updatedBy({'base': id, 'plan': plan}, offers: offers) ?? this;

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
