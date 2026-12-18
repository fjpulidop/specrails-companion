import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../widgets/adaptive.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_models.dart' show MobileCapabilities;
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

/// Whether [offer] hands the open Intent off.
bool isHandOff(McpOffer offer) => offer.tool == 'specrails_missions' && offer.args['action'] == 'intent_hand_off';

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

  /// The open Intent's state (`paused`…, null without one) and its destructive
  /// moves (discard…), which belong in the chat's "…" menu, not in this row.
  final void Function(String? intentState, List<McpOffer> menuOffers)? onIntent;

  /// The next steps, when the conversation's own read brought them: nothing
  /// is asked of Desktop then. Null: the panel reads them itself.
  final List<McpOffer>? offers;

  /// The agent's own check before the hand-off is still running (the Scribe
  /// pill says so): Hand off waits for it, and the person may hand off anyway.
  final bool holdHandOff;
  const PendingCardsPanel({super.key, required this.missionId, required this.revision, this.enabled = true, this.onDecided, this.showCards = true, this.onIntent, this.offers, this.holdHandOff = false});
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

  /// The last move's failure, told on its own line under the row, with Retry.
  ({String message, VoidCallback? retry})? _failure;
  final _scroll = ScrollController();
  bool _moreRight = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Whether the row runs past the right edge (it fades there).
  void _measure() {
    if (!_scroll.hasClients) return;
    final more = _scroll.position.maxScrollExtent - _scroll.offset > 4;
    if (more != _moreRight) setState(() => _moreRight = more);
  }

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
    if (widget.offers != null) {
      if (!identical(old.offers, widget.offers)) _take();
    } else if (old.revision != widget.revision || old.missionId != widget.missionId || old.offers != null) {
      _load();
    }
  }

  /// An offer this phone can run, that no other control already makes.
  bool _runnable(McpOffer o, MobileCapabilities? caps) => o.needs.isEmpty && !_offersElsewhere.contains(o.id) && (caps?.canMcp(o.tool, '${o.args['action'] ?? ''}') ?? false);

  /// The next steps the conversation's read brought (the capabilities may
  /// still be on their way: then they show when those arrive).
  void _take() {
    final caps = ref.read(mobileCapabilitiesProvider).value;
    final seen = <String>{};
    final offers = [
      for (final o in widget.offers!)
        if (_runnable(o, caps) && !o.weighty && !o.id.startsWith('option.') && seen.add('${o.tool}:${o.args['action']}')) o,
    ];
    _cards = const [];
    _offers = offers;
  }

  Future<void> _load() async {
    if (widget.offers != null) {
      if (mounted) setState(_take);
      return;
    }
    final client = ref.read(mcpClientProvider);
    if (client == null) return;
    final missionId = widget.missionId;
    final env = await client.call('specrails_missions', {'action': 'get', 'ref': _ref, 'fields': ['cards', 'intent']});
    if (!mounted || missionId != widget.missionId || !env.ok) return;
    final raw = env.data['pendingCards'] is List ? env.data['pendingCards'] as List : const [];
    final caps = await ref.read(mobileCapabilitiesProvider.future).catchError((_) => null);
    if (!mounted || missionId != widget.missionId) return;
    bool runnable(McpOffer o) => _runnable(o, caps);
    // With the `intent` section, an open Intent's own moves (pause, hand off,
    // discard…) come in the same answer: each shows once.
    final seen = <String>{};
    // Reply options already sit under the agent's message as quick replies.
    final offers = [
      for (final o in env.offers.where(runnable))
        if (!o.id.startsWith('option.') && seen.add('${o.tool}:${o.args['action']}')) o,
    ];
    final intent = env.data['intent'] is Map ? env.data['intent'] as Map : null;
    widget.onIntent?.call(intent?['state'] is String ? intent!['state'] as String : null, [for (final o in offers) if (o.weighty) o]);
    setState(() {
      _offers = [for (final o in offers) if (!o.weighty) o];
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
      // Retry runs the whole decision again, so a success reloads the row.
      final env = await runMcpOffer(context, ref, offer, quiet: true, onFailure: (m, retry) => _failed(m, retry == null ? null : () => _decide(card, decision)));
      _succeeded(env, offer.label);
      await _load();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _failed(String message, VoidCallback? retry) {
    if (mounted) setState(() => _failure = (message: message, retry: retry));
  }

  /// Done: no toast. The change shows where it happens (the row, the header,
  /// a line in the chat from Desktop); a tap of haptics, and VoiceOver hears it.
  void _succeeded(McpEnvelope? env, String label) {
    if (env?.ok != true || !mounted) return;
    HapticFeedback.selectionClick();
    SemanticsService.sendAnnouncement(View.of(context), label, Directionality.of(context));
    setState(() => _failure = null);
    widget.onDecided?.call();
  }

  Future<void> _runOffer(McpOffer offer) async {
    setState(() {
      _busy = offer.id;
      _failure = null;
    });
    try {
      final env = await runMcpOffer(context, ref, offer, quiet: true, onFailure: (m, retry) => _failed(m, retry == null ? null : () => _runOffer(offer)));
      _succeeded(env, offer.label);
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final row = NotificationListener<ScrollNotification>(
      onNotification: (_) {
        _measure();
        return false;
      },
      child: ListView(
        controller: _scroll,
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
          for (final offer in _offers) ...[
            // Handing off now would repeat the checks the agent has not finished: say so, and let the person choose.
            if (widget.holdHandOff && isHandOff(offer)) chip(const ValueKey('mission-offer-hand-off-held'), context.tr('Checking before the hand-off…'), null),
            chip(
              ValueKey('mission-offer-${offer.id}'),
              widget.holdHandOff && isHandOff(offer) ? context.tr('Hand off anyway') : offer.label,
              enabled ? () => _runOffer(offer) : null,
            ),
          ],
        ],
      ),
    );
    final failure = _failure;
    // One slim, scrollable row of the mission's next steps above the composer;
    // it fades at the right edge while more of it waits there.
    return Column(
      key: const ValueKey('pending-cards'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 46,
          child: _moreRight
              ? ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => const LinearGradient(
                    colors: [Colors.black, Colors.black, Colors.transparent],
                    stops: [0, .86, 1],
                  ).createShader(rect),
                  child: row,
                )
              : row,
        ),
        if (failure != null)
          Padding(
            key: const ValueKey('pending-cards-failure'),
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
            child: Row(
              children: [
                Icon(isApple(context) ? CupertinoIcons.exclamationmark_circle : Icons.error_outline, size: 16, color: c.danger),
                const SizedBox(width: 6),
                Expanded(child: Text(failure.message, style: TextStyle(fontSize: 13, color: c.textMuted))),
                if (failure.retry != null)
                  TextButton(
                    onPressed: () {
                      setState(() => _failure = null);
                      failure.retry!();
                    },
                    child: AppText('Try again'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
