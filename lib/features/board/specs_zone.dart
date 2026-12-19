import 'spec_status_control.dart';
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/common.dart';
import '../specs/spec_screen.dart';
import '../specs/spec_chain.dart' show ChainChip;
import '../specs/spec_state_pill.dart';

// ─── Rail-membership helpers (shared by the picker sheet and drag-drop) ───────

int railTicketCount(Map<String, dynamic> rail) => ((rail['ticketIds'] ?? const []) as List).length;
List<int> railTicketIds(Map<String, dynamic> rail) =>
    ((rail['ticketIds'] ?? const []) as List).map((e) => (e as num).toInt()).toList();

/// The single sanctioned path to assign a spec to a rail: add to the target
/// (dedup) and strip from any other rail (move semantics), then invalidate.
/// BOTH the "Move to Rail" sheet and the drag-and-drop drop target funnel
/// through here so the two interactions can never diverge.
Future<bool> assignTicketToRail(
  WidgetRef ref, {
  required String pid,
  required int target,
  required int ticketId,
  required List<Map<String, dynamic>> rails,
}) async {
  final repo = ref.read(repoProvider);
  if (repo == null) return false;
  final targetRail = railAt(rails, target);
  if (targetRail == null) return false;
  final targetIds = {...railTicketIds(targetRail), ticketId}.toList();
  await repo.setRailTickets(pid, target, targetIds);
  for (final rail in rails) {
    final index = railIndexOf(rail);
    if (index == target) continue;
    final ids = railTicketIds(rail);
    if (ids.contains(ticketId)) {
      await repo.setRailTickets(pid, index, ids.where((x) => x != ticketId).toList());
    }
  }
  ref.invalidate(railsProvider(pid));
  return true;
}

/// Show the "Move to which rail?" picker and assign the spec to the chosen rail.
/// Returns the target index (or null if cancelled). Shared a11y/non-drag path.
Future<int?> pickRailAndAssign(
  BuildContext context,
  WidgetRef ref,
  String pid,
  int ticketId,
  List<Map<String, dynamic>> rails,
) async {
  if (demoGuard(context, ref)) return null;
  final target = await showModalBottomSheet<int>(
    context: context,
    backgroundColor: context.colors.surface,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(padding: EdgeInsets.all(16), child: AppText('Move to which rail?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
        for (final rail in rails)
          ListTile(
            leading: Icon(Icons.alt_route, color: context.colors.primary),
            title: Text(railLabel(rail)),
            subtitle: Text('${rail['mode'] ?? 'implement'} · ${context.trf('{n} spec(s)', {'n': railTicketCount(rail)})}', style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
            onTap: () => Navigator.pop(ctx, railIndexOf(rail)),
          ),
      ]),
    ),
  );
  if (target == null) return null;
  final rail = railAt(rails, target);
  final ok = await assignTicketToRail(ref, pid: pid, target: target, ticketId: ticketId, rails: rails);
  if (ok && rail != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.trf('Moved to {rail}', {'rail': railLabel(rail)}))));
  }
  return ok ? target : null;
}

/// The SPECS surface body — a To Do / Done tabbed list of spec tiles. Embedded
/// unchanged by the phone [BoardScreen] (inside a Scaffold + FAB) and by the
/// tablet shell's left zone (under a zone header). Owns no Scaffold so it
/// composes anywhere.
class SpecsZone extends ConsumerWidget {
  final String projectId;

  /// When non-null, each spec tile becomes draggable and is wrapped via this
  /// builder (the tablet drag layer supplies it; phone passes null = no drag).
  final Widget Function(BuildContext context, Ticket ticket, Widget child)? dragWrap;

  /// Optional drop target pinned below the To Do list (the tablet "drop to mark
  /// done" bucket); phone passes null.
  final Widget? doneDropBucket;

  /// Optional drop target pinned below the Done list (drag a done spec back to
  /// To Do); phone passes null.
  final Widget? todoDropBucket;

  /// Opens a mission (the one a Spec is defined or built in).
  final ValueChanged<String>? onOpenMission;

  const SpecsZone({
    super.key,
    required this.projectId,
    this.dragWrap,
    this.doneDropBucket,
    this.todoDropBucket,
    this.onOpenMission,
  });

