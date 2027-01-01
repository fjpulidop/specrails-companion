import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/notice_address.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart' show personTasksOf;
import '../../data/cloud/cloud_providers.dart' show DataSource, sourceProvider;
import '../../data/intent_providers.dart' show toIntent;
import '../../data/mission_providers.dart';
import '../../data/schedule_providers.dart';
import '../../data/spec_providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../board/specs_zone.dart' show SpecBodyView, trashSpec;
import '../cloud/order_status.dart' show specItem;
import '../inbox/what_waits_in_view.dart';
import '../project/project_live.dart';
import '../schedule/schedule_form.dart';
import '../schedule/schedule_screen.dart';
import 'intent_card.dart';
import 'intent_card_parts.dart' show FromTheTop;
import 'intent_gesture.dart';
import 'spec_build_gesture.dart';
import 'spec_dock.dart';
import 'spec_merge.dart';
import '../../widgets/action_dock.dart';
import 'spec_panel.dart';
import 'spec_ui.dart' show OutOfReach, SpecLine;

/// One Spec as its own screen: opened from the pill of its mission, from a
/// card of the board or from a row of the rails list.
class SpecScreen extends ConsumerStatefulWidget {
  final String projectId;
  final int specId;

  /// The mission it was opened from, when it was opened from one.
  final String? missionId;
  final ValueChanged<String>? onOpenMission;

  /// Its card, when it was opened from the board: a card from before Specs
  /// had criteria keeps its original text, and can go to the trash.
  final Ticket? ticket;
  const SpecScreen({super.key, required this.projectId, required this.specId, this.missionId, this.onOpenMission, this.ticket});

  @override
  ConsumerState<SpecScreen> createState() => _SpecScreenState();
}

class _SpecScreenState extends ConsumerState<SpecScreen> {
  final dock = DockController();
  final _card = GlobalKey<IntentCardState>();

