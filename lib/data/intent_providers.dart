import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'intent_card.dart';
import 'intent_change.dart';
import 'mcp_client.dart';
import 'spec_models.dart';
import 'spec_providers.dart';
import 'spec_repository.dart';

// What the phone keeps of the card of an Intent while the app is open: what
// the person has read of it, what they are changing on it, and what they
// pressed and has not happened yet. None of it lives in the card, so that it
// goes on while they look at something else.

typedef SpecKey = ({String pid, int id});

/// Reads again everything that shows a Spec of [pid], and waits until the ones
/// named say how they are now. What was read before stays when they cannot.
Future<void> _readAgain(Ref ref, String pid, Iterable<int> ids) async {
  // Nothing is read that nobody listens to, and the card may be gone by now.
  final holds = [for (final id in ids) ref.container.listen(specStandingProvider((pid: pid, id: id)), (_, _) {})];
  refreshSpecsWith(ref.invalidate, pid);
  try {
    await Future.wait([for (final id in ids) ref.container.read(specStandingProvider((pid: pid, id: id)).future), ref.container.read(specChainsProvider(pid).future)]).timeout(const Duration(seconds: 10));
  } catch (_) {
  } finally {
    for (final hold in holds) {
      hold.close();
    }
  }
}

/// What Desktop answers; that it could not be reached, when it does not.
Future<McpEnvelope> _askDesktop(Ref ref, Future<McpEnvelope> Function(SpecRepository repo) action) async {
  final repo = ref.read(specRepositoryProvider);
  if (repo == null) return McpEnvelope.failure('offline', '');
  try {
    return await action(repo);
  } catch (error) {
    return McpEnvelope.failure('offline', '$error');
  }
}

// ─── What the person has read of it ──────────────────────────────────────

/// What each part of a card said when the person last had it in front, to say
/// afterwards what is new or was reworded.
final seenPartsProvider = NotifierProvider.family<SeenParts, Map<String, SeenPart>, SpecKey>(SeenParts.new);

class SeenParts extends Notifier<Map<String, SeenPart>> {
  SeenParts(this.key);
  final SpecKey key;

  @override
  Map<String, SeenPart> build() => const {};

  /// They have it in front for the first time: all of it is simply what it says.
  void begin(SpecRecord record) {
    if (state.isEmpty) state = {for (final part in cardParts(record)) part.key: (text: part.text, before: null)};
  }

  void see(Iterable<CardPart> parts) {
    final news = {for (final part in parts) if (state[part.key]?.text != part.text) part.key: (text: part.text, before: state[part.key]?.text)};
    if (news.isNotEmpty) state = {...state, ...news};
  }

  /// They wrote it themselves: [record] is the Intent with their change in it. What came with it is news to them.
  void wrote(IntentChange change, SpecRecord record) {
    final mine = change.parts(record);
    state = {...state, for (final part in cardParts(record)) if (mine.contains(part.key)) part.key: (text: part.text, before: null)};
  }
}

/// The steps of a plan in their order, as the person last had all of them in front. Null until they have.
final seenOrderProvider = NotifierProvider.family<SeenOrder, List<int>?, AgreeTo>(SeenOrder.new);

class SeenOrder extends Notifier<List<int>?> {
  SeenOrder(this.to);
  final AgreeTo to;

  @override
  List<int>? build() => null;
  void begin(List<int> steps) => state ??= steps;
  void see(List<int> steps) => state = steps;
}

// ─── What they are changing on it ────────────────────────────────────────

class IntentActsState {
  /// Their changes on the way, in the order they made them: the card shows them made.
  final List<IntentChange> changes;

  /// How many acts of theirs are on the way, changes and the rest.
  final int underway;

  /// What they changed had just changed under them.
  final bool stale;

  /// Words of theirs about something that is gone. They stay until they send them to the agent or throw them away.
  final List<TypedWords> unplaced;

  /// The reader's marks they left to the agent.
  final Set<String> asked;
  const IntentActsState({this.changes = const [], this.underway = 0, this.stale = false, this.unplaced = const [], this.asked = const {}});

  bool get busy => underway > 0;

  IntentActsState copyWith({List<IntentChange>? changes, int? underway, bool? stale, List<TypedWords>? unplaced, Set<String>? asked}) =>
      IntentActsState(changes: changes ?? this.changes, underway: underway ?? this.underway, stale: stale ?? this.stale, unplaced: unplaced ?? this.unplaced, asked: asked ?? this.asked);
}

