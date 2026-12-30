import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'cloud/cloud_providers.dart';
import 'intent_card.dart';
import 'intent_change.dart';
import 'mcp_client.dart';
import 'mission_providers.dart';
import 'providers.dart';
import 'rpc_channel.dart';
import 'spec_models.dart';
import 'spec_providers.dart';
import 'spec_repository.dart';

// What the phone keeps of the card of an Intent: what the person has read of
// it, what they are writing or changing on it, and what they pressed and has
// not happened yet. None of it lives in the card, so that it goes on while
// they look at something else. All of it is of one computer, the one that
// `mcpClientProvider` speaks to, and is forgotten when another takes its place,
// except what they wrote: it is there when they come back to that one.
//
// A yes takes what they had in front, with what they had already said, and
// nothing else: it waits for what is on its way, and does not go without it.

typedef SpecKey = ({String pid, int id});

/// What goes out to a computer, and comes back from it, is of that one: the
/// `ref` that each of these begins with was of it.
mixin _OfOneComputer<T> on Notifier<T> {
  /// The phone still speaks to it. What nobody is looking at hears of another only when it is read.
  bool _isOf(Ref ref) {
    state;
    return ref.mounted;
  }

  /// Reads again everything that shows a Spec of [pid], and waits until the ones
  /// named say how they are now. What was read before stays when they cannot.
  Future<void> _readAgain(Ref ref, String pid, Iterable<int> ids) async {
    if (!_isOf(ref)) return;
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
    final repo = _isOf(ref) ? ref.read(specRepositoryProvider) : null;
    if (repo == null) return McpEnvelope.failure('offline', '');
    try {
      return await action(repo);
    } catch (error) {
      return McpEnvelope.failure('offline', '$error');
    }
  }
}

// ─── What the person has read of it ──────────────────────────────────────

/// Where what they last had in front, and what they wrote and is not known to be
/// written, are kept for when the app opens again: with what was read of a
/// computer linked directly, and forgotten with it.
final _keptCardsProvider = Provider<RpcReadCache?>((ref) => ref.watch(demoModeProvider) || ref.watch(sourceProvider) == DataSource.cloud ? null : ref.watch(rpcCacheProvider));

/// What the person last had in front of a card: what their yes takes. Of a
/// plan, the order of its steps, each of which has its own. Null until they open it.
final hadInFrontProvider = NotifierProvider.family<HadInFront, CardSays?, AgreeTo>(HadInFront.new);

class HadInFront extends Notifier<CardSays?> {
  HadInFront(this.to);
  final AgreeTo to;
  String get _name => 'card:${to.pid}/${to.id ?? to.chain}';

  @override
  CardSays? build() {
    ref.watch(mcpClientProvider);
    return null;
  }

  /// They open it, and it [says] this. What they had in front before, when that is known: the last time the app was
  /// open, or when they said yes to it somewhere else ([had]).
  CardSays? begin(CardSays says, {CardSays? had}) {
    final kept = ref.read(_keptCardsProvider)?.read(_name), before = _lastSeen(says, kept == null ? null : CardSays.from(jsonDecode(kept) as Map), had);
    if (before == null) now(says);
    return before == null ? null : state = before;
  }

  /// Of what they had in front on this phone and somewhere else, whatever it still [says]; and what both of them said and it does not.
  static CardSays? _lastSeen(CardSays says, CardSays? here, CardSays? elsewhere) => here == null || elsewhere == null
      ? here ?? elsewhere
      : {
          for (final part in {...here.keys, ...elsewhere.keys})
            if (says.containsKey(part) || here.containsKey(part) && elsewhere.containsKey(part)) part: here[part] == says[part] ? here[part]! : elsewhere[part] ?? here[part]!,
        };

  /// They have had these parts of it in front.
  void see(Iterable<CardPart> parts) {
    final had = state;
    if (had != null && parts.any((part) => had[part.key] != part.text)) now({...had, for (final part in parts) part.key: part.text});
  }

  void wrote(IntentChange change, SpecRecord before, SpecRecord after) {
    if (state case final had?) now(withTheirs(had, change, before, after));
  }

  /// They have all that it [says] in front.
  void now(CardSays says) {
    state = says;
    ref.read(_keptCardsProvider)?.write(_name, jsonEncode(says));
  }
}

/// What each part of a card said when the person last read it, to say
/// afterwards what is new or was reworded.
final seenPartsProvider = NotifierProvider.family<SeenParts, Map<String, SeenPart>, SpecKey>(SeenParts.new);

class SeenParts extends Notifier<Map<String, SeenPart>> {
  SeenParts(this.key);
  final SpecKey key;
  HadInFront get _front => ref.read(hadInFrontProvider(toIntent(key)).notifier);