  /// The dock that is over the list, and how high it has been: the end of the list is read above it.
  final _overlay = GlobalKey();
  var _overlayHeight = 0.0;

  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final height = _overlay.currentContext?.size?.height ?? 0;
    if (mounted && height > _overlayHeight) setState(() => _overlayHeight = height);
  });

  @override
  void dispose() {
    dock.dispose();
    super.dispose();
  }

  ValueChanged<String>? get _open => widget.onOpenMission == null
      ? null
      : (String id) {
          Navigator.of(context).pop();
          widget.onOpenMission!(id);
        };

  @override
  Widget build(BuildContext context) => AgreeHost(to: toIntent((pid: widget.projectId, id: widget.specId)), card: _card, onOpenMission: _open, isInMission: widget.missionId != null, child: _screen(context));

  Widget _screen(BuildContext context) {
    final projectId = widget.projectId, specId = widget.specId, missionId = widget.missionId, open = _open;
    final c = context.colors;
    final card = widget.ticket;
    final summaries = ref.watch(specSummariesProvider(projectId)).value, recorded = summaries?.containsKey(specId) ?? true;
    final standing = ref.watch(specStandingProvider((pid: projectId, id: specId))).value;
    final isIntent = (standing?.record.state ?? summaries?[specId]?.state) == 'intent';
    final to = (pid: projectId, id: specId);
    // By itself at an hour: what has one says which, and what waits to be launched can be given one. Through the cloud its computer would be
    // asked each time that a Spec is opened: there it is seen where the whole night is.
    final hour = ref.watch(schedulesProvider) && ref.watch(sourceProvider) != DataSource.cloud ? ref.watch(scheduleProvider).value?.listOf(projectId, specId) : null;
    final canWait = ref.watch(schedulesProvider) && standing != null && standing.elsewhere == null && (standing.record.state == 'saved' || standing.standing == 'stopped');
    final asks = standing != null && isAskedAtTheFoot(ref, to, standing);
    final target = asks || standing == null || personTasksOf(standing, ref.watch(orderAboutProvider(specItem(projectId, specId))).value).any((task) => task.kind == 'amendment')
        ? null
        : mergeTargetOf(standing, ref.watch(specChainsProvider(projectId)).value ?? const []);
    final overlay = target != null && !standing!.pendingDelivery;
    // An Intent they can agree to has its gesture there, and everything else about it on its card.
    final agrees = standing != null && isIntentCard(ref, standing) && standing.summary.intent != null && standing.elsewhere == null && ref.watch(canSpecProvider('agree'));
    final builds = standing != null && isBuiltFromHere(context, ref, to, standing), foot = asks || builds || agrees && !isBeingLookedAt(standing);
    final Widget actions = asks
        ? SpecAskGesture(to: to, standing: standing)
        : agrees
        ? IntentGesture(to: to)
        : SpecDock(
            projectId: projectId,
            specId: specId,
            controller: dock,
            ticket: card,
            missionId: missionId,
            onStarted: open,
            target: target,
            builds: builds,
          );
    if (overlay) _measure();
    return Scaffold(
      // Its texts are written in sheets of their own: the keyboard moves nothing here.
      resizeToAvoidBottomInset: !foot,
      // There nothing that is said at the foot of the screen covers it.
      bottomNavigationBar: foot ? actions : null,
      appBar: AppNavBar(
        floating: true,
        title: Text('${isIntent ? 'Intent' : 'Spec'} #$specId'),
        actions: [
          if (hour == null && canWait)
            IconButton(
              key: const ValueKey('spec-schedule'),
              icon: Icon(isApple(context) ? CupertinoIcons.calendar : Icons.event_outlined),
              tooltip: context.tr('Schedule'),
              onPressed: () async {
                if (await openScheduleForm(context, ScheduleForm.add(about: (projectId: projectId, specId: specId))) && context.mounted) {
                  ref.invalidate(scheduleProvider);
                  refreshSpecs(ref, projectId);
                }
              },
            ),
          if (card != null && ref.watch(offersProvider((tool: 'specrails_specs', action: 'delete'))))
            IconButton(
              key: const ValueKey('spec-trash'),
              icon: Icon(Icons.delete_outline, color: c.danger),
              tooltip: context.tr('Delete Spec'),
              onPressed: () async {
                if (demoGuard(context, ref)) return;
                final navigator = Navigator.of(context);
                if (await trashSpec(context, ref, projectId, card)) navigator.pop();
              },
            ),
        ],
      ),
      body: SaysWhatWaits.own(NoticeAddress(NoticePlace.spec, project: projectId, id: '$specId'), child: Stack(
        children: [
          Column(
            children: [
              const OutOfReach(),
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: dock.onScroll,
                  child: ReadableWidth(
                    child: ListView(
                      key: const ValueKey('spec-screen'),
                      padding: EdgeInsets.only(top: 12, bottom: 32 + (overlay ? _overlayHeight : 0)),
                      children: [
                        if (hour != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                            child: SpecLine(
                              key: const ValueKey('spec-hour'),
                              icon: isApple(context) ? CupertinoIcons.calendar : Icons.event_outlined,
                              color: c.info,
                              text: hour.title,
                              onTap: () => pushScreen(context, (_) => ScheduleScreen(onOpenMission: (_, _, mission) => open?.call(mission))),
                            ),
                          ),
                        FromTheTop(of: isIntent, child: SpecPanel(projectId: projectId, specId: specId, missionId: missionId, actionsDocked: true, card: _card, onOpenMission: open)),
                        if (card != null && !recorded)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Theme(
                              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                              child: ExpansionTile(
                                key: const ValueKey('spec-original-text'),
                                title: Text(context.tr('The card’s original text'), style: TextStyle(fontSize: 14, color: c.textMuted)),
                                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                children: [SpecBodyView(projectId: projectId, ticket: card, softLineBreak: true)],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (!overlay && !foot) actions,
            ],
          ),
          if (overlay) ...[
            // What is read goes under the dock, and does not come out below it.
            Positioned(left: 0, right: 0, bottom: 0, height: ActionDock.below(context) + ActionDock.pillHeight / 2, child: IgnorePointer(child: ColoredBox(color: c.background))),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) {
                  _measure();
                  return true;
                },
                child: SizeChangedLayoutNotifier(key: _overlay, child: actions),
              ),
            ),
          ],
        ],
      )),
    );
  }
}

/// Opens a Spec as its own screen. It may be with nothing else of its project open.
Future<void> openSpecScreen(
  BuildContext context, {
  required String projectId,
  required int specId,
  String? missionId,
  ValueChanged<String>? onOpenMission,
  Ticket? ticket,
}) => pushScreen(
  context,
  (_) => ProjectLive(projectId: projectId, child: SpecScreen(projectId: projectId, specId: specId, missionId: missionId, onOpenMission: onOpenMission, ticket: ticket)),
);
