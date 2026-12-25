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

  /// Writes the choice, where whoever shows it has its own way to.
  final Future<void> Function(List<String> next)? onChoose;

  /// They are only read, whatever could be done from here.
  final bool readOnly;

  /// Something to know of them, beside their heading.
  final TextSpan? mark;
  const SpecRepositoriesSection({super.key, required this.pid, required this.standing, this.onChoose, this.readOnly = false, this.mark});

  @override
  ConsumerState<SpecRepositoriesSection> createState() => _SpecRepositoriesSectionState();
}

class _SpecRepositoriesSectionState extends ConsumerState<SpecRepositoriesSection> {
  bool _busy = false;

  Future<void> _choose(List<String> next) async {
    if (_busy) return;
    setState(() => _busy = true);
    final id = widget.standing.record.id, choose = widget.onChoose;
    await (choose != null ? choose(next) : runSpecAction(context, ref, widget.pid, (repo) => repo.repositories(widget.pid, id, next)));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final repositories = widget.standing.repositories;
    final record = widget.standing.record;
    final named = record.repositoryIds;
    final editable = !widget.readOnly && (record.state == 'intent' || record.state == 'saved') && ref.watch(canSpecProvider('repositories'));
    if (repositories.length <= 1 || (!editable && named.isEmpty)) return const SizedBox.shrink();
    final heading = Semantics(header: true, child: SpecHeading(context.tr('Repositories'), mark: widget.mark));
    if (!editable) {
      return Column(key: const ValueKey('spec-repositories'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        heading,
        ReadApart(child: Text(named.map(widget.standing.repositoryName).join(', '), style: TextStyle(fontSize: 15, height: 1.4, color: c.textPrimary))),
      ]);
    }
    return Column(key: const ValueKey('spec-repositories'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      heading,
      ReadApart(child: Text(context.tr('Those its work changes: the agent finds them, you correct them.'), style: TextStyle(fontSize: 13, color: c.textMuted))),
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
          child: ReadApart(child: Text(context.tr('Not chosen yet: it cannot be built until it says which ones.'), key: const ValueKey('spec-repositories-none'), style: TextStyle(fontSize: 13, color: c.warning))),
        ),
    ]);
  }
}