  @override
  Map<String, SeenPart> build() {
    ref.watch(mcpClientProvider);
    return const {};
  }

  /// They open it. The first time all of it is simply what it says, and all of it is in front but the parts of [below].
  /// [had]: how it was when they said yes to it, if that yes did not go ahead.
  void begin(SpecRecord record, {Set<String> below = const {}, SpecRecord? had}) {
    if (state.isNotEmpty) return;
    final says = cardSays(record), before = _front.begin({for (final part in says.entries) if (!below.contains(part.key)) part.key: part.value}, had: had == null ? null : cardSays(had));
    state = {
      for (final part in (before ?? says).entries) part.key: (text: part.value, before: null),
      for (final part in cardParts(had ?? record)) if (!isAgreedTo(part)) part.key: (text: part.text, before: null),
    };
  }

  void see(Iterable<CardPart> parts) {
    _front.see(parts.where(isAgreedTo));
    final news = {for (final part in parts) if (state[part.key]?.text != part.text) part.key: (text: part.text, before: state[part.key]?.text)};
    if (news.isNotEmpty) state = {...state, ...news};
  }

  /// They agree to it: what they have had in front is not new any more.
  void agree(SpecRecord record) {
    final had = ref.read(hadInFrontProvider(toIntent(key))) ?? const {};
    see(cardParts(record).where((part) => !isAgreedTo(part) || had[part.key] == part.text));
  }

  /// They wrote it themselves: [after] is the Intent with their change in it. What came with it, and what it took the place of, is news to them.
  void wrote(IntentChange change, SpecRecord before, SpecRecord after) {
    final mine = change.parts(after), lost = takenOver(ref.read(hadInFrontProvider(toIntent(key))) ?? const {}, change, before, after);
    _front.wrote(change, before, after);
    state = {...state, for (final part in cardParts(after)) if (mine.contains(part.key)) part.key: (text: lost[part.key] ?? part.text, before: null)};
  }
}

/// The steps of a plan in their order, as the person last read them all. Null until they have.
final seenOrderProvider = NotifierProvider.family<SeenOrder, List<int>?, AgreeTo>(SeenOrder.new);

class SeenOrder extends Notifier<List<int>?> {
  SeenOrder(this.to);
  final AgreeTo to;

  @override
  List<int>? build() {
    ref.watch(mcpClientProvider);
    return null;
  }

  void begin(List<int> steps) {
    if (state == null) state = orderIn(ref.read(hadInFrontProvider(to).notifier).begin(orderSays(steps)) ?? orderSays(steps));
  }

  void agree(List<int> steps) {
    if (saysTheSame(orderSays(steps), ref.read(hadInFrontProvider(to)) ?? const {})) state = steps;
  }
}

// ─── What they are changing on it ────────────────────────────────────────

class IntentActsState {
  /// Their changes on the way, in the order they made them: the card shows them made.
  final List<IntentChange> changes;

  /// How many acts of theirs are on the way, changes and the rest.
  final int underway;

  /// They are writing something on it.
  final bool writing;

  /// What they changed had just changed under them.
  final bool stale;

  /// What they wrote and is not known to be written. It stays until it is, or they send it to the agent or throw it away.
  final List<IntentChange> written;

  /// The reader's marks they left to the agent.
  final Set<String> asked;
  const IntentActsState({this.changes = const [], this.underway = 0, this.writing = false, this.stale = false, this.written = const [], this.asked = const {}});

  /// Something of theirs is on its way, or about to be.
  bool get busy => underway > 0 || writing;

  /// What they wrote, is not on its way and [record] does not say.
  List<IntentChange> unwrittenIn(SpecRecord record) => [for (final change in written) if (!changes.contains(change) && !change.isIn(record)) change];

  /// Something of that can be written in [record]: what they press on it does not go without it.
  bool isMissingIn(SpecRecord record) => unwrittenIn(record).any((change) => change.hasPlaceIn(record));

  IntentActsState copyWith({List<IntentChange>? changes, int? underway, bool? writing, bool? stale, List<IntentChange>? written, Set<String>? asked}) =>
      IntentActsState(changes: changes ?? this.changes, underway: underway ?? this.underway, writing: writing ?? this.writing, stale: stale ?? this.stale, written: written ?? this.written, asked: asked ?? this.asked);
}

/// What there is where they write: nothing that was not there, something, or something that they were taken away from.
enum Writing { nothing, something, left }

/// Hears of it as they write, with what they have typed so far.
typedef OnWriting<T> = void Function(Writing now, [T? typed]);

