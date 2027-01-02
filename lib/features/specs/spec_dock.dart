import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart';
import '../../data/mission_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/action_dock.dart';
import '../../widgets/common.dart';
import '../board/spec_status_control.dart';
import '../cloud/order_status.dart';
import '../missions/mission_attachments.dart';
import 'intent_acts.dart' show editIntentText;
import 'spec_merge.dart';
import 'spec_build_gesture.dart';
import 'spec_pill.dart';
import 'spec_tasks.dart';
import 'spec_ui.dart';
import 'spec_words.dart';

class SpecDock extends ConsumerStatefulWidget {
  final String projectId;
  final int specId;
  final Ticket? ticket;
  final MergeTarget? target;
  final String? missionId;
  final ValueChanged<String>? onStarted;
  final DockController controller;

  /// It is saved and nothing of it waits for them: what there is to do is to build it.
  final bool builds;
  const SpecDock({
    super.key,
    required this.projectId,
    required this.specId,
    required this.controller,
    this.ticket,
    this.target,
    this.missionId,
    this.onStarted,
    this.builds = false,
  });

  @override
  ConsumerState<SpecDock> createState() => _SpecDockState();
}

class _SpecDockState extends ConsumerState<SpecDock> {
  bool busy = false;
  String get pid => widget.projectId;
  int get id => widget.specId;
  bool allowed(String action) => action == 'edit'
      ? ref.read(specRepositoryProvider) != null && ref.read(canSpecProvider('edit')) && ref.read(specStandingProvider((pid: pid, id: id))).value?.record.state == 'intent'
      : ref.read(mobileCapabilitiesProvider).value?.canMcp('specrails_specs', action) == true;

  static bool _isFirstRead(AsyncValue<Object?> read) => read.isLoading && !read.hasValue && !read.hasError;

  void _reread() {
    if (!mounted) return;
    ref.invalidate(ticketsProvider(pid));
    refreshSpecs(ref, pid);
  }

