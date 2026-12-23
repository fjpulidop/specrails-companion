// The repositories a Spec is built in. In a project with several, the agent
// names the ones its work changes while defining it; the person sees them here
// and corrects them until the work starts (then they only read). A project
// with one repository has nothing to choose: the section is not shown.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import 'spec_actions.dart';
import 'spec_ui.dart';

class SpecRepositoriesSection extends ConsumerStatefulWidget {
  final String pid;
  final SpecStanding standing;
  const SpecRepositoriesSection({super.key, required this.pid, required this.standing});

  @override
  ConsumerState<SpecRepositoriesSection> createState() => _SpecRepositoriesSectionState();
}

class _SpecRepositoriesSectionState extends ConsumerState<SpecRepositoriesSection> {
  bool _busy = false;

  Future<void> _choose(List<String> next) async {
    if (_busy) return;
    setState(() => _busy = true);
    final id = widget.standing.record.id;
    await runSpecAction(context, ref, widget.pid, (repo) => repo.repositories(widget.pid, id, next));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final repositories = widget.standing.repositories;
    final record = widget.standing.record;
    final named = record.repositoryIds;
    final editable = (record.state == 'intent' || record.state == 'saved') && ref.watch(canSpecProvider('repositories'));
    if (repositories.length <= 1 || (!editable && named.isEmpty)) return const SizedBox.shrink();
    final heading = SpecHeading(context.tr('Repositories'));
    if (!editable) {
      final names = [for (final id in named) repositories.where((r) => r.id == id).firstOrNull?.name ?? id];
      return Column(key: const ValueKey('spec-repositories'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        heading,
        Text(names.join(', '), style: TextStyle(fontSize: 15, height: 1.4, color: c.textPrimary)),
      ]);
    }
    return Column(key: const ValueKey('spec-repositories'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      heading,
      Text(context.tr('Those its work changes: the agent finds them, you correct them.'), style: TextStyle(fontSize: 13, color: c.textMuted)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final repository in repositories)
          Builder(builder: (context) {
            final on = named.contains(repository.id);
            return FilterChip(
              key: ValueKey('spec-repository-${repository.id}'),
              label: Text(repository.name),
              selected: on,
              // The last one stays: a Spec is built somewhere.
              onSelected: _busy || (on && named.length == 1) ? null : (_) => _choose(on ? [for (final id in named) if (id != repository.id) id] : [...named, repository.id]),
            );
          }),
      ]),
      if (named.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(context.tr('Not chosen yet: it cannot be built until it says which ones.'), key: const ValueKey('spec-repositories-none'), style: TextStyle(fontSize: 13, color: c.warning)),
        ),
    ]);
  }
}
