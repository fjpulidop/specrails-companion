import 'mcp_client.dart';
import 'spec_models.dart';

/// The Spec of a card through Desktop's `specrails_specs(record)`: the same
/// action the Desktop window and any MCP client use, so the phone can do
/// nothing with a Spec that they cannot. Reads replay their last answer while
/// Desktop is unreachable; every change answers with Desktop's own envelope.
class SpecRepository {
  final McpClient _mcp;
  const SpecRepository(this._mcp);

  static const tool = 'specrails_specs';

  Map<String, dynamic> _args(String pid, {int? id, String? op, Map<String, Object?> options = const {}, Map<String, Object?>? patch}) => {
    'action': 'record',
    'project': pid,
    'ref': ?(id == null ? null : '$id'),
    if (op != null || options.isNotEmpty) 'options': {'op': ?op, ...options},
    'patch': ?patch,
  };

  void _ensureOk(McpEnvelope env, String what) {
    if (!env.ok) throw Exception('Failed to load $what (${env.errorCode ?? env.errorMessage ?? 'error'})');
  }

  static List<Map<String, dynamic>> _rows(Object? raw) => [for (final e in (raw is List ? raw : const [])) if (e is Map) Map<String, dynamic>.from(e)];

  // ─── Reads ──────────────────────────────────────────────────────────────

  /// One summary per Spec of the project that has a record, by spec id.
  Future<Map<int, SpecSummary>> summaries(String pid) async {
    final env = await _mcp.read(tool, _args(pid, op: 'summaries'));
    _ensureOk(env, 'specs');
    return {for (final row in _rows(env.data['records'])) (row['id'] as num?)?.toInt() ?? 0: SpecSummary.fromJson(row)};
  }

  /// The Spec a mission is defining, has saved or is building, with the other Intents that it is defining; null when it has none.
  Future<SpecSummary?> ofMission(String pid, String missionId) async {
    final env = await _mcp.read(tool, _args(pid, op: 'summaries', options: {'conversation': missionId}));
    _ensureOk(env, 'spec');
    final rows = _rows(env.data['records']);
    return rows.isEmpty ? null : SpecSummary.fromJson({...rows.first, 'beside': rows.skip(1).toList()});
  }

  /// Everything the panel shows of one Spec.
  Future<SpecStanding> standing(String pid, int id) async {
    final env = await _mcp.read(tool, _args(pid, id: id, op: 'state'));
    _ensureOk(env, 'spec');
    return SpecStanding.fromJson(env.data, elsewhere: env.holdKind == 'elsewhere' && !env.holdActs ? env.holdReason : null, at: env.holdKind == 'elsewhere' ? env.holdReason : null, remembered: env.remembered);
  }

  /// The Specs of the project that are built with nobody present.
  Future<SpecRails> rails(String pid) async {
    final env = await _mcp.read(tool, _args(pid, op: 'rails'));
    _ensureOk(env, 'rails');
    return SpecRails(rails: _rows(env.data['rails']).map(RailRow.fromJson).toList(), capacity: (env.data['capacity'] as num?)?.toInt());
  }

  /// What is over on the rails, the newest first. Null: a Desktop from before it kept them.
  Future<List<ArchivedRail>?> archivedRails(String pid) async {
    final env = await _mcp.read(tool, _args(pid, op: 'archived_rails'));
    if (!env.ok && env.errorCode == 'invalid_input') return null;
    _ensureOk(env, 'archived rails');
    return [for (final row in _rows(env.data['archived'])) ArchivedRail.fromJson(row)].where((rail) => rail.members.isNotEmpty).toList();
  }

  /// Every chain of the project: several Specs in order, launched at once.
  /// A Desktop from before chains answers none.
  Future<List<SpecChain>> chains(String pid) async {
    final env = await _mcp.read(tool, _args(pid, op: 'chains'));
    if (!env.ok && env.errorCode == 'invalid_input') return const [];
    _ensureOk(env, 'chains');
    return [for (final row in _rows(env.data['chains'])) SpecChain.fromJson(row, remembered: env.remembered)];
  }

  /// The rules every Spec of the project starts with.
  Future<SpecRules> projectRules(String pid) async {
    final env = await _mcp.read(tool, _args(pid));
    _ensureOk(env, 'rules');
    return SpecRules.fromJson(env.data['rules']);
  }

  // ─── What the person changes ────────────────────────────────────────────

  Future<McpEnvelope> _change(String pid, int? id, String op, {Map<String, Object?> options = const {}, Map<String, Object?>? patch}) {
    final args = _args(pid, id: id, op: op, options: options, patch: patch);
    return _mcp.call(tool, args, timeout: actionTimeout(args));
  }

