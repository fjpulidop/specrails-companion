import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../mission_drafts.dart';
import '../mission_providers.dart';
import '../models.dart';
import '../spec_providers.dart';
import 'cloud_orders.dart';
import 'cloud_providers.dart';

/// Asking the person's computers through the cloud. Null with a computer
/// connected directly, in the demo, and with a cloud that does not carry orders.
final cloudOrdersProvider = Provider<CloudOrders?>((ref) {
  // As one text: the same kinds read again are not another way of asking.
  final kinds = ref.watch(orderKindsProvider.select((kinds) => (kinds.where(orderKinds.contains).toList()..sort()).join(' ')));
  if (kinds.isEmpty) return null;
  final session = watchSession(ref);
  return session == null ? null : CloudOrders(session, kinds.split(' ').toSet());
});

/// The computers where a mission of a project can be. Empty with a computer connected directly, and while none does what is asked from here.
final missionPlacesProvider = FutureProvider.autoDispose.family<List<OrderPlace>, String>((ref, project) async {
  final orders = ref.watch(cloudOrdersProvider);
  if (orders == null || !ref.watch(onlyReadsProvider) || ref.watch(specsOnlyReadProvider)) return const [];
  // Who is there, and what each one takes, come with the state.
  ref.watch(cloudProvider.select((view) => view.state));
  try {
    return await orders.places(project);
  } on OrdersUnread catch (_) {
    return const [];
  }
});

/// The computer where the person last chose to begin a mission.
class MissionComputer extends Notifier<String?> {
  static const prefsKey = 'cloud_mission_computer';
  @override
  String? build() {
    unawaited(SharedPreferences.getInstance().then((prefs) {
      if (ref.mounted) state ??= prefs.getString(prefsKey);
    }));
    return null;
  }

  Future<void> choose(String id) async {
    state = id;
    await (await SharedPreferences.getInstance()).setString(prefsKey, id);
  }
}

final missionComputerProvider = NotifierProvider<MissionComputer, String?>(MissionComputer.new);

/// Where a new mission begins: the one they chose, while it can take it, or else the first that can.
OrderPlace? missionPlaceOf(List<OrderPlace> places, String? chosen) {
  final can = places.where((place) => place.why == null);
  return can.where((place) => place.id == chosen).firstOrNull ?? can.firstOrNull;
}

/// What can be asked about one thing now. Null where nothing is ever asked this way.
///
/// What it was offered with (`seen`) says what the person was looking at. So
/// when that changes, what is on screen is read again first, and only then are
/// its buttons the new ones: nobody says yes to something they have not seen.
/// A mission is read by its own screen, which does the same with it.
final orderAboutProvider = AsyncNotifierProvider.autoDispose.family<OrderAboutNotifier, OrderAbout?, OrderItem>(OrderAboutNotifier.new);

class OrderAboutNotifier extends AsyncNotifier<OrderAbout?> {
  final OrderItem item;
  OrderAboutNotifier(this.item);

  /// The readings of the source in use.
  Readings? _readings;

  @override
  Future<OrderAbout?> build() async {
    final orders = ref.watch(cloudOrdersProvider);
    _readings = null;
    if (orders == null || !orders.kinds.any((kind) => kind.startsWith('${item.item.split('/').first}.'))) return null;
    OrderAbout? shown;
    late final Readings readings;
    readings = _readings = Readings(() async {
      final next = await _look(orders, shown);
      // Signed out meanwhile, or another way of asking: it says nothing about now.
      if (ref.mounted && identical(_readings, readings)) state = AsyncData(shown = next);
    });
    final news = orders.news.listen((frame) {
      if (_concerns(frame)) again();
    });
    ref.onDispose(news.cancel);
    // Who is there, what takes orders and which letters are compared come with the state.
    ref.listen(cloudProvider.select((view) => view.state), (_, _) => again());
    await readings.again();
    return shown;
  }

