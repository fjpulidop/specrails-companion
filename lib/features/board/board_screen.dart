import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import 'add_spec_flow.dart';

class BoardScreen extends ConsumerWidget {
  final String projectId;
  final String projectName;
  const BoardScreen({super.key, required this.projectId, required this.projectName});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickets = ref.watch(ticketsProvider(projectId));
    // Specs assigned to a rail live on the Rails tab — hide them from To Do
    // until removed from the rail (mirrors the desktop board).
    final onRail = ref.watch(railsProvider(projectId)).maybeWhen(
          data: (rails) => {
            for (final r in rails)
              for (final id in (r['ticketIds'] ?? const []) as List) (id as num).toInt(),
          },
          orElse: () => const <int>{},
        );
    final all = tickets.maybeWhen(data: (l) => l, orElse: () => const <Ticket>[]);
    final pendingCount = all.where((t) => t.status != 'done' && !onRail.contains(t.id)).length;
    final doneCount = all.where((t) => t.status == 'done').length;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        body: Column(children: [
          TabBar(
            labelColor: AppColors.primary,
            unselectedLabelColor: AppColors.textMuted,
            indicatorColor: AppColors.primary,
            tabs: [
              Tab(child: _TabLabel(label: 'To Do', count: pendingCount)),
              Tab(child: _TabLabel(label: 'Done', count: doneCount)),
            ],
          ),
          Expanded(
            child: TabBarView(children: [
              AsyncList<Ticket>(
                value: tickets,
                onRefresh: () async {
                  ref.invalidate(ticketsProvider(projectId));
                  ref.invalidate(railsProvider(projectId));
                },
                emptyIcon: Icons.task_alt,
                emptyMessage: 'No specs yet',
                builder: (items) {
                  final pending = items.where((t) => t.status != 'done' && !onRail.contains(t.id)).toList();
                  if (pending.isEmpty) {
                    return ListView(children: const [SizedBox(height: 120), EmptyState(icon: Icons.task_alt, message: 'No pending specs — all on rails or done')]);
                  }
                  return ListView(
                    padding: const EdgeInsets.only(bottom: 90, top: 8),
                    children: [for (final t in pending) _TicketTile(projectId: projectId, ticket: t)],
                  );
                },
              ),
              AsyncList<Ticket>(
                value: tickets,
                onRefresh: () async => ref.invalidate(ticketsProvider(projectId)),
                emptyIcon: Icons.check_circle_outline,
                emptyMessage: 'No implemented specs yet',
                builder: (items) {
                  final done = items.where((t) => t.status == 'done').toList();
                  if (done.isEmpty) {
                    return ListView(children: const [SizedBox(height: 120), EmptyState(icon: Icons.check_circle_outline, message: 'No implemented specs yet')]);
                  }
                  return ListView(
                    padding: const EdgeInsets.only(bottom: 90, top: 8),
                    children: [for (final t in done) _TicketTile(projectId: projectId, ticket: t)],
                  );
                },
              ),
            ]),
          ),
        ]),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () {
            if (demoGuard(context, ref)) return;
            Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => AddSpecFlow(projectId: projectId, projectName: projectName),
            ));
          },
          icon: const Icon(Icons.add),
          label: const Text('Add spec'),
        ),
      ),
    );
  }
}

/// Tab label with a count chip ("To Do (3)") so each tab shows how many specs
/// it holds without opening it.
class _TabLabel extends StatelessWidget {
  final String label;
  final int count;
  const _TabLabel({required this.label, required this.count});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text('$count', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        ),
      ]);
}

