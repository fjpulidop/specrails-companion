import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart';
import '../../widgets/common.dart';
import '../missions/missions_screen.dart' show effortLabel;
import '../missions/model_picker.dart';
import '../specs/spec_ui.dart';
import '../specs/spec_words.dart';
import 'order_status.dart';
import 'order_words.dart';

/// How long a computer that is there takes, at most, to say what it has.
const checkAnswersWithin = Duration(seconds: 45);

/// Launching a Spec or a chain from the phone: on which computer, what that
/// one says it is missing, and with which of its agents. Nothing goes out
/// until "Launch"; choosing a computer only asks it what it has, and the only one
/// that can have it is chosen already. [isPlan]: a chain that has not started,
/// which is called as on its card.
Future<void> showOrderLaunchSheet(BuildContext context, {required OrderItem item, required OrderCan can, bool isPlan = false}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: context.colors.background,
  builder: (_) => _OrderLaunchSheet(item: item, can: can, isPlan: isPlan),
);

class _OrderLaunchSheet extends ConsumerStatefulWidget {
  final OrderItem item;

  /// As it was offered with the button that opened this.
  final OrderCan can;
  final bool isPlan;
  const _OrderLaunchSheet({required this.item, required this.can, required this.isPlan});

  @override
  ConsumerState<_OrderLaunchSheet> createState() => _OrderLaunchSheetState();
}

class _OrderLaunchSheetState extends ConsumerState<_OrderLaunchSheet> {
  late final CloudOrders? _orders = ref.read(cloudOrdersProvider);
  StreamSubscription<Map<String, dynamic>>? _news;

  /// The computer that was chosen, and what was asked of it: one at a time.
  String? _to;
  int _round = 0;
  CloudOrder? _check;
  OrderAnswer? _refused;
  bool _late = false;
  Timer? _patience;

  /// What was heard of each question, which may come before it is known to be ours.
  final _heard = <String, CloudOrder>{};

  /// Null until the person touches it: that computer uses its own.
  OrderEngine? _engine;

  bool _busy = false;
  OrderAnswer? _failure;

  @override
  void initState() {
    super.initState();
    _news = _orders?.news.listen((frame) {
      if (frame['type'] != 'cloud.order') return;
      final order = CloudOrder.fromJson(frame['order']);
      if (order == null || order.kind != 'check') return;
      _heard[order.id] = order;
      if (order.id == _check?.id && mounted) setState(() => _check = order);
    });
    final can = [for (final one in ref.read(orderAboutProvider(widget.item)).value?.places ?? const <OrderPlace>[]) if (one.why == null) one.id];
    if (can.length == 1) unawaited(_choose(can.single));
  }

  @override
  void dispose() {
    _news?.cancel();
    _drop();
    super.dispose();
  }

  /// Nobody waits for its answer any more: it is taken back.
  void _drop() {
    _patience?.cancel();
    final check = _check;
    if (check != null && check.isWaiting) unawaited(_orders?.cancel(check.id));
  }

  Future<void> _choose(String id) async {
    final orders = _orders;
    if (_busy || orders == null) return;
    _drop();
    final round = ++_round;
    setState(() {
      _to = id;
      _check = null;
      _refused = null;
      _failure = null;
      _engine = null;
      _late = false;
    });
    _patience = Timer(checkAnswersWithin, () => _ask(round));
    final answer = await orders.check(widget.item, to: id);
    if (!mounted || round != _round) {
      // Another one was chosen, or this was closed, while it left.
      if (answer.order?.isWaiting ?? false) unawaited(orders.cancel(answer.order!.id));
      return;
    }
    setState(() {
      _check = _heard[answer.order?.id] ?? answer.order;
      _refused = answer.order == null ? answer : null;
    });
  }

  /// It takes too long. The answer may be here without its news having come.
  Future<void> _ask(int round) async {
    final check = _check;
    CloudOrder? now;
    if (check != null && check.isOpen) {
      try {
        now = await _orders?.follow(check.id);
      } on OrdersUnread catch (_) {
        // Said below as what it is: no answer.
      }
    }
    if (!mounted || round != _round) return;
    setState(() {
      if (now != null) _check = now;
      _late = true;
    });
  }