  /// Reads again what is on screen of it.
  Future<void> _readShown() async {
    switch (item.item.split('/')) {
      case ['spec', final id] when int.tryParse(id) != null:
        final shown = specStandingProvider((pid: item.project, id: int.parse(id)));
        ref.invalidate(shown);
        final held = ref.listen(shown, (_, _) {});
        await ref.read(shown.future).whenComplete(held.close);
      case ['chain', _]:
        ref.invalidate(specChainsProvider(item.project));
        await ref.read(specChainsProvider(item.project).future);
    }
  }

  bool _concerns(Map<String, dynamic> frame) {
    if (frame['type'] == 'cloud.order') return CloudOrder.fromJson(frame['order'])?.about == item;
    return frame['projectId'] == item.project &&
        switch (frame['type']) {
          'spec_record_updated' || 'spec_chain_updated' => !item.item.startsWith('mission/'),
          'mission.updated' => item.item == 'mission/${frame['conversationId']}',
          _ => false,
        };
  }

  /// Reads it again. Done once it was read from now on: what is offered then is not from before.
  Future<void> again() async => _readings?.again();

  Future<OrderAbout> _look(CloudOrders orders, OrderAbout? shown) async {
    final OrderAbout next;
    try {
      next = await orders.about(item);
    } on OrdersUnread catch (error) {
      return error.passing && shown != null ? shown : OrderAbout.unread;
    }
    // Each look at the cloud asks for it again, and most of them say the same.
    if (next.saysAs(shown, DateTime.now())) return shown!;
    if (!ref.mounted || next.asksAs(shown)) return next;
    try {
      await _readShown();
    } catch (_) {
      return shown ?? OrderAbout.unread;
    }
    return next;
  }
}

/// One reading at a time. Whoever asks for one waits for one that began after.
class Readings {
  final Future<void> Function() _read;
  Readings(this._read);

  Future<void>? _now;
  bool _more = false;

  Future<void> again() {
    _more = true;
    return _now ??= _on();
  }

  Future<void> _on() async {
    try {
      while (_more) {
        _more = false;
        await _read();
      }
    } finally {
      _now = null;
    }
  }
}

/// The last things asked from this phone, newest first.
final orderListProvider = FutureProvider.autoDispose<List<CloudOrder>>((ref) async {
  final orders = ref.watch(cloudOrdersProvider);
  if (orders == null) return const [];
  final news = orders.news.listen((frame) {
    if (frame['type'] == 'cloud.order') ref.invalidateSelf();
  });
  ref.onDispose(news.cancel);
  try {
    return await orders.list();
  } catch (_) {
    // It is read again with the next thing the cloud says.
    if (ref.mounted) ref.listen(cloudProvider.select((view) => view.state), (_, _) => ref.invalidateSelf());
    rethrow;
  }
}, retry: (_, _) => null);

/// Something was asked about this and has not ended.
final orderOpenProvider = Provider.autoDispose.family<CloudOrder?, OrderItem>(
  (ref, item) => ref.watch(orderListProvider).value?.where((order) => order.isOpen && order.about == item).firstOrNull,
);

/// A message its computer already has, whose words have not come back in the conversation. [after]: the last one the person saw when they wrote it.
typedef SentMessage = ({OrderItem item, String text, String after, DateTime since});

/// What this phone remembers of what it asked while the app is open. Of that, only
/// the words that are not known to have arrived stay on it ([MissionDrafts.asked]).
class OrdersAsked {
  /// Being sent now.
  final Set<String> sending;

  /// What each order was about, by its id: an order only says its kind.
  final Map<String, String> things;

  /// Done, and what it changed has not been seen here yet: since when.
  final Map<String, DateTime> arriving;

  /// The messages that are not known to have arrived, by the order that took them.
  final Map<String, String> texts;

  /// The messages that were delivered, by their order, oldest first.
  final Map<String, SentMessage> sent;

  /// Ended ones the person has put away.
  final Set<String> away;
  const OrdersAsked({this.sending = const {}, this.things = const {}, this.arriving = const {}, this.texts = const {}, this.sent = const {}, this.away = const {}});

  OrdersAsked copyWith({Set<String>? sending, Map<String, String>? things, Map<String, DateTime>? arriving, Map<String, String>? texts, Map<String, SentMessage>? sent, Set<String>? away}) =>
      OrdersAsked(sending: sending ?? this.sending, things: things ?? this.things, arriving: arriving ?? this.arriving, texts: texts ?? this.texts, sent: sent ?? this.sent, away: away ?? this.away);

