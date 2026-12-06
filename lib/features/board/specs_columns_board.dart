import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import 'spec_status_control.dart';
import 'specs_zone.dart';

/// Width from which the board can show every status as a column.
const specsColumnsWidth = 1200.0;

/// The whole board as Desktop shows it: one column per status (draft → cancelled).
/// A spec moves by dragging it to another column (long-press, then drop).
class SpecsColumnsBoard extends ConsumerWidget {
  final String projectId;
  const SpecsColumnsBoard({super.key, required this.projectId});

  Future<void> _move(BuildContext context, WidgetRef ref, Ticket ticket, String status) async {
    if (ticket.status == status || demoGuard(context, ref)) return;
    HapticFeedback.selectionClick();
    final ok = await ref.read(repoProvider)?.patchTicket(projectId, ticket.id, status: status) ?? false;
    if (!context.mounted) return;
    if (!ok) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText('Update failed')));
    ref.invalidate(ticketsProvider(projectId));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickets = ref.watch(ticketsProvider(projectId)).maybeWhen(data: (l) => l, orElse: () => const <Ticket>[]);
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
