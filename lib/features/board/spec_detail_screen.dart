import 'spec_status_control.dart';
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/mission_providers.dart';
import '../../widgets/common.dart';

/// Full-screen spec/ticket detail with a back button. Reached by tapping a spec
/// in a rail's detail (and reusable anywhere a spec needs a dedicated view).
class SpecDetailScreen extends ConsumerWidget {
  final String projectId;
  final Ticket ticket;
  const SpecDetailScreen({super.key, required this.projectId, required this.ticket});

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    if (demoGuard(context, ref)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.surface,
        title: const AppText('Delete spec?'),
        content: Text('#${ticket.id} · ${ticket.title}\n\nThis permanently removes the spec.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const AppText('Cancel')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: context.colors.danger), onPressed: () => Navigator.pop(ctx, true), child: const AppText('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    final deleted = await ref.read(repoProvider)?.deleteTicket(projectId, ticket.id) ?? false;
    ref.invalidate(ticketsProvider(projectId));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText(deleted ? 'Spec deleted' : 'Delete failed'), backgroundColor: deleted ? null : context.colors.danger));
      if (deleted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ticket;
    final repositories = t.repositoryIds.isEmpty ? null : ref.watch(missionRepositoriesProvider(projectId)).asData?.value;
    return Scaffold(
      appBar: AppBar(
        title: Text('#${t.id}'),
        actions: [
          IconButton(icon: Icon(Icons.delete_outline, color: context.colors.danger), tooltip: context.tr('Delete spec'), onPressed: () => _delete(context, ref)),
        ],
      ),
      body: ReadableWidth(child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(t.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Row(children: [
            SpecStatusControl(projectId: projectId, ticketId: t.id, status: t.status),
            const SizedBox(width: 8),
            if (t.priority != null) AppText(t.priority!, style: TextStyle(color: context.colors.textMuted)),
          ]),
          if (t.inFlow) FlowNotice(paused: t.flowPaused),
          if (t.repositoryIds.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(context.tr('Repository scope').toUpperCase(), style: TextStyle(fontSize: 11, color: context.colors.textMuted)),
            Wrap(spacing: 6, children: t.repositoryIds.map((id) => Chip(avatar: const Icon(Icons.account_tree_outlined, size: 14), label: Text(repositories?.where((repo) => repo.id == id).firstOrNull?.name ?? id))).toList()),
          ],
          if (t.labels.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final l in t.labels) Chip(label: Text(l), visualDensity: VisualDensity.compact)]),
          ],
          const Divider(height: 32),
          MarkdownBody(data: t.description.isEmpty ? '_${context.tr('No description')}_' : t.description, softLineBreak: true),
        ],
      )),
    );
  }
}