  static String _thing(OrderItem item, OrderCan can) => '${item.project} ${item.item} ${can.key}';

  bool isSending(OrderItem item, OrderCan can) => sending.contains(_thing(item, can));

  /// Asking for [can] now would be asking twice: it is leaving, it is under
  /// way, or it is done and what it changed is still on its way here.
  bool holds(OrderItem item, OrderCan can, OrderAbout about) {
    if (isSending(item, can)) return true;
    // One message can follow another.
    if (can.kind == 'mission.send') return false;
    final thing = _thing(item, can);
    return about.orders.any((order) {
      final known = things[order.id];
      if (order.isOpen) {
        // Stopping or discarding it leaves nothing else to ask meanwhile.
        if (order.kind == 'spec.stop' || order.kind == 'spec.discard') return true;
        return order.kind == can.kind && (known == null || known == thing);
      }
      return arriving.containsKey(order.id) && known == thing;
    });
  }

  /// Something is being done about it, or is done and on its way here: there is nothing to decide meanwhile.
  bool isUnderWay(OrderAbout about) => about.orders.any((order) => order.isOpen || arriving.containsKey(order.id));

  static const _forItsAgent = ['mission.send', 'mission.card'];

  /// What was asked of the agent of [item], a mission, is on its way to it or
  /// under way, on a computer that is there. For one that is not, it may wait
  /// for an hour: that is told, and nothing is happening meanwhile.
  bool asksItsAgent(OrderItem item, OrderAbout? about, DateTime now) {
    if (about == null || !(about.at?.isThere(now) ?? false)) return false;
    return _forItsAgent.any((kind) => sending.any((thing) => thing.startsWith('${item.project} ${item.item} $kind'))) ||
        about.orders.any((order) => _forItsAgent.contains(order.kind) && (order.isOpen || arriving.containsKey(order.id)));
  }

  /// A message was just delivered to [item], and its agent has not been seen at work with it yet. [said]: the conversation as it is here.
  bool waitsForItsAgent(OrderItem item, List<({String id, String text, bool mine})> said, DateTime now) =>
      sent.values.any((one) => one.item == item && now.difference(one.since) < _untilItsAgentShows) && (onTheirWay(item, said).isNotEmpty || (said.lastOrNull?.mine ?? false));

  /// The same, where the conversation is not read: the last thing in it, as [about] says it, is still the one that the person answered.
  bool toldItsAgent(OrderItem item, OrderAbout about, DateTime now) =>
      sent.values.any((one) => one.item == item && one.after == about.of('mission.send')?.seen && now.difference(one.since) < _untilItsAgentShows);

  /// Longer than its computer takes to say that it began.
  static const _untilItsAgentShows = Duration(minutes: 2);

  /// Of the messages delivered to [item], the ones that are not in [said], its whole conversation with who says each thing: its agent has
  /// not read them, or it has and that is still on its way here.
  List<({String id, String text})> onTheirWay(OrderItem item, List<({String id, String text, bool mine})> said) {
    final left = [...said.indexed], result = <({String id, String text})>[];
    for (final MapEntry(key: id, value: message) in sent.entries) {
      if (message.item != item) continue;
      final from = said.indexWhere((one) => one.id == message.after), words = _words(message.text);
      final here = left.indexWhere((one) => one.$1 > from && one.$2.mine && _words(one.$2.text) == words);
      if (here < 0) {
        result.add((id: id, text: message.text));
      } else {
        left.removeAt(here);
      }
    }
    return result;
  }