  /// The agents of the computer that was chosen, once it said them.
  List<OrderAgent> get _agents => _check?.state == 'done' ? _check!.check?.agents ?? const [] : const [];

  /// The one that is chosen: by the person, or by that computer. Without either, one that can work there.
  OrderAgent _agentOf(List<OrderAgent> agents) => agents.where((one) => one.id == _engine?.provider).firstOrNull ?? agents.where((one) => one.usual).firstOrNull ?? agents.first;

  Future<void> _launch() async {
    final to = _to;
    if (_busy || to == null) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    // The one on screen is the one that goes: left alone, only where it is the one that computer uses.
    final agents = _agents, shown = agents.isEmpty ? null : _agentOf(agents);
    final engine = _engine ?? (shown == null || shown.usual ? null : (provider: shown.id, model: null, effort: null));
    final answer = await ref.read(ordersAskedProvider.notifier).ask(
      widget.item,
      widget.can,
      to: to,
      says: {
        if (engine != null) 'engine': {'provider': engine.provider, 'model': ?engine.model, 'effort': ?engine.effort},
      },
    );
    if (!mounted) return;
    if (answer?.order != null) return Navigator.pop(context);
    setState(() {
      _busy = false;
      _failure = answer;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, can = widget.can, chain = can.kind == 'chain.launch';
    final about = ref.watch(orderAboutProvider(widget.item)).value;
    final asked = ref.watch(ordersAskedProvider);
    final now = about?.can.where((one) => one.key == can.key).firstOrNull;
    // What is behind this sheet is not what it was opened on: the person looks at it again first.
    final read = about?.known ?? false, moved = !_busy && read && now?.seen != can.seen;
    final places = about?.places ?? const <OrderPlace>[];
    final place = places.where((one) => one.id == _to).firstOrNull;
    final found = _check?.state == 'done' ? _check!.check : null;
    final waits = _refused == null && (_check == null || _check!.isOpen);
    final silent = waits && place != null && (_late || !place.isThere(DateTime.now()));
    final ready = place != null && place.why == null && read && !moved && (found != null ? !found.stops : silent) && !(about != null && asked.holds(widget.item, can, about) && !_busy);
    final muted = TextStyle(fontSize: 14, height: 1.35, color: c.textMuted);
    final holder = can.from == null ? null : about?.at;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        key: const ValueKey('order-launch-sheet'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(header: true, child: Text(context.tr(widget.isPlan ? 'Build the plan' : chain ? 'Launch the chain' : 'Launch this Spec'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4))),
          if (about != null && about.title.isNotEmpty) Text(about.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
          const SizedBox(height: 4),
          Text(context.tr('There it is built with nobody present, and what it spends counts on that computer.'), style: muted),
          if (!chain) ...[SpecHeading(context.tr('Limit')), _limits(can)],
          SpecHeading(context.tr('Where')),
          if (places.isEmpty) Text(context.tr('There is no other computer in your account to build it on.'), style: muted),
          for (final one in places) ...[
            _place(one),
            // What it says goes under it, where the person is looking.
            if (one == place && one.why == null) _there(one, found, holder, waits: waits, silent: silent),
          ],
          if (!read) _failed(context.tr('What can be asked of your computers could not be read.'), key: const ValueKey('order-launch-unread')),
          if (moved)
            _failed(context.tr('It changed while this was open. Close this, look at it again and launch it from there.'), key: const ValueKey('order-launch-moved')),
          if (_failure case final failure? when !moved || failure.code != 'changed') ...[
            _failed(orderRefusalWords(context, failure.code, place?.name ?? ''), key: const ValueKey('order-launch-failure')),
            if (failure.detail case final detail?) OrderDetail(detail, computer: place?.name ?? ''),
          ],
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: SpecButton(context.tr('Cancel'), onPressed: _busy ? null : () => Navigator.pop(context))),
            const SizedBox(width: 10),
            Expanded(child: SpecButton(context.tr(widget.isPlan ? 'Build the plan' : 'Launch'), key: const ValueKey('order-launch-confirm'), filled: true, busy: _busy, onPressed: ready ? _launch : null)),
          ]),
        ],
      ),
    );
  }

  Widget _failed(String text, {required Key key}) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Semantics(liveRegion: true, child: Text(text, key: key, style: TextStyle(fontSize: 14, height: 1.35, color: context.colors.danger))),
  );

  /// The limits it is saved with: seen here, changed on a computer.
  Widget _limits(OrderCan can) {
    final c = context.colors, minutes = can.minutes, spend = can.spendUsd;
    return Column(key: const ValueKey('order-limits'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${context.tr('Time')}: ${minutes == null ? context.tr('No limit') : minutesWords(minutes)}', style: TextStyle(fontSize: 14, height: 1.4, color: c.textPrimary)),
      Text('${context.tr('Spend')}: ${spend == null ? context.tr('No limit') : formatUsd(context, spend)}', style: TextStyle(fontSize: 14, height: 1.4, color: c.textPrimary)),
      Text(context.tr('They are changed on a computer.'), style: TextStyle(fontSize: 13, height: 1.4, color: c.textMuted)),
    ]);
  }

  Widget _place(OrderPlace place) {
    final c = context.colors, why = placeWhyWords(context, place), chosen = place.id == _to;
    final name = orderComputer(context, place.name), seen = placeSeenWords(context, place);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        inMutuallyExclusiveGroup: true,
        checked: chosen,
        enabled: why == null,
        label: [name, seen, ?why].join('. '),
        excludeSemantics: true,
        onTap: why == null && !_busy ? () => _choose(place.id) : null,
        child: InkWell(
          key: ValueKey('order-place-${place.id}'),
          borderRadius: BorderRadius.circular(12),
          onTap: why == null && !_busy && !chosen ? () => _choose(place.id) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(chosen ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: chosen ? c.primary : c.textMuted.withValues(alpha: why == null ? 1 : .5)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: why == null ? c.textPrimary : c.textMuted)),
                  Text(seen, style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted)),
                  if (why != null) Text(why, key: ValueKey('order-place-why-${place.id}'), style: TextStyle(fontSize: 13, height: 1.35, color: c.textPrimary)),
                ]),
              ),
            ]),
          ),
        ),
      ),
      if (!place.compared) Padding(padding: const EdgeInsets.only(left: 24), child: ComparePlace(place)),
    ]);
  }

  static const _inset = EdgeInsets.symmetric(horizontal: 16);

  /// The computer that was chosen: what it has, or that it has not said, and what happens to the one that had it.
  Widget _there(OrderPlace place, OrderCheck? found, OrderPlace? holder, {required bool waits, required bool silent}) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        key: const ValueKey('order-there'),
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.border)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          // The rows to choose from bring their own margin.
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (found != null) ..._says(found, holder?.id == place.id) else Padding(padding: _inset, child: _asking(place, waits: waits, silent: silent)),
            if (holder != null && holder.id != place.id)
              Padding(
                padding: _inset + const EdgeInsets.only(top: 8),
                child: Text(
                  context.trf('{computer} stops building it as soon as it finds out. What it had not delivered stays on it. The other one begins from what was delivered or, if nothing was, from the project\'s branch.', {'computer': orderComputer(context, holder.name)}),
                  key: const ValueKey('order-takes-over'),
                  style: TextStyle(fontSize: 14, height: 1.35, color: c.textPrimary),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  /// While that computer has not said what it has, or when it could not.
  Widget _asking(OrderPlace place, {required bool waits, required bool silent}) {
    final c = context.colors, name = {'computer': orderComputer(context, place.name)}, check = _check;
    final words = _refused != null
        ? orderRefusalWords(context, _refused!.code, place.name)
        : waits
        ? context.trf(silent ? '{computer} has not answered. If you launch it, it starts when that computer is back, if that is within the next hour.' : 'Asking {computer} what it has…', name)
        : check!.state == 'done'
        ? context.trf('It is not known what {computer} is missing. Ask again.', name)
        : orderStateWords(context, check);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (waits && !silent) const Padding(padding: EdgeInsets.only(top: 2, right: 10), child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))),
        Expanded(child: Semantics(liveRegion: true, child: Text(words, key: ValueKey('order-check-${waits ? silent ? 'silent' : 'asking' : 'refused'}'), style: TextStyle(fontSize: 14, height: 1.35, color: c.textPrimary)))),
      ]),
      if (_refused?.detail ?? check?.detail case final detail?) OrderDetail(detail, computer: place.name),
      if (!waits || silent && _late) _again(place),
    ]);
  }

  Widget _again(OrderPlace place) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(key: const ValueKey('order-check-again'), onPressed: _busy ? null : () => _choose(place.id), child: Text(context.tr('Ask again'))),
  );

  /// What that computer says that it has.
  List<Widget> _says(OrderCheck check, bool holds) {
    final c = context.colors;
    final lacks = [
      for (final tool in check.tools)
        switch (tool.why) {
          'signed_out' => '${tool.name} (${context.tr('signed out|tool')})',
          'too_old' => '${tool.name} (${context.tr('too old|tool')})',
          _ => tool.name,
        },
      ...check.variables,
      ...check.repositories,
    ];
    final stops = check.stops, full = check.taken >= check.total;
    final lines = <(IconData, Color, String)>[
      if (check.item == 'missing') (Icons.error_outline, c.danger, context.tr('It has not reached that computer yet. Leave Specrails open there for a moment and ask again.')),
      if (check.item == 'here' && !holds) (Icons.info_outline, c.textMuted, context.tr('That computer has it already.')),
      if (lacks.isNotEmpty)
        (Icons.warning_amber_rounded, c.warning, context.trf('Missing there: {names}.', {'names': lacks.join(', ')}))
      else if (!check.unchecked && !stops)
        (Icons.check_circle_outline, c.success, context.tr('It has everything this project needs.')),
      if (check.unchecked) (Icons.info_outline, c.warning, context.tr('Some checks did not finish there in time, so something else may be missing.')),
      if (check.agents.isEmpty) (Icons.error_outline, c.danger, context.tr('No agent can work there now. Install one or sign in to it on that computer.')),
      (full ? Icons.hourglass_empty : Icons.layers_outlined, c.textMuted, full ? context.tr('It is building all it can at once: this one waits its turn there.') : context.trf('Specs it builds with nobody present: {taken} of {total}.', {'taken': check.taken, 'total': check.total})),
    ];
    return [
      Semantics(
        liveRegion: true,
        child: Padding(
          padding: _inset,
          child: Column(key: const ValueKey('order-check-done'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (icon, color, text) in lines) SpecLine(icon: icon, color: color, text: text),
          ]),
        ),
      ),
      if (check.agents.isNotEmpty) ..._agent(check.agents),
      if (stops || lacks.isNotEmpty || check.unchecked)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Align(alignment: Alignment.centerLeft, child: TextButton(key: const ValueKey('order-check-again'), onPressed: _busy ? null : () => _choose(_to!), child: Text(context.tr('Ask again')))),
        ),
    ];
  }

  /// With which of its agents. Left alone, it is the one that computer would use.
  List<Widget> _agent(List<OrderAgent> agents) {
    final engine = _engine, agent = _agentOf(agents);
    final usual = agent.models.where((one) => one.usual).firstOrNull;
    final auto = context.tr('The usual one there');
    return [
      const SizedBox(height: 4),
      PullDownRow<String>(
        key: const ValueKey('order-agent'),
        title: context.tr('Agent'),
        value: agent.id,
        options: [for (final one in agents) (value: one.id, label: one.name, detail: null)],
        optionKey: (id) => 'order-agent-$id',
        onChanged: (id) => setState(() => _engine = (provider: id, model: null, effort: null)),
      ),
      if (agent.models.isNotEmpty)
        PullDownRow<String?>(
          key: const ValueKey('order-model'),
          title: context.tr('Model'),
          value: engine?.model,
          options: [(value: null, label: auto, detail: usual?.name), for (final model in agent.models) (value: model.id, label: model.name, detail: null)],
          optionKey: (id) => 'order-model-${id ?? 'usual'}',
          onChanged: (id) => setState(() => _engine = (provider: agent.id, model: id, effort: engine?.effort)),
        ),
      if (agent.efforts.isNotEmpty)
        PullDownRow<String?>(
          key: const ValueKey('order-effort'),
          title: context.tr('Effort'),
          value: engine?.effort,
          options: [(value: null, label: auto, detail: null), for (final effort in agent.efforts) (value: effort, label: context.tr(effortLabel(effort)), detail: null)],
          optionKey: (id) => 'order-effort-${id ?? 'usual'}',
          onChanged: (id) => setState(() => _engine = (provider: agent.id, model: engine?.model, effort: id)),
        ),
    ];
  }
}
