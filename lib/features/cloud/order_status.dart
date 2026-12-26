import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../missions/mission_event_cards.dart' show cardTime;
import '../specs/spec_actions.dart' show confirmSpecAction;
import '../specs/spec_ui.dart';
import '../specs/spec_words.dart' show whereWords;
import 'cloud_notice.dart';
import 'cloud_settings.dart' show CloudComputerScreen;
import 'order_words.dart';

OrderItem specItem(String projectId, int specId) => (project: projectId, item: 'spec/$specId');
OrderItem chainItem(String projectId, String chainId) => (project: projectId, item: 'chain/$chainId');
OrderItem missionItem(String projectId, String missionId) => (project: projectId, item: 'mission/$missionId');

/// Asks [to] for [can], once, from the person's tap. True when it was asked:
/// from then on [OrderRows] says how it goes. When it was not, why is told
/// where [onRefused] does, or here, also when what asked is not on screen any more.
Future<bool> askComputer(BuildContext context, WidgetRef ref, OrderItem item, OrderCan can, {required OrderPlace to, Map<String, Object?> says = const {}, ValueChanged<OrderAnswer>? onRefused}) async {
  final messenger = ScaffoldMessenger.of(context);
  final answer = await ref.read(ordersAskedProvider.notifier).ask(item, can, to: to.id, says: says);
  if (answer == null || answer.order != null) return answer != null;
  HapticFeedback.heavyImpact();
  if (context.mounted && onRefused != null) {
    onRefused(answer);
    return false;
  }
  if (!messenger.mounted) return false;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      persist: false,
      // It covers what can be pressed at the foot of the screen.
      showCloseIcon: true,
      duration: const Duration(seconds: 10),
      content: Builder(
        builder: (context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(orderRefusalWords(context, answer.code, to.name), key: const ValueKey('order-refusal')),
          if (answer.detail case final detail?) Padding(padding: const EdgeInsets.only(top: 6), child: Text(detail, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
        ]),
      ),
    ));
  return false;
}

/// Stops what that computer is building, once the person says yes.
Future<void> askToStop(BuildContext context, WidgetRef ref, OrderItem item, OrderCan can, OrderPlace at) async {
  final computer = {'computer': orderComputer(context, at.name)};
  final yes = await confirmSpecAction(
    context,
    title: context.trf('Stop building it on {computer}?', computer),
    body: context.tr('Its agent is interrupted. What it did stays there, and it can go on from there later.'),
    action: context.tr('Stop'),
    danger: true,
  );
  if (yes && context.mounted) await askComputer(context, ref, item, can, to: at);
}

/// Discards the Spec, once the person says yes to what that does.
Future<void> askToDiscard(BuildContext context, WidgetRef ref, OrderItem item, OrderCan can, OrderPlace at) async {
  final yes = await confirmSpecAction(
    context,
    title: context.tr('Discard this Spec?'),
    body: '${context.tr('It leaves the list of what is being worked on. Its work stays where it is, and you can restore it.')} ${goesToWords(context, at)}',
    action: context.tr('Discard|spec'),
    danger: true,
  );
  if (yes && context.mounted) await askComputer(context, ref, item, can, to: at);
}

/// Which computer something goes to, and what happens when it is not there.
String goesToWords(BuildContext context, OrderPlace at) {
  final computer = {'computer': orderComputer(context, at.name)};
  return at.isThere(DateTime.now()) ? context.trf('It goes to {computer}.', computer) : context.trf('It goes to {computer}, which is not there now. It waits for a while, and you can cancel it.', computer);
}

class GoesTo extends StatelessWidget {
  final OrderPlace at;
  const GoesTo(this.at, {super.key});

  @override
  Widget build(BuildContext context) {
    final muted = context.colors.textMuted;
    return Row(key: const ValueKey('order-goes-to'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.computer, size: 14, color: muted)),
      const SizedBox(width: 6),
      Expanded(child: Text(goesToWords(context, at), style: TextStyle(fontSize: 13, height: 1.3, color: muted))),
    ]);
  }
}

