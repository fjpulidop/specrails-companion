import 'package:flutter/material.dart';
import '../../core/localization.dart';
import 'mission_protocol.dart';
import 'mission_content.dart';

class MissionCard extends StatelessWidget {
  final MissionPart part;
  final bool showDesktopHint;
  final Widget? configuration;
  final ValueChanged<String>? onChoose;

  /// Opens the delivery to review and decide it (delivery cards, when Desktop serves it).
  final VoidCallback? onReview;
  const MissionCard({
    super.key,
    required this.part,
    this.showDesktopHint = true,
    this.configuration,
    this.onChoose,
    this.onReview,
  });

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final d = part.data;
    final kind = part.kind;
    final title = switch (kind) {
      'problem-frame' => 'Framing',
      'spec-draft' => 'Spec draft',
      'rail-launch' => 'Implementation proposal',
      'delivery' => 'Implementation',
      'pending' => 'Preparing card…',
      _ => 'Card unavailable',
    };
    final icon = switch (kind) {
      'problem-frame' => Icons.auto_awesome_outlined,
      'spec-draft' => Icons.description_outlined,
      'rail-launch' => Icons.rocket_launch_outlined,
      'delivery' => Icons.account_tree_outlined,
      'pending' => Icons.more_horiz,
      _ => Icons.info_outline,
    };
    final failed = '${d['decision']}'.contains('failed');
    final tone = failed ? c.error : c.primary;
    Widget prose(String value) => MissionMarkdown(text: value);
    Widget label(String value) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: AppText(
        value,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: c.onSurfaceVariant,
        ),
      ),
    );
    Widget tags(List<String> values) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: values
          .map(
            (v) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: c.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                v,
                softWrap: true,
                style: TextStyle(fontSize: 12, color: c.onSurfaceVariant),
              ),
            ),
          )
          .toList(),
    );
    Widget bullets(List<String> values) => Column(
      children: values
          .map(
            (v) => Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle_outline, size: 17, color: tone),
                  const SizedBox(width: 9),
                  Expanded(child: prose(v)),
                ],
              ),
            ),
          )
          .toList(),
    );
    Widget reading(String key, String heading) {
      final value = d[key] as Map;
      final text = cardString(value['reading']);
      return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: key == 'restated' ? tone.withValues(alpha: .06) : c.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: key == 'restated'
                ? tone.withValues(alpha: .25)
                : c.outlineVariant,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppText(
              heading,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tone,
              ),
            ),
            const SizedBox(height: 8),
            prose(text),
            if (cardStrings(value['touches']).isNotEmpty) ...[
              const SizedBox(height: 10),
              tags(cardStrings(value['touches'])),
            ],
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: onChoose == null ? null : () => onChoose!(text),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: AppText(
                      'Reply with this',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  SizedBox(width: 8),
                  Icon(Icons.arrow_forward, size: 16),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final tickets = d['ticketIds'] ?? d['specs'] ?? d['tickets'];
    final ticketLabels = tickets is List
        ? tickets.map((v) => '#${'$v'.replaceFirst('#', '')}').toList()
        : <String>[];
    final repositories = d['repositoryDeliveries'];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tone.withValues(alpha: .24)),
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
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    tone.withValues(alpha: .12),
                    tone.withValues(alpha: .025),
                  ],
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, size: 20, color: tone),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppText(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  if (kind == 'pending')
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tone,
                      ),
                    ),
                ],
              ),
            ),
            if (kind != 'pending')
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (kind == 'problem-frame') ...[
                      reading('restated', 'What I understood'),
                      reading('alternative', 'It could also mean'),
                      label('Which is it?'),
                      prose(cardString(d['discriminator'])),
                      if (cardStrings(d['assumptions']).isNotEmpty ||
                          cardStrings(d['unknowns']).isNotEmpty)
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: const EdgeInsets.only(bottom: 8),
                          title: const AppText(
                            'Assumptions and open questions',
                            style: TextStyle(fontSize: 13),
                          ),
                          children: [
                            if (cardStrings(d['assumptions']).isNotEmpty) ...[
                              label("What I'm assuming"),
                              bullets(cardStrings(d['assumptions'])),
                            ],
                            if (cardStrings(d['unknowns']).isNotEmpty) ...[
                              label('Still open'),
                              bullets(cardStrings(d['unknowns'])),
                            ],
                          ],
                        ),
                    ],
                    if (kind == 'spec-draft') ...[
                      const SizedBox(height: 16),
                      Text(
                        cardString(d['title']),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 12),
                      tags([
                        context.tr(switch (d['priority']) {
                          'low' => 'Low',
                          'high' => 'High',
                          'critical' => 'Critical',
                          _ => 'Medium',
                        }),
                        ...cardStrings(d['labels']),
                      ]),
                      if (cardString(d['description']).isNotEmpty) ...[
                        const SizedBox(height: 16),
                        prose(cardString(d['description'])),
                      ],
                      if (cardStrings(d['acceptanceCriteria']).isNotEmpty) ...[
                        label('Acceptance criteria'),
                        bullets(cardStrings(d['acceptanceCriteria'])),
                      ],
                    ],
                    if (kind == 'rail-launch' || kind == 'delivery') ...[
                      const SizedBox(height: 14),
                      if (kind == 'delivery')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            children: [
                              Icon(
                                failed
                                    ? Icons.error_outline
                                    : d['decision'] == 'building'
                                    ? Icons.pending_outlined
                                    : Icons.radio_button_checked,
                                size: 18,
                                color: tone,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: AppText(
                                  deliveryLabel(d['decision']),
                                  style: TextStyle(
                                    color: tone,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      tags([
                        if (d['railName'] is String)
                          d['railName'] as String
                        else if (d['railIndex'] is int)
                          'Rail ${(d['railIndex'] as int) + 1}',
                        ...ticketLabels,
                        if (d['prNumber'] is num) 'PR #${d['prNumber']}',
                      ]),
                      if (kind == 'delivery' &&
                          d['runtime'] is Map &&
                          cardString(
                            (d['runtime'] as Map)['currentStep'],
                          ).isNotEmpty) ...[
                        label('Current step'),
                        prose(cardString((d['runtime'] as Map)['currentStep'])),
                      ],
                      if (kind == 'delivery' &&
                          cardString(d['statusDetail']).isNotEmpty) ...[
                        const SizedBox(height: 12),
                        prose(cardString(d['statusDetail'])),
                      ],
                      if (cardString(d['rationale']).isNotEmpty) ...[
                        const SizedBox(height: 12),
                        prose(cardString(d['rationale'])),
                      ],
                      if (kind == 'rail-launch' && configuration != null)
                        configuration!,
                      if (kind == 'rail-launch' && configuration == null) ...[
                        const SizedBox(height: 12),
                        tags([
                          for (final key in [
                            'mode',
                            'aiEngine',
                            'model',
                            'reasoningEffort',
                            'loopId',
                            'profileName',
                            'baseBranch',
                          ])
                            if (cardString(d[key]).isNotEmpty)
                              cardString(d[key]),
                        ]),
                        if (showDesktopHint)
                          label('Review and launch on Desktop'),
                      ],
                      if (repositories is List)
                        ...repositories.whereType<Map>().map(
                          (r) => Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.folder_outlined,
                                  size: 17,
                                  color: c.onSurfaceVariant,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${r['repositoryName'] ?? r['repositoryId'] ?? ''}',
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: AppText(
                                    deliveryLabel(r['decision']),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (kind == 'delivery' && onReview != null) ...[
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          key: const ValueKey('delivery-card-review'),
                          onPressed: onReview,
                          icon: const Icon(Icons.rate_review_outlined, size: 18),
                          label: const AppText('Review and decide'),
                        ),
                      ] else if (kind == 'delivery') ...[
                        const SizedBox(height: 14),
                        AppText(
                          'Delivery state reported by Desktop. Review and integration remain on Desktop.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: c.onSurfaceVariant,
                          ),
                        ),
                      ],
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
              ),
          ],
        ),
      ),
    );
  }
}

String deliveryLabel(dynamic status) => switch (status) {
  'building' => 'In progress',
  'on_review' => 'Ready for review',
  'accepted' || 'merged' || 'integrated' => 'Integrated',
  'implementation_failed' || 'pr_failed' || 'failed' => 'Needs attention',
  'rejected' || 'discarded' => 'Declined',
  'cancelled' || 'canceled' => 'Cancelled',
  'no_changes' => 'No changes needed',
  'partially_integrated' => 'Partially integrated',
  'pending' => 'Pending',
  'pr_draft' => 'Draft PR',
  'pr_ready' => 'PR ready',
  'completed' => 'Completed',
  'pr_closed' => 'PR closed',
  'superseded' => 'Superseded',
  _ => 'Check delivery on Desktop',
};