/// What the person does on a card goes out one thing after another, in the
/// order they did it: pressing two things quickly loses neither.
final intentActsProvider = NotifierProvider.family<IntentActs, IntentActsState, SpecKey>(IntentActs.new);

class IntentActs extends Notifier<IntentActsState> {
  IntentActs(this.key);
  final SpecKey key;
  Future<void> _last = Future.value();

  @override
  IntentActsState build() => const IntentActsState();

  SpecRecord? get _record => ref.read(specStandingProvider(key)).value?.record;

  /// Null when it did not land because what it was about moved or is gone, which the card itself says.
  Future<McpEnvelope?> change(IntentChange change) {
    state = state.copyWith(changes: [...state.changes, change]);
    return _inTurn(() async {
      final before = _record;
      var env = await _askDesktop(ref, (repo) => change.send(repo, key.pid, key.id));
      if (!ref.mounted) return null;
      if (!env.ok && const {'changed-since', 'missing-field', 'unknown-decision', 'unknown-criterion'}.contains(refusalOf(env))) {
        // It moved while they were at it: the same, where that is now.
        await _readAgain(ref, key.pid, [key.id]);
        if (!ref.mounted) return null;
        final now = _record, moved = now == null ? null : change.movedTo(now);
        if (moved == null) {
          state = state.copyWith(stale: true, unplaced: [...state.unplaced, ?change.words]);
          return null;
        }
        env = await _askDesktop(ref, (repo) => moved.send(repo, key.pid, key.id));
      }
      if (ref.mounted) await _readAgain(ref, key.pid, [key.id]);
      if (!ref.mounted) return null;
      final after = _record;
      if (env.ok) state = state.copyWith(stale: false);
      if (env.ok && before != null && after != null) {
        ref.read(seenPartsProvider(key).notifier).wrote(change, after);
        for (final agreement in _agreements) {
          agreement.wrote(change, before, after);
        }
      }
      return env;
    }, done: () => state = state.copyWith(changes: [for (final other in state.changes) if (!identical(other, change)) other]));
  }

  /// Anything else they do on it, in its turn.
  Future<McpEnvelope?> act(Future<McpEnvelope> Function(SpecRepository repo) action) => _inTurn(() async {
    final env = await _askDesktop(ref, action);
    if (ref.mounted) await _readAgain(ref, key.pid, [key.id]);
    return env;
  });

  /// Leaves a mark of the reader to the agent, or words of theirs that lost their place.
  Future<McpEnvelope?> askAgent({String? mark, TypedWords? words}) async {
    final env = await act((repo) => repo.askAgent(key.pid, key.id, mark: mark, text: words == null ? null : [words.about, words.text].where((line) => line.isNotEmpty).join('\n')));
    if (env?.ok == true && ref.mounted) {
      if (mark != null) state = state.copyWith(asked: {...state.asked, mark});
      if (words != null) drop(words);
    }
    return env;
  }

  void drop(TypedWords words) => state = state.copyWith(unplaced: [for (final other in state.unplaced) if (other != words) other]);

  Future<McpEnvelope?> _inTurn(Future<McpEnvelope?> Function() action, {void Function()? done}) {
    state = state.copyWith(underway: state.underway + 1);
    final mine = _last.then((_) => action()).whenComplete(() {
      if (!ref.mounted) return;
      done?.call();
      state = state.copyWith(underway: state.underway - 1);
      // What they pressed waited for this.
      for (final agreement in _agreements) {
        agreement.consider();
      }
    });
    _last = mine.then((_) {}, onError: (_) {});
    return mine;
  }

  /// A yes to this Intent, and one to the plan it is a step of.
  Iterable<IntentAgreement> get _agreements sync* {
    yield ref.read(intentAgreementProvider(toIntent(key)).notifier);
    final plan = chainOfSpec(ref.read(specChainsProvider(key.pid)).value ?? const [], key.id);
    if (plan != null && !plan.launched) yield ref.read(intentAgreementProvider(toPlan(key.pid, plan.id)).notifier);
  }
}

// ─── What they pressed ───────────────────────────────────────────────────

/// What a yes is given to: an Intent, or a whole plan.
typedef AgreeTo = ({String pid, int? id, String? chain});
AgreeTo toIntent(SpecKey key) => (pid: key.pid, id: key.id, chain: null);
AgreeTo toPlan(String pid, String chain) => (pid: pid, id: null, chain: chain);

