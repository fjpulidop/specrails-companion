import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../deliveries/decision_flow.dart';

/// A mission card that waits for the person (`specrails_missions(get)`'s
/// `pendingCards`): its id, kind and the decisions Desktop accepts now.
class PendingCard {
  final String id;
  final String kind;
  final List<String> decisions;
  const PendingCard(this.id, this.kind, this.decisions);

  static PendingCard? fromJson(Object? raw) {
    if (raw is! Map || raw['id'] is! String || raw['kind'] is! String) return null;
    final decisions = [for (final d in (raw['decisions'] is List ? raw['decisions'] as List : const [])) '$d'];
    return PendingCard(raw['id'] as String, raw['kind'] as String, decisions);
  }
}

/// Kinds the phone decides from this panel. Rail launches keep their own
/// editor card; option lists are answered from the composer.
const decidableCardKinds = {'spec-draft', 'spec-created', 'intent-draft', 'flow-offer', 'pr-ci-offer', 'workspace-plan'};

/// Interface key for a card kind.
String cardKindTitle(String kind) => switch (kind) {
  'spec-draft' => 'Spec draft',
  'spec-created' => 'Spec created',
  'intent-draft' => 'Intent draft',
  'flow-offer' => 'How to build it',
  'pr-ci-offer' => 'Fix the PR\'s CI',
  'workspace-plan' => 'Workspace plan',
  _ => 'Decision',
};

/// Interface key for a card decision.
String cardDecisionLabel(String kind, String decision) => switch ((kind, decision)) {
  ('spec-draft', 'create') => 'Create the spec',
  ('spec-created', 'assign') => 'Assign to a rail',
  ('intent-draft', 'restated') => 'Go with the restated intent',
  ('intent-draft', 'alternative') => 'Go with the alternative',
  ('intent-draft', 'explore') => 'Explore it in Intent',
  ('intent-draft', 'delegate') => 'Delegate: the agent writes the spec',
  ('flow-offer', 'intent') => 'Build it in Intent',
  ('flow-offer', 'implement') => 'Implement on a rail',
  ('pr-ci-offer', 'start') => 'Fix CI',
  ('workspace-plan', 'approve') => 'Approve the plan',
  (_, 'dismiss') => 'Dismiss',
  _ => decision,
};

/// The mission's cards that wait for a decision, decided through Desktop's
/// MCP surface (same policies, costs and confirmations as any MCP client).
/// Re-read whenever [revision] changes (a new snapshot).
class PendingCardsPanel extends ConsumerStatefulWidget {
  final String missionId;
  final int revision;
  final bool enabled;
  final VoidCallback? onDecided;

  /// False where the chat shows each card's decisions on the card itself.
  final bool showCards;
  const PendingCardsPanel({super.key, required this.missionId, required this.revision, this.enabled = true, this.onDecided, this.showCards = true});
  @override
  ConsumerState<PendingCardsPanel> createState() => _PendingCardsPanelState();
}

/// Mission offers the composer and header already cover.
const _offersElsewhere = {'send', 'abort', 'interrupt', 'intent'};

class _PendingCardsPanelState extends ConsumerState<PendingCardsPanel> {
  List<PendingCard> _cards = const [];

  /// Desktop's own next steps for the mission and its Intent (continue after a
  /// usage limit, pause/resume/hand off/close the Intent…), already labelled
  /// in the app language.
  List<McpOffer> _offers = const [];
  String? _busy;

  String get _ref => 'mission:${widget.missionId}';

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
    // Desktop's capabilities arrive (or change) after the panel opened: offer again.
    ref.listenManual(mobileCapabilitiesProvider, (prev, next) {
      if (next.hasValue && next.value != prev?.value) _load();
    });
  }

  @override
  void didUpdateWidget(PendingCardsPanel old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision || old.missionId != widget.missionId) _load();
  }

  Future<void> _load() async {
    final client = ref.read(mcpClientProvider);
    if (client == null) return;
    final missionId = widget.missionId;
    final env = await client.call('specrails_missions', {'action': 'get', 'ref': _ref, 'fields': ['cards', 'intent']});
    if (!mounted || missionId != widget.missionId || !env.ok) return;
    final raw = env.data['pendingCards'] is List ? env.data['pendingCards'] as List : const [];
    final caps = await ref.read(mobileCapabilitiesProvider.future).catchError((_) => null);
    if (!mounted || missionId != widget.missionId) return;
    bool runnable(McpOffer o) => o.needs.isEmpty && !_offersElsewhere.contains(o.id) && (caps?.canMcp(o.tool, '${o.args['action'] ?? ''}') ?? false);
    // With the `intent` section, an open Intent's own moves (pause, hand off,
    // discard…) come in the same answer: each shows once.
    final seen = <String>{};
    final offers = [for (final o in env.offers.where(runnable)) if (seen.add('${o.tool}:${o.args['action']}')) o];
    setState(() {
      _offers = offers;
      _cards = [
        for (final c in raw)
          if (PendingCard.fromJson(c) case final card? when widget.showCards && decidableCardKinds.contains(card.kind) && card.decisions.isNotEmpty) card,
      ];
    });
  }

  Future<void> _decide(PendingCard card, String decision) async {
    setState(() => _busy = card.id);
    try {
      final offer = McpOffer(
        id: 'card_decide.$decision',
        label: context.tr(cardDecisionLabel(card.kind, decision)),
        tool: 'specrails_missions',
        args: {'action': 'card_decide', 'ref': _ref, 'cardId': card.id, 'decision': decision},
      );
      final env = await runMcpOffer(context, ref, offer);
      if (env?.ok == true) widget.onDecided?.call();
      await _load();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _runOffer(McpOffer offer) async {
    setState(() => _busy = offer.id);
    try {
      final env = await runMcpOffer(context, ref, offer);
      if (env?.ok == true) widget.onDecided?.call();
      await _load();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cards.isEmpty && _offers.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    return Container(
      key: const ValueKey('pending-cards'),
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.warning.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.warning.withValues(alpha: .35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final card in _cards) ...[
            AppText(cardKindTitle(card.kind), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (i, decision) in card.decisions.indexed)
                  if (i == 0)
                    FilledButton(
                      key: ValueKey('card-${card.id}-$decision'),
                      onPressed: !widget.enabled || _busy != null ? null : () => _decide(card, decision),
                      child: AppText(cardDecisionLabel(card.kind, decision)),
                    )
                  else
                    OutlinedButton(
                      key: ValueKey('card-${card.id}-$decision'),
                      onPressed: !widget.enabled || _busy != null ? null : () => _decide(card, decision),
                      child: AppText(cardDecisionLabel(card.kind, decision)),
                    ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (_offers.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final offer in _offers)
                  OutlinedButton(
                    key: ValueKey('mission-offer-${offer.id}'),
                    style: offer.weighty ? OutlinedButton.styleFrom(foregroundColor: c.danger) : null,
                    onPressed: !widget.enabled || _busy != null ? null : () => _runOffer(offer),
                    child: Text(offer.label),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
