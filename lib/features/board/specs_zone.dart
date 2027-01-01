import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../../core/markdown_syntax.dart';
import '../../core/theme.dart';
import '../../data/intent_providers.dart' show toIntent;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/common.dart';
import '../cloud/order_status.dart' show OrderSign, specItem;
import '../specs/spec_screen.dart';
import '../specs/spec_chain.dart' show ChainChip;
import '../specs/spec_state_pill.dart';
import '../specs/spec_words.dart' show whereWords;

/// The SPECS surface body: the cards by where their Spec stands, open and
/// closed. Embedded by the board (under a zone header). Owns no Scaffold so it
/// composes anywhere.
class SpecsZone extends ConsumerWidget {
  final String projectId;

  /// Opens a mission (the one a Spec is defined or built in).
  final ValueChanged<String>? onOpenMission;

  const SpecsZone({super.key, required this.projectId, this.onOpenMission});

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
      emptyMessage: over ? 'No closed Specs yet' : 'No Specs yet',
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
          labelPadding: const EdgeInsets.symmetric(horizontal: 8),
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
  Widget build(BuildContext context, WidgetRef ref) =>
      _bySpec(context, ref, ref.watch(ticketsProvider(projectId)), ref.watch(specSummariesProvider(projectId)).value ?? const {});
}

/// Tab label with a count chip ("To Do (3)").
class _TabLabel extends StatelessWidget {
  final String label;
  final int count;
  const _TabLabel({required this.label, required this.count});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: AppText(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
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
    // The card says where its Spec stands, and opens it.
    {
      final summary = ref.watch(specSummariesProvider(projectId)).value?[ticket.id], state = cardSpecState(ticket.status, summary);
      // Of one that is built alone, how its rail stands: a paused one does not work.
      final isOnRail = summary != null && summary.alone && (state == 'building' || state == 'delivered');
      final rail = isOnRail ? ref.watch(specRailsProvider(projectId)).value?.rails.where((rail) => rail.id == ticket.id).firstOrNull : null;
      return Card(
        // Pressed, it lights up as far as its round corners.
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          title: NameAndState(
            name: Text('#${ticket.id} · ${ticket.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
            // Where its Spec stands, and its place in a chain, when it is in one.
            state: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: SpecStatePill(
                  state: state,
                  mode: summary?.mode,
                  stop: summary?.stop,
                  standing: rail?.standing,
                  isStarting: summary?.state == 'saved' && startOnItsWay(ref, toIntent((pid: projectId, id: ticket.id)), summary!.starting) != null,
                ),
              ),
              ChainChip(projectId: projectId, specId: ticket.id),
              OrderSign(specItem(projectId, ticket.id)),
            ]),
          ),
          subtitle: summary?.elsewhere != null
              ? Padding(padding: const EdgeInsets.only(top: 2), child: Text(whereWords(context, summary!.elsewhere!), key: ValueKey('spec-tile-elsewhere-${ticket.id}'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: context.colors.info)))
              : summary == null || summary.state == 'intent' || summary.state == 'saved' || summary.over
              ? null
              : Padding(padding: const EdgeInsets.only(top: 2), child: Text(context.trf('{proven}/{total} shown', {'proven': summary.proven, 'total': summary.criteria}), style: TextStyle(fontSize: 12, color: context.colors.textMuted))),
          onTap: () => openSpecScreen(context, projectId: projectId, specId: ticket.id, ticket: ticket, onOpenMission: onOpenMission),
        ),
      );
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
    Widget text(String body) => MarkdownBody(data: body.isEmpty ? '_${context.tr('No description')}_' : body, extensionSet: markdownSyntax, softLineBreak: softLineBreak);
    if (ticket.description.isNotEmpty) return text(ticket.description);
    return ref.watch(specBodyProvider((pid: projectId, id: ticket.id))).when(
          data: text,
          loading: () => const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: CircularProgressIndicator())),
          error: (_, _) => Row(children: [
            Expanded(child: AppText('Could not load the text of the Spec.', style: TextStyle(color: context.colors.textMuted))),
            TextButton(onPressed: () => ref.invalidate(specBodyProvider((pid: projectId, id: ticket.id))), child: const AppText('Try again')),
          ]),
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
    content: AppText(trashed ? 'Spec moved to trash' : 'Could not move the Spec to trash'),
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