/// What stands of a press that has not done what it says.
sealed class Agreement {
  const Agreement();
}

/// It goes on by itself as soon as what they were changing is written and Auto
/// Check has read it, if it still says what they had in front.
class KeptPress extends Agreement {
  /// `live`, `alone` or `save`.
  final String then;
  final InFront seen;

  /// They were shown what had to be decided before it starts.
  final bool decided;

  /// Desktop has it, for what the Intent said with these [IntentView.words]: it goes on there while the phone sleeps.
  final String? held;
  const KeptPress(this.then, this.seen, {this.decided = false, this.held});

  KeptPress heldFor(String? words) => KeptPress(then, seen, decided: decided, held: words);
}

class SendingPress extends Agreement {
  final String then;
  const SendingPress(this.then);
}

/// They thought better of it, and Desktop, where it waited, is being told.
class TakenBack extends Agreement {
  const TakenBack();
}

/// Nothing was done: it does not say what they had in front any more. [less]:
/// something was taken out of it and the rest is as it was, so no part of it is new.
class ChangedMeanwhile extends Agreement {
  final bool less;
  const ChangedMeanwhile({this.less = false});
}

/// Nothing was done: reading it left something it would still change. The same press again goes on without it.
class LeftMarks extends Agreement {
  const LeftMarks();
}

/// Nothing was done: something has to be decided before it can start.
class ToDecide extends Agreement {
  final String then;
  final InFront seen;
  final AgreeNeeds needs;

  /// Desktop's own words, for what this app does not know of.
  final McpEnvelope answer;
  const ToDecide(this.then, this.seen, this.needs, this.answer);
}

/// What came of a press.
sealed class AgreeOutcome {
  const AgreeOutcome();
}

/// It was agreed. [mission]: where it is being built with them, once it started. [notStarted]: why it could not.
class Agreed extends AgreeOutcome {
  final String then;
  final String? mission, notStarted;
  const Agreed(this.then, {this.mission, this.notStarted});
}

/// Nothing was done, and the card says why.
class NeedsThem extends AgreeOutcome {
  final Agreement? stands;
  const NeedsThem([this.stands]);
}

/// Nothing was done: Desktop's reason, or that it could not be reached.
class Refused extends AgreeOutcome {
  final McpEnvelope answer;
  const Refused(this.answer);
}

/// Their press on each Intent, and on each plan: one at a time for each, and as many at once as there are.
final intentAgreementProvider = NotifierProvider.family<IntentAgreement, Agreement?, AgreeTo>(IntentAgreement.new);

/// How often what somebody waits for is read again: Desktop says when it changes only to whoever has the project open.
const keptPressEvery = Duration(seconds: 5);

/// How many times it is looked at whether what was agreed to has started, before saying only that it was agreed to.
const _looksForStart = 24;

/// How what a yes is given to stands, as it was last read. [view]: null once nothing of it is an Intent.
/// [settling]: Auto Check is taking care of it by itself. [starting]: saved with a yes, and nobody builds it yet.
typedef _Stands = ({IntentView? view, InFront front, bool settling, HeldYes? kept, SpecAgreed? agreed, bool starting, String? mission, String? notStarted});

class IntentAgreement extends Notifier<Agreement?> {
  IntentAgreement(this.to);
  final AgreeTo to;
  Timer? _timer;
  final _watches = <Object, ProviderSubscription<Object?>>{};
  final _cards = <bool Function(AgreeOutcome)>[];
  void Function(AgreeOutcome)? _away;

  /// What goes out to Desktop about it, one thing after another. Each one counts as [_underway] until what came of it is seen to.
  Future<void> _last = Future.value();
  int _underway = 0;

  /// How many times it was looked at whether it has started, since it was agreed to.
  int? _looks;

  @override
  Agreement? build() {
    ref.onDispose(_rest);
    return null;
  }

  /// Its card is there: it is told first, and says whether the person can see it. What this answers takes it off.
  void Function() attach(bool Function(AgreeOutcome) card) {
    _cards.add(card);
    return () => _cards.remove(card);
  }

