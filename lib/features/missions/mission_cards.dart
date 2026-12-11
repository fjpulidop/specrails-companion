import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../core/localization.dart';
import 'mission_protocol.dart';
import 'mission_content.dart';

/// A decision a card offers right where it is shown in the chat.
class CardAction {
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  /// Leaves the card be (Not now, Dismiss): a plain text button.
  final bool quiet;
  final IconData? icon;
  const CardAction(this.label, this.onTap, {this.primary = false, this.quiet = false, this.icon});
}

class MissionCard extends StatelessWidget {
  final MissionPart part;

  /// The card's own decisions (Desktop's pending card), shown as its buttons.
  final List<CardAction> actions;

  /// Heading for a card with no body of its own (an interface key).
  final String? title;
  final bool showDesktopHint;
  final Widget? configuration;
  final ValueChanged<String>? onChoose;

  /// What became of the card (a spec created, a draft superseded…), under its body.
  final String? outcome;

  /// The delivery's own moves (merge, publish, discard…), where Desktop offers them.
  final Widget? decisions;

  /// Opens the delivery to review and decide it (delivery cards, when Desktop serves it).
  final VoidCallback? onReview;
  const MissionCard({
    super.key,
    required this.part,
    this.showDesktopHint = true,
    this.configuration,
    this.onChoose,
    this.onReview,
    this.actions = const [],
    this.title,
    this.outcome,
    this.decisions,
  });

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final d = part.data;
    final kind = part.kind;
    final title = this.title ?? switch (kind) {
      'problem-frame' => 'Framing',
      'intent-draft' => 'Intent',
      'flow-offer' => 'How to build it',
      'workspace-plan' => 'Workspace plan',
      'spec-draft' => 'Spec draft',
      'rail-launch' => 'Implementation proposal',
      'delivery' => 'Implementation',
      'spec-created' => 'Spec created',
      'pending' => 'Preparing card…',
      _ => 'Card unavailable',
    };
    final icon = switch (kind) {
      'problem-frame' => Icons.auto_awesome_outlined,
      'intent-draft' => Icons.explore_outlined,
      'flow-offer' => Icons.alt_route,
      'workspace-plan' => Icons.folder_copy_outlined,
      'spec-draft' => Icons.description_outlined,
      'rail-launch' => Icons.rocket_launch_outlined,
      'delivery' => Icons.account_tree_outlined,
      'spec-created' => Icons.task_outlined,
      'pending' => Icons.more_horiz,
      _ => Icons.info_outline,
    };
    final failed = '${d['decision']}'.contains('failed');
    // A run still owned by the rail but held (paused, a question, a limit…):
    // the card says so instead of "In progress".
    final hold = d['decision'] == 'building' && d['hold'] is String ? d['hold'] as String : null;
    final integrated = const {'accepted', 'merged', 'integrated', 'partially_integrated'}.contains(d['decision']);
    final tone = failed
        ? context.colors.danger
        : hold != null
        ? context.colors.warning
        : integrated
        ? context.colors.success
        : context.colors.cardAccent(kind);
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
    return MissionCardFrame(
      icon: icon,
      title: title,
      tone: tone,
      busy: kind == 'pending',
      child: kind == 'pending' ? null : Column(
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
                                    : hold != null
                                    ? Icons.pause_circle_outline
                                    : d['decision'] == 'building'
                                    ? Icons.pending_outlined
                                    : Icons.radio_button_checked,
                                size: 18,
                                color: tone,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: AppText(
                                  hold != null
                                      ? runHoldLabel(hold)
                                      : const {'implementation_failed', 'pr_failed'}.contains(d['decision'])
                                      ? runFailureLabel(cardString(d['statusCode']).isEmpty ? cardString(d['decision']) : cardString(d['statusCode']))
                                      : deliveryLabel(d['decision']),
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
                      if (kind == 'delivery' && d['failure'] is Map && cardString((d['failure'] as Map)['detail']).isNotEmpty && cardString((d['failure'] as Map)['detail']) != cardString(d['statusDetail'])) ...[
                        label('Why it stopped'),
                        prose(cardString((d['failure'] as Map)['detail'])),
                      ],
                      if (kind == 'delivery' && d['review'] is Map) ...[
                        label('What the reviewer asked for'),
                        if (cardString((d['review'] as Map)['summary']).isNotEmpty) prose(cardString((d['review'] as Map)['summary'])),
                        if (cardStrings((d['review'] as Map)['issues']).isNotEmpty) ...[
                          const SizedBox(height: 8),
                          bullets(cardStrings((d['review'] as Map)['issues'])),
                        ],
                      ],
                      if (kind == 'delivery' && d['risk'] is Map && (d['risk'] as Map)['top'] is Map && cardString(((d['risk'] as Map)['top'] as Map)['whatToLookAt']).isNotEmpty) ...[
                        label('What to look at'),
                        prose(cardString(((d['risk'] as Map)['top'] as Map)['whatToLookAt'])),
                      ],
                      if (kind == 'delivery' && cardString(d['branch']).isNotEmpty && d['decision'] != 'building') ...[
                        const SizedBox(height: 12),
                        Row(children: [
                          Icon(Icons.call_split, size: 15, color: c.onSurfaceVariant),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${d['branch']}${cardString(d['baseBranch']).isEmpty ? '' : ' → ${d['baseBranch']}'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, fontFamily: monoFont, fontFamilyFallback: monoFallback, color: c.onSurfaceVariant),
                            ),
                          ),
                        ]),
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
                      // Decided from the phone: the review opens from the card. A
                      // delivery still building has nothing to review yet.
                      if (kind == 'delivery' && decisions != null) ...[
                        const SizedBox(height: 14),
                        decisions!,
                      ],
                      if (kind == 'delivery' && onReview != null && d['decision'] != 'building' && hold == null) ...[
                        SizedBox(height: decisions == null ? 14 : 8),
                        // With the moves on the card, the review is one of them, not the only way in.
                        decisions == null && (d['decision'] == 'on_review' || d['decision'] == 'pending')
                            ? FilledButton.icon(
                                key: const ValueKey('delivery-card-review'),
                                onPressed: onReview,
                                icon: const Icon(Icons.rate_review_outlined, size: 18),
                                label: const AppText('Review and decide'),
                              )
                            : OutlinedButton.icon(
                                key: const ValueKey('delivery-card-review'),
                                onPressed: onReview,
                                icon: const Icon(Icons.difference_outlined, size: 18),
                                label: const AppText('See the changes'),
                              ),
                      ] else if (kind == 'delivery' && onReview == null && d['hasDelivery'] != false && d['decision'] != 'building') ...[
                        const SizedBox(height: 14),
                        AppText(
                          'Update Specrails Desktop to decide it here.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: c.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                    if (kind == 'intent-draft') ...[
                      if (cardString(d['title']).isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(cardString(d['title']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, height: 1.25)),
                      ],
                      label('Problem'),
                      prose(cardString(d['problem'])),
                      label('Outcome sought'),
                      prose(cardString(d['outcome'])),
                      if (cardStrings(d['successSignals']).isNotEmpty) ...[
                        label('How we will know'),
                        bullets(cardStrings(d['successSignals'])),
                      ],
                      if (cardStrings(d['affects']).isNotEmpty) ...[
                        label('Who and what it affects'),
                        tags(cardStrings(d['affects'])),
                      ],
                      if (cardStrings(d['constraints']).isNotEmpty) ...[
                        label('Constraints'),
                        tags(cardStrings(d['constraints'])),
                      ],
                      if (intentQuestions(d['openQuestions']).isNotEmpty) ...[
                        label('Open questions'),
                        for (final q in intentQuestions(d['openQuestions']))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(q.question),
                                if (q.answer != null)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 12, top: 2),
                                    child: Text('→ ${q.answer}', style: TextStyle(color: c.onSurfaceVariant)),
                                  ),
                              ],
                            ),
                          ),
                      ],
                      if (d['readings'] is Map) ...[
                        if (d['ready'] == true) ...[
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.check_circle, size: 17, color: tone),
                              const SizedBox(width: 8),
                              Expanded(child: prose(cardString((d['readings'] as Map)['restated']))),
                            ],
                          ),
                        ] else ...[
                          for (final (key, heading) in const [('restated', 'What I understood'), ('alternative', 'It could also mean')])
                            Container(
                              margin: const EdgeInsets.only(top: 12),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: key == 'restated' ? tone.withValues(alpha: .06) : c.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: key == 'restated' ? tone.withValues(alpha: .25) : c.outlineVariant),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  AppText(heading, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tone)),
                                  const SizedBox(height: 6),
                                  prose(cardString((d['readings'] as Map)[key])),
                                ],
                              ),
                            ),
                          label('Which is it?'),
                          prose(cardString((d['readings'] as Map)['discriminator'])),
                        ],
                      ],
                    ],
                    if (kind == 'flow-offer') ...[
                      const SizedBox(height: 14),
                      prose(cardString(d['idea'])),
                      if (cardString(d['reason']).isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(cardString(d['reason']), style: TextStyle(color: c.onSurfaceVariant)),
                      ],
                    ],
                    if (kind == 'workspace-plan') ...[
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
                    if (kind == 'spec-created') ...[
                      const SizedBox(height: 14),
                      prose(context.trf('Assign spec #{id} to a rail?', {'id': d['specId'] ?? ''})),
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
  final Widget? child;
  const MissionCardFrame({super.key, required this.icon, required this.title, required this.tone, this.busy = false, this.child});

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

/// Why a run that still owns its rail is not working right now (Desktop's
/// run holds), in plain words.
String runHoldLabel(String kind) => switch (kind) {
  'paused' => 'Paused',
  'question' => 'Waiting for your answer',
  'approval' => 'Waiting for your approval',
  'provider_limit' => 'Paused: usage limit reached',
  'budget' => 'Paused at its budget',
  'restart' || 'interrupted' => 'Interrupted: waiting to restart',
  'queued' => 'Queued',
  _ => 'Paused',
};

/// Interface key: why a run stopped, from Desktop's failure code.
String runFailureLabel(String code) => switch (code) {
  'implementation_failed' => 'The implementation failed',
  'stalled' => 'The run stalled',
  'stuck' => 'The run got stuck',
  'provider_limit' => 'The provider usage limit stopped it',
  'launch_failed' => 'The run could not start',
  'delivery_failed' => 'The result could not be delivered',
  'push_failed' => 'The branch could not be pushed',
  'pr_failed' => 'The PR could not be created',
  'run_stopped' || 'cancelled' => 'Run stopped',
  'review_changes_requested' => 'The reviewer asked for changes',
  _ => 'It stopped with an error',
};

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

/// An Intent's open questions (plain strings, or `{question, answer}` once answered).
List<({String question, String? answer})> intentQuestions(dynamic value) => [
  if (value is List)
    for (final q in value)
      if (q is String && q.trim().isNotEmpty)
        (question: q.trim(), answer: null)
      else if (q is Map && cardString(q['question']).trim().isNotEmpty)
        (question: cardString(q['question']).trim(), answer: cardString(q['answer']).trim().isEmpty ? null : cardString(q['answer']).trim()),
];