/// The computer that the cards are of, by its id. Null: they are the cloud's copy.
final cardsComputerProvider = Provider<String?>((ref) => ref.watch(sourceProvider) == DataSource.cloud ? null : ref.watch(desktopProvider)?.hubInstanceId);

/// What the person does on a card goes out one thing after another, in the
/// order they did it: pressing two things quickly loses neither.
final intentActsProvider = NotifierProvider.family<IntentActs, IntentActsState, SpecKey>(IntentActs.new);

class IntentActs extends Notifier<IntentActsState> with _OfOneComputer {
  IntentActs(this.key);
  final SpecKey key;
  Future<void> _last = Future.value();
  String? _computer;

  /// What they wrote for each computer before the phone went to another, or to the cloud's copy: back in it, it is there.
  final _left = <String?, List<IntentChange>>{};

  /// What they are writing, as far as it goes, and what it takes the place of: something they had left unwritten.
  IntentChange? _typing, _goesOnWith;
  String get _name => 'typed:${key.pid}/${key.id}';

  @override
  IntentActsState build() {
    ref.watch(mcpClientProvider);
    if (stateOrNull?.written case final written?) _left[_computer] = written;
    _computer = ref.watch(cardsComputerProvider);
    _last = Future.value();
    _typing = null;
    final kept = ref.watch(_keptCardsProvider)?.read(_name);
    listenSelf((before, now) {
      if (!identical(before?.written, now.written)) _leaveOnThePhone();
    });
    ref.listen(specStandingProvider(key), weak: true, (_, _) {
      final left = _notSaid(state.written);
      if (left.length < state.written.length) state = state.copyWith(written: left);
    });
    return IntentActsState(written: _notSaid(_left[_computer] ?? [for (final typed in jsonDecode(kept ?? '[]') as List) IntentChange.typed(typed as Map)]));
  }

  /// Those that the Spec itself does not say: the answer to one that was written may not have got here.
  List<IntentChange> _notSaid(List<IntentChange> written) {
    final now = written.isEmpty ? null : _now?.record;
    return now == null ? written : [for (final change in written) if (!change.isIn(now)) change];
  }

  /// The phone may close the app at any moment, also while they write.
  void _leaveOnThePhone() {
    final kept = ref.read(_keptCardsProvider), typed = [
      for (final change in state.written) if (_typing == null || !identical(change, _goesOnWith)) change,
      if (_typing?.words != null) _typing!,
    ];
    if (typed.isNotEmpty || kept?.read(_name) != null) kept?.write(_name, jsonEncode(typed));
  }

  SpecRecord? get _record => ref.read(specStandingProvider(key)).value?.record;

  /// As Desktop has just said that it is; null when it did not answer.
  SpecStanding? get _now => switch (ref.read(specStandingProvider(key))) {
    AsyncValue(isLoading: false, hasError: false, :final value?) when !value.remembered => value,
    _ => null,
  };

  /// They write something of it where [ask] shows them, and it is changed with what [changeOf] makes of that, whatever has
  /// become of its card by then. [ask] says what there is so far: what they pressed waits for it. [left]: something of theirs
  /// that they go on with, which stays as it was unless they end it.
  Future<McpEnvelope?> write<T>(Future<T?> Function(OnWriting<T> onWriting) ask, IntentChange? Function(T typed) changeOf, {IntentChange? left}) async {
    final ref = this.ref, computer = _computer;
    _goesOnWith = left;
    var last = Writing.nothing;
    void onWriting(Writing now, [T? typed]) {
      last = now;
      if (!_isOf(ref)) return;
      _typing = typed == null ? null : changeOf(typed);
      _leaveOnThePhone();
      final writing = now != Writing.nothing;
      if (state.writing == writing) return;
      state = state.copyWith(writing: writing);
      for (final agreement in _agreements) {
        writing ? agreement.hold() : agreement.consider();
      }
    }

    final typed = await ask(onWriting), written = typed == null ? null : changeOf(typed), isHere = _isOf(ref);
    Future<McpEnvelope?>? going;
    if (left != null && written != null && isHere) drop(left);
    if (written != null && isHere && last != Writing.left) {
      going = change(written);
    } else if (written != null) {
      _keep(written, computer);
      if (isHere) _notWritten(written);
    }
    onWriting(Writing.nothing);
    return going;
  }

  /// It is not sent to the [computer] it was for: they had not said it yet, or the phone speaks to another by now.
  void _keep(IntentChange change, String? computer) {
    final now = state;
    if (change.words == null) return;
    if (computer != _computer) {
      _left[computer] = [...?_left[computer], change];
    } else {
      state = now.copyWith(written: [...now.written, change]);
    }
  }

