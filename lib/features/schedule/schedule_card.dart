import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_models.dart' show MissionCardState;
import '../../data/mission_providers.dart' show mcpClientProvider;
import '../../data/schedule_models.dart';
import '../../data/schedule_providers.dart';
import '../../widgets/decision_flow.dart';
import '../missions/mission_cards.dart';
import '../missions/mission_protocol.dart' show MissionPart;
import '../specs/spec_ui.dart' show SpecButton;
import '../specs/spec_words.dart' show countWords;
import 'schedule_form.dart';

const schedulePlanKind = 'schedule-plan';

/// What the agent of a mission proposes to leave for an hour: which, when and with what limits. Nothing starts until they say yes, here or in words.
class SchedulePlanCard extends ConsumerStatefulWidget {
  final String missionId;
  final MissionPart part;

  /// How the card stands; null until it is known.
  final MissionCardState? card;

  /// Whether it can be decided from here now.
  final bool canDecide;

  /// Its message is being written.
  final bool isLive;
  final VoidCallback onDecided;
  const SchedulePlanCard({super.key, required this.missionId, required this.part, required this.card, required this.canDecide, this.isLive = false, required this.onDecided});

  @override
  ConsumerState<SchedulePlanCard> createState() => _SchedulePlanCardState();
}

class _SchedulePlanCardState extends ConsumerState<SchedulePlanCard> {
  McpConfirmation? _held;
  String? _failure, _busy;
  bool _reading = false, _changed = false;

  ScheduleProposal? get _plan => ScheduleProposal.fromJson(_held?.card);
  bool get _isOpen => widget.card?.pending == true;

  McpOffer _offer(String decision) => McpOffer(id: 'card_decide.$decision', label: 'Schedule', tool: 'specrails_missions', args: {'action': 'card_decide', 'ref': 'mission:${widget.missionId}', 'cardId': widget.card!.id, 'decision': decision});

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(SchedulePlanCard old) {
    super.didUpdateWidget(old);
    if (_held == null && !_reading && (old.card?.id != widget.card?.id || old.canDecide != widget.canDecide || _failure == null)) _read();
  }

  /// What its yes would do, asked of whoever would do it: that is what the card says.
  Future<void> _read() async {
    final client = ref.read(mcpClientProvider);
    if (!_isOpen || !widget.canDecide || client == null) return;
    _reading = true;
    final env = await client.run(_offer('approve'));
    _reading = false;
    if (mounted) setState(() => _take(env));
  }

  void _take(McpEnvelope env) {
    _held = env.confirmation;
    _failure = _held?.card == null ? mcpFailureText(context, env) : null;
  }

  Future<void> _accept() async {
    final client = ref.read(mcpClientProvider), held = _held;
    if (client == null || held == null || _busy != null) return;
    setState(() => _busy = 'approve');
    var env = await client.confirm(held);
    // A yes lasts some minutes: for the same thing it is given again. What changed since is shown, and they decide again.
    if (env.confirmation case final now? when jsonEncode(now.card) == jsonEncode(held.card)) env = await client.confirm(now);
    if (!mounted) return;
    setState(() {
      _busy = null;
      if (env.ok) return;
      _changed = env.needsConfirmation;
      _take(env);
    });
    if (env.ok) _done();
  }

  Future<void> _dismiss() async {
    if (_busy != null) return;
    setState(() => _busy = 'dismiss');
    final env = await runMcpOffer(context, ref, _offer('dismiss'), quiet: true);
    if (mounted) setState(() => _busy = null);
    if (env?.ok == true) widget.onDecided();
  }

  Future<void> _change(ScheduleProposal plan) async {
    final form = ScheduleForm.proposal(mission: widget.missionId, card: widget.card!.id, refs: [for (final row in plan.rows) row.ref], start: plan.start);
    if (await openScheduleForm(context, form) && mounted) _done();
  }

  void _done() {
    ref.invalidate(scheduleProvider);
    widget.onDecided();
  }