  /// They press [then] with [seen] in front. Pressed again while it waits, here or in Desktop: not any more.
  /// [away]: told when they cannot see its card.
  void press(String then, InFront seen, {required void Function(AgreeOutcome) away}) {
    final stands = state;
    if (stands is SendingPress) return;
    _away = away;
    final waits = switch (stands) {
      KeptPress() => stands.then,
      null => _stands?.kept?.then,
      _ => null,
    };
    if (waits == then) {
      _takeBack();
      return;
    }
    state = KeptPress(then, seen);
    consider();
  }

  /// They thought better of it. Wherever Desktop may have it, it has to hear of it.
  Future<void> _takeBack() async {
    final press = state, there = _underway > 0 || _stands?.kept?.then != null || press is KeptPress && press.held != null;
    clear();
    if (!there) return;
    state = const TakenBack();
    final env = await _ask((repo) => to.id != null ? repo.undo(to.pid, to.id!) : repo.undoChain(to.pid, to.chain!));
    _underway--;
    if (!ref.mounted) return;
    if (state is TakenBack) state = null;
    if (!env.ok) _tell(Refused(env));
    consider();
  }

  /// What had to be decided first is decided. They agreed to what they had [seen] then, not to what is there now.
  /// Null while it waits to be read again: it goes on by itself.
  Future<AgreeOutcome?> decided(String then, InFront seen) async {
    if (state is SendingPress) return null;
    final now = _stands;
    if (now == null || !saysTheSame(now.front.says, seen.says)) {
      state = _changed(now, seen);
      return NeedsThem(state);
    }
    return _send(KeptPress(then, seen, decided: true));
  }

  void clear() {
    _rest();
    state = null;
  }

  /// A change of theirs is part of what they agreed to; what somebody else wrote meanwhile is not.
  void wrote(IntentChange change, SpecRecord before, SpecRecord after) {
    if (state case KeptPress(:final then, :final seen, :final decided)) {
      // Desktop had it for what it said before.
      state = KeptPress(then, (says: to.id != null ? withTheirs(seen.says, change, before, after) : _planWithTheirs(seen.says, change, before, after), marks: seen.marks), decided: decided);
    }
  }

  CardSays _planWithTheirs(CardSays seen, IntentChange change, SpecRecord before, SpecRecord after) {
    final step = '${after.id}/';
    final mine = withTheirs({for (final part in seen.entries) if (part.key.startsWith(step)) part.key.substring(step.length): part.value}, change, before, after);
    return {for (final part in seen.entries) if (!part.key.startsWith(step)) part.key: part.value, for (final part in mine.entries) '$step${part.key}': part.value};
  }

  bool get _waits => state is KeptPress && _underway == 0 && !_specs.any((id) => ref.read(intentActsProvider((pid: to.pid, id: id))).busy);

  /// Goes on with what they pressed, if it can be done now.
  void consider() {
    if (!_waits) return;
    // Reading how it stands may bring news of it, and with them another look at this.
    final now = _stands, press = state;
    if (press is! KeptPress || !_waits) return;
    if (now == null || _isComingIn) return _watch();
    final view = now.view;
    if (view == null) return _saved(press, now);
    final kept = now.kept?.then, reading = _isReading(now);
    // Desktop goes on with it by itself.
    if (press.held != null && kept == press.then) return _watch();
    final marked = now.front.marks.difference(press.seen.marks).isNotEmpty;
    // Another was pressed somewhere else since, or this one was taken back there: it let go of it, and nothing of the Intent says why.
    if (press.held != null && (kept != null || view.words == press.held && (reading || !marked && view.stage != 'failed'))) return clear();
    final same = saysTheSame(now.front.says, press.seen.says);
    if (reading) {
      _watch();
      // Left with Desktop, it goes on while the phone sleeps.
      if (same && now.kept != null && !now.settling) _go(press);
      return;
    }
    if (!same) return _stop(_changed(now, press.seen));
    // Something of it is theirs to say first, or Desktop has just tried to read it, and could not.
    if (view.stage == 'asks' || view.stage == 'incomplete' || view.stage == 'failed' && press.held != null) return _stop(null);
    if (marked) return _stop(const LeftMarks());
    _go(press);
  }

  /// Nothing of it is an Intent any more: Desktop went on with it, or somebody else did something.
  void _saved(KeptPress press, _Stands now) {
    final agreed = now.agreed;
    // Saved without a yes of theirs, what they pressed has not happened.
    if (agreed == null) return _stop(null);
    // They gave another one somewhere else.
    if (agreed.then != press.then) return clear();
    // It starts right after it is saved, and what came of both is told at once.
    if (press.then != 'save' && now.starting && (_looks ??= 0) < _looksForStart) return _watch();
    clear();
    _tell(_agreed(press.then, now));
  }