IconData _icon(String state) => switch (state) {
  'sending' => Icons.schedule_send_outlined,
  'waiting' => Icons.hourglass_empty,
  'running' => Icons.bolt,
  'done' => Icons.check_circle_outline,
  'cancelled' => Icons.cancel_outlined,
  'unknown' => Icons.help_outline,
  _ => Icons.error_outline,
};

/// One thing that was asked and how it goes: with a way to take it back while
/// it waits, and the words of that computer apart from the app's own.
class OrderRow extends ConsumerStatefulWidget {
  final CloudOrder order;

  /// In a list of several things it also says what it was about.
  final bool named;
  const OrderRow({super.key, required this.order, this.named = false});

  @override
  ConsumerState<OrderRow> createState() => _OrderRowState();
}

class _OrderRowState extends ConsumerState<OrderRow> {
  bool _busy = false;

  Future<void> _cancel() async {
    if (_busy) return;
    setState(() => _busy = true);
    final order = widget.order, messenger = ScaffoldMessenger.of(context);
    final answer = await ref.read(ordersAskedProvider.notifier).cancel(order);
    if (mounted) setState(() => _busy = false);
    final said = switch (answer) {
      OrderAnswer(order: final now?) => now.state == 'running' ? '{computer} had already begun: it could not be cancelled.' : null,
      OrderAnswer(code: 'offline') => 'There is no connection, so it could not be cancelled. Try again when there is.',
      OrderAnswer(code: 'slow_down') => 'Too much has been asked of the cloud in a short time, so it could not be cancelled. Cancel it again in a moment.',
      _ => 'It could not be cancelled. Look at how it is going, and cancel it again if it is still waiting.',
    };
    if (said != null && messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Builder(builder: (context) => Text(context.trf(said, {'computer': orderComputer(context, order.toName)}))),
          persist: false,
          showCloseIcon: true,
          duration: const Duration(seconds: 8),
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, order = widget.order;
    final asked = ref.watch(ordersAskedProvider);
    final arriving = asked.arriving.containsKey(order.id), text = asked.texts[order.id];
    final bad = const {'refused', 'failed', 'expired', 'unknown'}.contains(order.state);
    // Its message box is only under it where it was asked.
    final returns = bad && text != null && !widget.named;
    final tone = bad ? c.warning : order.state == 'done' ? c.success : order.state == 'running' ? c.info : c.textMuted;
    final muted = TextStyle(fontSize: 13, height: 1.35, color: c.textMuted);
    final about = [orderItemWords(context, order.item), order.title].where((one) => one.isNotEmpty).join(' · ');
    final words = [
      Text(orderWords(context, order.kind), style: TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: c.textPrimary)),
      if (text != null) Text('“${plainText(text)}”', maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
      if (widget.named && about.isNotEmpty) Text(about, maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
      Text(orderStateWords(context, order, arriving: arriving), key: ValueKey('order-state-${order.state}'), style: bad ? muted.copyWith(color: c.textPrimary) : muted),
      for (final spec in order.comes) Text('#${spec.spec} · ${spec.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
      if (widget.named && order.at != null) Text('${orderComputer(context, order.toName)} · ${cardTime(context, order.at!.toLocal())}', style: muted),
    ];
    return Padding(
      key: ValueKey('order-${order.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(_icon(order.state), size: 18, color: tone)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(liveRegion: !widget.named, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: words)),
            if (order.detail case final detail?) OrderDetail(detail, computer: order.toName),
            if (order.isWaiting || returns)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  if (order.isWaiting) SpecButton(context.tr('Cancel'), key: ValueKey('order-cancel-${order.id}'), busy: _busy, onPressed: _cancel),
                  if (returns) SpecButton(context.tr('Put it back in the message box'), key: ValueKey('order-write-again-${order.id}'), onPressed: () => ref.read(ordersAskedProvider.notifier).putBack(order)),
                ]),
              ),
          ]),
        ),
        if (bad && !widget.named)
          IconButton(
            key: ValueKey('order-away-${order.id}'),
            tooltip: context.tr('Close'),
            icon: Icon(Icons.close, size: 18, color: c.textMuted),
            onPressed: () => ref.read(ordersAskedProvider.notifier).putAway(order),
          ),
      ]),
    );
  }
}

