import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../board/spec_detail_screen.dart';
import 'job_detail_screen.dart';
import 'job_history_screen.dart';

class JobsScreen extends ConsumerWidget {
  final String projectId;
  const JobsScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rails = ref.watch(railsProvider(projectId));
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(queueProvider(projectId));
        ref.invalidate(railsProvider(projectId));
        ref.invalidate(jobsProvider(projectId));
      },
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          rails.when(
            loading: () => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
            error: (_, _) => const SizedBox.shrink(),
            data: (list) => list.isEmpty ? const SizedBox.shrink() : _RailsSection(projectId: projectId, rails: list),
          ),
          // Execution history lives on its own screen so the Rails tab stays
          // focused on the live rails.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.history, size: 18),
              label: const Text('Execution history'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => JobHistoryScreen(projectId: projectId)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailsSection extends ConsumerWidget {
  final String projectId;
  final List<Map<String, dynamic>> rails;
  const _RailsSection({required this.projectId, required this.rails});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _Header('Rails'),
      for (var i = 0; i < rails.length; i++) _RailTile(projectId: projectId, index: i, rail: rails[i]),
    ]);
  }
}

class _RailTile extends ConsumerWidget {
  final String projectId;
  final int index;
  final Map<String, dynamic> rail;
  const _RailTile({required this.projectId, required this.index, required this.rail});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = (rail['status'] ?? rail['state'] ?? 'idle').toString();
    final running = status == 'running' || rail['jobId'] != null;
    final mode = (rail['mode'] ?? 'implement').toString();
    final engine = (rail['aiEngine'] ?? 'default').toString();
    final ticketIds = ((rail['ticketIds'] ?? const []) as List).map((e) => (e as num).toInt()).toList();
    final tickets = ref.watch(ticketsProvider(projectId)).maybeWhen(data: (l) => l, orElse: () => const <Ticket>[]);
    final ticketById = {for (final t in tickets) t.id: t};
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openDetail(context, ref, ticketIds, ticketById, mode, status, running),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(railLabel(rail, index), style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('$mode · $engine${running ? ' · $status' : ''}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                ]),
              ),
              running
                  ? OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger, side: const BorderSide(color: AppColors.danger)),
                      icon: const Icon(Icons.stop, size: 18),
                      label: const Text('Cancel'),
                      onPressed: () async {
                        if (demoGuard(context, ref)) return;
                        await ref.read(repoProvider)?.stopRail(projectId, index);
                        ref.invalidate(railsProvider(projectId));
                      },
                    )
                  : FilledButton(
                      onPressed: ticketIds.isEmpty ? null : () => confirmLaunchRail(context, ref, projectId, index),
                      child: const Text('Launch'),
                    ),
            ]),
            const SizedBox(height: 10),
            if (ticketIds.isEmpty)
              const Text('No specs assigned — add one from Specs → Move to Rail', style: TextStyle(fontSize: 12, color: AppColors.textMuted))
            else
              Wrap(spacing: 6, runSpacing: 6, children: [for (final id in ticketIds) _SpecChip(id: id)]),
          ]),
        ),
      ),
    );
  }

  void _openDetail(BuildContext context, WidgetRef ref, List<int> ticketIds, Map<int, Ticket> ticketById, String mode, String status, bool running) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      builder: (ctx) => _RailDetailSheet(projectId: projectId, railIndex: index),
    );
  }
}