  Agreed _agreed(String then, _Stands now) => Agreed(then, mission: then == 'live' && !now.starting && now.notStarted == null ? now.mission : null, notStarted: now.notStarted);

  void _stop(Agreement? stands) {
    _rest();
    state = stands;
    _tell(NeedsThem(stands));
  }

  void _tell(AgreeOutcome outcome) {
    if (_cards.isEmpty || !_cards.last(outcome)) _away?.call(outcome);
  }

  /// It may be read long after they left its card: somebody has to go on looking.
  void _watch() {
    _timer ??= Timer.periodic(keptPressEvery, (_) => _look());
    if (to.chain != null) _watches[to.chain!] ??= ref.container.listen(specChainsProvider(to.pid), (_, _) => consider());
    for (final id in _specs) {
      _watches[id] ??= ref.container.listen(specStandingProvider((pid: to.pid, id: id)), (_, _) => consider());
    }
  }

  void _look() {
    if (_looks case final looks?) _looks = looks + 1;
    if (to.chain != null) ref.invalidate(specChainsProvider(to.pid));
    for (final id in _specs) {
      ref.invalidate(specStandingProvider((pid: to.pid, id: id)));
    }
  }

  void _rest() {
    _timer?.cancel();
    _timer = null;
    _looks = null;
    for (final watch in _watches.values) {
      watch.close();
    }
    _watches.clear();
  }

  AsyncValue<List<SpecChain>> get _plans => ref.read(specChainsProvider(to.pid));
  AsyncValue<SpecStanding> _read(int id) => ref.read(specStandingProvider((pid: to.pid, id: id)));
  SpecChain? get _plan => to.chain == null ? null : _plans.value?.where((chain) => chain.id == to.chain).firstOrNull;
  List<int> get _specs => to.id != null ? [to.id!] : [for (final step in _plan?.members ?? const <ChainMember>[]) if (step.state != 'discarded') step.id];

  /// How a plan stands comes in several answers. Until the last one is here they may not be of the same moment.
  bool get _isComingIn => to.chain != null && (_plans.isLoading || _specs.any((id) => _read(id).isLoading));
  bool _isReading(_Stands now) => now.settling || now.view?.stage == 'checking';

  ChangedMeanwhile _changed(_Stands? now, InFront seen) => ChangedMeanwhile(less: now != null && saysNothingElse(now.front.says, seen.says));

  /// It says what they had in front, and nothing has been marked that they have not seen.
  bool _isInFront(_Stands now, KeptPress press) => saysTheSame(now.front.says, press.seen.says) && (_isReading(now) || now.front.marks.difference(press.seen.marks).isEmpty);

  /// Null while that is not known, or cannot be read now.
  _Stands? get _stands {
    final reads = [for (final id in _specs) _read(id)], steps = [for (final read in reads) if (!read.hasError) ?read.value];
    if (steps.isEmpty || steps.length != reads.length || to.chain != null && _plans.hasError) return null;
    final records = [for (final step in steps) step.record], plan = _plan, view = to.id != null ? steps.single.summary.intent : plan?.intent;
    final notStarted = [for (final record in records) if (record.state == 'saved') ?record.notStarted].firstOrNull;
    return (
      view: view,
      front: inFrontOf(records, plan: to.id == null, read: view?.stage != 'checking'),
      settling: (plan?.autoChecking ?? false) || records.any((record) => record.autoCheck?.running ?? false),
      kept: to.id != null ? steps.single.kept : plan?.kept,
      // Of a plan some step may have been saved before: what counts is the last yes.
      agreed: [for (final record in records) ?record.agreed].fold<SpecAgreed?>(null, (last, agreed) => last == null || agreed.at.compareTo(last.at) > 0 ? agreed : last),
      starting: notStarted == null && (to.id != null ? records.single.state == 'saved' : !(plan?.launched ?? false)),
      mission: to.id != null ? records.single.conversationId : plan?.conversationId,
      notStarted: notStarted,
    );
  }

