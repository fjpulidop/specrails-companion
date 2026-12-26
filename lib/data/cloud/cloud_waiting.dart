import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../inbox_models.dart';
import '../mission_models.dart' show parseDesktopTime;
import '../mission_providers.dart';
import '../models.dart' show Project, refId;
import '../providers.dart';
import '../spec_models.dart' show SpecSummary;
import '../spec_providers.dart';
import 'cloud_order_providers.dart';
import 'cloud_orders.dart';
import 'cloud_providers.dart';

/// Something that waits for the person, with what it can be asked with from here when it can be.
typedef WaitingRow = ({InboxItem row, OrderItem item, OrderCan? can, OrderAbout? about});

/// What waits for the person in the cloud's copy, as the app finds it by itself.
class CloudWaiting {
  final List<WaitingRow> rows;

  /// The deliveries that it has no row for, and why, by the id of the row: the list of the script may have them.
  final Map<String, DeliveryNote> notes;

  /// Everything was looked at once. Until then, nothing found does not mean that nothing waits.
  final bool loadedOnce;

  /// Something could not be read the last time: what was known of it stays.
  final bool failed;
  const CloudWaiting({this.rows = const [], this.notes = const {}, this.loadedOnce = false, this.failed = false});
}

/// A card of a mission that nobody has decided. [answered]: the person has written since, which is an answer too.
typedef _Card = ({String id, String kind, DateTime? at, bool answered});

/// The copy has it and cannot open it, now or later: a lost connection is another thing.
class _Unopened implements Exception {
  const _Unopened();
}

/// The cards of the missions and the deliveries that wait for the person's word.
/// The list of the cloud's script has no cards, and the deliveries only since
/// some version, without what can be asked about each: they are found where the
/// screens of a mission and of a Spec find them, and [InboxSnapshot.withFound]
/// makes one row of the two. With a computer connected directly there is
/// nothing to look for: its own list says it all.
class CloudWaitingNotifier extends Notifier<CloudWaiting> {
  Readings? _readings;
  final _rows = <OrderItem, List<WaitingRow>>{};
  final _notes = <OrderItem, ({String id, DeliveryNote note})>{};

  /// The cards of each mission. All its messages are opened to read them, so once is enough until it changes.
  final _cards = <OrderItem, ({String updated, List<_Card> cards})>{};

  /// What can be asked about each mission, and since when that is known. To say it all its messages are opened too.
  final _abouts = <OrderItem, ({OrderAbout about, DateTime at})>{};

  /// Everything that may make it something else is told. This is only for what
  /// is not: when its computer was last seen, and news that never came.
  static const _aboutHolds = Duration(minutes: 5);

  /// How many times each thing has changed: what was being read meanwhile is not news.
  final _changes = <OrderItem, int>{};

  /// How many times something was forgotten: what was being read meanwhile is not kept.
  int _forgotten = 0;

  /// The questions of a project that are looked for: as many things as Desktop's own list has of each one.
  static const _most = 50;

  @override
  CloudWaiting build() {
    _readings = null;
    _rows.clear();
    _notes.clear();
    _cards.clear();
    _changes.clear();
    _forget((_) => true);
    final session = ref.watch(sourceProvider) == DataSource.cloud ? watchSession(ref) : null;
    if (session == null) return const CloudWaiting(loadedOnce: true);
    late final Readings readings;
    readings = _readings = Readings(() => _look(() => ref.mounted && identical(_readings, readings)));
    final news = session.messages.listen(_hear);
    ref.onDispose(news.cancel);
    // Which computers can be asked says which of their questions can be answered.
    void others() {
      _forget((_) => true);
      refresh();
    }

    ref.listen(cloudOrdersProvider, (_, _) => others());
    ref.listen(cloudProvider.select((view) => [for (final one in view.state.computers) if (one.compared) one.id].join(' ')), (_, _) => others());
    return const CloudWaiting();
  }

  /// Looks again. Done once it was looked at from now on.
  Future<void> refresh() async => _readings?.again();

