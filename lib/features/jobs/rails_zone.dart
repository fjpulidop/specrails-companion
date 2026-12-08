import '../../data/desktop_repository.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../deliveries/decision_flow.dart';
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../board/spec_detail_screen.dart';
import 'job_detail_screen.dart';
import '../../widgets/swipe_back_route.dart';

/// Wraps a rail tile so it can become a drop target (tablet drag layer). Given
/// the rail index, the rail map, and the built tile; returns the wrapped widget.
typedef RailDropWrap = Widget Function(BuildContext context, int railIndex, Map<String, dynamic> rail, Widget child);

/// The RAILS surface body — the live list of rails with launch/stop/engine and
/// their assigned specs. Reused by the phone [JobsScreen] (inside a ListView +
/// "Execution history" button) and by the tablet shell's right zone (under a
/// zone header). Watches [railsProvider] so it stays live.
class RailsZone extends ConsumerWidget {
  final String projectId;

  /// Phone renders the inline "RAILS" header; the tablet zone supplies its own
  /// header and passes false.
  final bool showInlineHeader;

  /// P2 drag layer: wraps each rail tile as a DragTarget. Null = no drop.
  final RailDropWrap? railDropWrap;

  const RailsZone({
    super.key,
    required this.projectId,
    this.showInlineHeader = true,
    this.railDropWrap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rails = ref.watch(railsProvider(projectId));
    return rails.when(
      loading: () => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
      error: (_, _) => const SizedBox.shrink(),
      data: (list) {
        if (list.isEmpty) {
          return showInlineHeader
              ? const SizedBox.shrink()
              : const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: EmptyState(icon: Icons.play_circle_outline, message: 'No rails yet'),
                );
        }
        // Every rail with specs and nothing running, launched at once (each with its own settings).
        final ready = list.where((r) => '${r['status'] ?? r['state'] ?? 'idle'}' != 'running' && r['jobId'] == null && r['loopRunId'] == null && ((r['ticketIds'] as List?) ?? const []).isNotEmpty).length;
        final canLaunchAll = ready >= 2 && (ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_runs', 'launch_all') ?? false);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (showInlineHeader) const _RailsHeader('Rails'),
          for (var i = 0; i < list.length; i++) _wrapRail(context, i, list[i]),
          if (canLaunchAll)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('rails-launch-all'),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text(context.trf('Launch all {n} rails', {'n': ready})),
                  onPressed: () => _launchAll(context, ref),
                ),
              ),
            ),
        ]);
      },
    );
  }

  /// Desktop shows what it will cost first, then launches each ready rail.
  Future<void> _launchAll(BuildContext context, WidgetRef ref) async {
    final env = await runMcpOffer(
      context,
      ref,
      McpOffer(id: 'launch_all', label: context.tr('Launch all rails'), tool: 'specrails_runs', tier: 'ai-spawn', needsConfirm: true, args: {'action': 'launch_all', 'project': projectId}),
    );
    if (env != null && env.ok) ref.invalidate(railsProvider(projectId));
  }

  Widget _wrapRail(BuildContext context, int i, Map<String, dynamic> rail) {
    final tile = _RailTile(projectId: projectId, index: i, rail: rail);
    return railDropWrap == null ? tile : railDropWrap!(context, i, rail, tile);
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
    // rails-as-loops: a loop-backed rail is running with a loopRunId (no jobId).
    final running = status == 'running' || rail['jobId'] != null || rail['loopRunId'] != null;
    // Prefer the loop identity + the run's resolved provider over the stale
    // persisted `mode`/null engine when the rail is running a Loop.
    final label = (rail['loopName'] ?? rail['mode'] ?? 'implement').toString();
    final engine = (rail['loopProvider'] ?? rail['aiEngine'] ?? 'default').toString();
    final iteration = rail['iteration'];
    final iterationSuffix = (running && iteration is num) ? ' · iter ${iteration.toInt()}' : '';
    final ticketIds = ((rail['ticketIds'] ?? const []) as List).map((e) => (e as num).toInt()).toList();
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openDetail(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(railLabel(rail, index), style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('$label · $engine${running ? ' · ${context.tr(status)}$iterationSuffix' : ''}', style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
                ]),
              ),
              running
                  ? OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: context.colors.danger, side: BorderSide(color: context.colors.danger)),
                      icon: const Icon(Icons.stop, size: 18),
                      label: const AppText('Cancel'),
                      onPressed: () async {
                        if (demoGuard(context, ref)) return;
                        await ref.read(repoProvider)?.stopRail(projectId, index);
                        ref.invalidate(railsProvider(projectId));
                      },
                    )
                  : FilledButton(
                      onPressed: ticketIds.isEmpty ? null : () => confirmLaunchRail(context, ref, projectId, index),
                      child: const AppText('Launch'),
                    ),
            ]),
            const SizedBox(height: 10),
            if (ticketIds.isEmpty)
              AppText('No specs assigned — add one from Specs → Move to Rail', style: TextStyle(fontSize: 12, color: context.colors.textMuted))
            else
              Wrap(spacing: 6, runSpacing: 6, children: [for (final id in ticketIds) SpecChip(id: id)]),
          ]),
        ),
      ),
    );
  }

  void _openDetail(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: context.colors.surface,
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
            return const Padding(padding: EdgeInsets.all(24), child: AppText('This rail no longer exists.'));
          }
          final rail = list[railIndex];
          final status = (rail['status'] ?? rail['state'] ?? 'idle').toString();
          final loopRunId = rail['loopRunId'] as String?;
          final running = status == 'running' || rail['jobId'] != null || loopRunId != null;
          // Show the Loop name + the run's resolved provider when running a Loop;
          // fall back to the persisted mode / configured engine otherwise.
          final mode = (rail['loopName'] ?? rail['mode'] ?? 'implement').toString();
          final engine = (rail['loopProvider'] ?? rail['aiEngine']) as String?;
          final jobId = rail['jobId'] as String?;
          final iteration = rail['iteration'];
          Future<void> rename() async {
            if (demoGuard(ctx, ref)) return;
            final current = (rail['name'] as String?)?.trim() ?? '';
            final controller = TextEditingController(text: current);
            final picked = await showDialog<String>(
              context: ctx,
              builder: (dctx) => AlertDialog(
                backgroundColor: context.colors.surface,
                title: const AppText('Rename rail'),
                content: TextField(
                  controller: controller,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(hintText: context.tr('e.g. Backend, Bugfixes…'), helperText: context.tr('Leave empty to reset to the default name')),
                  onSubmitted: (v) => Navigator.pop(dctx, v),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(dctx), child: const AppText('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(dctx, controller.text), child: const AppText('Save')),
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
            if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(context.trf('Removed #{id} from {rail}', {'id': id, 'rail': railLabel(rail, railIndex)}))));
          }
          Future<void> changeEngine() async {
            if (demoGuard(ctx, ref)) return;
            final picked = await showModalBottomSheet<String>(
              context: ctx,
              backgroundColor: context.colors.surface,
              builder: (bctx) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Padding(padding: EdgeInsets.all(16), child: AppText('AI engine for this rail', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                  ListTile(title: const AppText('Project default'), trailing: engine == null ? Icon(Icons.check, color: context.colors.primary) : null, onTap: () => Navigator.pop(bctx, '__default__')),
                  for (final p in providers)
                    ListTile(title: Text(p == 'claude' ? 'Claude' : (p == 'codex' ? 'Codex' : p)), trailing: engine == p ? Icon(Icons.check, color: context.colors.primary) : null, onTap: () => Navigator.pop(bctx, p)),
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
                  tooltip: context.tr('Rename rail'),
                  icon: Icon(Icons.edit_outlined, size: 20, color: context.colors.textMuted),
                  onPressed: rename,
                ),
              ]),
              const SizedBox(height: 4),
              Text('${context.tr('Mode')}: $mode${running ? ' · ${context.tr(status)}' : ''}', style: TextStyle(color: context.colors.textMuted)),
              const SizedBox(height: 12),
              Row(children: [
                Icon(Icons.smart_toy_outlined, size: 16, color: context.colors.primary),
                const SizedBox(width: 6),
                Text('${context.tr('Engine')}: ', style: TextStyle(color: context.colors.textMuted)),
                Text(engine == null ? context.tr('project default') : (engine == 'claude' ? 'Claude' : (engine == 'codex' ? 'Codex' : engine)), style: const TextStyle(fontWeight: FontWeight.w600)),
                const Spacer(),
                if (providers.length > 1 && !running)
                  TextButton.icon(icon: const Icon(Icons.edit, size: 15), label: const AppText('Change'), onPressed: changeEngine),
              ]),
              const Divider(height: 28),
              Text('${context.tr('Assigned specs').toUpperCase()} (${ticketIds.length})', style: TextStyle(fontSize: 11, letterSpacing: 1, color: context.colors.textMuted)),
              const SizedBox(height: 6),
              if (ticketIds.isEmpty)
                Padding(padding: EdgeInsets.symmetric(vertical: 8), child: AppText('No specs on this rail yet. Open a spec → Move to Rail.', style: TextStyle(color: context.colors.textMuted)))
              else
                for (final id in ticketIds)
                  Row(children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: ticketById[id] == null
                            ? null
                            : () => Navigator.of(context).push(AppPageRoute(builder: (_) => SpecDetailScreen(projectId: projectId, ticket: ticketById[id]!))),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(children: [
                            SpecChip(id: id),
                            const SizedBox(width: 8),
                            Expanded(child: Text(ticketById[id]?.title ?? 'spec #$id', maxLines: 2, overflow: TextOverflow.ellipsis)),
                            if (ticketById[id] != null) Icon(Icons.chevron_right, size: 18, color: context.colors.textMuted),
                          ]),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: context.tr('Remove from rail'),
                      icon: Icon(Icons.remove_circle_outline, size: 20, color: context.colors.textMuted),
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
                    label: const AppText('Launch rail'),
                  ),
                )
              else ...[
                if (jobId != null)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.article_outlined),
                      onPressed: () => Navigator.of(context).push(
                        AppPageRoute(builder: (_) => JobDetailScreen(projectId: projectId, jobId: jobId)),
                      ),
                      label: const AppText('View running job log'),
                    ),
                  )
                // A loop run has no tailable job log — surface its live heartbeat
                // (iteration / current node) from the loop.run_progress stream.
                else if (loopRunId != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: context.colors.surface, borderRadius: BorderRadius.circular(10)),
                    child: Row(children: [
                      const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(
                        iteration is num ? context.trf('Loop running · iteration {n}', {'n': iteration.toInt()}) : context.tr('Loop running…'),
                        style: TextStyle(color: context.colors.textMuted),
                      )),
                    ]),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: context.colors.danger, side: BorderSide(color: context.colors.danger)),
                    icon: const Icon(Icons.stop),
                    onPressed: () async {
                      if (demoGuard(ctx, ref)) return;
                      Navigator.pop(ctx);
                      await ref.read(repoProvider)?.stopRail(projectId, railIndex);
                      ref.invalidate(railsProvider(projectId));
                    },
                    label: const AppText('Cancel'),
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