  static String _words(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// [newer] asks again for what [order] asked for. A message whose words can still be put back is not replaced by another one.
  bool _asksAgain(CloudOrder newer, CloudOrder order) {
    final thing = things[order.id], newerThing = things[newer.id];
    return newer.kind == order.kind && !texts.containsKey(order.id) && (thing == null || newerThing == null || thing == newerThing);
  }

  /// One of days ago says nothing of how the thing is now. The list in the settings has it.
  static bool _isRecent(CloudOrder order) => order.at == null || DateTime.now().difference(order.at!) < const Duration(days: 1);

  /// It did not work, or that is not known, and it is still told.
  static bool _wentWrong(CloudOrder order) => const {'refused', 'failed', 'unknown', 'expired'}.contains(order.state) && _isRecent(order);

  /// What is said of [orders] where they were asked: what goes on, what is done
  /// until it shows, and what did not work, for a day or until it is asked for again.
  List<CloudOrder> toTell(List<CloudOrder> orders) => [
    for (final (index, order) in orders.indexed)
      if (order.isOpen || order.state == 'done' && arriving.containsKey(order.id) || _wentWrong(order) && !away.contains(order.id) && !orders.take(index).any((newer) => _asksAgain(newer, order)))
        order,
  ];
}

class OrdersAskedNotifier extends Notifier<OrdersAsked> {
  /// What was last heard of each one, which may come before it is known to be ours.
  final _heard = <String, CloudOrder>{};

  /// By the order of a message, the last one the person had seen when they wrote it.
  final _after = <String, String>{};

  @override
  OrdersAsked build() {
    _heard.clear();
    _after.clear();
    // Signed out, or another source: what was asked is not kept. While a key
    // changes nothing can be asked, and the messages of the person stay.
    final (isIn, _) = ref.watch(cloudProvider.select((view) => (view.state.signedIn, view.state.account)));
    if (ref.watch(sourceProvider) != DataSource.cloud || !isIn) return const OrdersAsked();
    StreamSubscription<Map<String, dynamic>>? news;
    ref.listen(cloudOrdersProvider, (_, orders) {
      news?.cancel();
      news = orders?.news.listen(_hear);
      if (orders != null) _catchUp(orders);
    }, fireImmediately: true);
    ref.onDispose(() => news?.cancel());
    ref.listen(cloudProvider.select((view) => view.state.syncedAt), (_, at) {
      // Looked at for a while since: whatever it changed is here, or never will be news.
      if (at == null) return;
      _arrived((id, since) => at.difference(since) > const Duration(minutes: 1));
      // An agent that is working reads it when it ends its turn. Much later, the conversation is what counts.
      if (state.sent.values.any((one) => at.difference(one.since) > _sentIsTold)) {
        state = state.copyWith(sent: {for (final MapEntry(:key, :value) in state.sent.entries) if (at.difference(value.since) <= _sentIsTold) key: value});
      }
    });
    return OrdersAsked(texts: {for (final MapEntry(:key, :value) in _drafts.asked.entries) key: value.text});
  }

  static const _sentIsTold = Duration(minutes: 30);

  /// The words of the person that are on their way, or did not arrive.
  MissionDrafts get _drafts => ref.read(draftsProvider).to(cloudMissions);

  /// What became, while nobody listened here, of the messages that were on
  /// their way. The words of one that is told no more go back to their box: it
  /// is not known that anybody has them.
  Future<void> _catchUp(CloudOrders orders) async {
    final waiting = _drafts.asked.keys.toList();
    if (waiting.isEmpty) return;
    final List<CloudOrder> now;
    try {
      now = await orders.list();
    } catch (_) {
      return; // The next thing the cloud says of them is heard.
    }
    if (!ref.mounted) return;
    for (final id in waiting) {
      final order = now.where((one) => one.id == id).firstOrNull;
      if (order?.state == 'done') {
        state = state.copyWith(texts: _without(id));
      } else if (order == null || !order.isOpen && !OrdersAsked._wentWrong(order)) {
        _return(id);
      }
    }
  }

  /// Nobody waits for the words of [order] any more.
  Map<String, String> _without(String order) {
    _drafts.answered(order);
    return {...state.texts}..remove(order);
  }

  void _hear(Map<String, dynamic> frame) {
    final type = frame['type'];
    if (type == 'cloud.order') {
      final order = CloudOrder.fromJson(frame['order']);
      if (order != null && order.kind != 'check') _moved(order);
    } else if (type == 'spec_record_updated' || type == 'spec_chain_updated' || type == 'mission.updated') {
      final mission = type == 'mission.updated' ? 'mission/${frame['conversationId']}' : null;
      _arrived((id, _) => switch (_heard[id]) {
        null => false,
        final order => order.project == frame['projectId'] && (mission == null ? !order.item.startsWith('mission/') : order.item == mission),
      });
    }
  }