  /// The cards by where their Spec stands: what is still worked on, most
  /// advanced first, then what is over. A card follows its Spec, so nothing
  /// here is moved by hand.
  Widget _bySpec(BuildContext context, WidgetRef ref, AsyncValue<List<Ticket>> tickets, Map<int, SpecSummary> summaries) {
    SpecState stateOf(Ticket t) => cardSpecState(t.status, summaries[t.id]);
    final all = tickets.maybeWhen(data: (l) => l, orElse: () => const <Ticket>[]);
    List<Ticket> pick(List<Ticket> items, bool over) =>
        [for (final t in items) if (specIsOver(stateOf(t)) == over) t]..sort((a, b) {
          final rank = specStateRank(stateOf(a)) - specStateRank(stateOf(b));
          return rank != 0 ? rank : b.id - a.id;
        });
    Future<void> refresh() async {
      ref.invalidate(ticketsProvider(projectId));
      refreshSpecs(ref, projectId);
    }

    Widget list(bool over) => AsyncList<Ticket>(
      value: tickets,
      onRefresh: refresh,
      emptyIcon: over ? Icons.check_circle_outline : Icons.task_alt,
      emptyMessage: over ? 'No closed Specs yet' : 'No specs yet',
      builder: (items) {
        final shown = pick(items, over);
        if (shown.isEmpty) return ListView(children: [const SizedBox(height: 120), EmptyState(icon: over ? Icons.check_circle_outline : Icons.task_alt, message: over ? 'No closed Specs yet' : 'No open Specs')]);
        return ListView(
          padding: const EdgeInsets.only(bottom: 90, top: 8),
          children: [for (final t in shown) SpecTicketTile(key: ValueKey('spec-tile-${t.id}'), projectId: projectId, ticket: t, onOpenMission: onOpenMission)],
        );
      },
    );
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        TabBar(
          labelColor: context.colors.primary,
          unselectedLabelColor: context.colors.textMuted,
          indicatorColor: context.colors.primary,
          tabs: [
            Tab(child: _TabLabel(label: 'Open|specs', count: pick(all, false).length)),
            Tab(child: _TabLabel(label: 'Closed|specs', count: pick(all, true).length)),
          ],
        ),
        Expanded(child: TabBarView(children: [list(false), list(true)])),
      ]),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickets = ref.watch(ticketsProvider(projectId));
    // A Desktop that serves Specs: every card shows where its Spec stands.
    if (ref.watch(specRepositoryProvider) != null) return _bySpec(context, ref, tickets, ref.watch(specSummariesProvider(projectId)).value ?? const {});
    // Specs assigned to a rail live on the Rails surface — hide them from To Do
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
      child: Column(children: [
        TabBar(
          labelColor: context.colors.primary,
          unselectedLabelColor: context.colors.textMuted,
          indicatorColor: context.colors.primary,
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
                  return ListView(children: [
                    const SizedBox(height: 120),
                    const EmptyState(icon: Icons.task_alt, message: 'No pending specs — all on rails or done'),
                    ?doneDropBucket,
                  ]);
                }
                return ListView(
                  padding: const EdgeInsets.only(bottom: 90, top: 8),
                  children: [
                    for (final t in pending) _wrapTile(context, t),
                    ?doneDropBucket,
                  ],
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
                  return ListView(children: [
                    const SizedBox(height: 120),
                    const EmptyState(icon: Icons.check_circle_outline, message: 'No implemented specs yet'),
                    ?todoDropBucket,
                  ]);
                }
                return ListView(
                  padding: const EdgeInsets.only(bottom: 90, top: 8),
                  children: [
                    for (final t in done) _wrapTile(context, t),
                    ?todoDropBucket,
                  ],
                );
              },
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _wrapTile(BuildContext context, Ticket t) {
    final tile = SpecTicketTile(projectId: projectId, ticket: t);
    return dragWrap == null ? tile : dragWrap!(context, t, tile);
  }
}