  void _hear(Map<String, dynamic> frame) {
    if (frame['type'] == 'mission.updated') {
      final item = (project: '${frame['projectId']}', item: 'mission/${frame['conversationId']}');
      _cards.remove(item);
      _changed(item);
    } else if (frame['type'] == 'spec_chain_updated') {
      // What a computer says of itself, and that it left, is told so: as a change of who builds what, in every project.
      _forget((item) => item.project == frame['projectId']);
    } else if (frame['type'] == 'cloud.order') {
      final order = CloudOrder.fromJson(frame['order']);
      if (order == null || order.kind == 'check') return;
      _changed(order.about);
      // What was just answered does not wait any more, also before it is looked at again.
      if (order.isOpen || order.state == 'done') {
        final now = DateTime.now(), had = _rows[order.about];
        bool isAnswered(WaitingRow one) => switch (order.kind) {
          'spec.stop' || 'spec.discard' => true,
          // Words answer whatever was asked, once somebody is there to hear them.
          'mission.send' => one.about?.at?.isThere(now) ?? false,
          final kind => one.can?.kind == kind,
        };
        if (had == null || !had.any(isAnswered)) return;
        _put(order.about, [for (final one in had) if (!isAnswered(one)) one]);
        for (final (:row, item: _, can: _, about: _) in had) {
          if (row.kind == InboxKind.delivery) _notes[order.about] = (id: row.id, note: (computer: row.computer, answered: true));
        }
        _tell();
      }
    }
  }

  void _changed(OrderItem item) {
    _changes[item] = (_changes[item] ?? 0) + 1;
    _forget((one) => one == item);
  }

  void _forget(bool Function(OrderItem item) which) {
    _forgotten++;
    _abouts.removeWhere((item, _) => which(item));
  }

  void _put(OrderItem item, List<WaitingRow> rows) => rows.isEmpty ? _rows.remove(item) : _rows[item] = rows;

  /// Lets go of what is not there any more, or waits for nothing.
  void _keep(bool Function(OrderItem item) stays) {
    _rows.removeWhere((item, _) => !stays(item));
    _notes.removeWhere((item, _) => !stays(item));
  }

  /// Not with each thing that is read: a list of hundreds would be made again
  /// for each one, and would move under the finger meanwhile.
  void _tell({bool? loadedOnce, bool? failed}) =>
      state = CloudWaiting(rows: [for (final rows in _rows.values) ...rows], notes: {for (final (:id, :note) in _notes.values) id: note}, loadedOnce: loadedOnce ?? state.loadedOnce, failed: failed ?? state.failed);

  Future<void> _look(bool Function() isOn) async {
    var whole = true;
    Future<void> part(Future<void> Function() read) async {
      if (!isOn()) return;
      try {
        await read();
      } on _Unopened {
        // What was known of it stays, and the rest is as it is.
      } catch (_) {
        whole = false;
      }
    }

    // True when what was read is how it is now.
    Future<bool> thing(OrderItem item, Future<List<WaitingRow>> Function() read) async {
      var isKnown = false;
      await part(() async {
        final before = _changes[item];
        final rows = await read();
        if (!isOn() || _changes[item] != before) return;
        _put(item, rows);
        isKnown = true;
      });
      return isKnown;
    }

    await part(() async {
      // What can be asked for is told with what the cloud serves.
      await ref.read(mobileCapabilitiesProvider.future);
      if (!isOn()) return;
      final projects = await ref.read(projectsProvider.future);
      if (!isOn()) return;
      final there = {for (final project in projects) project.id};
      _keep((item) => there.contains(item.project));
      for (final project in projects) {
        await part(() => _lookAtSpecs(project, isOn, thing));
      }
      if (isOn()) _tell();
      await part(() => _lookAtMissions(projects, isOn, thing));
    });
    if (isOn()) _tell(loadedOnce: whole || state.loadedOnce, failed: !whole);
  }