class _TicketTile extends ConsumerWidget {
  final String projectId;
  final Ticket ticket;
  const _TicketTile({required this.projectId, required this.ticket});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: ListTile(
        title: Text('#${ticket.id} · ${ticket.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: ticket.priority == null ? null : Text(ticket.priority!, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
        trailing: StatusPill(ticket.status),
        onTap: () => _openDetail(context, ref),
      ),
    );
  }

  void _openDetail(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (ctx, scroll) => Padding(
          padding: const EdgeInsets.all(20),
          child: ListView(controller: scroll, children: [
            Text('#${ticket.id} · ${ticket.title}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Row(children: [
              StatusPill(ticket.status),
              const SizedBox(width: 8),
              if (ticket.priority != null) Text(ticket.priority!, style: const TextStyle(color: AppColors.textMuted)),
            ]),
            const SizedBox(height: 12),
            const SizedBox(height: 4),
            RailAssign(projectId: projectId, ticketId: ticket.id, onClose: () => Navigator.pop(ctx)),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Delete spec'),
              onPressed: () => _confirmDelete(ctx, ref),
            ),
            const Divider(height: 28),
            MarkdownBody(data: ticket.description.isEmpty ? '_No description_' : ticket.description),
          ]),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    if (demoGuard(context, ref)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Delete spec?'),
        content: Text('#${ticket.id} · ${ticket.title}\n\nThis permanently removes the spec.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('Cancel')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(dctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    final deleted = await ref.read(repoProvider)?.deleteTicket(projectId, ticket.id) ?? false;
    ref.invalidate(ticketsProvider(projectId));
    if (context.mounted) {
      Navigator.pop(context); // close the detail sheet
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(deleted ? 'Spec deleted' : 'Delete failed')));
    }
  }
}

int _railTicketCount(Map<String, dynamic> rail) => ((rail['ticketIds'] ?? const []) as List).length;
List<int> _railTicketIds(Map<String, dynamic> rail) => ((rail['ticketIds'] ?? const []) as List).map((e) => (e as num).toInt()).toList();

/// "Move to Rail" when the spec isn't on a rail; "Go to Rail" once it is —
/// assigning a spec to a rail makes it executable from the Rails tab.
class RailAssign extends ConsumerWidget {
  final String projectId;
  final int ticketId;
  final VoidCallback onClose;
  const RailAssign({super.key, required this.projectId, required this.ticketId, required this.onClose});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rails = ref.watch(railsProvider(projectId));
    return rails.maybeWhen(
      data: (list) {
        int? assigned;
        for (var i = 0; i < list.length; i++) {
          if (_railTicketIds(list[i]).contains(ticketId)) { assigned = i; break; }
        }
        if (assigned != null) {
          final idx = assigned;
          return Row(children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.play_circle_outline),
                label: Text('Go to ${railLabel(list[idx], idx)}'),
                onPressed: () {
                  onClose();
                  ref.read(projectTabProvider.notifier).set(1); // Rails tab
                },
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              icon: const Icon(Icons.remove_circle_outline, size: 18),
              label: const Text('Remove'),
              onPressed: () async {
                if (demoGuard(context, ref)) return;
                final repo = ref.read(repoProvider);
                final ids = _railTicketIds(list[idx]).where((x) => x != ticketId).toList();
                await repo?.setRailTickets(projectId, idx, ids);
                ref.invalidate(railsProvider(projectId));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Removed from ${railLabel(list[idx], idx)}')));
                }
              },
            ),
          ]);
        }
        return SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.alt_route),
            label: const Text('Move to Rail'),
            onPressed: () => _pickRail(context, ref, list),
          ),
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }

  Future<void> _pickRail(BuildContext context, WidgetRef ref, List<Map<String, dynamic>> rails) async {
    if (demoGuard(context, ref)) return;
    final target = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('Move to which rail?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          for (var i = 0; i < rails.length; i++)
            ListTile(
              leading: const Icon(Icons.alt_route, color: AppColors.primary),
              title: Text(railLabel(rails[i], i)),
              subtitle: Text('${rails[i]['mode'] ?? 'implement'} · ${_railTicketCount(rails[i])} spec(s)', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
              onTap: () => Navigator.pop(ctx, i),
            ),
        ]),
      ),
    );
    if (target == null) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    // Add to the target rail (dedup), and remove from any other rail (move).
    final targetIds = {..._railTicketIds(rails[target]), ticketId}.toList();
    await repo.setRailTickets(projectId, target, targetIds);
    for (var i = 0; i < rails.length; i++) {
      if (i == target) continue;
      final ids = _railTicketIds(rails[i]);
      if (ids.contains(ticketId)) {
        await repo.setRailTickets(projectId, i, ids.where((x) => x != ticketId).toList());
      }
    }
    ref.invalidate(railsProvider(projectId));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Moved to ${railLabel(rails[target], target)}')));
    }
  }
}