/// Tab label with a count chip ("To Do (3)").
class _TabLabel extends StatelessWidget {
  final String label;
  final int count;
  const _TabLabel({required this.label, required this.count});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        AppText(label),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
          decoration: BoxDecoration(
            color: context.colors.primary.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text('$count', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        ),
      ]);
}

class SpecTicketTile extends ConsumerWidget {
  final String projectId;
  final Ticket ticket;

  /// Opens a mission (the one the card's Spec is defined or built in).
  final ValueChanged<String>? onOpenMission;
  const SpecTicketTile({super.key, required this.projectId, required this.ticket, this.onOpenMission});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A Desktop that serves Specs: the card says where its Spec stands, and opens it.
    if (ref.watch(specRepositoryProvider) != null) {
      final summary = ref.watch(specSummariesProvider(projectId)).value?[ticket.id];
      return Card(
        child: ListTile(
          title: Text('#${ticket.id} · ${ticket.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: summary == null || summary.state == 'intent' || summary.state == 'saved' || summary.over
              ? null
              : Padding(padding: const EdgeInsets.only(top: 2), child: Text(context.trf('{proven}/{total} shown', {'proven': summary.proven, 'total': summary.criteria}), style: TextStyle(fontSize: 12, color: context.colors.textMuted))),
          // Its place in a chain, when it is in one, and where its Spec stands.
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            ChainChip(projectId: projectId, specId: ticket.id),
            const SizedBox(width: 8),
            SpecStatePill(state: cardSpecState(ticket.status, summary), mode: summary?.mode, stop: summary?.stop),
          ]),
          onTap: () => openSpecScreen(context, projectId: projectId, specId: ticket.id, ticket: ticket, onOpenMission: onOpenMission),
        ),
      );
    }
    return Card(
      child: ListTile(
        title: Text('#${ticket.id} · ${ticket.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: ticket.priority == null && !ticket.inFlow
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (ticket.inFlow) FlowPill(inFlow: true, paused: ticket.flowPaused),
                  if (ticket.priority != null) AppText(ticket.priority!, style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
                ]),
              ),
        trailing: StatusPill(ticket.status),
        onTap: () => _openDetail(context, ref),
      ),
    );
  }

  void _openDetail(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surface,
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
              SpecStatusControl(projectId: projectId, ticketId: ticket.id, status: ticket.status),
              const SizedBox(width: 8),
              if (ticket.priority != null) AppText(ticket.priority!, style: TextStyle(color: context.colors.textMuted)),
            ]),
            if (ticket.inFlow) FlowNotice(paused: ticket.flowPaused),
            const SizedBox(height: 12),
            const SizedBox(height: 4),
            RailAssign(projectId: projectId, ticketId: ticket.id, onClose: () => Navigator.pop(ctx)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const AppText('Edit'),
                  onPressed: () => _editTicket(ctx, ref),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: context.colors.danger),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const AppText('Delete'),
                  onPressed: () => _confirmDelete(ctx, ref),
                ),
              ),
            ]),
            const Divider(height: 28),
            SpecBodyView(projectId: projectId, ticket: ticket),
          ]),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    if (demoGuard(context, ref)) return;
    final trashing = trashSpec(context, ref, projectId, ticket);
    Navigator.pop(context); // close the detail sheet
    await trashing;
  }

  /// Inline edit of title + priority — both already accepted by the gateway's
  /// PATCH allow-list, so this needs no server change and works on phone and
  /// tablet alike. (Editing description/labels would need an additive widen of
  /// the gateway PATCH narrowing — deferred.)
  Future<void> _editTicket(BuildContext context, WidgetRef ref) async {
    if (demoGuard(context, ref)) return;
    final controller = TextEditingController(text: ticket.title);
    String priority = ticket.priority ?? 'medium';
    final saved = await showDialog<bool>(
      context: context,
      builder: (dctx) => StatefulBuilder(
        builder: (dctx, setLocal) => AlertDialog(
          backgroundColor: context.colors.surface,
          title: const AppText('Edit spec'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(labelText: context.tr('Title')),
            ),
            const SizedBox(height: 16),
            Align(alignment: Alignment.centerLeft, child: AppText('Priority', style: TextStyle(color: context.colors.textMuted, fontSize: 12))),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final p in const ['critical', 'high', 'medium', 'low'])
                ChoiceChip(
                  label: AppText(p),
                  selected: priority == p,
                  onSelected: (_) => setLocal(() => priority = p),
                ),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dctx, false), child: const AppText('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dctx, true), child: const AppText('Save')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final title = controller.text.trim();
    final ok = await ref.read(repoProvider)?.patchTicket(
              projectId,
              ticket.id,
              title: title.isEmpty ? null : title,
              priority: priority,
            ) ??
        false;
    ref.invalidate(ticketsProvider(projectId));
    if (context.mounted) {
      Navigator.pop(context); // close the (now-stale) detail sheet
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText(ok ? 'Spec updated' : 'Update failed')));
    }
  }
}

