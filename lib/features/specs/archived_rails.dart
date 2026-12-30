import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/spec_models.dart';
import '../../widgets/adaptive.dart';
import '../missions/mission_content.dart' show dayWords;
import 'spec_state_pill.dart';

/// What is over on the rails of a project: chains and Specs built alone,
/// completed or cancelled, the newest first. Each is folded in two lines; a
/// chain unfolds into its Specs, and a tap on a Spec opens it.
///
/// It owns no scrolling, as the list of the active ones.
class ArchivedRails extends StatelessWidget {
  final List<ArchivedRail> rails;
  final ValueChanged<int> onOpen;
  const ArchivedRails({super.key, required this.rails, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (rails.isEmpty) {
      return Padding(
        key: const ValueKey('archived-rails-empty'),
        padding: const EdgeInsets.fromLTRB(28, 80, 28, 24),
        child: Column(children: [
          Icon(Icons.archive_outlined, size: 40, color: c.textMuted),
          const SizedBox(height: 12),
          Text(context.tr('Nothing archived yet'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.textPrimary)),
          const SizedBox(height: 6),
          Text(context.tr('Chains and Specs built alone come here by themselves once they are completed or cancelled.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted)),
        ]),
      );
    }
    return Column(
      key: const ValueKey('archived-rails'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final rail in rails) _ArchivedCard(key: ValueKey('archived-rail-${rail.id}'), rail: rail, onOpen: onOpen)],
    );
  }
}

class _ArchivedCard extends StatefulWidget {
  final ArchivedRail rail;
  final ValueChanged<int> onOpen;
  const _ArchivedCard({super.key, required this.rail, required this.onOpen});

  @override
  State<_ArchivedCard> createState() => _ArchivedCardState();
}

class _ArchivedCardState extends State<_ArchivedCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, rail = widget.rail, at = rail.at?.toLocal();
    final tone = rail.cancelled ? c.textMuted : c.success;
    final facts = [
      if (at != null) '${dayWords(context, at)}, ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(at), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}',
      if (rail.cancelled) context.tr('You cancelled it'),
      if (rail.merged) context.tr(rail.prUrl == null ? 'Merged' : 'Pull request merged'),
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          button: true,
          expanded: rail.isChain ? _open : null,
          child: Pressable(
            onTap: () => rail.isChain ? setState(() => _open = !_open) : widget.onOpen(rail.members.first.id),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(rail.isChain ? rail.name : '#${rail.id} · ${rail.name}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: c.textPrimary))),
                  const SizedBox(width: 8),
                  Container(
                    constraints: const BoxConstraints(maxWidth: 190),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: tone.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(20)),
                    child: Text(context.tr(rail.cancelled ? 'Chain cancelled' : 'Completed'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: tone, fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                  if (rail.isChain) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(_open ? Icons.expand_less : Icons.expand_more, size: 20, color: c.textMuted)),
                ]),
                const SizedBox(height: 6),
                Text([if (rail.isChain) '${rail.done}/${rail.total}', if (facts.isNotEmpty) facts].join(' · '), style: TextStyle(fontSize: 13, color: c.textMuted)),
              ]),
            ),
          ),
        ),
        if (_open)
          for (final (index, member) in rail.members.indexed)
            Pressable(
              key: ValueKey('archived-spec-${member.id}'),
              onTap: () => widget.onOpen(member.id),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 22, child: Text('${index + 1}', style: TextStyle(fontSize: 13, color: c.textMuted))),
                  Expanded(child: Text('#${member.id} · ${member.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, height: 1.3, color: c.textPrimary))),
                  const SizedBox(width: 8),
                  SpecStatePill(state: member.state),
                ]),
              ),
            ),
        if (_open) const SizedBox(height: 6),
      ]),
    );
  }
}
