import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/notice_address.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart' show personTasksOf;
import '../../data/mission_providers.dart';
import '../../data/spec_providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../board/specs_zone.dart' show SpecBodyView, trashSpec;
import '../cloud/order_status.dart' show specItem;
import '../inbox/what_waits_in_view.dart';
import '../project/project_live.dart';
import 'spec_dock.dart';
import 'spec_merge.dart';
import '../../widgets/action_dock.dart';
import 'spec_panel.dart';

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

  @override
  void dispose() {
    dock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final projectId = widget.projectId, specId = widget.specId, missionId = widget.missionId;
    final open = widget.onOpenMission == null
        ? null
        : (String id) {
            Navigator.of(context).pop();
            widget.onOpenMission!(id);
          };
    final c = context.colors;
    final card = widget.ticket;
    final recorded = ref.watch(specSummariesProvider(projectId)).value?.containsKey(specId) ?? true;
    final standing = ref.watch(specStandingProvider((pid: projectId, id: specId))).value;
    final target = standing == null || personTasksOf(standing, ref.watch(orderAboutProvider(specItem(projectId, specId))).value).any((task) => task.kind == 'amendment')
        ? null
        : mergeTargetOf(standing, ref.watch(specChainsProvider(projectId)).value ?? const []);
    final overlay = target != null && !standing!.pendingDelivery;
    final actions = SpecDock(
      projectId: projectId,
      specId: specId,
      controller: dock,
      ticket: card,
      missionId: missionId,
      onStarted: open,
      target: target,
    );
    return Scaffold(
      appBar: AppNavBar(
        floating: true,
        title: Text('Spec #$specId'),
        actions: [
          if (card != null && ref.watch(offersProvider((tool: 'specrails_specs', action: 'delete'))))
            IconButton(
              key: const ValueKey('spec-trash'),
              icon: Icon(Icons.delete_outline, color: c.danger),
              tooltip: context.tr('Delete spec'),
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
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: dock.onScroll,
                  child: ReadableWidth(
                    child: ListView(
                      key: const ValueKey('spec-screen'),
                      padding: EdgeInsets.only(top: 12, bottom: 32 + (overlay ? mergeDockHeight : 0)),
                      children: [
                        SpecPanel(projectId: projectId, specId: specId, missionId: missionId, actionsDocked: true, onOpenMission: open),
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
              if (!overlay) actions,
            ],
          ),
          if (overlay) Positioned(left: 0, right: 0, bottom: 0, child: actions),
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