  /// What Desktop answers, once everything that shows it says how it stands now. Whoever asks ends what is [_underway] with it.
  Future<McpEnvelope> _ask(Future<McpEnvelope> Function(SpecRepository repo) action) {
    _underway++;
    final mine = _last.then((_) async {
      if (!ref.mounted) return McpEnvelope.failure('offline', '');
      final env = await _askDesktop(ref, action);
      if (ref.mounted) await _readAll();
      return env;
    });
    _last = mine.then((_) {}, onError: (_) {});
    return mine;
  }

  /// Reads again how all of it stands, with what has just come to a plan.
  Future<void> _readAll() async {
    final known = _specs;
    await _readAgain(ref, to.pid, known);
    if (ref.mounted && _specs.any((id) => !known.contains(id))) await _readAgain(ref, to.pid, _specs);
  }

  /// The version their yes is to: the one of what they had in front. Null when it says something else by now.
  Future<String?> _versionInFront(SpecRepository repo, KeptPress press) async {
    String? ofPlan;
    if (to.chain != null) {
      // It is read apart from the words of the steps: before them, it never stands for words they have not seen.
      ofPlan = (await repo.chains(to.pid)).where((chain) => chain.id == to.chain).firstOrNull?.intent?.version;
      await _readAll();
    }
    final now = _stands;
    if (now == null) throw StateError('How it stands cannot be read');
    return _isInFront(now, press) ? ofPlan ?? now.view?.version : null;
  }

  void _go(KeptPress press) => _send(press).then((outcome) {
    if (outcome != null && ref.mounted) _tell(outcome);
  });

  /// Null when there is nothing to tell yet: it goes on by itself.
  Future<AgreeOutcome?> _send(KeptPress press) async {
    // Reading it first may take a while: how that goes is seen meanwhile.
    _watch();
    final before = _stands, waits = before != null && _isReading(before);
    // While it is being read nothing of it moves for them: it only goes to wait in Desktop.
    final mine = waits ? press : SendingPress(press.then);
    state = mine;
    for (var tries = 0; ; tries++) {
      final env = await _ask((repo) async {
        final seen = await _versionInFront(repo, press);
        if (seen == null) return McpEnvelope.failure('changed-since', '');
        return to.id != null ? repo.agree(to.pid, to.id!, then: press.then, seen: seen, decided: press.decided) : repo.agreeChain(to.pid, to.chain!, then: press.then, seen: seen, decided: press.decided);
      });
      _underway--;
      if (!ref.mounted) return null;
      // Meanwhile they changed something of it, or took it back.
      if (!identical(state, mine)) {
        consider();
        return null;
      }
      final now = _stands, code = refusalOf(env), reading = now == null ? waits : _isReading(now);
      if (env.ok && env.data['kept'] is Map) {
        state = press.heldFor(now?.kept?.then == press.then ? now?.view?.words : null);
        if (!reading) consider();
        return null;
      }
      // What the reader marks, or its agent settles, makes it another version that says the same.
      if (code == 'changed-since' && now?.view != null && _isInFront(now!, press) && tries < 2) continue;
      // It is looked at again until it has been read, and what is in the way by then is told once.
      if (!env.ok && reading && const {'changed-since', 'not-sufficient', 'auto-checking', 'offline', 'timeout'}.contains(code)) {
        state = press;
        return null;
      }
      final (stands, outcome) = _whatCame(press, env, now);
      _rest();
      state = stands;
      return outcome;
    }
  }

  (Agreement?, AgreeOutcome) _whatCame(KeptPress press, McpEnvelope env, _Stands? now) {
    (Agreement?, AgreeOutcome) stopped(Agreement? stands) => (stands, NeedsThem(stands));
    final stage = now?.view?.stage, same = now?.view != null && saysTheSame(now!.front.says, press.seen.says);
    if (env.ok) {
      final started = env.data['started'], failed = env.data['notStarted'];
      return (null, Agreed(press.then, mission: press.then == 'live' && started is Map ? started['conversationId'] as String? : null, notStarted: failed is Map ? failed['reason'] as String? : null));
    }
    return switch (refusalOf(env)) {
      'changed-since' => stopped(same ? const LeftMarks() : _changed(now, press.seen)),
      'not-sufficient' => stopped(stage == 'asks' || stage == 'incomplete' ? null : const LeftMarks()),
      'to-decide' => stopped(ToDecide(press.then, press.seen, AgreeNeeds.of(env), env)),
      // The phone slept while Desktop did it.
      _ when now != null && now.view == null && now.agreed?.then == press.then => (null, _agreed(press.then, now)),
      _ => (null, Refused(env)),
    };
  }
}