/// What another computer wrote, apart from what the app says and as plain text.
class OrderDetail extends StatelessWidget {
  final String text, computer;
  const OrderDetail(this.text, {super.key, required this.computer});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      key: const ValueKey('order-detail'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: c.surfaceAlt, borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.trf('What {computer} said', {'computer': orderComputer(context, computer)}), style: TextStyle(fontSize: 12, color: c.textMuted)),
        const SizedBox(height: 2),
        Text(text, maxLines: 8, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.35, color: c.textPrimary)),
      ]),
    );
  }
}

/// Why something could not be asked, where it was asked, until it is put away.
class OrderRefusal extends StatelessWidget {
  final OrderAnswer answer;
  final String computer;
  final VoidCallback onClose;
  const OrderRefusal(this.answer, {super.key, required this.computer, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(_icon('refused'), size: 18, color: c.warning)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(liveRegion: true, child: Text(orderRefusalWords(context, answer.code, computer), key: const ValueKey('order-refusal'), style: TextStyle(fontSize: 13, height: 1.35, color: c.textPrimary))),
            if (answer.detail case final detail?) OrderDetail(detail, computer: computer),
          ]),
        ),
        IconButton(key: const ValueKey('order-refusal-away'), tooltip: context.tr('Close'), icon: Icon(Icons.close, size: 18, color: c.textMuted), onPressed: onClose),
      ]),
    );
  }
}

/// What was asked about [item] and has not ended, or did not end well: where
/// it was asked. Nothing when there is nothing to say.
class OrderRows extends ConsumerWidget {
  final OrderItem item;
  const OrderRows(this.item, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ordersToTell(ref, item);
    return orders.isEmpty
        ? const SizedBox.shrink()
        : Column(
            key: const ValueKey('order-rows'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final order in orders) OrderRow(key: ValueKey(order.id), order: order)],
          );
  }
}

/// Which computer has [item], as it was said, unless it takes what is asked from here: then it is more than read.
String heldWords(BuildContext context, WidgetRef ref, OrderItem item, String said) {
  final at = ref.watch(orderAboutProvider(item)).value?.at;
  return at == null || at.why != null ? whereWords(context, said) : context.trf('It is on {computer}.', {'computer': orderComputer(context, at.name)});
}

/// What [OrderRows] says of [item] now.
List<CloudOrder> ordersToTell(WidgetRef ref, OrderItem item) => ref.watch(ordersAskedProvider).toTell(ref.watch(orderAboutProvider(item)).value?.orders ?? const []);

/// The small sign of something under way, where its Spec or its mission is one of many.
class OrderSign extends ConsumerWidget {
  final OrderItem item;
  const OrderSign(this.item, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(orderOpenProvider(item));
    if (order == null) return const SizedBox.shrink();
    final words = '${orderWords(context, order.kind)}. ${orderStateWords(context, order)}', running = order.state == 'running';
    return Tooltip(
      message: words,
      // The sign says it: a browser would say both.
      excludeFromSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Icon(_icon(order.state), key: ValueKey('order-sign-${order.item}'), size: 16, semanticLabel: words, color: running ? context.colors.info : context.colors.textMuted),
      ),
    );
  }
}

/// Whether nothing can be asked about [item]. Not while that is being read, nor with something under way.
bool nothingToAsk(WidgetRef ref, OrderItem item) {
  final read = ref.watch(orderAboutProvider(item)), about = read.value;
  if (about == null) return !read.isLoading || ref.watch(cloudOrdersProvider) == null;
  return !about.known || about.can.isEmpty && !ref.watch(ordersAskedProvider).isUnderWay(about);
}

