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
import 'archived_rails.dart';
import 'spec_chain.dart';
import 'spec_panel.dart' show specRefreshEvery;
import 'spec_screen.dart' show openSpecScreen;
import 'spec_state_pill.dart';
import 'spec_ui.dart' show WorkedTime;
import 'spec_words.dart';

/// How many rails are active: each chain that is not over, and each Spec built
/// outside of them. Null until they are read.
int? activeRails(WidgetRef ref, String pid) {
  final rails = ref.watch(specRailsProvider(pid)).value, chains = shownChains(ref.watch(specChainsProvider(pid)).value ?? const <SpecChain>[]);
  final inChains = {for (final chain in chains) for (final member in chain.members) member.id};
  return rails == null ? null : chains.length + rails.rails.where((rail) => !inChains.contains(rail.id)).length;
}

/// The rails of a project: one row per Spec the agent builds with nobody
/// present, with how it stands, what it has worked and spent, and the last
/// thing the supervisor did. A tap opens the Spec. A Spec of a chain shown
/// above is said in its chain's row, once, and not again here.
///
/// What is over, completed or cancelled, is behind its own tab ([ArchivedRails]).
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
  bool _archived = false;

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
    final pid = widget.projectId, over = ref.watch(archivedRailsProvider(pid));
    // A Desktop from before says nothing of what is over: only the active ones, as always.
    if (over.hasValue && over.value == null) return _active(context, const []);
    final active = activeRails(ref, pid), archived = over.value;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: AppSegmented<bool>(
          key: const ValueKey('rails-tabs'),
          segments: {false: [context.tr('Active'), ?active].join(' '), true: [context.tr('Archived rails'), ?archived?.length].join(' ')},
          value: _archived,
          onChanged: (v) => setState(() => _archived = v),
        ),
      ),
      if (!_archived)
        _active(context, archived ?? const [])
      else if (archived != null)
        ArchivedRails(rails: archived, onOpen: (id) => openSpecScreen(context, projectId: pid, specId: id, onOpenMission: widget.onOpenMission))
      else
        Padding(padding: const EdgeInsets.symmetric(vertical: 60), child: over.hasError ? EmptyState(icon: Icons.cloud_off, message: context.tr('Could not load.')) : const Center(child: CircularProgressIndicator())),
    ]);
  }

  Widget _active(BuildContext context, List<ArchivedRail> archived) {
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
          Text(context.tr(archived.isEmpty ? 'No rails yet' : 'Nothing under way'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.textPrimary)),
          const SizedBox(height: 6),
          Text(context.tr(archived.isEmpty ? 'A saved Spec launched on a rail shows here while the agent builds it alone, with what it has worked and spent.' : 'What was completed or cancelled is in Archived.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted)),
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
              Expanded(
                child: NameAndState(
                  name: Text('#${rail.id} · ${rail.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: c.textPrimary)),
                  state: SpecStatePill(state: state, mode: 'alone', stop: rail.stop, standing: rail.standing == 'stopped' ? null : rail.standing),
                ),
              ),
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
            for (final line in [railLastText(context, rail), ?railUnderText(context, rail)]) Text(line, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted)),
          ]),
        ),
      ),
    );
  }
}
