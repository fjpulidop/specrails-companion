import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart';
import '../../data/intent_providers.dart' show intentActsProvider;
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import '../cloud/order_launch_sheet.dart';
import '../cloud/order_status.dart';
import 'intent_card.dart' show notSavedText;
import 'spec_actions.dart';
import 'spec_launch_sheet.dart';
import 'spec_ui.dart';
import 'spec_words.dart';

/// What waits for the person on a Spec, one card per thing, with its decision
/// on the card: answer an amendment, give the go-ahead to a delivery, deliver
/// with findings in sight, or decide what happens to a Spec that stopped.
class SpecTasks extends ConsumerStatefulWidget {
  final String projectId;
  final SpecStanding standing;

  /// The mission the Spec is shown in, when it is shown in one.
  final String? missionId;

  /// The Spec went on in [mission] (taken up live, or sent off again).
  final ValueChanged<String>? onStarted;

  /// The Spec went on live in [mission]: the person goes there to build it with the agent.
  final ValueChanged<String>? onLive;
  final bool disabled;
  final bool docked;
  final ValueChanged<bool>? onBusy;
  const SpecTasks({super.key, required this.projectId, required this.standing, this.missionId, this.onStarted, this.onLive, this.disabled = false, this.docked = false, this.onBusy});

  @override
  ConsumerState<SpecTasks> createState() => _SpecTasksState();
}

class _SpecTasksState extends ConsumerState<SpecTasks> {
  /// The action in flight (its button turns, the rest wait).
  String? _busy;
  Duration _elapsed = Duration.zero;

  String get _pid => widget.projectId;
  int get _id => widget.standing.record.id;