  void _moved(CloudOrder order) {
    final wasDone = _heard[order.id]?.state == 'done';
    _heard[order.id] = order;
    if (order.state == 'done' && order.kind == 'mission.send' && state.texts.containsKey(order.id)) {
      // It is shown among the messages, not as something that was asked.
      final message = (item: order.about, text: state.texts[order.id]!, after: _after[order.id] ?? '', since: DateTime.now());
      state = state.copyWith(arriving: {...state.arriving}..remove(order.id), texts: _without(order.id), sent: {...state.sent, order.id: message});
    } else if (order.state == 'done') {
      state = state.copyWith(arriving: wasDone ? null : {...state.arriving, order.id: DateTime.now()});
    } else if (order.state == 'cancelled') {
      _return(order.id);
    }
  }

  void _arrived(bool Function(String id, DateTime since) here) {
    if (!state.arriving.entries.any((one) => here(one.key, one.value))) return;
    state = state.copyWith(arriving: {for (final MapEntry(:key, :value) in state.arriving.entries) if (!here(key, value)) key: value});
  }

  /// Asks for [can] of [to]. Null: it is already being asked for, and nothing
  /// was sent. Only ever called from the person's tap on that very thing.
  Future<OrderAnswer?> ask(OrderItem item, OrderCan can, {required String to, Map<String, Object?> says = const {}}) async {
    final thing = OrdersAsked._thing(item, can);
    if (state.sending.contains(thing)) return null;
    final orders = ref.read(cloudOrdersProvider);
    if (orders == null) return const OrderAnswer(code: 'not_available');
    state = state.copyWith(sending: {...state.sending, thing});
    try {
      final answer = await orders.send(item, can, to: to, says: says);
      if (!ref.mounted) return answer;
      if (answer.order case final order?) {
        final text = says['text'];
        _after[order.id] = can.seen ?? '';
        if (text is String) _drafts.ask(order.id, item.item.split('/').last, text);
        state = state.copyWith(things: {...state.things, order.id: thing}, texts: text is String ? {...state.texts, order.id: text} : null);
        _moved(_heard[order.id] ?? order);
      }
      // Whatever it said, what can be asked now is read before the button is back.
      await _look(item);
      return answer;
    } finally {
      if (ref.mounted) state = state.copyWith(sending: {...state.sending}..remove(thing));
    }
  }

  Future<OrderAnswer> cancel(CloudOrder order) async {
    final orders = ref.read(cloudOrdersProvider);
    if (orders == null) return const OrderAnswer(code: 'not_available');
    final answer = await orders.cancel(order.id);
    if (!ref.mounted) return answer;
    if (answer.order case final now?) _moved(now);
    ref.invalidate(orderListProvider);
    await _look(order.about);
    return answer;
  }

  Future<void> _look(OrderItem item) async {
    if (ref.exists(orderAboutProvider(item))) await ref.read(orderAboutProvider(item).notifier).again();
  }

  /// The person has read how it ended, and does not want its words back.
  void putAway(CloudOrder order) => state = state.copyWith(away: {...state.away, order.id}, texts: _without(order.id));

  /// Its words go back to their message box, to be read there before they go again.
  void putBack(CloudOrder order) {
    _return(order.id);
    putAway(order);
  }

  void _return(String order) {
    final words = _drafts.answered(order);
    if (words == null) return;
    state = state.copyWith(texts: {...state.texts}..remove(order));
    _drafts.giveBack(words.mission, words.text);
  }
}

final ordersAskedProvider = NotifierProvider<OrdersAskedNotifier, OrdersAsked>(OrdersAskedNotifier.new);

/// The agents to offer for a mission on [place]: the ones that computer has, first those the project is worked with.
/// With none that says its own, the project's.
List<String> agentsToOffer(List<String> project, OrderPlace? place) {
  final there = place?.engines ?? const <String>[];
  if (there.isEmpty) return project.isEmpty ? companionProviderIds : project;
  return {...project.where(there.contains), ...there}.toList();
}