/// Built-in launch modes offered by the rail picker: `(mode, label, subtitle)`.
/// `label` is the product mode name (not translated); `subtitle` is a
/// translations.dart key rendered through [AppText].
/// Values must match Desktop's rails-router `VALID_MODES` (`implement` |
/// `loop`); anything else is answered with a 400. Implement is the only
/// built-in workflow: Batch was folded into it, and Freestyle (formerly
/// Ultracode) became a gallery loop. Desktop refuses a `freestyle` launch with
/// `400 builtin_loop_retired`; a gallery copy added on Desktop is listed below
/// with the other loops and launches by its `loopId`.
const kBuiltInRailLaunchModes = <(String, String, String)>[
  ('implement', 'Implement', 'Plan, implement, review and verify every spec on the rail'),
];

/// Pick a launch target (a built-in mode or a custom Loop) and launch a rail.
/// Shared by the rail card + detail sheet.
///
/// rails-as-loops: the built-in entries send a bare `mode` (works on every
/// desktop — a rails-as-loops desktop maps the factory loop back to that mode).
/// A custom published Loop sends `loopId` (an older desktop strips it and falls
/// back to `implement`, so the picker only lists custom loops when the desktop's
/// loop catalog endpoint returns them — graceful degrade to modes-only).
Future<void> confirmLaunchRail(BuildContext context, WidgetRef ref, String projectId, int railIndex) async {
  if (demoGuard(context, ref)) return;
  // Load the custom loop catalog up front (empty on a pre-loops desktop / no loops).
  // The catalog also lists the built-in (`factory:*`) loops, already offered
  // above as modes; only the person's own and gallery loops go in this list.
  final customLoops = [
    for (final loop in await ref.read(repoProvider)?.loops() ?? const <Map<String, dynamic>>[])
      if (!'${loop['id']}'.startsWith('factory:')) loop,
  ];
  // What runs like this one cost and took, from Desktop's history (MCP forecast).
  String? forecast;
  final caps = await ref.read(mobileCapabilitiesProvider.future).catchError((_) => null);
  if (caps != null && caps.canMcp('specrails_insights', 'forecast')) {
    final env = await ref.read(mcpClientProvider)?.call('specrails_insights', {'action': 'forecast', 'project': projectId, 'options': {'loopId': 'factory:implement'}});
    if (env != null && env.ok && env.summary.isNotEmpty) forecast = env.summary;
  }
  if (!context.mounted) return;
  // Picked value: a bare mode, or `loop:<id>` for a custom loop.
  final picked = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: context.colors.surface,
    builder: (ctx) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        const Padding(padding: EdgeInsets.all(16), child: AppText('Launch', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
        if (forecast != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(children: [
              Icon(Icons.insights_outlined, size: 16, color: ctx.colors.textMuted),
              const SizedBox(width: 6),
              Expanded(child: Text(forecast, key: const ValueKey('launch-forecast'), style: TextStyle(fontSize: 12, color: ctx.colors.textMuted))),
            ]),
          ),
        for (final (value, label, subtitle) in kBuiltInRailLaunchModes)
          ListTile(
            leading: const Icon(Icons.bolt_outlined, size: 20),
            title: Text(label),
            subtitle: AppText(subtitle, style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
            onTap: () => Navigator.pop(ctx, value),
          ),
        if (customLoops.isNotEmpty) ...[
          const Divider(),
          Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 4), child: Text(context.tr('Custom loops').toUpperCase(), style: TextStyle(fontSize: 11, letterSpacing: 1, color: context.colors.textMuted))),
          for (final loop in customLoops)
            ListTile(
              leading: Icon(Icons.all_inclusive, size: 20, color: context.colors.primary),
              title: Text((loop['name'] ?? context.tr('Loop')).toString()),
              onTap: () => Navigator.pop(ctx, 'loop:${loop['id']}'),
            ),
        ],
      ]),
    ),
  );
  if (picked == null) return;

  String mode = picked;
  String? loopId;
  if (picked.startsWith('loop:')) {
    loopId = picked.substring(5);
    mode = 'implement'; // the server routes by loopId; mode is just the legacy default
  }
  if (!context.mounted) return;
  // Desktop's launch preview (forecast, preflight) and the person's yes come
  // first; a refusal shows where it happened, with a way to try again.
  final env = await runMcpOffer(context, ref, railLaunchOffer(projectId, railIndex, label: context.tr('Launch rail'), mode: mode, loopId: loopId), quiet: true);
  if (env != null && env.ok && context.mounted) {
    final what = loopId != null ? 'loop' : mode;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${context.tr('Rail launched')} ($what)')));
  }
  ref.invalidate(railsProvider(projectId));
  ref.invalidate(queueProvider(projectId));
}

class SpecChip extends StatelessWidget {
  final int id;
  const SpecChip({super.key, required this.id});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: context.colors.primary.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.colors.primary.withValues(alpha: 0.4)),
        ),
        child: Text('#$id', style: TextStyle(color: context.colors.primary, fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

class _RailsHeader extends StatelessWidget {
  final String label;
  const _RailsHeader(this.label);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
        child: Text(context.tr(label).toUpperCase(), style: TextStyle(color: context.colors.textMuted, fontSize: 12, letterSpacing: 1, fontWeight: FontWeight.w700)),
      );
}