/// Live rail detail: assigned specs (tap → spec detail, remove with the ✕),
/// plus launch/stop. Watches railsProvider so removals update instantly.
class _RailDetailSheet extends ConsumerWidget {
  final String projectId;
  final int railIndex;
  const _RailDetailSheet({required this.projectId, required this.railIndex});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final railsAsync = ref.watch(railsProvider(projectId));
    final tickets = ref.watch(ticketsProvider(projectId)).maybeWhen(data: (l) => l, orElse: () => const <Ticket>[]);
    final ticketById = {for (final t in tickets) t.id: t};
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.9,
      builder: (ctx, scroll) => railsAsync.maybeWhen(
        data: (list) {
          if (railIndex >= list.length) {
            return const Padding(padding: EdgeInsets.all(24), child: Text('This rail no longer exists.'));
          }
          final rail = list[railIndex];
          final status = (rail['status'] ?? rail['state'] ?? 'idle').toString();
          final running = status == 'running' || rail['jobId'] != null;
          final mode = (rail['mode'] ?? 'implement').toString();
          final engine = rail['aiEngine'] as String?;
          final jobId = rail['jobId'] as String?;
          Future<void> rename() async {
            if (demoGuard(ctx, ref)) return;
            final current = (rail['name'] as String?)?.trim() ?? '';
            final controller = TextEditingController(text: current);
            final picked = await showDialog<String>(
              context: ctx,
              builder: (dctx) => AlertDialog(
                backgroundColor: AppColors.surface,
                title: const Text('Rename rail'),
                content: TextField(
                  controller: controller,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(hintText: 'e.g. Backend, Bugfixes…', helperText: 'Leave empty to reset to the default name'),
                  onSubmitted: (v) => Navigator.pop(dctx, v),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(dctx), child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(dctx, controller.text), child: const Text('Save')),
                ],
              ),
            );
            if (picked == null) return;
            await ref.read(repoProvider)?.setRailName(projectId, railIndex, picked.trim().isEmpty ? null : picked.trim());
            ref.invalidate(railsProvider(projectId));
          }
          final providers = ref.watch(projectProvidersProvider(projectId)).maybeWhen(data: (l) => l, orElse: () => const <String>[]);
          final ticketIds = ((rail['ticketIds'] ?? const []) as List).map((e) => (e as num).toInt()).toList();
          Future<void> remove(int id) async {
            if (demoGuard(ctx, ref)) return;
            await ref.read(repoProvider)?.setRailTickets(projectId, railIndex, ticketIds.where((x) => x != id).toList());
            ref.invalidate(railsProvider(projectId));
            if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('Removed #$id from ${railLabel(rail, railIndex)}')));
          }
          Future<void> changeEngine() async {
            if (demoGuard(ctx, ref)) return;
            final picked = await showModalBottomSheet<String>(
              context: ctx,
              backgroundColor: AppColors.surface,
              builder: (bctx) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Padding(padding: EdgeInsets.all(16), child: Text('AI engine for this rail', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                  ListTile(title: const Text('Project default'), trailing: engine == null ? const Icon(Icons.check, color: AppColors.primary) : null, onTap: () => Navigator.pop(bctx, '__default__')),
                  for (final p in providers)
                    ListTile(title: Text(p == 'claude' ? 'Claude' : (p == 'codex' ? 'Codex' : p)), trailing: engine == p ? const Icon(Icons.check, color: AppColors.primary) : null, onTap: () => Navigator.pop(bctx, p)),
                ]),
              ),
            );
            if (picked == null) return;
            await ref.read(repoProvider)?.setRailEngine(projectId, railIndex, picked == '__default__' ? null : picked);
            ref.invalidate(railsProvider(projectId));
          }
          return Padding(
            padding: const EdgeInsets.all(20),
            child: ListView(controller: scroll, children: [
              Row(children: [
                Expanded(child: Text(railLabel(rail, railIndex), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                IconButton(
                  tooltip: 'Rename rail',
                  icon: const Icon(Icons.edit_outlined, size: 20, color: AppColors.textMuted),
                  onPressed: rename,
                ),
              ]),
              const SizedBox(height: 4),
              Text('Mode: $mode${running ? ' · $status' : ''}', style: const TextStyle(color: AppColors.textMuted)),
              const SizedBox(height: 12),
              Row(children: [
                const Icon(Icons.smart_toy_outlined, size: 16, color: AppColors.primary),
                const SizedBox(width: 6),
                const Text('Engine: ', style: TextStyle(color: AppColors.textMuted)),
                Text(engine == null ? 'project default' : (engine == 'claude' ? 'Claude' : (engine == 'codex' ? 'Codex' : engine)), style: const TextStyle(fontWeight: FontWeight.w600)),
                const Spacer(),
                if (providers.length > 1 && !running)
                  TextButton.icon(icon: const Icon(Icons.edit, size: 15), label: const Text('Change'), onPressed: changeEngine),
              ]),
              const Divider(height: 28),
              Text('ASSIGNED SPECS (${ticketIds.length})', style: const TextStyle(fontSize: 11, letterSpacing: 1, color: AppColors.textMuted)),
              const SizedBox(height: 6),
              if (ticketIds.isEmpty)
                const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No specs on this rail yet. Open a spec → Move to Rail.', style: TextStyle(color: AppColors.textMuted)))
              else
                for (final id in ticketIds)
                  Row(children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: ticketById[id] == null
                            ? null
                            : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SpecDetailScreen(projectId: projectId, ticket: ticketById[id]!))),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(children: [
                            _SpecChip(id: id),
                            const SizedBox(width: 8),
                            Expanded(child: Text(ticketById[id]?.title ?? 'spec #$id', maxLines: 2, overflow: TextOverflow.ellipsis)),
                            if (ticketById[id] != null) const Icon(Icons.chevron_right, size: 18, color: AppColors.textMuted),
                          ]),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove from rail',
                      icon: const Icon(Icons.remove_circle_outline, size: 20, color: AppColors.textMuted),
                      onPressed: running ? null : () => remove(id),
                    ),
                  ]),
              const SizedBox(height: 20),
              if (!running)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.play_arrow),
                    onPressed: ticketIds.isEmpty ? null : () { Navigator.pop(ctx); confirmLaunchRail(context, ref, projectId, railIndex); },
                    label: const Text('Launch rail'),
                  ),
                )
              else ...[
                if (jobId != null)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.article_outlined),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => JobDetailScreen(projectId: projectId, jobId: jobId)),
                      ),
                      label: const Text('View running job log'),
                    ),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger, side: const BorderSide(color: AppColors.danger)),
                    icon: const Icon(Icons.stop),
                    onPressed: () async {
                      if (demoGuard(ctx, ref)) return;
                      Navigator.pop(ctx);
                      await ref.read(repoProvider)?.stopRail(projectId, railIndex);
                      ref.invalidate(railsProvider(projectId));
                    },
                    label: const Text('Cancel'),
                  ),
                ),
              ],
            ]),
          );
        },
        orElse: () => const Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

