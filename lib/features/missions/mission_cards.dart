import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../core/localization.dart';
import 'mission_protocol.dart';

/// A decision a card offers right where it is shown in the chat.
class CardAction {
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  /// Leaves the card be (Not now, Dismiss): a plain text button.
  final bool quiet;

  /// It was pressed, and is being done.
  final bool busy;
  final IconData? icon;
  const CardAction(this.label, this.onTap, {this.primary = false, this.quiet = false, this.busy = false, this.icon});
}

class MissionCard extends StatelessWidget {
  final MissionPart part;

  /// The card's own decisions (Desktop's pending card), shown as its buttons.
  final List<CardAction> actions;

  /// Heading for a card with no body of its own (an interface key).
  final String? title;

  /// What became of the card (a plan approved, dismissed…), under its body.
  final String? outcome;
  const MissionCard({
    super.key,
    required this.part,
    this.actions = const [],
    this.title,
    this.outcome,
  });

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final d = part.data;
    final kind = part.kind;
    final title = this.title ?? switch (kind) {
      'workspace-plan' => 'Workspace plan',
      'pending' => 'Preparing card…',
      _ => 'Card unavailable',
    };
    final icon = switch (kind) {
      'workspace-plan' => Icons.folder_copy_outlined,
      'pending' => Icons.more_horiz,
      _ => Icons.info_outline,
    };
    final tone = context.colors.cardAccent(kind);
    return MissionCardFrame(
      icon: icon,
      title: title,
      tone: tone,
      busy: kind == 'pending',
      child: kind == 'pending' ? null : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (kind == 'workspace-plan' && d['project'] is Map && d['repositories'] is List) ...[
                      const SizedBox(height: 14),
                      Text(
                        cardString((d['project'] as Map)['name']).isNotEmpty
                            ? cardString((d['project'] as Map)['name'])
                            : cardString((d['project'] as Map)['slug']),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      for (final r in (d['repositories'] as List).whereType<Map>())
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              Icon(Icons.folder_outlined, size: 17, color: c.onSurfaceVariant),
                              const SizedBox(width: 8),
                              Expanded(child: Text(cardString(r['name']).isNotEmpty ? cardString(r['name']) : cardString(r['url']))),
                            ],
                          ),
                        ),
                    ],
                    if (outcome != null) ...[
                      const SizedBox(height: 14),
                      Row(children: [
                        Icon(Icons.check_circle_outline, size: 17, color: c.onSurfaceVariant),
                        const SizedBox(width: 8),
                        Expanded(child: Text(outcome!, key: const ValueKey('card-outcome'), style: TextStyle(fontSize: 14, color: c.onSurfaceVariant))),
                      ]),
                    ],
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      for (final a in actions)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: a.quiet
                              ? TextButton(
                                  onPressed: a.onTap,
                                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(40), foregroundColor: c.onSurfaceVariant),
                                  child: AppText(a.label, textAlign: TextAlign.center),
                                )
                              : a.primary
                              ? FilledButton(
                                  onPressed: a.onTap,
                                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                                  child: AppText(a.label, textAlign: TextAlign.center),
                                )
                              : OutlinedButton.icon(
                                  onPressed: a.onTap,
                                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                                  icon: a.icon == null ? null : Icon(a.icon, size: 18),
                                  label: AppText(a.label, textAlign: TextAlign.center),
                                ),
                        ),
                    ],
                    if (kind == 'invalid') ...[
                      const SizedBox(height: 12),
                      const AppText(
                        'This card could not be read. Ask the mission to generate it again.',
                      ),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const AppText('Details'),
                        children: [SelectableText(part.text)],
                      ),
                    ],
                  ],
                ),
    );
  }
}

/// The box every mission card shares: its icon and title on a wash of its
/// colour, its content under them.
class MissionCardFrame extends StatelessWidget {
  final IconData icon;

  /// An interface key.
  final String title;
  final Color tone;
  final bool busy;

  /// A few words at the end of its title: how many it has.
  final String? aside;
  final Widget? child;
  const MissionCardFrame({super.key, required this.icon, required this.title, required this.tone, this.busy = false, this.aside, this.child});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tone.withValues(alpha: .32)),
        boxShadow: [
          BoxShadow(
            color: c.shadow.withValues(alpha: .04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [tone.withValues(alpha: .2), tone.withValues(alpha: .04)],
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(10)),
                    child: Icon(icon, size: 18, color: tone),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: AppText(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                  if (aside case final aside?) Padding(padding: const EdgeInsets.only(left: 8), child: Text(aside, style: TextStyle(fontSize: 13.5, color: context.colors.textMuted))),
                  if (busy) SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: tone)),
                ],
              ),
            ),
            if (child != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: child),
          ],
        ),
      ),
    );
  }
}