  Future<void> _lookAtSpecs(Project project, bool Function() isOn, Future<bool> Function(OrderItem, Future<List<WaitingRow>> Function()) thing) async {
    // Only the computer that builds a Spec knows that its delivery waits, and says it to who can give the word.
    final orders = ref.read(cloudOrdersProvider), specs = ref.read(specRepositoryProvider);
    final built = orders == null || specs == null || !orders.kinds.contains('spec.deliver') ? const <OrderItem, SpecSummary>{} : {
      for (final spec in (await specs.summaries(project.id)).values)
        // One that is built alone delivers by itself, and one that nobody has waits for nobody.
        if (spec.elsewhere != null && spec.mode != 'alone' && const {'building', 'delivered'}.contains(spec.state)) (project: project.id, item: 'spec/${spec.id}'): spec,
    };
    if (!isOn()) return;
    _keep((item) => item.project != project.id || !item.item.startsWith('spec/') || built.containsKey(item));
    for (final MapEntry(key: item, value: spec) in built.entries) {
      final id = '${project.id}:delivery:${spec.id}';
      Future<DateTime?> changed() async => (await specs!.standing(project.id, spec.id)).record.updatedAt;
      DeliveryNote? note;
      final isKnown = await thing(item, () async {
        final about = await _about(orders!, item), can = about?.of('spec.deliver'), at = about?.at;
        if (about == null || at == null) return const [];
        if (can == null) {
          final given = about.orders.where((order) => const {'spec.deliver', 'spec.stop', 'spec.discard'}.contains(order.kind)), done = given.where((order) => order.state == 'done');
          // The word was given, and what it changed is still on its way here: the copy is the one of before it.
          bool isOnItsWay(DateTime? since) => done.any((order) => ref.read(ordersAskedProvider).arriving.containsKey(order.id) || since != null && order.at != null && !since.isAfter(order.at!));
          note = (computer: at.name, answered: given.any((order) => order.isOpen) || done.isNotEmpty && isOnItsWay(await changed()));
          return const [];
        }
        final since = await changed() ?? _rows[item]?.firstOrNull?.row.at ?? DateTime.now();
        final row = InboxItem(
          id: id, projectId: project.id, projectName: project.name, kind: InboxKind.delivery, //
          title: plainText(spec.title), at: since, version: '${can.waits}:${can.seen}', subject: spec.ref ?? 'spec:${spec.id}', missionId: spec.conversationId, //
          waits: can.waits, computer: at.name, asks: true,
        );
        return [(row: row, item: item, can: can, about: about)];
      });
      if (!isKnown) continue;
      if (note case final note?) {
        _notes[item] = (id: id, note: note);
      } else {
        _notes.remove(item);
      }
    }
  }

  Future<void> _lookAtMissions(List<Project> projects, bool Function() isOn, Future<bool> Function(OrderItem, Future<List<WaitingRow>> Function()) thing) async {
    bool reads(String action) => ref.read(offersProvider((tool: 'specrails_missions', action: action)));
    final repo = ref.read(repoProvider);
    final rows = repo == null || !reads('list') || !reads('get') ? const <Map<String, dynamic>>[] : await repo.openMissions();
    if (!isOn()) return;
    final missions = <OrderItem, ({Project project, Map<String, dynamic> row})>{};
    for (final row in rows) {
      final project = projects.where((one) => one.slug == row['project'] || one.id == row['project']).firstOrNull;
      final working = row['status'] == 'running' || row['elsewhere'] is Map && (row['elsewhere'] as Map)['workingSince'] != null;
      // While its agent works, what it had asked is not being waited for.
      if (project != null && row['archived'] != true && !working) missions[(project: project.id, item: 'mission/${refId(row['ref'])}')] = (project: project, row: row);
    }
    _keep((item) => !item.item.startsWith('mission/') || missions.containsKey(item));
    _cards.removeWhere((item, _) => !missions.containsKey(item));
    _abouts.removeWhere((item, _) => !missions.containsKey(item));
    final orders = ref.read(cloudOrdersProvider), found = <String, int>{};
    for (final MapEntry(key: item, value: (:project, :row)) in missions.entries) {
      final before = found[project.id] ?? 0;
      // They come newest first: the ones left are the oldest.
      if (before >= _most) {
        _rows.remove(item);
        continue;
      }
      await thing(item, () => _waitingCards(project, item, row, orders != null && orders.kinds.contains('mission.card') ? orders : null));
      found[project.id] = before + (_rows[item]?.length ?? 0);
    }
  }