/// A spec's text, read from Desktop when the backlog list did not carry it.
class SpecBodyView extends ConsumerWidget {
  final String projectId;
  final Ticket ticket;
  final bool softLineBreak;
  const SpecBodyView({super.key, required this.projectId, required this.ticket, this.softLineBreak = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget text(String body) => MarkdownBody(data: body.isEmpty ? '_${context.tr('No description')}_' : body, softLineBreak: softLineBreak);
    if (ticket.description.isNotEmpty) return text(ticket.description);
    return ref.watch(specBodyProvider((pid: projectId, id: ticket.id))).when(
          data: text,
          loading: () => const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: CircularProgressIndicator())),
          error: (_, _) => Row(children: [
            Expanded(child: AppText('Could not load the spec text.', style: TextStyle(color: context.colors.textMuted))),
            TextButton(onPressed: () => ref.invalidate(specBodyProvider((pid: projectId, id: ticket.id))), child: const AppText('Try again')),
          ]),
        );
  }
}

/// "Move to Rail" when the spec isn't on a rail; "Go to Rail" once it is —
/// assigning a spec to a rail makes it executable from the Rails surface.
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
        final assigned = list.where((r) => railTicketIds(r).contains(ticketId)).firstOrNull;
        if (assigned != null) {
          return Row(children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.play_circle_outline),
                label: Text(context.trf('Go to {rail}', {'rail': railLabel(assigned)})),
                onPressed: () {
                  onClose();
                  ref.read(projectTabProvider.notifier).set(1); // Rails surface (phone)
                },
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: context.colors.danger),
              icon: const Icon(Icons.remove_circle_outline, size: 18),
              label: const AppText('Remove'),
              onPressed: () async {
                if (demoGuard(context, ref)) return;
                final repo = ref.read(repoProvider);
                final ids = railTicketIds(assigned).where((x) => x != ticketId).toList();
                await repo?.setRailTickets(projectId, railIndexOf(assigned), ids);
                ref.invalidate(railsProvider(projectId));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.trf('Removed from {rail}', {'rail': railLabel(assigned)}))));
                }
              },
            ),
          ]);
        }
        return SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.alt_route),
            label: const AppText('Move to Rail'),
            onPressed: () => pickRailAndAssign(context, ref, projectId, ticketId, list),
          ),
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}

/// Moves [ticket] to Desktop's trash and says so with Undo (no dialog: the
/// trash keeps it and Undo restores it). True when it went.
Future<bool> trashSpec(BuildContext context, WidgetRef ref, String projectId, Ticket ticket) async {
  final repo = ref.read(repoProvider);
  final messenger = ScaffoldMessenger.of(context);
  final colors = context.colors;
  final undo = context.tr('Undo');
  // Everything the snackbar needs is read above: the sheet may close meanwhile.
  final trashed = await repo?.deleteTicket(projectId, ticket.id) ?? false;
  ref.invalidate(ticketsProvider(projectId));
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    persist: false,
    duration: const Duration(seconds: 6),
    backgroundColor: trashed ? null : colors.danger,
    content: AppText(trashed ? 'Spec moved to trash' : 'Could not move the spec to trash'),
    action: trashed
        ? SnackBarAction(
            label: undo,
            onPressed: () async {
              await repo?.restoreTicket(projectId, ticket.id);
              ref.invalidate(ticketsProvider(projectId));
            },
          )
        : null,
  ));
  return trashed;
}