/// What there is to do with something, and no computer is ever asked for: only the person does it, there or with a phone
/// connected directly to it.
enum OnlyThere {
  /// It waits for their yes, or for their answers.
  agree('order-note-unagreed', Icons.visibility_outlined, 'Here you can only read it. To answer it, save it or build it, use a computer or connect this phone directly to it.'),

  /// It was delivered, and is still to be merged.
  merge('order-note-merge', Icons.computer, 'To merge it, use the computer that delivered it or connect this phone directly to it.');

  final String key, text;
  final IconData icon;
  const OnlyThere(this.key, this.icon, this.text);
}

/// Where nothing can be asked about [item], why: in place of its buttons.
class OrderNote extends ConsumerWidget {
  final OrderItem item;

  /// What is left to do with it, when it is one of these.
  final OnlyThere? only;
  const OrderNote(this.item, {super.key, this.only});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!nothingToAsk(ref, item)) return const SizedBox.shrink();
    final about = ref.watch(orderAboutProvider(item)).value;
    if (about == null) return const CloudReadingNote();
    if (only case final only?) return CloudNote(key: ValueKey(only.key), icon: only.icon, text: only.text);
    if (!about.known) {
      return CloudNote(
        key: const ValueKey('order-note-unread'),
        icon: Icons.cloud_off_outlined,
        text: 'What can be asked of your computers could not be read.',
        actions: [TextButton(key: const ValueKey('order-note-again'), onPressed: () => ref.read(orderAboutProvider(item).notifier).again(), child: const AppText('Try again'))],
      );
    }
    final at = about.at;
    if (at?.why == null) return const CloudNote(key: ValueKey('order-note'), icon: Icons.visibility_outlined, text: 'There is nothing to ask a computer about this right now.');
    return CloudNote(
      key: ValueKey('order-note-${at!.why}'),
      icon: Icons.computer,
      text: '${orderComputer(context, at.name)}: ${placeWhyWords(context, at)}',
      // Under its words, not under its picture.
      actions: [Padding(padding: const EdgeInsets.only(left: 18), child: ComparePlace(at))],
    );
  }
}

/// Leads to the letters of a computer, while they are not compared on this phone.
class ComparePlace extends ConsumerWidget {
  final OrderPlace place;
  const ComparePlace(this.place, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final there = !place.compared && ref.watch(cloudProvider.select((view) => view.state.computers.any((one) => one.id == place.id && one.letters != null && !one.compared)));
    if (!there) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(key: ValueKey('order-compare-${place.id}'), onPressed: () => pushScreen(context, (_) => CloudComputerScreen(id: place.id)), child: Text(context.tr('Compare the letters'))),
    );
  }
}

/// The last things asked from this phone, in the settings of the cloud.
class OrdersScreen extends ConsumerWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(orderListProvider), rows = orders.value;
    return Scaffold(
      appBar: AppNavBar(floating: true, title: Text(context.tr('What you asked for'))),
      body: ReadableWidth(
        child: ListView(
          key: const ValueKey('orders-screen'),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            if (rows == null && !orders.hasError)
              const Padding(padding: EdgeInsets.symmetric(vertical: 48), child: Center(child: CircularProgressIndicator.adaptive()))
            else if (rows == null)
              Column(children: [
                const SizedBox(height: 48),
                const EmptyState(icon: Icons.cloud_off_outlined, message: 'It could not be read.'),
                TextButton(onPressed: () => ref.invalidate(orderListProvider), child: const AppText('Try again')),
              ])
            else if (rows.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 48), child: EmptyState(icon: Icons.computer, message: 'Nothing has been asked from this phone yet.'))
            else ...[
              for (final order in rows) ...[OrderRow(key: ValueKey(order.id), order: order, named: true), Divider(height: 0.5, thickness: 0.5, color: context.colors.border)],
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: AppText('Only the latest are kept here. What a message said is erased from this phone once its computer has it.', style: TextStyle(fontSize: 13, height: 1.35, color: context.colors.textMuted)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