  /// What they pressed waited for this, and does not go without it.
  void _notWritten(IntentChange? change) {
    for (final agreement in _agreements) {
      agreement.notWritten(key.id, change);
    }
  }

  /// Null when it did not land because what it was about moved or is gone, which the card itself says.
  Future<McpEnvelope?> change(IntentChange change) {
    final now = _record;
    // What they press is what they have in front. What they write takes a while, and may not be there any more.
    if (change.words == null && now != null) ref.read(hadInFrontProvider(toIntent(key)).notifier).see(cardParts(now).where((part) => change.parts(now).contains(part.key)));
    state = state.copyWith(changes: [...state.changes, change], written: [...state.written, if (change.words != null) change]);
    final held = [for (final agreement in _agreements) agreement.hold()];
    return _inTurn((ref) async {
      await Future.wait(held);
      // As it is now, to know what theirs takes the place of.
      if (change.words != null) await _readAgain(ref, key.pid, [key.id]);
      if (!_isOf(ref)) return null;
      // Its answer may be what does not get here, or did not the time before.
      bool isWritten() => _now != null && change.isIn(_now!.record);
      final before = _record;
      var isGone = false, env = change.words != null && isWritten() ? const McpEnvelope(ok: true) : await _askDesktop(ref, (repo) => change.send(repo, key.pid, key.id));
      if (!_isOf(ref)) return null;
      if (!env.ok && const {'changed-since', 'missing-field', 'unknown-decision', 'unknown-criterion'}.contains(refusalOf(env))) {
        // It moved while they were at it: the same, where that is now.
        await _readAgain(ref, key.pid, [key.id]);
        if (!_isOf(ref)) return null;
        final now = _record, moved = now == null ? null : change.movedTo(now);
        isGone = moved == null;
        if (moved != null) env = await _askDesktop(ref, (repo) => moved.send(repo, key.pid, key.id));
      }
      await _readAgain(ref, key.pid, [key.id]);
      if (!_isOf(ref)) return null;
      final after = _record;
      if (!env.ok && isWritten()) env = const McpEnvelope(ok: true);
      if (!env.ok) {
        state = state.copyWith(stale: isGone);
        return isGone ? null : env;
      }
      state = state.copyWith(stale: false);
      drop(change);
      if (before != null && after != null) {
        ref.read(seenPartsProvider(key).notifier).wrote(change, before, after);
        for (final agreement in _agreements) {
          agreement.wrote(change, before, after);
        }
      }
      return env;
    }, change: change);
  }

  /// Anything else they do on it, in its turn.
  Future<McpEnvelope?> act(Future<McpEnvelope> Function(SpecRepository repo) action) => _inTurn((ref) async {
    final env = await _askDesktop(ref, action);
    await _readAgain(ref, key.pid, [key.id]);
    return env;
  });

  /// Has it read again. Nothing waits for that: Desktop answers once it has been read, and its card says meanwhile that it is being read.
  Future<McpEnvelope> check() async {
    final ref = this.ref;
    var isOver = false;
    final asked = _askDesktop(ref, (repo) => repo.check(key.pid, key.id)).whenComplete(() => isOver = true);
    await asked.then<void>((_) {}).timeout(const Duration(seconds: 1), onTimeout: () {});
    if (!isOver) await _readAgain(ref, key.pid, [key.id]);
    final env = await asked;
    await _readAgain(ref, key.pid, [key.id]);
    // It goes on there whether or not this link lasted as long.
    return _isOf(ref) && _now?.summary.intent?.stage == 'checking' ? const McpEnvelope(ok: true) : env;
  }

  /// Leaves a mark of the reader to the agent, or something they wrote ([unwritten]) about what is not there any more.
  Future<McpEnvelope?> askAgent({String? mark, IntentChange? unwritten}) async {
    final ref = this.ref, words = unwritten?.words;
    final env = await act((repo) => repo.askAgent(key.pid, key.id, mark: mark, text: words == null ? null : [words.about, words.text].where((line) => line.isNotEmpty).join('\n')));
    if (env?.ok == true && _isOf(ref)) {
      if (mark != null) state = state.copyWith(asked: {...state.asked, mark});
      if (unwritten != null) drop(unwritten);
    }
    return env;
  }

  /// Writes again what could not be written.
  Future<McpEnvelope?> writeAgain(IntentChange unwritten) {
    drop(unwritten);
    return change(unwritten);
  }

  void drop(IntentChange change) => state = state.copyWith(written: [for (final other in state.written) if (!identical(other, change)) other]);

