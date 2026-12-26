import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/common.dart';
import '../specs/spec_words.dart';
import 'spec_status_control.dart';
import 'specs_zone.dart';

/// Width from which the board can show every status as a column.
const specsColumnsWidth = 1200.0;

/// The whole board as Desktop shows it: one column per status (draft → cancelled).
/// A spec moves by dragging it to another column (long-press, then drop).
class SpecsColumnsBoard extends ConsumerWidget {
  final String projectId;

  /// Opens a mission (the one a Spec is defined or built in).
  final ValueChanged<String>? onOpenMission;
  const SpecsColumnsBoard({super.key, required this.projectId, this.onOpenMission});

  Future<void> _move(BuildContext context, WidgetRef ref, Ticket ticket, String status) async {
    if (ticket.status == status || demoGuard(context, ref)) return;
    HapticFeedback.selectionClick();
    final ok = await ref.read(repoProvider)?.patchTicket(projectId, ticket.id, status: status) ?? false;
    if (!context.mounted) return;
    if (!ok) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText('Update failed')));
    ref.invalidate(ticketsProvider(projectId));
  }

  /// The board by where each card's Spec stands. Nothing is dragged: a card
  /// follows its Spec.
  Widget _bySpec(BuildContext context, WidgetRef ref, List<Ticket> tickets, Map<int, SpecSummary> summaries) {
    final c = context.colors;
    // A stopped Spec stays in the column of what is being built: it waits there.
    String columnOf(Ticket t) {
      final state = cardSpecState(t.status, summaries[t.id]);
      return state == 'stopped' ? 'building' : state;
    }

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(ticketsProvider(projectId));
        refreshSpecs(ref, projectId);
      },
      child: ListView(
        key: const ValueKey('specs-columns'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(12),
        children: [
          for (final state in const ['intent', 'saved', 'building', 'delivered', 'closed', 'discarded'])
            () {
              final column = [for (final t in tickets) if (columnOf(t) == state) t]..sort((a, b) => b.id - a.id);
              return Container(
                key: ValueKey('column-$state'),
                width: 280,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.border)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    child: Row(children: [
                      Expanded(child: Text(specStateLabel(context, state), style: const TextStyle(fontWeight: FontWeight.w700))),
                      Text('${column.length}', style: TextStyle(color: c.textMuted)),
                    ]),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                      children: [for (final t in column) SpecTicketTile(key: ValueKey('column-spec-${t.id}'), projectId: projectId, ticket: t, onOpenMission: onOpenMission)],
                    ),
                  ),
                ]),
              );
            }(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickets = ref.watch(ticketsProvider(projectId)).maybeWhen(data: (l) => l, orElse: () => const <Ticket>[]);
    if (ref.watch(specRepositoryProvider) != null || !ref.watch(offersProvider((tool: 'specrails_specs', action: 'update')))) return _bySpec(context, ref, tickets, ref.watch(specSummariesProvider(projectId)).value ?? const {});
    final c = context.colors;
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(ticketsProvider(projectId)),
      child: ListView(
        key: const ValueKey('specs-columns'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(12),
        children: [
          for (final MapEntry(key: status, value: label) in specStatuses.entries)
            DragTarget<Ticket>(
              onWillAcceptWithDetails: (d) => d.data.status != status,
              onAcceptWithDetails: (d) => _move(context, ref, d.data, status),
              builder: (context, candidates, _) {
                final column = tickets.where((t) => t.status == status).toList();
                return Container(
                  key: ValueKey('column-$status'),
                  width: 280,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                    color: candidates.isNotEmpty ? c.primary.withValues(alpha: .08) : c.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: candidates.isNotEmpty ? c.primary : c.border),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                      child: Row(children: [
                        Expanded(child: AppText(label, style: const TextStyle(fontWeight: FontWeight.w700))),
                        Text('${column.length}', style: TextStyle(color: c.textMuted)),
                      ]),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                        children: [
                          for (final t in column)
                            LongPressDraggable<Ticket>(
                              data: t,
                              feedback: Material(
                                elevation: 6,
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(width: 260, child: SpecTicketTile(projectId: projectId, ticket: t)),
                              ),
                              childWhenDragging: Opacity(opacity: .35, child: SpecTicketTile(projectId: projectId, ticket: t)),
                              child: SpecTicketTile(key: ValueKey('column-spec-${t.id}'), projectId: projectId, ticket: t),
                            ),
                        ],
                      ),
                    ),
                  ]),
                );
              },
            ),
        ],
      ),
    );
  }
}
