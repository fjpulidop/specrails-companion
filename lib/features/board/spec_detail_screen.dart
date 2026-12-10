import '../deliveries/decision_flow.dart';
import '../missions/mission_attachments.dart';
import 'spec_notes.dart';
import 'spec_status_control.dart';
import 'specs_zone.dart' show SpecBodyView, trashSpec;
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/mission_providers.dart';
import '../../widgets/common.dart';
import '../../widgets/adaptive.dart';

/// Full-screen spec/ticket detail with a back button. Reached by tapping a spec
/// in a rail's detail (and reusable anywhere a spec needs a dedicated view).
class SpecDetailScreen extends ConsumerWidget {
  final String projectId;
  final Ticket ticket;
  const SpecDetailScreen({super.key, required this.projectId, required this.ticket});

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    if (demoGuard(context, ref)) return;
    final navigator = Navigator.of(context);
    if (await trashSpec(context, ref, projectId, ticket)) navigator.pop();
  }

  /// Edit the title and description through Desktop's MCP `specrails_specs(update)`.
  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    if (demoGuard(context, ref)) return;
    // The text as Desktop has it (the backlog list carries none).
    final String current;
    try {
      current = ticket.description.isNotEmpty ? ticket.description : await ref.read(specBodyProvider((pid: projectId, id: ticket.id)).future);
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText('Could not load the spec text.')));
      return;
    }
    if (!context.mounted) return;
    final title = TextEditingController(text: ticket.title);
    final description = TextEditingController(text: current);
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const AppText('Edit spec'),
        content: SizedBox(
          width: 560,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(key: const ValueKey('spec-edit-title'), controller: title, decoration: InputDecoration(labelText: ctx.tr('Title'))),
            const SizedBox(height: 12),
            TextField(key: const ValueKey('spec-edit-description'), controller: description, minLines: 6, maxLines: 14, decoration: InputDecoration(labelText: ctx.tr('Description'), alignLabelWithHint: true)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const AppText('Cancel')),
          FilledButton(key: const ValueKey('spec-edit-save'), onPressed: () => Navigator.pop(ctx, true), child: const AppText('Save')),
        ],
      ),
    );
    if (save != true || !context.mounted) return;
    final patch = {
      if (title.text.trim().isNotEmpty && title.text.trim() != ticket.title) 'title': title.text.trim(),
      if (description.text != current) 'description': description.text,
    };
    if (patch.isEmpty) return;
    final env = await ref.read(mcpClientProvider)?.call('specrails_specs', {'action': 'update', 'ref': '${ticket.id}', 'project': projectId, 'patch': patch});
    ref.invalidate(ticketsProvider(projectId));
    if (!context.mounted || env == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(env.ok ? context.tr('Spec updated') : mcpFailureText(context, env))));
    if (env.ok) Navigator.of(context).pop();
  }

  Future<void> _attachPhoto(BuildContext context, WidgetRef ref) async {
    if (demoGuard(context, ref)) return;
    final attached = await pickAndAttachTo(context, ref, tool: 'specrails_specs', target: {'ref': '${ticket.id}', 'project': projectId});
    if (attached != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.trf('{name} attached to the spec', {'name': attached.name}))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ticket;
    final caps = ref.watch(mobileCapabilitiesProvider).value;
    final repositories = t.repositoryIds.isEmpty ? null : ref.watch(missionRepositoriesProvider(projectId)).asData?.value;
    return Scaffold(
      appBar: AppNavBar(floating: true, 
        title: Text('#${t.id}'),
        actions: [
          if (caps?.canMcp('specrails_specs', 'attach') ?? false)
            IconButton(key: const ValueKey('spec-attach'), icon: const Icon(Icons.add_photo_alternate_outlined), tooltip: context.tr('Attach a photo or file'), onPressed: () => _attachPhoto(context, ref)),
          if (caps?.canMcp('specrails_specs', 'update') ?? false)
            IconButton(key: const ValueKey('spec-edit'), icon: const Icon(Icons.edit_outlined), tooltip: context.tr('Edit spec'), onPressed: () => _edit(context, ref)),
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
          SpecBodyView(projectId: projectId, ticket: t, softLineBreak: true),
          SpecNotes(projectId: projectId, specId: t.id),
        ],
      )),
    );
  }
}