  /// Corrects the texts of an Intent: only what [patch] names changes (its
  /// title, problem, outcome, constraints, what is out of scope). Criteria
  /// and open questions change one at a time, through [item].
  Future<McpEnvelope> edit(String pid, int id, Map<String, Object?> patch) => _change(pid, id, 'edit', patch: patch);

  /// Changes one part of an Intent and nothing else: a criterion by its id
  /// ([text], [judgement], or [remove]), a new criterion ([text] alone), or an
  /// open question by its position ([answer], or [delegated]). The phone reads
  /// every text with the computer's paths taken out, so it never sends back a
  /// text the person did not write here.
  ///
  /// [shown]: how the criterion will be shown to be met; empty takes it out. [answers]: what
  /// the reader marked, by its ids, that the criterion written settles.
  Future<McpEnvelope> item(String pid, int id, {String? criterion, String? text, bool? judgement, String? shown, bool remove = false, int? question, String? answer, bool delegated = false, List<String> answers = const []}) => _change(pid, id, 'item', options: {
    'criterion': ?criterion,
    'text': ?text,
    if (judgement != null) 'kind': judgement ? 'judgement' : 'checkable',
    'shown': ?shown,
    if (remove) 'remove': true,
    'question': ?question,
    'answer': ?answer,
    if (delegated) 'delegated': true,
    if (answers.isNotEmpty) 'answers': answers,
  });

  /// Settles a question of the Intent: one of the answers it offers, by its
  /// place ([option]), a written one ([answer]) or left to the agent
  /// ([delegated]); with none of them it is open again. An option also writes
  /// the criteria it carries. [asked] and [chosen]: the question and that
  /// option as the phone has them, so that an answer never lands on another.
  Future<McpEnvelope> settle(String pid, int id, int question, {String? asked, int? option, String? chosen, String? answer, bool delegated = false}) => _change(pid, id, 'item', options: {
    'question': question,
    // With a path taken out it is not what Desktop has, and would be refused.
    if (asked != null && !holdsRedaction(asked)) 'asked': asked,
    'option': ?option,
    if (chosen != null && !holdsRedaction(chosen)) 'chosen': chosen,
    'answer': ?answer,
    if (delegated) 'delegated': true,
    if (option == null && answer == null && !delegated) 'open': true,
  });

  /// Turns over a decision the agent took: the other way it offers, or the one
  /// the person writes ([instead]). [back]: as the agent had it.
  Future<McpEnvelope> turn(String pid, int id, String decision, {String? instead, bool back = false}) =>
      _change(pid, id, 'item', options: {'decision': decision, if (back) 'back': true else if (instead != null) 'instead': instead else 'turn': true});

  /// Whether it goes the lighter way of a small change.
  Future<McpEnvelope> small(String pid, int id, bool small) => _change(pid, id, 'item', options: {'small': small});

  /// Leaves to the agent that defines the Intent something the reader marked, or something the person wrote.
  Future<McpEnvelope> askAgent(String pid, int id, {String? mark, String? text}) => _change(pid, id, 'ask_agent', options: {'mark': ?mark, 'text': ?text});

  /// Has the agent of its mission define what comes after it too, as the next
  /// steps of a plan. Desktop says it there in their words, and answers at once.
  Future<McpEnvelope> defineLater(String pid, int id) => _change(pid, id, 'define_later');

  /// The person's one yes to an Intent: the recommended answers they did not
  /// touch are taken, its criteria accepted, and it is saved; then it is built
  /// with them (`live`), on a rail (`alone`), or left there (`save`). [seen]:
  /// the version they had in front. [press]: the name of that press, the same
  /// each time it is sent, so that it is never two. [decided]: they were shown
  /// what had to be decided before it starts.
  Future<McpEnvelope> agree(String pid, int id, {required String then, required String seen, required String press, bool decided = false}) async =>
      _sayYes(await _change(pid, id, 'agree', options: {'then': then, 'seen': seen, 'press': press, if (decided) 'decided': true}), seen);

  /// The same yes for a whole plan: all its Intents are saved and, with `alone`, built in their order.
  Future<McpEnvelope> agreeChain(String pid, String chainId, {required String then, required String seen, required String press, bool decided = false}) async =>
      _sayYes(await _change(pid, null, 'agree_chain', options: {'chain': chainId, 'then': then, 'seen': seen, 'press': press, if (decided) 'decided': true}), seen);

  /// Desktop asks once more before anything that spends. The press on the very
  /// Intent it asks about was that yes, so the phone gives it, once; if it asks
  /// about another version, the person looks at that one first.
  Future<McpEnvelope> _sayYes(McpEnvelope env, String seen) async {
    final asked = env.confirmation;
    if (asked == null) return env;
    if (RegExp(r'^[0-9a-f]{16}$').hasMatch(asked.version) && asked.version != seen) return McpEnvelope.failure('changed-since', '');
    final answer = await _mcp.confirm(asked);
    return answer.confirmation == null ? answer : McpEnvelope.failure('changed-since', '');
  }

