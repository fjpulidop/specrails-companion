import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../widgets/adaptive.dart';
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
    // Reply options already sit under the agent's message as quick replies.
    final offers = [
      for (final o in env.offers.where(runnable))
        if (!o.id.startsWith('option.') && seen.add('${o.tool}:${o.args['action']}')) o,
    ];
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
    Widget chip(Key key, String label, VoidCallback? onTap, {bool primary = false, bool danger = false}) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Pressable(
        onTap: onTap,
        child: Container(
          key: key,
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: primary ? c.primary : c.surfaceAlt,
            borderRadius: BorderRadius.circular(17),
            border: primary ? null : Border.all(color: c.border, width: 0.5),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: onTap == null ? c.textMuted : primary ? c.onPrimary : danger ? c.danger : c.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
    final enabled = widget.enabled && _busy == null;
    // One slim, scrollable row of the mission's next steps above the composer.
    return SizedBox(
      key: const ValueKey('pending-cards'),
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        children: [
          for (final card in _cards)
            for (final (i, decision) in card.decisions.indexed)
              chip(
                ValueKey('card-${card.id}-$decision'),
                context.tr(cardDecisionLabel(card.kind, decision)),
                enabled ? () => _decide(card, decision) : null,
                primary: i == 0,
              ),
          for (final offer in _offers)
            chip(
              ValueKey('mission-offer-${offer.id}'),
              offer.label,
              enabled ? () => _runOffer(offer) : null,
              danger: offer.weighty,
            ),
        ],
      ),
    );
  }
}
