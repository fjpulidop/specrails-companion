import 'rpc_channel.dart';

/// One legal next step Desktop offers for an entity (an MCP v2 `state.offers`
/// entry): its label and effect are already in the app language, and [call]
/// is the exact tool call that runs it.
class McpOffer {
  final String id;
  final String label;
  final String? effect;
  final String tier;
  final bool needsConfirm;
  final String tool;
  final Map<String, dynamic> args;

  /// Arguments the person must still give (`message`…): such an offer runs
  /// from its own control (the composer), never as a bare button.
  final List<String> needs;

  /// Its permission tier is off on Desktop (Settings ▸ MCP): running it is refused.
  final bool off;
  const McpOffer({
    required this.id,
    required this.label,
    required this.tool,
    required this.args,
    this.effect,
    this.tier = 'write',
    this.needsConfirm = false,
    this.needs = const [],
    this.off = false,
  });

  /// The same call with [options] added to its `options` (a cap choice…).
  McpOffer withOptions(Map<String, dynamic> options) => _but(args: {
        ...args,
        'options': {...(args['options'] is Map ? Map<String, dynamic>.from(args['options'] as Map) : const <String, dynamic>{}), ...options},
      });

  /// The same call, asked of the computer [id] through the cloud.
  McpOffer on(String id) => _but(args: {...args, 'on': id});

  /// The same call, said with other words.
  McpOffer named(String label) => _but(label: label);

  McpOffer _but({String? label, Map<String, dynamic>? args}) => McpOffer(
        id: id,
        label: label ?? this.label,
        effect: effect,
        tier: tier,
        needsConfirm: needsConfirm,
        needs: needs,
        off: off,
        tool: tool,
        args: args ?? this.args,
      );

  /// Cannot be undone, or reaches outside this machine (a push, a pull request).
  bool get weighty => tier == 'destructive';

  static McpOffer? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final call = raw['call'] is Map ? raw['call'] as Map : const {};
    final id = raw['id'];
    if (id is! String || call['tool'] is! String) return null;
    return McpOffer(
      id: id,
      label: '${raw['label'] ?? id}',
      effect: raw['effect'] is String ? raw['effect'] as String : (raw['why'] is String ? raw['why'] as String : null),
      tier: '${raw['tier'] ?? 'write'}',
      needsConfirm: raw['needsConfirm'] == true,
      tool: call['tool'] as String,
      args: Map<String, dynamic>.from(call['args'] is Map ? call['args'] as Map : const {}),
      needs: [for (final n in (raw['needs'] is List ? raw['needs'] as List : const [])) '$n'],
      off: raw['off'] == true,
    );
  }
}

/// An action Desktop holds until the person says yes: what it will do, and the
/// token to resend with (bound to this device, single use).
class McpConfirmation {
  final String effect;
  final bool irreversible;
  final String token;
  final String tool;
  final Map<String, dynamic> resendArgs;
  final double? forecastUsd;

  /// Of what it would change, as Desktop has it now.
  final String version;

  /// The same, by its parts, for the card that draws it where it is decided.
  final Map<String, dynamic>? card;
  const McpConfirmation({
    required this.effect,
    required this.irreversible,
    required this.token,
    required this.tool,
    required this.resendArgs,
    this.forecastUsd,
    this.version = '',
    this.card,
  });
}

/// The MCP v2 envelope as the phone reads it.
class McpEnvelope {
  final bool ok;
  final String summary;
  final Map<String, dynamic> data;

  /// Whether it says how the entity stands: Desktop may leave it out of an
  /// answer when it is as it was.
  final bool hasState;
  final String? stateLabel;
  final String? stateStatus;
  final String? version;
  final List<McpOffer> offers;

  /// The offer Desktop recommends (its id), when it names one.
  final String? recommended;

  /// Why the entity waits (a Spec held on a usage limit…), in the app language.
  final String? holdReason;

  /// What kind of wait it is (`limit`, `elsewhere`: another computer has it…).
  final String? holdKind;

  /// Another computer has it, and does what is asked from here.
  final bool holdActs;
  final String? errorCode;
  final String? errorMessage;

  /// The whole `error` object (its extras: `budget`, `http`…); empty on success.
  final Map<String, dynamic> error;
  final McpConfirmation? confirmation;
  final String? cursor;
  final int? total;

  /// What it is about besides what was asked for, by what each one is (`mission`: where something goes on).
  final Map<String, String> refs;

  /// What the answer lacks and why, in English and for no screen: the cloud says it.
  final List<String> warnings;

  /// The gateway's own HTTP status when it refused the call before any tool
  /// ran (401 unpaired, 403 not allowed for this device, 0 offline); null
  /// when the tool answered.
  final int? gatewayStatus;

  /// Nobody answered this read now: it is what was answered to it before.
  final bool remembered;

