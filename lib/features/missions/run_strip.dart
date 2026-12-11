import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_models.dart';
import '../deliveries/delivery_decisions.dart' show deliveryAwaits;
import 'mission_protocol.dart';
import 'status_pills.dart';

/// Work of the mission that is under way or waits for the person, however far
/// up its card is: a run building, a delivery to decide, a launch proposed.
class WorkInFlight {
  /// The message whose card it is, and which card.
  final MissionMessage? message;
  final MissionCardState? card;

  /// What it says ("#12 · Ready for your review").
  final String label;
  final bool running;
  const WorkInFlight({this.message, this.card, required this.label, required this.running});
  String get key => card?.id ?? message!.id;
}

/// The mission's work in flight, oldest first, as Desktop's run strip gathers
/// it: the live deliveries (the newest of each) and the launches nobody has
/// answered, unless the card is already the last thing in the conversation.
List<WorkInFlight> workInFlight(BuildContext context, MissionSnapshot snapshot) {
  String specs(Object? ids) => [for (final id in (ids is List ? ids : const [])) '#${'$id'.replaceFirst('#', '')}'].join(', ');
  final last = snapshot.messages.lastOrNull?.id;
  final out = <WorkInFlight>[];
  final newest = <String, MissionMessage>{};
  for (final m in snapshot.messages) {
    final card = m.card;
    if (m.role == 'system' && card != null && card['kind'] == 'pr_decision') newest['${card['prDeliveryId'] ?? card['railIndex']}'] = m;
  }
  for (final m in newest.values) {
    final d = m.card!;
    final decision = cardString(d['decision']);
    final running = decision == 'building';
    if (!running && !deliveryAwaits.contains(decision)) continue;
    final name = specs(d['ticketIds']);
    out.add(WorkInFlight(message: m, running: running, label: [if (name.isNotEmpty) name, context.tr(workLabel(decision))].join(' · ')));
  }
  for (final card in snapshot.cards) {
    if (!card.pending || card.kind != 'rail-launch' || card.messageId == last) continue;
    final message = snapshot.messages.where((m) => m.id == card.messageId).firstOrNull;
    if (message == null) continue;
    final name = specs(card.data['ticketIds']);
    out.add(WorkInFlight(message: message, card: card, running: false, label: name.isEmpty ? context.tr('Launch proposed') : context.trf('Launch proposed for {specs}', {'specs': name})));
  }
  return out;
}

/// Interface key: how a delivery stands, in the strip's few words.
String workLabel(String decision) => switch (decision) {
  'building' => 'In progress',
  'on_review' => 'Ready for your review',
  'pr_draft' => 'Draft PR ready to publish',
  'pr_ready' => 'PR ready',
  'pr_closed' => 'PR closed without merging',
  'no_changes' => 'Finished without changes',
  'implementation_failed' => 'The implementation failed',
  'pr_failed' => 'The PR could not be created',
  _ => 'Waiting for your decision',
};

/// One piece of work in flight, as a pill of the status row.
class WorkPill extends StatelessWidget {
  final WorkInFlight work;
  final VoidCallback onTap;
  const WorkPill({super.key, required this.work, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tone = work.running ? c.info : c.warning;
    return MissionPill(
      semantics: work.label,
      tint: tone,
      onTap: onTap,
      children: [
        if (work.running) LiveDot(color: tone) else Icon(work.card != null ? Icons.rocket_launch_outlined : Icons.rate_review_outlined, size: 15, color: tone),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Text(work.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.textPrimary)),
        ),
      ],
    );
  }
}
