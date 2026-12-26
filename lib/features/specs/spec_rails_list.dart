import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../missions/status_pills.dart' show LiveDot;
import 'spec_chain.dart';
import 'spec_panel.dart' show specRefreshEvery;
import 'spec_state_pill.dart';
import 'spec_ui.dart' show WorkedTime;
import 'spec_words.dart';

/// The rails of a project: one row per Spec the agent builds with nobody
/// present, with how it stands, what it has worked and spent, and the last
/// thing the supervisor did. A tap opens the Spec. A Spec of a chain shown
/// above is said in its chain's row, once, and not again here.
///
/// It owns no scrolling: the board's pane hosts it.
class SpecRailsList extends ConsumerStatefulWidget {
  final String projectId;
  final ValueChanged<RailRow> onOpen;

  /// Opens the mission of a Spec, from the Spec screen a chain's row opens.
  final ValueChanged<String>? onOpenMission;
  const SpecRailsList({super.key, required this.projectId, required this.onOpen, this.onOpenMission});

  @override
  ConsumerState<SpecRailsList> createState() => _SpecRailsListState();
}

class _SpecRailsListState extends ConsumerState<SpecRailsList> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Time and spend move without Desktop saying so: read again while a rail does.
    _timer = Timer.periodic(specRefreshEvery, (_) {
      final rails = ref.read(specRailsProvider(widget.projectId)).value;
      if (mounted && rails != null && rails.rails.any((r) => r.moving)) ref.invalidate(specRailsProvider(widget.projectId));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final async = ref.watch(specRailsProvider(widget.projectId));
    final rails = async.value;
    if (rails == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 60),
        child: async.hasError ? EmptyState(icon: Icons.cloud_off, message: context.tr('Could not load.')) : const Center(child: CircularProgressIndicator()),
      );
    }
    // The chains of the project come first: one is launched from here, and says which of its Specs is on a rail now.
    final shown = shownChains(ref.watch(specChainsProvider(widget.projectId)).value ?? const <SpecChain>[]);
    // Each Spec once: a rail of a chain shown above is said in its chain's row, with what its own row said.
    final inChains = {for (final chain in shown) for (final member in chain.members) member.id};
    final alone = [for (final rail in rails.rails) if (!inChains.contains(rail.id)) rail];
    final chains = SpecChainsSection(projectId: widget.projectId, onOpenMission: widget.onOpenMission, rails: {for (final rail in rails.rails) rail.id: rail});
    if (rails.rails.isEmpty && shown.isNotEmpty) return chains;
    if (rails.rails.isEmpty) {
      return Padding(
        key: const ValueKey('spec-rails-empty'),
        padding: const EdgeInsets.fromLTRB(28, 80, 28, 24),
        child: Column(children: [
          Icon(Icons.alt_route, size: 40, color: c.textMuted),
          const SizedBox(height: 12),
          Text(context.tr('No rails yet'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.textPrimary)),
          const SizedBox(height: 6),
          Text(context.tr('A saved Spec launched on a rail shows here while the agent builds it alone, with what it has worked and spent.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted)),
        ]),
      );
    }
    return Column(
      key: const ValueKey('spec-rails'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        chains,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Text(
            rails.capacity == null
                ? countWords(context, rails.rails.length, '{count} rail · {working} working', '{count} rails · {working} working', {'working': rails.working})
                : countWords(context, rails.rails.length, '{count} rail · {working} working of {capacity} places', '{count} rails · {working} working of {capacity} places', {'working': rails.working, 'capacity': rails.capacity!}),
            style: TextStyle(fontSize: 13, color: c.textMuted),
          ),
        ),
        for (final rail in alone) _RailTile(rail: rail, onTap: () => widget.onOpen(rail)),
      ],
    );
  }
}

class _RailTile extends StatelessWidget {
  final RailRow rail;
  final VoidCallback onTap;
  const _RailTile({required this.rail, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = rail.standing == 'stopped' ? 'stopped' : rail.standing == 'delivered' ? 'delivered' : 'building';
    final working = rail.standing == 'working' || rail.standing == 'delivering';
    return Card(
      key: ValueKey('spec-rail-${rail.id}'),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Pressable(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (working) Padding(padding: const EdgeInsets.only(top: 4, right: 8), child: LiveDot(color: c.info)),
              Expanded(child: Text('#${rail.id} · ${rail.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: c.textPrimary))),
              const SizedBox(width: 8),
              SpecStatePill(state: state, mode: 'alone', stop: rail.stop, standing: rail.standing == 'stopped' ? null : rail.standing),
            ]),
            const SizedBox(height: 8),
            if (rail.elsewhere case final where?)
              Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(whereWords(context, where), key: ValueKey('spec-rail-elsewhere-${rail.id}'), style: TextStyle(fontSize: 13, height: 1.35, color: c.info))),
            WorkedTime(
              ms: rail.wholeWorkedMs,
              isGoing: rail.isGoing && rail.elsewhere == null,
              builder: (context, ms) => Text(railFactsText(context, rail, worked: ms), style: TextStyle(fontSize: 13, color: c.textMuted)),
            ),
            const SizedBox(height: 4),
            Text(railLastText(context, rail), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted)),
          ]),
        ),
      ),
    );
  }
}