  const McpEnvelope({
    required this.ok,
    this.summary = '',
    this.data = const {},
    this.hasState = false,
    this.stateLabel,
    this.stateStatus,
    this.version,
    this.offers = const [],
    this.recommended,
    this.holdReason,
    this.holdKind,
    this.holdActs = false,
    this.errorCode,
    this.errorMessage,
    this.error = const {},
    this.confirmation,
    this.cursor,
    this.total,
    this.refs = const {},
    this.warnings = const [],
    this.gatewayStatus,
    this.remembered = false,
  });

  bool get needsConfirmation => confirmation != null;

  /// Desktop's MCP permission tier for this action is off (Settings ▸ MCP):
  /// the v2 pipeline answers `unauthorized` with the tier to turn on.
  bool get tierDisabled => errorCode == 'unauthorized';

  /// What was decided changed since the phone read it: re-read and decide again.
  bool get stale => errorCode == 'stale';

  /// Desktop's own reason for a refusal (`intent_incomplete`…), when it gives one.
  String? get backendCode => error['backendCode'] is String ? error['backendCode'] as String : null;

  /// The HTTP status Desktop's own route answered with, when the failure came from one.
  int? get httpStatus {
    final http = error['http'];
    return http is Map && http['status'] is num ? (http['status'] as num).toInt() : null;
  }

  factory McpEnvelope.failure(String code, String message, {int? status}) =>
      McpEnvelope(ok: false, errorCode: code, errorMessage: message, summary: message, gatewayStatus: status);

  factory McpEnvelope.fromJson(Object? raw, {String tool = '', bool remembered = false}) {
    if (raw is! Map) return McpEnvelope.failure('bad_response', 'Desktop sent an unreadable answer.');
    final state = raw['state'] is Map ? raw['state'] as Map : const {};
    final error = raw['error'] is Map ? raw['error'] as Map : null;
    final page = raw['page'] is Map ? raw['page'] as Map : const {};
    McpConfirmation? confirmation;
    // `stale`: what was confirmed changed meanwhile. Desktop shows what it
    // would do now and asks again.
    if (error != null && const {'confirmation_required', 'stale'}.contains(error['code']) && error['confirmToken'] is String) {
      final preview = error['preview'] is Map ? error['preview'] as Map : const {};
      final resend = error['resend'] is Map ? error['resend'] as Map : const {};
      final cost = preview['cost'] is Map ? preview['cost'] as Map : const {};
      confirmation = McpConfirmation(
        effect: '${preview['effect'] ?? raw['summary'] ?? ''}',
        irreversible: preview['reversible'] == false || preview['class'] == 'irreversible',
        token: error['confirmToken'] as String,
        tool: '${resend['tool'] ?? tool}',
        resendArgs: Map<String, dynamic>.from(resend['args'] is Map ? resend['args'] as Map : const {}),
        forecastUsd: cost['forecastUsd'] is num ? (cost['forecastUsd'] as num).toDouble() : null,
        version: '${preview['version'] ?? ''}',
        card: preview['card'] is Map ? Map<String, dynamic>.from(preview['card'] as Map) : null,
      );
    }
    final data = raw['data'];
    return McpEnvelope(
      ok: raw['ok'] == true,
      summary: '${raw['summary'] ?? ''}',
      data: data is Map ? Map<String, dynamic>.from(data) : const {},
      hasState: raw['state'] is Map,
      stateLabel: state['label'] is String ? state['label'] as String : null,
      stateStatus: state['status'] is String ? state['status'] as String : null,
      version: state['version'] is String ? state['version'] as String : null,
      offers: [
        for (final o in (state['offers'] is List ? state['offers'] as List : const []))
          ?McpOffer.fromJson(o),
      ],
      recommended: state['recommended'] is String ? state['recommended'] as String : null,
      holdReason: state['hold'] is Map && (state['hold'] as Map)['reason'] is String ? (state['hold'] as Map)['reason'] as String : null,
      holdKind: state['hold'] is Map && (state['hold'] as Map)['kind'] is String ? (state['hold'] as Map)['kind'] as String : null,
      holdActs: state['hold'] is Map && (state['hold'] as Map)['acts'] == true,
      errorCode: error?['code'] is String ? error!['code'] as String : null,
      errorMessage: error?['message'] is String ? error!['message'] as String : null,
      error: error == null ? const {} : Map<String, dynamic>.from(error),
      confirmation: confirmation,
      cursor: page['cursor'] is String ? page['cursor'] as String : null,
      total: page['total'] is num ? (page['total'] as num).toInt() : null,
      refs: {if (raw['refs'] case final Map<dynamic, dynamic> refs) for (final MapEntry(:key, :value) in refs.entries) if (value is String) '$key': value},
      warnings: [if (raw['warnings'] case final List<dynamic> said) ...said.whereType<String>()],
      remembered: remembered,
    );
  }
}