  Future<void> _act(String action, String title) async {
    if (busy || !allowed(action) || demoGuard(context, ref)) return;
    setState(() => busy = true);
    try {
      if (action == 'attach') {
        final file = await pickAttachmentFile(context);
        if (!mounted || file == null || !allowed(action)) return;
        final result = await uploadAttachment(context, ref, file, tool: 'specrails_specs', target: {'project': pid, 'ref': '$id'});
        if (result == null || !mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.name)));
        _reread();
      } else if (action == 'edit') {
        return await editIntentText(context, ref, (pid: pid, id: id), field: 'title', title: context.tr('Title'), current: title, minLines: 1);
      } else {
        final repo = ref.read(repoProvider), failed = context.tr('Update failed');
        await askSpecText(
          context,
          title: context.tr('Title'),
          initial: title,
          action: context.tr('Save'),
          minLines: 1,
          most: mostTitle,
          send: (next) async {
            if (next != title && await repo?.patchTicket(pid, id, title: next) != true) return failed;
            _reread();
            return null;
          },
        );
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: AppText('Update failed')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(specStandingProvider((pid: pid, id: id))), s = read.value;
    final record = s?.record;
    // Until it has been read, and the chains it may be in, what there is to do with it may be something else.
    final settling = _isFirstRead(read) || record?.state == 'delivered' && _isFirstRead(ref.watch(specChainsProvider(pid)));
    final item = specItem(pid, id), told = ordersToTell(ref, item);
    final task = s == null ? null : footTasksOf(s, ref.watch(orderAboutProvider(item)).value).firstOrNull;
    final c = context.colors;
    final target = widget.target;
    final caps = ref.watch(mobileCapabilitiesProvider).value;
    final update = caps?.canMcp('specrails_specs', 'update') == true;
    final attach = caps?.canMcp('specrails_specs', 'attach') == true;
    final ticket = update ? ref.watch(ticketsProvider(pid)).value?.where((t) => t.id == id).firstOrNull ?? widget.ticket : widget.ticket;
    final intent = record?.state == 'intent';
    final title = intent ? record!.title : ticket?.title ?? record?.title ?? '';
    final legacy = record == null && ref.watch(specRepositoryProvider) == null;
    final stopped = record?.state == 'stopped' && (task == null || task.kind == 'stopped');
    final running = record?.state == 'building' && task == null;
    // Nothing is asked and nothing goes on: what is left to do says its name.
    final isQuiet = record != null && task == null && !stopped && !running && told.isEmpty && !widget.builds;
    // Its name is there when there is nothing else to press.
    List<Widget> actionsOf({required bool isNamed}) => [
      // What was agreed to keeps its title: Desktop refuses another one for its card, or puts it back.
      if ((intent ? s!.elsewhere == null && ref.watch(canSpecProvider('edit')) : legacy && update && title.isNotEmpty) && !holdsRedaction(title))
        IconButton(
          key: const ValueKey('dock-edit'),
          tooltip: context.tr('Edit'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: busy ? null : () => _act(intent ? 'edit' : 'update', title),
        ),
      if (attach && isNamed)
        TextButton.icon(
          key: const ValueKey('dock-attach'),
          onPressed: busy ? null : () => _act('attach', title),
          icon: const Icon(Icons.attach_file),
          label: const AppText('Attach a photo or file'),
        )
      else if (attach)
        IconButton(
          key: const ValueKey('dock-attach'),
          tooltip: context.tr('Attach a photo or file'),
          icon: const Icon(Icons.attach_file),
          onPressed: busy ? null : () => _act('attach', title),
        ),
      if (update && legacy && ticket != null) SpecStatusControl(projectId: pid, ticketId: id, status: ticket.status),
    ];
    final actions = actionsOf(isNamed: isQuiet && !intent);
    final tools = Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: actions);
    if (target != null) {
      return SpecMergeRow(
        key: ValueKey('spec-merge-dock-${target.chainId ?? target.specId}'),
        projectId: pid,
        specId: target.specId,
        chainId: target.chainId,
        chainName: target.chainName,
        refreshKey: target.refreshKey,
        pending: s != null && s.pendingDelivery ? s : null,
        delivering: s?.delivering ?? false,
        settling: settling,
        controller: widget.controller,
        tools: actions.isEmpty ? null : Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: actionsOf(isNamed: false)),
        toolsAlone: actions.isEmpty ? null : tools,
      );
    }
    if (widget.builds && s != null) return SpecBuildGesture(to: (pid: pid, id: id), standing: s, missionId: widget.missionId, onOpenMission: widget.onStarted, before: [if (told.isNotEmpty) OrderRows(item)], tools: actions);
    // What is over takes nothing more, and its own page says how it ended.
    if (isQuiet && specIsOver(record.state)) return const SizedBox.shrink();
    final paused = running && isPaused(s?.standing);
    final stop = record?.stop;
    final reason = stop == null ? '' : stopDetail(context, stop);
    final last = s?.log.lastOrNull, usage = s?.usage;
    // The step it is on says more than the last thing its supervisor did, unless it is paused; of another computer nobody sees it from here.
    final step = s?.at != null || s?.standing?.startsWith('paused') == true ? null : usage?.step;
    final activity = step != null ? stepWords(context, step) : last == null ? null : logLineText(context, last);
    // What was left empty in what was delivered is asked on the page, right above.
    final label = s == null ? context.tr(specStatuses[ticket?.status] ?? 'Title') : specPillWords(context, s.summary, s, asks: task != null || s.record.state != 'delivered').headline;
    final summary = [
      '#$id',
      label,
      if (stopped && reason.isNotEmpty) reason,
      if (running) ?activity,
    ].join(' · ');
    String metrics(int worked) => [
      if (usage?.wholeWorkedMs != null) workedWords(worked),
      if (usage?.wholeSpentUsd case final cost?) formatUsd(context, cost),
    ].join(' · ');
    if (actions.isEmpty && task == null && !running && !stopped && told.isEmpty) return const SizedBox.shrink();
    return ActionDock(
      controller: widget.controller,
      looking: settling,
      summary: running || (stopped && task != null) ? '#$id · $label' : summary,
      compactSummary: summary,
      icon: stopped
          ? Icons.error_outline
          : task != null
          ? Icons.question_answer_outlined
          : paused
          ? Icons.pause_circle_outline
          : running
          ? Icons.bolt
          : Icons.description_outlined,
      tone: stopped
          ? c.danger
          : task != null || paused
          ? c.warning
          : running
          ? c.success
          : c.primary,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // First what became of what was asked: the rest may not fit here at once.
          if (told.isNotEmpty) OrderRows(item),
          if (task != null)
            SpecTasks(
              docked: true,
              projectId: pid,
              standing: s!,
              missionId: widget.missionId,
              onStarted: (mission) {
                if (mission != widget.missionId) widget.onStarted?.call(mission);
              },
              onLive: widget.onStarted,
            )
          else if (running)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(activity ?? title, maxLines: 3, overflow: TextOverflow.ellipsis),
                      if (metrics(0).isNotEmpty)
                        WorkedTime(ms: usage?.wholeWorkedMs ?? 0, isGoing: usage?.isGoing == true && s?.at == null, builder: (context, ms) => Text(metrics(ms), style: TextStyle(color: c.textMuted))),
                    ],
                  ),
                ),
                if (actions.isNotEmpty) tools,
              ],
            )
          else if (title.isNotEmpty && !isQuiet)
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (actions.isNotEmpty && !running) tools,
        ],
      ),
    );
  }
}
