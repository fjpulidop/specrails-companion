import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../board/specs_zone.dart' show SpecBodyView, trashSpec;
import 'spec_merge.dart';
import 'spec_panel.dart';

/// One Spec as its own screen: opened from the pill of its mission, from a
/// card of the board or from a row of the rails list.
class SpecScreen extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final card = ticket;
    final recorded = ref.watch(specSummariesProvider(projectId)).value?.containsKey(specId) ?? true;
    return Scaffold(
      appBar: AppNavBar(
        floating: true,
        title: Text('Spec #$specId'),
        actions: [
          if (card != null)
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
      // The merge, once there is one, stays at the foot of the screen while the Spec scrolls above it.
      bottomNavigationBar: SpecMergeDock(projectId: projectId, specId: specId),
      body: ReadableWidth(
        child: ListView(
          key: const ValueKey('spec-screen'),
          padding: const EdgeInsets.only(top: 12, bottom: 32),
          children: [
            SpecPanel(
              projectId: projectId,
              specId: specId,
              missionId: missionId,
              mergeDocked: true,
              onOpenMission: onOpenMission == null
                  ? null
                  : (id) {
                      Navigator.of(context).pop();
                      onOpenMission!(id);
                    },
            ),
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
    );
  }
}

/// Opens a Spec as its own screen.
Future<void> openSpecScreen(BuildContext context, {required String projectId, required int specId, String? missionId, ValueChanged<String>? onOpenMission, Ticket? ticket}) =>
    pushScreen(context, (_) => SpecScreen(projectId: projectId, specId: specId, missionId: missionId, onOpenMission: onOpenMission, ticket: ticket));
