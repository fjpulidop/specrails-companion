import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../widgets/common.dart';
import 'add_spec_flow.dart';
import 'specs_zone.dart';
import '../../widgets/swipe_back_route.dart';

/// Phone SPECS surface: the reusable [SpecsZone] under a Scaffold with the
/// "Add spec" FAB. The tablet shell embeds [SpecsZone] directly (FAB lives in
/// the zone header there). Keeping the body in [SpecsZone] makes phone and
/// tablet share one source of truth with zero behaviour drift.
class BoardScreen extends ConsumerWidget {
  final String projectId;
  final String projectName;
  const BoardScreen({super.key, required this.projectId, required this.projectName});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SpecsZone(projectId: projectId),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          if (demoGuard(context, ref)) return;
          Navigator.of(context).push(AppPageRoute(
            builder: (_) => AddSpecFlow(projectId: projectId, projectName: projectName),
          ));
        },
        icon: const Icon(Icons.add),
        label: const AppText('Add spec'),
      ),
    );
  }
}