  Future<List<WaitingRow>> _waitingCards(Project project, OrderItem item, Map<String, dynamic> mission, CloudOrders? orders) async {
    final cards = await _cardsOf(item, '${mission['updated'] ?? ''}');
    if (cards.isEmpty) return const [];
    final about = orders == null ? null : await _aboutMission(orders, item), at = about?.at;
    // It is not there any more, or the computer that had it is not in the account: nobody is there to be answered.
    if (orders != null && at == null) return const [];
    final asks = at != null && at.why == null, there = mission['elsewhere'];
    final waiting = <WaitingRow>[];
    for (final card in cards) {
      final can = about?.can.where((can) => can.kind == 'mission.card' && can.card == card.id).firstOrNull;
      // A computer that can be asked says what it waits for. Of another one, its messages say it.
      if (asks ? can == null : card.answered) continue;
      final row = InboxItem(
        id: '${project.id}:mission:${card.id}', projectId: project.id, projectName: project.name, kind: InboxKind.question, //
        title: plainText(mission['title']), at: card.at ?? parseDesktopTime(mission['updated']) ?? DateTime.now(), version: can?.seen ?? card.id, subject: 'mission:${item.item.substring(8)}', //
        waits: card.kind, computer: at?.name ?? plainText(there is Map ? there['computer'] : null, max: 80), asks: asks,
      );
      waiting.add((row: row, item: item, can: can, about: about));
    }
    return waiting;
  }

  /// What can be asked about [item] now; null: it is not there any more.
  Future<OrderAbout?> _about(CloudOrders orders, OrderItem item) async {
    try {
      return await orders.about(item);
    } on OrdersUnread catch (error) {
      if (error.code == 'not_there') return null;
      rethrow;
    }
  }

  Future<OrderAbout?> _aboutMission(CloudOrders orders, OrderItem item) async {
    final kept = _abouts[item], now = DateTime.now();
    if (kept != null && now.difference(kept.at) < _aboutHolds) return kept.about;
    final before = _forgotten, about = await _about(orders, item);
    if (about != null && _forgotten == before) _abouts[item] = (about: about, at: now);
    return about;
  }

  /// The cards of a mission that nobody has decided yet.
  Future<List<_Card>> _cardsOf(OrderItem item, String updated) async {
    final kept = _cards[item];
    if (kept != null && kept.updated == updated) return kept.cards;
    final before = _changes[item];
    final env = await ref.read(mcpClientProvider)!.call('specrails_missions', {'action': 'get', 'ref': 'mission:${item.item.substring(8)}', 'fields': ['cards', 'messages'], 'limit': 8});
    if (env.errorCode == 'not_available') throw const _Unopened();
    if (!env.ok && env.errorCode != 'not_found') throw StateError('the cards could not be read');
    List<Map> rows(String name) => [if (env.data[name] case final List all) for (final one in all) if (one is Map) one];
    // The rows that the app writes between the two say nothing of who spoke last.
    final spoke = rows('messageList').where((message) => message['role'] == 'user' || message['role'] == 'assistant').lastOrNull?['role'];
    final cards = <_Card>[
      for (final card in rows('cards'))
        if (card case {'id': final String id, 'kind': final String kind, 'decisions': final List decisions} when decisions.isNotEmpty)
          (id: id, kind: kind, at: parseDesktopTime(card['at']), answered: kind == 'options' && spoke == 'user'),
    ];
    if (_changes[item] == before) _cards[item] = (updated: updated, cards: cards);
    return cards;
  }
}

final cloudWaitingProvider = NotifierProvider<CloudWaitingNotifier, CloudWaiting>(CloudWaitingNotifier.new);

/// What it found, without what this phone has just answered and has not come back yet.
final cloudFoundProvider = Provider<InboxFound>((ref) {
  final (rows, notes) = ref.watch(cloudWaitingProvider.select((waiting) => (waiting.rows, waiting.notes)));
  if (rows.isEmpty) return (rows: const [], notes: notes);
  final asked = ref.watch(ordersAskedProvider), now = DateTime.now();
  bool isAnswered(WaitingRow one) {
    final (:row, :item, :can, :about) = one;
    if (can == null || about == null) return false;
    return asked.holds(item, can, about) || row.kind == InboxKind.question && (asked.asksItsAgent(item, about, now) || asked.toldItsAgent(item, about, now));
  }

  return (
    rows: [for (final one in rows) if (!isAnswered(one)) one.row],
    notes: {...notes, for (final one in rows) if (isAnswered(one)) one.row.id: (computer: one.row.computer, answered: true)},
  );
});
