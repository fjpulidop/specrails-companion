import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../mission_providers.dart';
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

  bool _reading = false, _more = false;

  @override
  Future<OrderAbout?> build() async {
    final orders = ref.watch(cloudOrdersProvider);
    if (orders == null || !orders.kinds.any((kind) => kind.startsWith('${item.item.split('/').first}.'))) return null;
    final news = orders.news.listen((frame) {
      if (_concerns(frame)) again();
    });
    ref.onDispose(news.cancel);
    // Who is there, what takes orders and which letters are compared come with the state.
    ref.listen(cloudProvider.select((view) => view.state), (_, _) => again());
    _reading = true;
    try {
      return await _look(orders, null);
    } finally {
      _reading = false;
      if (_more && ref.mounted) scheduleMicrotask(again);
    }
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

  /// Reads it again. One read at a time; news that comes meanwhile brings one more.
  Future<void> again() async {
    if (_reading) {
      _more = true;
      return;
    }
    _reading = true;
    try {
      do {
        _more = false;
        final orders = ref.read(cloudOrdersProvider);
        if (orders == null) return;
        final next = await _look(orders, state.value);
        if (!ref.mounted) return;
        state = AsyncData(next);
      } while (_more);
    } finally {
      _reading = false;
    }
  }

  Future<OrderAbout> _look(CloudOrders orders, OrderAbout? shown) async {
    final OrderAbout next;
    try {
      next = await orders.about(item);
    } on OrdersUnread catch (error) {
      return error.passing && shown != null ? shown : OrderAbout.unread;
    }
    if (!ref.mounted || next.asksAs(shown)) return next;
    try {
      await _readShown();
    } catch (_) {
      return shown ?? OrderAbout.unread;
    }
    return next;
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

/// What this phone remembers of what it asked while the app is open, in memory
/// only: the page keeps no words of the person anywhere.
class OrdersAsked {
  /// Being sent now.
  final Set<String> sending;

  /// What each order was about, by its id: an order only says its kind.
  final Map<String, String> things;

  /// Done, and what it changed has not been seen here yet: since when.
  final Map<String, DateTime> arriving;

  /// The messages, by the order that took them.
  final Map<String, String> texts;

  /// Messages that could not be sent after their screen was closed, for when it is open again.
  final Map<OrderItem, String> unsent;

  /// Ended ones the person has put away.
  final Set<String> away;
  const OrdersAsked({this.sending = const {}, this.things = const {}, this.arriving = const {}, this.texts = const {}, this.unsent = const {}, this.away = const {}});

  OrdersAsked copyWith({Set<String>? sending, Map<String, String>? things, Map<String, DateTime>? arriving, Map<String, String>? texts, Map<OrderItem, String>? unsent, Set<String>? away}) =>
      OrdersAsked(sending: sending ?? this.sending, things: things ?? this.things, arriving: arriving ?? this.arriving, texts: texts ?? this.texts, unsent: unsent ?? this.unsent, away: away ?? this.away);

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

  /// What is said of [orders] where they were asked: what goes on, what is done
  /// until it shows, and what did not work until something of the same kind is asked again.
  List<CloudOrder> toTell(List<CloudOrder> orders) => [
    for (final (index, order) in orders.indexed)
      if (order.isOpen ||
          order.state == 'done' && arriving.containsKey(order.id) ||
          const {'refused', 'failed', 'unknown', 'expired'}.contains(order.state) && !away.contains(order.id) && !orders.take(index).any((newer) => newer.kind == order.kind))
        order,
  ];
}

class OrdersAskedNotifier extends Notifier<OrdersAsked> {
  @override
  OrdersAsked build() {
    final orders = ref.watch(cloudOrdersProvider);
    // Signed out, or another source: what was asked is not kept.
    if (orders == null) return const OrdersAsked();
    final news = orders.news.listen(_heard);
    ref.onDispose(news.cancel);
    ref.listen(cloudProvider.select((view) => view.state.syncedAt), (_, at) {
      // Looked at for a while since: whatever it changed is here, or never will be news.
      if (at != null) _arrived((id, since) => at.difference(since) > const Duration(minutes: 1));
    });
    return const OrdersAsked();
  }

  void _heard(Map<String, dynamic> frame) {
    final type = frame['type'];
    if (type == 'cloud.order') {
      final order = CloudOrder.fromJson(frame['order']);
      if (order != null && order.kind != 'check' && order.state == 'done') _done(order);
    } else if (type == 'spec_record_updated' || type == 'spec_chain_updated' || type == 'mission.updated') {
      final mission = type == 'mission.updated' ? 'mission/${frame['conversationId']}' : null;
      _arrived((id, _) => _about[id]?.project == frame['projectId'] && (mission == null ? !_about[id]!.item.startsWith('mission/') : _about[id]!.item == mission));
    }
  }

  /// What each one that is done was about.
  final _about = <String, OrderItem>{};

  void _done(CloudOrder order) {
    if (_about.containsKey(order.id)) return;
    _about[order.id] = order.about;
    state = state.copyWith(arriving: {...state.arriving, order.id: DateTime.now()}, texts: {...state.texts}..remove(order.id));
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
    if (orders == null) return const OrderAnswer(code: 'offline');
    state = state.copyWith(sending: {...state.sending, thing});
    try {
      final answer = await orders.send(item, can, to: to, says: says);
      if (!ref.mounted) return answer;
      if (answer.order case final order?) {
        final text = says['text'];
        state = state.copyWith(things: {...state.things, order.id: thing}, texts: text is String && !_about.containsKey(order.id) ? {...state.texts, order.id: text} : null);
        if (order.state == 'done') _done(order);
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
    if (orders == null) return const OrderAnswer(code: 'offline');
    final answer = await orders.cancel(order.id);
    if (ref.mounted) {
      ref.invalidate(orderListProvider);
      await _look(order.about);
    }
    return answer;
  }

  Future<void> _look(OrderItem item) async {
    if (ref.exists(orderAboutProvider(item))) await ref.read(orderAboutProvider(item).notifier).again();
  }

  /// The person has read how it ended.
  void putAway(CloudOrder order) => state = state.copyWith(away: {...state.away, order.id});

  void keepText(OrderItem item, String text) => state = state.copyWith(unsent: {...state.unsent, item: text});

  /// The message that waits for the screen of [item]; it is given once.
  String? takeText(OrderItem item) {
    final text = state.unsent[item];
    if (text != null) state = state.copyWith(unsent: {...state.unsent}..remove(item));
    return text;
  }
}

final ordersAskedProvider = NotifierProvider<OrdersAskedNotifier, OrdersAsked>(OrdersAskedNotifier.new);