  Future<McpEnvelope?> _inTurn(Future<McpEnvelope?> Function(Ref ref) action, {IntentChange? change}) {
    final ref = this.ref;
    state = state.copyWith(underway: state.underway + 1);
    McpEnvelope? env;
    final mine = _last.then((_) async => env = _isOf(ref) ? await action(ref) : null).whenComplete(() {
      if (!_isOf(ref)) return;
      state = state.copyWith(underway: state.underway - 1, changes: [for (final other in state.changes) if (!identical(other, change)) other]);
      if (env?.ok != true) return _notWritten(change);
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

/// It goes on by itself as soon as what they were changing is written, their
/// computer answers and Auto Check has read it, if it still says what they had
/// in front. Until then they can take it back.
class KeptPress extends Agreement {
  /// `live`, `alone` or `save`.
  final String then;
  final InFront seen;

  /// The same each time it is sent. Once it is taken back, or goes with something else of theirs, it is another one.
  final String name;

  /// They were shown what had to be decided before it starts.
  final bool decided;

  /// Desktop has it, for what the Intent said with these [IntentView.words]: it goes on there while the phone sleeps.
  final String? held;
  KeptPress(this.then, this.seen, {String? name, this.decided = false, this.held}) : name = name ?? _newName();

  KeptPress heldFor(String? words) => KeptPress(then, seen, name: name, decided: decided, held: words);

  static String _newName() => List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

class SendingPress extends Agreement {
  final String then;
  const SendingPress(this.then);
}

/// They thought better of it, and Desktop, where it waited, is being told.
class TakenBack extends Agreement {
  const TakenBack();
}

/// Nothing was done: it does not say what they had in front.
class ChangedMeanwhile extends Agreement {
  /// The first part that says something else, named as in [InFront.says].
  final String? at;
  const ChangedMeanwhile(this.at);

  /// Something was taken out of it and the rest is as it was: no part of it is new.
  bool get less => at == null;
}

/// Nothing was done: something of theirs that was to go with it could not be written.
class NotWritten extends Agreement {
  /// Where that was, named as in [InFront.says]. Null when it is nowhere on the card.
  final String? at;
  const NotWritten(this.at);
}

/// Nothing was done: reading it left something it would still change. The same press again goes on without it.
class LeftMarks extends Agreement {
  const LeftMarks();
}

/// Nothing was done: something has to be decided before it can start.
class ToDecide extends Agreement {
  final String then;
  final AgreeNeeds needs;

  /// Desktop's own words, for what this app does not know of.
  final McpEnvelope answer;
  const ToDecide(this.then, this.needs, this.answer);
}

/// What waits and they can still take back: their press here or, without one, the yes that Desktop has, wherever they gave it.
String? waitingOf(Agreement? stands, HeldYes? kept) => switch (stands) {
  KeptPress(:final then) => then,
  SendingPress() || TakenBack() || NotWritten() || ToDecide() => null,
  _ => kept?.then,
};

/// How what they have just agreed to is about to be built, while it is made ready: saved by then, it is not something to build again.
String? startingOf(Agreement? stands) => switch (stands) {
  KeptPress(:final then) || SendingPress(:final then) when then != 'save' => then,
  _ => null,
};

/// What came of a press.
sealed class AgreeOutcome {
  const AgreeOutcome();
}

/// It was agreed. [mission]: where it is being built, once it started: with them, the mission they were in; alone, one of its own. [notStarted]: why it could not.
class Agreed extends AgreeOutcome {
  final String then;
  final String? mission;
  final NotStarted? notStarted;
  const Agreed(this.then, {this.mission, this.notStarted});
}

/// Nothing was done, and the card says why. [stands]: what it is about, when that can be shown. [lapsed]: the yes that waited in Desktop, when it was that one.
class NeedsThem extends AgreeOutcome {
  final Agreement? stands;
  final LapsedYes? lapsed;
  const NeedsThem([this.stands, this.lapsed]);
}

/// The yes that waited in Desktop, wherever they gave it, and did not go
/// ahead: the one to tell, until they press something here or it waits again.
LapsedYes? lapsedOn(Agreement? stands, HeldYes? kept, LapsedYes? lapsed) => stands != null || kept?.then != null ? null : lapsed;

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
/// [settling]: Auto Check is taking care of it by itself. [lapsed]: the yes that Desktop had and that did not go ahead.
/// [starting]: saved with a yes, and nobody builds it yet. [remembered]: some of it is of before, because Desktop did not answer.
typedef _Stands = ({IntentView? view, InFront front, bool settling, HeldYes? kept, LapsedYes? lapsed, SpecAgreed? agreed, bool starting, String? mission, NotStarted? notStarted, bool remembered});

class IntentAgreement extends Notifier<Agreement?> with _OfOneComputer {
  IntentAgreement(this.to);
  final AgreeTo to;
  Timer? _timer;
  final _watches = <Object, ProviderSubscription<Object?>>{};
  final _cards = <bool Function(AgreeOutcome)>[];
  void Function(AgreeOutcome)? _away;

  /// What goes out to Desktop about it, one thing after another. Each one counts as [_underway] until what came of it is seen to.
  Future<void> _last = Future.value();
  int _underway = 0;

  /// How many times it was looked at whether it has gone on, since it was agreed to or Desktop no longer has it.
  int? _looks;

  @override
  Agreement? build() {
    ref.watch(mcpClientProvider);
    ref.onDispose(_rest);
    _last = Future.value();
    _underway = 0;
    return null;
  }

  /// Its card is there: it is told first, and says whether the person can see it. What this answers takes it off.
  void Function() attach(bool Function(AgreeOutcome) card) {
    _cards.add(card);
    return () => _cards.remove(card);
  }

  /// They press [then]. Pressed again while it waits, here or in Desktop: not any more. [decided]: they were shown
  /// what has to be decided before it starts. [away]: told when they cannot see its card.
  void press(String then, {bool decided = false, required void Function(AgreeOutcome) away}) {
    if (state is SendingPress) return;
    _away = away;
    if (!decided && _waiting == then) {
      _takeBack();
      return;
    }
    final now = _stands, press = KeptPress(then, _inFront(now), decided: decided);
    state = press;
    if (_isFree && now != null && !now.remembered && !_isComingIn && !saysTheSame(now.front.says, press.seen.says)) return _stop(_changed(now, press.seen));
    consider();
  }

  String? get _waiting => waitingOf(state, _stands?.kept);

  /// Desktop may have it.
  bool get _isThere => _underway > 0 || _stands?.kept?.then != null || switch (state) { KeptPress(:final held) => held != null, _ => false };

  /// Has Desktop let go of it. What has gone on already stays as it is.
  Future<McpEnvelope> _undo() => _ask((repo) => to.id != null ? repo.undo(to.pid, to.id!, waiting: true) : repo.undoChain(to.pid, to.chain!, waiting: true));

  /// They thought better of it. Wherever Desktop may have it, it has to hear of it.
  Future<void> _takeBack() async {
    final ref = this.ref, then = _waiting, there = _isThere;
    clear();
    if (!there) return;
    state = const TakenBack();
    final env = await _undo();
    if (!_isOf(ref)) return;
    _underway--;
    if (state is TakenBack) state = null;
    final now = _stands;
    if (!env.ok) {
      _tell(Refused(env));
    } else if (state == null && now != null && now.view == null && now.agreed?.then == then) {
      // It had gone on just before.
      _tell(_agreed(then!, now));
    }
    consider();
  }

  /// They are changing something of it. What Desktop has is taken back first, so that it does not go on without that; it goes again with it.
  Future<void> hold() async {
    final ref = this.ref, press = state, then = _waiting;
    if (then == null || !_isThere) return;
    state = KeptPress(then, press is KeptPress ? press.seen : _inFront(_stands), decided: press is KeptPress && press.decided);
    await _undo();
    if (!_isOf(ref)) return;
    _underway--;
    consider();
  }

  /// Something of theirs that was to go with it, [change] when it was one, could not be written: it does not go without that.
  void notWritten(int id, IntentChange? change) {
    if (state is! KeptPress) return;
    final record = _read(id).value?.record, part = change == null || record == null ? null : change.parts(record).firstOrNull;
    _stop(NotWritten(part == null || to.id != null ? part : '$id/$part'));
    // Nor does Desktop, if it could not be told before.
    _watch();
  }

  void clear() {
    _rest();
    state = null;
  }

  /// A change of theirs is part of what they agreed to; what somebody else wrote meanwhile is not.
  void wrote(IntentChange change, SpecRecord before, SpecRecord after) {
    if (state is NotWritten) return clear();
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

  /// Nothing of theirs is on its way to it: neither this, nor what they are writing or changing.
  bool get _isFree => _underway == 0 && !_specs.any((id) => ref.read(intentActsProvider((pid: to.pid, id: id))).busy);

  /// Goes on with what they pressed, if it can be done now.
  void consider() {
    if (state is! KeptPress && state is! NotWritten || !_isFree) return;
    // Reading how it stands may bring news of it, and with them another look at this.
    final now = _stands, press = state;
    if (!_isFree) return;
    // Not known now: Desktop has to answer first.
    if (press == null || now == null || now.remembered || _isComingIn) return _watch();
    if (press is! KeptPress) {
      _dropThere(now);
      return;
    }
    final view = now.view;
    if (view == null) return _saved(press, now);
    final kept = now.kept?.then, stage = _stageFor(press.then, view), reading = _isReading(now, press.then), marked = now.front.marks.difference(press.seen.marks).isNotEmpty;
    if (press.held != null) {
      // Desktop goes on with it by itself.
      if (kept == press.then) return _watch();
      // Another was pressed somewhere else since.
      if (kept != null) return clear();
      // It did not go ahead there, and why is said with it from now on.
      if (now.lapsed case final lapsed?) return _lapsed(lapsed, now, press.seen);
      // Nobody has it, and nothing of the Intent says why: it is just going on, or it was taken back somewhere else.
      if (view.words == press.held && (reading || !marked && stage != 'failed')) return (_looks ??= 0) == 0 ? _watch() : clear();
    }
    final same = saysTheSame(now.front.says, press.seen.says);
    if (reading) {
      _watch();
      // Left with Desktop, it goes on while the phone sleeps.
      if (same && now.kept != null && !now.settling) _go(press);
      return;
    }
    if (!same) return _stop(_changed(now, press.seen));
    // Something of it is theirs to say first, or Desktop has just tried to read it, and could not.
    if (stage == 'asks' || stage == 'incomplete' || stage == 'failed' && press.held != null) return _stop(null);
    if (marked) return _stop(const LeftMarks());
    _go(press);
  }

  Future<void> _dropThere(_Stands now) async {
    final ref = this.ref;
    _rest();
    if (now.kept?.then == null) return;
    final env = await _undo();
    if (!_isOf(ref)) return;
    _underway--;
    if (!env.ok && state is NotWritten) _watch();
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

  /// There is one mission where it goes on. Each step of a plan left alone gets its own.
  bool _isBuiltInOne(String then) => then == 'live' || then == 'alone' && to.id != null;

  Agreed _agreed(String then, _Stands now) => Agreed(then, mission: _isBuiltInOne(then) && !now.starting && now.notStarted == null ? now.mission : null, notStarted: now.notStarted);

  void _stop(Agreement? stands) {
    _rest();
    state = stands;
    _tell(NeedsThem(stands));
  }

  /// It did not go ahead in Desktop, which says so with the Intent from now on: here nothing of it stands.
  void _lapsed(LapsedYes lapsed, _Stands now, InFront seen) {
    clear();
    _tell(NeedsThem(
      switch (lapsed.why) {
        'changed' => _changed(now, seen),
        'marks' => const LeftMarks(),
        _ => null,
      },
      lapsed,
    ));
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

  /// How it stands for what they press: with them, a plan starts with its first Spec, and what a later one asks waits for its turn.
  String? _stageFor(String then, IntentView? view) => then == 'live' ? view?.stageToBuild : view?.stage;
  bool _isReading(_Stands now, String then) => now.settling || _stageFor(then, now.view) == 'checking';

  /// What they had in front, of the words of it. What is marked is said on the gesture itself.
  InFront _inFront(_Stands? now) {
    CardSays? had(AgreeTo to) => ref.read(hadInFrontProvider(to));
    final says = to.id != null ? had(to) : {...?had(to), for (final id in _specs) for (final part in (had(toIntent((pid: to.pid, id: id))) ?? const <String, String>{}).entries) '$id/${part.key}': part.value};
    return (says: says ?? now?.front.says ?? const {}, marks: now?.front.marks ?? const {});
  }

  ChangedMeanwhile _changed(_Stands? now, InFront seen) => ChangedMeanwhile(now == null ? null : firstNews(now.front.says, seen.says));

  /// It says what they had in front, and nothing has been marked that they have not seen.
  bool _isInFront(_Stands now, KeptPress press) => saysTheSame(now.front.says, press.seen.says) && (_isReading(now, press.then) || now.front.marks.difference(press.seen.marks).isEmpty);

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
      lapsed: to.id != null ? steps.single.lapsed : plan?.lapsed,
      // Of a plan some step may have been saved before: what counts is the last yes.
      agreed: [for (final record in records) ?record.agreed].fold<SpecAgreed?>(null, (last, agreed) => last == null || agreed.at.compareTo(last.at) > 0 ? agreed : last),
      starting: notStarted == null && (to.id != null ? records.single.state == 'saved' : !(plan?.launched ?? false)),
      mission: to.id != null ? records.single.conversationId : plan?.conversationId,
      notStarted: notStarted,
      remembered: (plan?.remembered ?? false) || steps.any((step) => step.remembered),
    );
  }

  /// What Desktop answers, once everything that shows it says how it stands now. Whoever asks ends what is [_underway] with it.
  Future<McpEnvelope> _ask(Future<McpEnvelope> Function(SpecRepository repo) action) {
    final ref = this.ref;
    _underway++;
    final mine = _last.then((_) async {
      final env = await _askDesktop(ref, action);
      await _readAll(ref);
      return env;
    });
    _last = mine.then((_) {}, onError: (_) {});
    return mine;
  }

  /// Reads again how all of it stands, with what has just come to a plan.
  Future<void> _readAll(Ref ref) async {
    if (!_isOf(ref)) return;
    final known = _specs;
    await _readAgain(ref, to.pid, known);
    if (_isOf(ref) && _specs.any((id) => !known.contains(id))) await _readAgain(ref, to.pid, _specs);
  }

  /// Sends it for the version of what they had in front.
  Future<McpEnvelope> _agreeTo(Ref ref, SpecRepository repo, KeptPress press) async {
    String? ofPlan;
    if (to.chain != null) {
      // It is read apart from the words of the steps: before them, it never stands for words they have not seen.
      final plan = (await repo.chains(to.pid)).where((chain) => chain.id == to.chain).firstOrNull;
      await _readAll(ref);
      if (!_isOf(ref) || (plan?.remembered ?? true) || _isComingIn) return McpEnvelope.failure('unread', '');
      ofPlan = plan?.intent?.version;
    }
    final now = _stands;
    if (now == null || to.chain != null && now.remembered) return McpEnvelope.failure('unread', '');
    final seen = _isInFront(now, press) ? ofPlan ?? now.view?.version : null;
    if (seen == null) return McpEnvelope.failure('changed-since', '');
    return to.id != null ? repo.agree(to.pid, to.id!, then: press.then, seen: seen, press: press.name, decided: press.decided) : repo.agreeChain(to.pid, to.chain!, then: press.then, seen: seen, press: press.name, decided: press.decided);
  }

  Future<void> _go(KeptPress press) async {
    final ref = this.ref;
    // Reading it first may take a while: how that goes is seen meanwhile.
    _watch();
    final before = _stands, waits = before != null && (_isReading(before, press.then) || const {'unread', 'failed'}.contains(_stageFor(press.then, before.view)));
    // While Desktop reads it nothing of it moves for them: it only goes to wait there.
    final mine = waits ? press : SendingPress(press.then);
    state = mine;
    for (var tries = 0; ; tries++) {
      final env = await _ask((repo) => _agreeTo(ref, repo, press));
      if (!_isOf(ref)) return;
      _underway--;
      // Meanwhile they changed something of it, or took it back.
      if (!identical(state, mine)) return consider();
      final now = _stands, code = refusalOf(env), reading = now == null ? waits : _isReading(now, press.then);
      if (env.ok && env.data['kept'] is Map) {
        state = press.heldFor(now?.kept?.then == press.then ? now?.view?.words : null);
        if (!reading) consider();
        return;
      }
      // What the reader marks, or its agent settles, makes it another version that says the same.
      if (code == 'changed-since' && now?.view != null && _isInFront(now!, press) && tries < 2) continue;
      // It is looked at again until Desktop answers and it has been read, and what is in the way by then is told once.
      if (code == 'unread' || !env.ok && reading && const {'changed-since', 'not-sufficient', 'auto-checking', 'offline', 'timeout'}.contains(code)) {
        state = press;
        return;
      }
      // It is still an Intent: that press had been taken back somewhere else before this got there.
      if (env.ok && now?.view != null && !now!.remembered && env.data['started'] is! Map && env.data['notStarted'] is! Map) return clear();
      final (stands, outcome) = _whatCame(press, env, now);
      _rest();
      state = stands;
      return _tell(outcome);
    }
  }

  (Agreement?, AgreeOutcome) _whatCame(KeptPress press, McpEnvelope env, _Stands? now) {
    (Agreement?, AgreeOutcome) stopped(Agreement? stands) => (stands, NeedsThem(stands));
    final stage = _stageFor(press.then, now?.view), same = now?.view != null && saysTheSame(now!.front.says, press.seen.says);
    if (env.ok) {
      final started = env.data['started'];
      return (null, Agreed(press.then, mission: _isBuiltInOne(press.then) && started is Map ? started['conversationId'] as String? : null, notStarted: notStartedOf(env.data['notStarted'])));
    }
    return switch (refusalOf(env)) {
      'changed-since' => stopped(same ? const LeftMarks() : _changed(now, press.seen)),
      'not-sufficient' => stopped(stage == 'asks' || stage == 'incomplete' ? null : const LeftMarks()),
      'to-decide' => stopped(ToDecide(press.then, AgreeNeeds.of(env), env)),
      // The phone slept while Desktop did it.
      _ when now != null && now.view == null && now.agreed?.then == press.then => (null, _agreed(press.then, now)),
      _ => (null, Refused(env)),
    };
  }
}