/// Pick a launch mode and launch a rail. Shared by the rail card + detail sheet.
Future<void> confirmLaunchRail(BuildContext context, WidgetRef ref, String projectId, int railIndex) async {
  if (demoGuard(context, ref)) return;
  final mode = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppColors.surface,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(padding: EdgeInsets.all(16), child: Text('Launch mode', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
        // Values must match the desktop's VALID_MODES exactly ('batch' alone 400s).
        for (final (value, label) in const [('implement', 'implement'), ('batch-implement', 'batch'), ('ultracode', 'ultracode')])
          ListTile(
            title: Text(label),
            subtitle: value == 'ultracode' ? const Text('Higher cost — runs the deep multi-agent pipeline', style: TextStyle(fontSize: 12, color: AppColors.warning)) : null,
            onTap: () => Navigator.pop(ctx, value),
          ),
      ]),
    ),
  );
  if (mode == null) return;
  // Ultracode is the one mode with a single per-launch model (haiku/sonnet/opus).
  String? model;
  if (mode == 'ultracode' && context.mounted) {
    model = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('Ultracode model', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          for (final m in const ['haiku', 'sonnet', 'opus'])
            ListTile(title: Text(m), onTap: () => Navigator.pop(ctx, m)),
        ]),
      ),
    );
    if (model == null) return; // cancelled the model pick
  }
  final result = await ref.read(repoProvider)?.launchRail(projectId, railIndex, mode: mode, model: model);
  final ok = result?.ok ?? false;
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? 'Rail launched ($mode${model != null ? ' · $model' : ''})'
          : 'Launch failed: ${result?.error ?? 'no connection'}'),
    ));
  }
  ref.invalidate(railsProvider(projectId));
  ref.invalidate(queueProvider(projectId));
}

class _SpecChip extends StatelessWidget {
  final int id;
  const _SpecChip({required this.id});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
        ),
        child: Text('#$id', style: const TextStyle(color: AppColors.primary, fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

class _Header extends StatelessWidget {
  final String label;
  const _Header(this.label);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
        child: Text(label.toUpperCase(), style: const TextStyle(color: AppColors.textMuted, fontSize: 12, letterSpacing: 1, fontWeight: FontWeight.w700)),
      );
}