  /// Takes the yes back while nothing has been built: an Intent again. [waiting]:
  /// only one that Desktop still holds until it is read; what has gone on stays as it is.
  Future<McpEnvelope> undo(String pid, int id, {bool waiting = false}) => _change(pid, id, 'undo', options: {if (waiting) 'waiting': true});

  /// The same for a whole plan: every step of it, or none.
  Future<McpEnvelope> undoChain(String pid, String chainId, {bool waiting = false}) => _change(pid, null, 'undo_chain', options: {'chain': chainId, if (waiting) 'waiting': true});

  /// Has all that is left settled for the person, up to the save. Desktop
  /// answers at once and goes on with it.
  Future<McpEnvelope> autoCheck(String pid, int id) => _change(pid, id, 'auto_check');
  Future<McpEnvelope> stopAutoCheck(String pid, int id) => _change(pid, id, 'stop_auto_check');

  /// The same for every Intent of a plan, one after another.
  Future<McpEnvelope> autoCheckChain(String pid, String chainId) => _change(pid, null, 'auto_check_chain', options: {'chain': chainId});
  Future<McpEnvelope> stopAutoCheckChain(String pid, String chainId) => _change(pid, null, 'stop_auto_check_chain', options: {'chain': chainId});

  /// The page the agent drew to agree on how it will look; null when Desktop has none.
  Future<String?> sketch(String pid, int id) async {
    final env = await _mcp.read(tool, _args(pid, id: id, op: 'sketch'));
    return env.ok && env.data['html'] is String ? env.data['html'] as String : null;
  }

  /// Accepts the agent's wording of [criteria] (all of them when null).
  Future<McpEnvelope> accept(String pid, int id, {List<String>? criteria}) => _change(pid, id, 'accept', options: {'criteria': ?criteria});

  /// "It is fine as it is": the reader's mark stays written and no longer blocks.
  Future<McpEnvelope> dismiss(String pid, int id, String mark) => _change(pid, id, 'dismiss', options: {'mark': mark});

  /// A question the reader asked: the person's [answer], or left to the agent ([delegated]). It becomes one
  /// of the Intent's open questions, settled.
  Future<McpEnvelope> answerMark(String pid, int id, String mark, {String? answer, bool delegated = false}) =>
      _change(pid, id, 'answer_mark', options: {'mark': mark, if (delegated) 'delegated': true else 'answer': answer});

  /// Has a fresh reader, who sees only the Intent, read what changed.
  Future<McpEnvelope> check(String pid, int id) => _change(pid, id, 'check');

  /// The Intent becomes a Spec (whatever was not read is read first).
  Future<McpEnvelope> save(String pid, int id) => _change(pid, id, 'save');

  /// The repositories the Spec is built in (their ids), until its work starts.
  Future<McpEnvelope> repositories(String pid, int id, List<String> repositories) => _change(pid, id, 'repositories', options: {'repositories': repositories});

  /// Starts building, or goes on: `live` with the person present, `alone` on a rail.
  Future<McpEnvelope> start(String pid, int id, String mode, {String? conversation}) => _change(pid, id, 'start', options: {'mode': mode, 'conversation': ?conversation});

  /// The person's answer to an amendment the agent asked for.
  Future<McpEnvelope> answer(String pid, int id, String amendment, {required bool accept}) => _change(pid, id, 'answer', options: {'amendment': amendment, 'accept': accept});

  /// Asks to add, change or retire a criterion of a saved Spec, with its reason.
  Future<McpEnvelope> amend(String pid, int id, {required String change, String? criterion, String? text, bool judgement = false, required String reason}) =>
      _change(pid, id, 'amend', options: {'change': change, 'criterion': ?criterion, 'text': ?text, if (text != null) 'kind': judgement ? 'judgement' : 'checkable', 'reason': reason});

  /// Launches a chain: from here on each of its Specs starts when the one
  /// before it has finished. [rules] are set on every Spec that has not started.
  /// [engine]: who builds its Specs (`provider`, `model`, `effort`).
  Future<McpEnvelope> launchChain(String pid, String chainId, {Map<String, Object?>? rules, Map<String, Object?>? engine}) => _change(pid, null, 'launch_chain', options: {'chain': chainId, 'rules': ?rules, 'engine': ?engine});

  /// No further Spec of the chain starts until it is launched again.
  Future<McpEnvelope> holdChain(String pid, String chainId) => _change(pid, null, 'hold_chain', options: {'chain': chainId});