/// How long an action may take on Desktop before the phone stops waiting: as
/// long as Desktop itself allows.
Duration actionTimeout(Map<String, dynamic> args) => switch (('${args['action']}', '${args['decision']}')) {
  // A workspace plan clones its repositories.
  ('card_decide', 'approve') => const Duration(minutes: 20),
  // A Spec: reading an Intent is a model's work, starting a build prepares its
  // checkout; delivering, verifying and reviewing answer "still running" and
  // are asked again.
  ('record', _) => switch (_recordOp(args)) {
    // Agreeing reads what nobody has read yet, and then starts the build.
    'check' || 'save' || 'agree' || 'agree_chain' => const Duration(minutes: 6),
    'start' || 'deliver' || 'verify' || 'review' || 'take_back' || 'undo' || 'undo_chain' => const Duration(minutes: 3),
    _ => const Duration(seconds: 90),
  },
  _ => const Duration(seconds: 90),
};

/// The `options.op` of a `specrails_specs(record)` call; null when it only reads the record.
String? _recordOp(Map<String, dynamic> args) {
  final options = args['options'];
  return options is Map && options['op'] != null ? '${options['op']}' : null;
}

/// Whether an MCP call only reads: it may be asked again on a new connection,
/// and it never holds back a check of the current one.
bool isMcpRead(Map<String, dynamic> args) {
  if (args.containsKey('confirm')) return false;
  final options = args['options'] is Map ? args['options'] as Map : const {};
  final op = args['op'] ?? options['op'];
  return switch ('${args['action']}') {
    // These read by default and change things with an `op`.
    'background' || 'continuity' => op == null || op == 'list' || op == 'logs',
    // What starts by itself at an hour, and what an agent proposes to leave for one: until they say yes, it is only what the card shows.
    'schedule' => op == null,
    'card_decide' => args['decision'] == 'approve' && '${args['cardId']}'.contains(':schedule-plan:'),
    // A card's Spec: read as it is, its state, its sketch, the project's Specs and rails, whether its delivery can be merged.
    'record' => op == null || op == 'state' || op == 'sketch' || op == 'rails' || op == 'archived_rails' || op == 'summaries' || op == 'chains' || op == 'merge_state',
    'list' || 'get' || 'search' || 'trash' || 'attachments' || 'subagents' || 'open' => true,
    'app' || 'project' || 'spend' || 'usage' || 'quota' || 'limits' || 'cost' => true,
    'models' || 'repositories' || 'code_tree' || 'code_find' || 'code_read' => true,
    _ => false,
  };
}

/// A message with its id: sent again, Desktop does not take it twice.
bool isMcpTakenOnce(Map<String, dynamic> args) => args['action'] == 'send' && args['options'] is Map && (args['options'] as Map)['queueId'] != null;

/// Calls Desktop's MCP v2 tools through the gateway (`POST /v1/mcp/:tool`).
/// Desktop runs the same pipeline an MCP client gets: offers, version guards,
/// permission tiers, confirmations and text in [language].
class McpClient {
  final RpcChannel _rpc;
  final String Function() language;

  /// It answers from the cloud: what a computer has to do goes to it and comes back.
  final bool fromCloud;
  McpClient(this._rpc, {required this.language, this.fromCloud = false});

  /// How long the cloud waits for a computer to take something, before it says that nobody was there.
  static const _trip = Duration(seconds: 80);

  /// [timeout]: how long the phone waits for the answer (a screen's read
  /// gives up sooner than an action that may run a while).
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    final r = await _rpc.request(
      'POST',
      '/v1/mcp/${Uri.encodeComponent(tool)}',
      body: {...args, 'lang': language()},
      timeout: fromCloud ? timeout + _trip : timeout,
      mutation: !isMcpRead(args),
      isTakenOnce: isMcpTakenOnce(args),
    );
    return _envelope(r, tool);
  }

  McpEnvelope _envelope(RpcResult r, String tool) {
    if (r.status == 0 || r.status == 408) return McpEnvelope.failure('offline', 'Desktop is unreachable. Retry when connected.', status: r.status);
    if (r.ok || (r.json is Map && (r.json as Map)['v'] == 2)) return McpEnvelope.fromJson(r.json, tool: tool, remembered: r.remembered);
    final m = r.map;
    final code = '${m['error'] ?? 'http_${r.status}'}';
    return McpEnvelope.failure(code, '${m['detail'] ?? code}', status: r.status);
  }

  /// A read for a screen: as [call], replayed from the offline cache when
  /// Desktop is unreachable (the screen keeps its last-synced data).
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) async {
    final path = '/v1/mcp/${Uri.encodeComponent(tool)}';
    final r = await _rpc.postRead(path, {...args, 'lang': language()});
    return _envelope(r, tool);
  }

  /// Runs [offer] as Desktop proposed it, with [extra] arguments (a note).
  Future<McpEnvelope> run(McpOffer offer, {Map<String, dynamic> extra = const {}}) =>
      call(offer.tool, {...offer.args, ...extra}, timeout: actionTimeout(offer.args));

  /// Resends a held call after the person said yes.
  Future<McpEnvelope> confirm(McpConfirmation confirmation) =>
      call(confirmation.tool, {...confirmation.resendArgs, 'confirm': confirmation.token}, timeout: actionTimeout(confirmation.resendArgs));
}