  /// What was decided, in the place of the card. It stays so whatever becomes of the list later.
  Widget _decided(MissionCardState card) {
    final c = context.colors, at = DateTime.tryParse('${(card.data['result'] is Map ? card.data['result'] as Map : const {})['startsAt']}')?.toLocal(), words = MaterialLocalizations.of(context);
    final isYes = card.decided == 'accepted';
    return Padding(
      key: const ValueKey('schedule-plan-decided'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Icon(isYes ? Icons.check_circle_outline : Icons.cancel_outlined, size: 17, color: c.textMuted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            !isYes ? context.tr('You did not schedule it.') : at == null ? context.tr('Scheduled') : context.trf('Scheduled for {when}.', {'when': '${words.formatMediumDate(at)}, ${TimeOfDay.fromDateTime(at).format(context)}'}),
            style: TextStyle(fontSize: 14, color: c.textMuted),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card, plan = _plan, c = context.colors;
    if (card != null && !card.pending) return _decided(card);
    final muted = TextStyle(fontSize: 14, height: 1.4, color: c.textMuted);
    final Widget? child;
    final isComing = plan == null && _failure == null && (widget.isLive || widget.canDecide);
    if (isComing) {
      child = null;
    } else if (plan == null) {
      // Where nothing can be asked, at least which ones they are.
      final refs = [for (final ref in widget.part.data['specs'] as List) '$ref'.startsWith('spec:') ? '#${'$ref'.split(RegExp('[:/]')).last}' : '$ref'.split(RegExp('[:/]')).last];
      child = Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (refs.isNotEmpty) Text(refs.join(', '), style: TextStyle(fontSize: 15, color: c.textPrimary)),
          if (_failure != null) ...[
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(_failure!, style: muted)),
            Align(alignment: AlignmentDirectional.centerStart, child: TextButton(onPressed: () { setState(() => _failure = null); _read(); }, child: Text(context.tr('Try again')))),
          ],
        ]),
      );
    } else {
      Widget line(ScheduleChoice one, {bool isIn = true}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: Icon(one.isChain ? Icons.link : Icons.article_outlined, size: 18, color: c.textMuted)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(one.name, style: TextStyle(fontSize: 15.5, height: 1.3, color: isIn ? c.textPrimary : c.textMuted)),
              if (one.line.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(one.line, style: muted.copyWith(fontSize: 13.5))),
              if (one.why case final why?) Padding(padding: const EdgeInsets.only(top: 2), child: Text(why, style: muted.copyWith(fontSize: 13.5, color: c.warning))),
            ]),
          ),
        ]),
      );
      final divider = Divider(height: 1, thickness: .5, color: c.border), isFree = _busy == null && widget.canDecide;
      child = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_changed) Padding(padding: const EdgeInsets.only(top: 10), child: Text(context.tr('This changed on Desktop. Review it again.'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.warning))),
        for (final row in plan.rows) ...[line(row), divider],
        if (plan.not.isNotEmpty) ...[Padding(padding: const EdgeInsets.only(top: 10), child: Text(plan.notTitle, style: muted)), for (final row in plan.not) line(row, isIn: false), divider],
        Padding(padding: const EdgeInsets.symmetric(vertical: 11), child: Text(plan.where, style: muted)),
        Wrap(spacing: 8, runSpacing: 8, children: [
          SpecButton(context.tr('Schedule'), key: const ValueKey('schedule-plan-accept'), filled: true, busy: _busy == 'approve', onPressed: isFree && plan.count > 0 ? _accept : null),
          SpecButton(context.tr('Change…'), key: const ValueKey('schedule-plan-change'), icon: Icons.edit_outlined, onPressed: isFree && ref.watch(schedulesProvider) ? () => _change(plan) : null),
          TextButton(key: const ValueKey('schedule-plan-dismiss'), onPressed: isFree ? _dismiss : null, style: TextButton.styleFrom(foregroundColor: c.textMuted, minimumSize: const Size(44, 44)), child: Text(context.tr('No, thanks'))),
        ]),
      ]);
    }
    return MissionCardFrame(key: const ValueKey('schedule-plan'), icon: Icons.event_outlined, title: 'Schedule', tone: c.cardAccent(schedulePlanKind), aside: plan == null ? null : countWords(context, plan.count, '{count} Spec|chain', '{count} Specs|chain'), busy: isComing, child: child);
  }
}