  /// Gives the chain up: its Specs not closed are discarded and the chain is gone.
  Future<McpEnvelope> discardChain(String pid, String chainId) => _change(pid, null, 'discard_chain', options: {'chain': chainId});

  /// Changes one rule for this Spec; [value] absent puts it back to the project's.
  Future<McpEnvelope> rule(String pid, int id, String rule, {Object? value, bool reset = false}) => _change(pid, id, 'rule', options: {'rule': rule, if (!reset) 'value': value});

  /// Changes one rule of the project: what every Spec starts with.
  Future<McpEnvelope> projectRule(String pid, String rule, Object? value) => _change(pid, null, 'rule', options: {'rule': rule, 'value': value});

  /// The person's word that it goes out. [acceptOpenFindings]: with review
  /// findings that still block. Desktop answers soon and keeps working: this
  /// asks again until it says how it ended.
  Future<McpEnvelope> deliver(String pid, int id, {bool acceptOpenFindings = false, void Function(Duration elapsed)? onProgress}) =>
      _untilDone(() => _change(pid, id, 'deliver', options: {if (acceptOpenFindings) 'accept': true}), onProgress);

  Future<McpEnvelope> verify(String pid, int id, {void Function(Duration elapsed)? onProgress}) => _untilDone(() => _change(pid, id, 'verify'), onProgress);

  Future<McpEnvelope> review(String pid, int id, {void Function(Duration elapsed)? onProgress}) => _untilDone(() => _change(pid, id, 'review'), onProgress);

  /// Closes the pull request and leaves the Spec stopped.
  Future<McpEnvelope> takeBack(String pid, int id, String reason) => _change(pid, id, 'take_back', options: {'reason': reason});

  /// Whether what a Spec ([id]) or a chain ([chainId]) delivered can be merged
  /// now; null when Desktop could not say.
  Future<MergeView?> mergeState(String pid, {int? id, String? chainId}) async {
    final env = await _mcp.read(tool, _args(pid, id: id, op: 'merge_state', options: {'chain': ?chainId}));
    if (!env.ok) return null;
    return MergeView.fromJson(env.data['merge'] is Map ? Map<String, dynamic>.from(env.data['merge'] as Map) : const {});
  }

  /// The person merges it. Desktop holds it for the person's yes first (the
  /// answer carries the confirmation to show); [confirm] sends that yes.
  Future<McpEnvelope> merge(String pid, {int? id, String? chainId}) => _change(pid, id, 'merge', options: {'chain': ?chainId});

  /// The person asks the Spec's agent (or the chain's last one) to put right
  /// what holds the merge back: a conflict, failing checks, a branch behind.
  Future<McpEnvelope> resolve(String pid, {int? id, String? chainId}) => _change(pid, id, 'resolve', options: {'chain': ?chainId});

  /// The person has the pull request of a delivery opened, when it could not be:
  /// only that, with nothing delivered again.
  Future<McpEnvelope> openPullRequest(String pid, {int? id, String? chainId}) => _change(pid, id, 'open_pr', options: {'chain': ?chainId});

  /// The first commit of a repository that has none, empty: a build starts from one.
  Future<McpEnvelope> firstCommit(String pid, String repository) => _mcp.call('specrails_integrations', {'action': 'git_initial_commit', 'project': pid, 'repository': repository});

  /// What a decision left empty for the person is in its place now; or it is not after all.
  Future<McpEnvelope> filledIn(String pid, int id, String decision, {bool filledIn = true}) => _change(pid, id, 'filled_in', options: {'decision': decision, if (!filledIn) 'filledIn': false});

  /// Sends the person's yes to a call Desktop held for it.
  Future<McpEnvelope> confirm(McpConfirmation confirmation) => _mcp.confirm(confirmation);

  /// The person stops its build: its agent is interrupted, and what it did stays.
  Future<McpEnvelope> stop(String pid, int id) => _change(pid, id, 'stop');

  Future<McpEnvelope> discard(String pid, int id) => _change(pid, id, 'discard');
  Future<McpEnvelope> restore(String pid, int id) => _change(pid, id, 'restore');
  Future<McpEnvelope> close(String pid, int id) => _change(pid, id, 'close');

  /// Work that takes minutes behind calls that answer soon: asks again while
  /// Desktop says it is still running (bounded: an hour of asking).
  Future<McpEnvelope> _untilDone(Future<McpEnvelope> Function() ask, void Function(Duration elapsed)? onProgress) async {
    for (var asked = 0; asked < 400; asked++) {
      final env = await ask();
      if (!env.ok || env.data['running'] != true) return env;
      onProgress?.call(Duration(milliseconds: (env.data['elapsedMs'] as num?)?.toInt() ?? 0));
    }
    return McpEnvelope.failure('timeout', 'Desktop is still working on it.');
  }
}