  Future<void> _run(String name, Future<void> Function() action) async {
    if (_busy != null || widget.disabled) return;
    final notify = widget.onBusy;
    notify?.call(true);
    setState(() {
      _busy = name;
      _elapsed = Duration.zero;
    });
    try {
      await action();
    } finally {
      notify?.call(false);
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _answer(SpecAmendment amendment, bool accept) =>
      _run('${amendment.id}:$accept', () => runSpecAction(context, ref, _pid, (repo) => repo.answer(_pid, _id, amendment.id, accept: accept)));

  Future<void> _deliver({bool acceptOpenFindings = false}) => _run('deliver', () async {
    final messenger = ScaffoldMessenger.of(context);
    final delivered = context.tr('Delivered.'), failed = context.tr('It was not delivered');
    final env = await runSpecAction(
      context,
      ref,
      _pid,
      (repo) => repo.deliver(_pid, _id, acceptOpenFindings: acceptOpenFindings, onProgress: (elapsed) {
        if (mounted) setState(() => _elapsed = elapsed);
      }),
    );
    if (env == null) return;
    // It answered: it went out, or the gate says the step it stopped at and why.
    final reason = env.data['reason'];
    messenger.showSnackBar(SnackBar(content: Text(env.data['delivered'] == true ? delivered : (reason is String && reason.isNotEmpty ? '$failed: $reason' : failed)), persist: false, duration: const Duration(seconds: 8)));
  });

  Future<void> _deliverWithFindings() async {
    final yes = await confirmSpecAction(
      context,
      title: context.tr('Deliver with findings that still block?'),
      body: context.tr('The pull request will say so at the top, and list each finding.'),
      action: context.tr('Deliver'),
    );
    if (yes && mounted && widget.standing.personTasks.any((task) => task.kind == 'findings')) await _deliver(acceptOpenFindings: true);
  }

  Future<void> _resume() => _run('resume', () async {
    String? mission;
    final env = await runSpecAction(context, ref, _pid, (repo) async {
      mission = await missionForSpec(ref, _pid, widget.standing.record, widget.missionId);
      return repo.start(_pid, _id, 'live', conversation: mission);
    });
    if (env != null && mission != null) (widget.onLive ?? widget.onStarted)?.call(mission!);
  });

  Future<void> _discard() async {
    final yes = await confirmSpecAction(
      context,
      title: context.tr('Discard this Spec?'),
      body: context.tr('It leaves the list of what is being worked on. Its work stays where it is, and you can restore it.'),
      action: context.tr('Discard|spec'),
      danger: true,
    );
    if (yes && mounted) await _run('discard', () => runSpecAction(context, ref, _pid, (repo) => repo.discard(_pid, _id)));
  }

  /// What can be asked about it of the computer that has it, when the phone reaches it through the cloud.
  OrderItem get _item => specItem(_pid, _id);
  OrderAbout? get _about => ref.watch(orderAboutProvider(_item)).value;

  /// It was decided from here already: how that goes is told beside it.
  bool get _underWay => switch (_about) {
    null => false,
    final about => ref.watch(ordersAskedProvider).isUnderWay(about),
  };

  /// It can be asked for now: what was asked already is not asked twice.
  bool _open(OrderCan can, OrderAbout about) => _busy == null && !widget.disabled && !ref.watch(ordersAskedProvider).holds(_item, can, about);

  Future<void> _ask(String name, OrderCan can, OrderPlace at, Map<String, Object?> says) => _run(name, () => askComputer(context, ref, _item, can, to: at, says: says));

  Future<void> _askToDeliver(OrderCan can, OrderPlace at) async {
    if (can.waits == 'findings') {
      final yes = await confirmSpecAction(
        context,
        title: context.tr('Deliver with findings that still block?'),
        body: context.tr('The pull request will say so at the top, and list each finding.'),
        action: context.tr('Deliver'),
        lines: [for (final finding in can.findings) _findingWords(finding)],
      );
      if (!yes || !mounted) return;
    }
    await _ask('deliver', can, at, {'acceptFindings': [for (final finding in can.findings) finding.id]});
  }

  String _findingWords(({String id, String text}) finding) => '${plainText(finding.id, max: 40)}  ${finding.text}';

  Widget _card({required String keyName, required IconData icon, required Color tone, required String title, List<String> body = const [], required List<Widget> actions, OrderPlace? goesTo}) {
    final c = context.colors;
    return Container(
      key: ValueKey('spec-task-$keyName'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Color.alphaBlend(tone.withValues(alpha: .07), c.surface), borderRadius: BorderRadius.circular(14), border: Border.all(color: tone.withValues(alpha: .4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 18, color: tone)),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: c.textPrimary))),
        ]),
        for (final line in body)
          if (line.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(line, style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted))),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          if (goesTo != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: GoesTo(goesTo)),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: actions),
        ] else if (!_underWay)
          Padding(padding: const EdgeInsets.only(top: 12), child: _onDesktop()),
      ]),
    );
  }

  /// Whether [op] can be done from here: what cannot has no button.
  bool _can(String op) => ref.watch(canSpecProvider(op));

  /// In place of the buttons, where the decision cannot be made from here.
  Widget _onDesktop() {
    final muted = context.colors.textMuted;
    return Row(key: const ValueKey('spec-task-desktop-only'), children: [
      Icon(Icons.computer, size: 14, color: muted),
      const SizedBox(width: 6),
      Expanded(child: Text(context.tr('Decide on Desktop'), style: TextStyle(fontSize: 13, color: muted))),
    ]);
  }

  Widget _amendment(SpecAmendment a, OrderAbout? about) {
    final c = context.colors;
    final can = about?.answerTo(a.id), at = about?.at;
    final asks = can != null && at != null;
    final open = asks ? _open(can, about!) : _busy == null;
    void answer(bool accept) => asks ? _ask('${a.id}:$accept', can, at, {'accept': accept}) : _answer(a, accept);
    return _card(
      goesTo: asks ? at : null,
      keyName: a.id,
      icon: Icons.edit_note_outlined,
      tone: c.warning,
      title: switch (a.change) {
        'added' => context.tr('The agent asks to add a criterion'),
        'retired' => context.trf('The agent asks to retire {id}', {'id': a.criterionId}),
        _ => context.trf('The agent asks to change {id}', {'id': a.criterionId}),
      },
      body: [
        if (a.before != null && a.change != 'added') '− ${a.before}',
        if (a.after != null) '+ ${a.after}',
        a.reason,
      ],
      actions: [
        if (asks || _can('answer')) ...[
        SpecButton(context.tr('Reject'), key: ValueKey('spec-amendment-reject-${a.id}'), busy: _busy == '${a.id}:false', onPressed: open ? () => answer(false) : null),
        SpecButton(context.tr('Accept'), key: ValueKey('spec-amendment-accept-${a.id}'), filled: true, busy: _busy == '${a.id}:true', onPressed: open ? () => answer(true) : null),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final standing = widget.standing;
    final about = _about, at = about?.at;
    final tasks = personTasksOf(standing, about);
    if (tasks.isEmpty) return const SizedBox.shrink();
    final asksDelivery = at == null ? null : about!.of('spec.deliver'), asksDiscard = at == null ? null : about!.of('spec.discard'), asksStart = about?.of('spec.start');
    final localDelivery = _busy == 'deliver';
    final delivering = localDelivery || standing.delivering;
    final deliveryLabel = localDelivery
        ? context.trf('Delivering… {elapsed}', {'elapsed': workedWords(_elapsed.inMilliseconds)})
        : standing.delivering
        ? context.tr('Delivering')
        : null;
    // It does not go on without what they have just written about its criteria.
    final acts = ref.watch(intentActsProvider((pid: _pid, id: _id))), isMissing = acts.isMissingIn(standing.record), goesOn = _busy == null && acts.underway == 0 && !isMissing;
    final delivers = asksDelivery != null || _can('deliver');
    final canDeliver = asksDelivery != null ? _open(asksDelivery, about!) : !widget.disabled && goesOn && !standing.delivering;
    void deliver() => asksDelivery != null ? _askToDeliver(asksDelivery, at!) : _deliver();
    late final redeliver = SpecButton(
      deliveryLabel ?? context.tr('Deliver again'),
      key: const ValueKey('spec-redeliver'),
      filled: true,
      busy: delivering,
      onPressed: canDeliver ? deliver : null,
    );
    return Column(
      key: const ValueKey('spec-tasks'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // First, for the dock shows only so much at once.
        if (isMissing && tasks.any((task) => task.amendment == null)) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(context.tr(notSavedText), style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted))),
        for (final task in tasks)
          switch (task.kind) {
            'amendment' => _amendment(task.amendment!, about),
            'deliver' => _card(
              goesTo: asksDelivery == null ? null : at,
              keyName: 'deliver',
              icon: Icons.verified_outlined,
              tone: c.success,
              title: context.tr('Everything passes. Deliver it?'),
              body: [context.tr('Every criterion is shown, the checks pass and the review approves. Delivering commits the work and opens a draft pull request.')],
              actions: [
                if (delivers) SpecButton(
                  deliveryLabel ?? context.tr('Deliver'),
                  key: const ValueKey('spec-deliver'),
                  filled: true,
                  busy: delivering,
                  onPressed: canDeliver ? deliver : null,
                ),
              ],
            ),
            'redeliver' when widget.docked => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.tr('Verify and review the changes before adding them to the same pull request.'), style: TextStyle(color: c.textMuted, fontSize: 13)),
                const SizedBox(height: 6),
                if (asksDelivery != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: GoesTo(at!)),
                if (delivers) redeliver else if (!_underWay) _onDesktop(),
              ],
            ),
            'redeliver' => _card(
              goesTo: asksDelivery == null ? null : at,
              keyName: 'redeliver',
              icon: Icons.upload_outlined,
              tone: c.success,
              title: context.tr('There is work since the delivery that is not in the pull request yet.'),
              body: [context.tr('Delivering again verifies it, has the reviewer look at what is new and adds it to the same pull request.')],
              actions: [if (delivers) redeliver],
            ),
            'findings' => _card(
              goesTo: asksDelivery == null ? null : at,
              keyName: 'findings',
              icon: Icons.rule_outlined,
              tone: c.warning,
              title: countWords(context, task.refs.length, 'The reviews ran out and {ids} still blocks.', 'The reviews ran out and {ids} still block.', {'ids': task.refs.join(', ')}),
              body: [
                context.tr('No review is left to settle them. You can deliver with the findings in sight, or go on working with the agent.'),
                if (asksDelivery != null) for (final finding in asksDelivery.findings) _findingWords(finding),
              ],
              actions: [
                if (delivers) SpecButton(
                  deliveryLabel ?? context.tr('Deliver with the findings in sight'),
                  key: const ValueKey('spec-deliver-findings'),
                  busy: delivering,
                  onPressed: canDeliver ? (asksDelivery != null ? deliver : _deliverWithFindings) : null,
                ),
              ],
            ),
            _ => _card(
              keyName: 'stopped',
              goesTo: asksDiscard == null ? null : at,
              icon: Icons.warning_amber_rounded,
              tone: c.warning,
              title: stopHeadline(context, task.stop!),
              body: [stopDetail(context, task.stop!)],
              actions: [
                if (asksDiscard != null)
                  SpecButton(context.tr('Discard|spec'), key: const ValueKey('order-discard'), danger: true, busy: _busy == 'discard', onPressed: _open(asksDiscard, about!) ? () => _run('discard', () => askToDiscard(context, ref, _item, asksDiscard, at!)) : null)
                else if (_can('discard')) SpecButton(context.tr('Discard|spec'), key: const ValueKey('spec-stopped-discard'), danger: true, busy: _busy == 'discard', onPressed: _busy == null ? _discard : null),
                if (_can('start')) SpecButton(
                  context.tr('Relaunch with more margin…'),
                  key: const ValueKey('spec-stopped-relaunch'),
                  onPressed: goesOn ? () => showSpecLaunchSheet(context, projectId: _pid, standing: standing, missionId: widget.missionId, purpose: SpecLaunchPurpose.relaunch, onStarted: widget.onStarted) : null,
                ),
                if (asksStart != null)
                  SpecButton(context.tr('Launch it again…'), key: const ValueKey('order-start'), filled: true, onPressed: _open(asksStart, about!) ? () => showOrderLaunchSheet(context, item: _item, can: asksStart) : null),
                if (_can('start') && !ref.watch(onlyReadsProvider)) SpecButton(context.tr('Take it up live'), key: const ValueKey('spec-stopped-resume'), filled: true, busy: _busy == 'resume', onPressed: goesOn ? _resume : null),
              ],
            ),
          },
      ],
    );
  }
}
