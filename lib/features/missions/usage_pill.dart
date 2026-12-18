import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_models.dart';
import '../../widgets/common.dart';
import 'context_ring.dart';

/// One colour per kind of agent: the pill's bar, the sheet's bar and its dots.
Color usageRoleColor(BuildContext context, String role) {
  final c = context.colors;
  return switch (role) {
    'main' => c.primary,
    'intent' => c.aside,
    'subagent' => c.info,
    'delegated' => c.secondary,
    'others' => c.info.withValues(alpha: .5),
    _ => c.textMuted.withValues(alpha: .45),
  };
}

/// A provider id as people read it: `claude` → Claude, `codex` → Codex; any
/// other provider by its own id, capitalised.
String providerName(String provider) => switch (provider) {
  'claude' => 'Claude',
  'codex' => 'Codex',
  'gemini' => 'Gemini',
  'kimi' => 'Kimi',
  _ => provider.isEmpty ? provider : provider[0].toUpperCase() + provider.substring(1),
};

/// The same agent worked on several providers (a mission moved from Claude to
/// Codex): Desktop sends one row per provider, and each names its provider.
bool sharesAgent(AgentUsage agent, List<AgentUsage> all) =>
    (agent.role == 'main' || agent.role == 'intent') &&
    all.any((other) => !identical(other, agent) && other.role == agent.role && other.intent == agent.intent);

/// The order kinds of agent are drawn in, left to right.
const _roleOrder = [
  'main',
  'intent',
  'subagent',
  'delegated',
  'others',
  'unitemized',
];

/// The text tone of the main agent's memory: amber from 75%, red from 90%.
Color usageLevelColor(BuildContext context, String level) => switch (level) {
  'danger' => context.colors.danger,
  'warning' => context.colors.warning,
  _ => context.colors.textPrimary,
};

/// The pill's figure: the cost when a provider bills per token, else the
/// tokens processed; null when there is no work yet.
String? usageFigure(BuildContext context, MissionUsageSummary usage) {
  if (usage.headline == 'cost' && (usage.costUsd ?? 0) > 0) {
    return '${usage.costEstimated ? '≈ ' : ''}${formatUsd(context, usage.costUsd!)}';
  }
  final processed = usage.processedTokens;
  return processed != null && processed > 0 ? compactTokens(processed) : null;
}

/// A bar of who did the work, one segment per kind of agent.
class UsageShareBar extends StatelessWidget {
  final Map<String, double> shares;
  final double height;
  const UsageShareBar({super.key, required this.shares, this.height = 3});

  @override
  Widget build(BuildContext context) {
    final parts = [
      for (final role in _roleOrder)
        if ((shares[role] ?? 0) > 0) (role, shares[role]!),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: ColoredBox(
          color: context.colors.textMuted.withValues(alpha: .2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (role, share) in parts)
                Expanded(
                  flex: (share * 1000).round().clamp(1, 1000),
                  child: ColoredBox(color: usageRoleColor(context, role)),
                ),
              if (parts.fold<double>(0, (sum, p) => sum + p.$2) < .999)
                Expanded(
                  flex:
                      ((1 - parts.fold<double>(0, (sum, p) => sum + p.$2)) *
                              1000)
                          .round()
                          .clamp(1, 1000),
                  child: const SizedBox.shrink(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The header pill's usage slot: the figure, a bar of who did the work under
/// it, tinted amber / red when the main agent's memory fills.
class UsageSlot extends StatelessWidget {
  final MissionUsageSummary usage;
  const UsageSlot({super.key, required this.usage});

  @override
  Widget build(BuildContext context) {
    final figure =
        usageFigure(context, usage) ??
        (usage.context?.percent != null
            ? '${usage.context!.percent!.round()}%'
            : '—');
    final tone = usageLevelColor(context, usage.context?.level ?? 'unknown');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          figure,
          key: const ValueKey('usage-figure'),
          maxLines: 1,
          overflow: TextOverflow.clip,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: tone,
            fontFeatures: const [FontFeature.tabularFigures()],
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 3),
        SizedBox(
          width: 26,
          child: UsageShareBar(shares: usage.shares, height: 3),
        ),
      ],
    );
  }
}

/// What the agents of a mission processed and cost, in a sheet: the totals,
/// every agent (the main one, Intents', sub-agents with their own memory,
/// what was not itemized) and the main agent's memory. [load] reads the
/// detail; until it answers (or on a Desktop without it) the summary shows.
Future<void> showUsageSheet(
  BuildContext context, {
  required MissionUsageSummary usage,
  required Future<MissionUsageDetail> Function() load,
}) {
  HapticFeedback.selectionClick();
  // A Desktop without the agent list answers with an error: the summary then stands alone.
  final Future<MissionUsageDetail?> detail = load().then<MissionUsageDetail?>(
    (value) => value,
    onError: (Object _) => null,
  );
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: context.colors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (sheet) => FutureBuilder<MissionUsageDetail?>(
      future: detail,
      builder: (sheet, snap) => _UsageSheetBody(
        summary: snap.data?.summary ?? usage,
        detail: snap.data,
        loading: snap.connectionState != ConnectionState.done,
      ),
    ),
  );
}

class _UsageSheetBody extends StatelessWidget {
  final MissionUsageSummary summary;
  final MissionUsageDetail? detail;
  final bool loading;
  const _UsageSheetBody({
    required this.summary,
    required this.detail,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final figure = usageFigure(context, summary);
    final cost = summary.costUsd;
    // A plan's list-price value from a rate card (a provider that reports no USD) is an estimate.
    final planValue = cost == null ? '' : '${summary.costEstimated ? '≈ ' : ''}${formatUsd(context, cost)}';
    final detail = this.detail;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.tr('Usage'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 12),
              if (figure != null)
                Text(
                  figure,
                  key: const ValueKey('usage-sheet-figure'),
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.8,
                  ),
                ),
              if (summary.processedTokens != null)
                Text(
                  [
                    context.trf('{tokens} tokens processed', {
                      'tokens': compactTokens(summary.processedTokens!),
                    }),
                    if ((detail?.cacheRead ?? 0) > 0)
                      context.trf('+{tokens} read from cache', {
                        'tokens': compactTokens(detail!.cacheRead!),
                      }),
                  ].join(' · '),
                  style: TextStyle(fontSize: 15, color: c.textMuted),
                ),
              if (cost != null && cost > 0) ...[
                const SizedBox(height: 4),
                Text(
                  key: const ValueKey('usage-sheet-cost'),
                  summary.onPlan
                      ? (summary.plan != null
                            ? context.trf(
                                'List-price value {usd}, included in your {plan} plan',
                                {
                                  'usd': planValue,
                                  'plan': summary.plan,
                                },
                              )
                            : context.trf(
                                'List-price value {usd}, included in your plan',
                                {'usd': planValue},
                              ))
                      : context.trf(
                          summary.costEstimated ? 'Cost ≈ {usd}' : 'Cost {usd}',
                          {'usd': formatUsd(context, cost)},
                        ),
                  style: TextStyle(fontSize: 13, color: c.textMuted),
                ),
              ],
              const SizedBox(height: 14),
              UsageShareBar(shares: summary.shares, height: 6),
              const SizedBox(height: 8),
              Text(
                context.tr('New work by each agent over the whole mission. What it re-reads from cache is not counted.'),
                key: const ValueKey('usage-agents-hint'),
                style: TextStyle(fontSize: 13, color: c.textMuted, height: 1.35),
              ),
              const SizedBox(height: 10),
              if (detail != null) ...[
                for (final agent in detail.agents) _AgentRow(agent: agent, all: detail.agents, footAgent: detail.summary.contextAgent ?? detail.agents.where((a) => a.role == 'main').firstOrNull?.id),
                if (detail.agents.any((a) => a.itemized == 'prompt-only'))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      context.tr(
                        'Claude does not itemize each sub-agent\'s output; it is counted in "Not itemized".',
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        color: c.textMuted,
                        height: 1.35,
                      ),
                    ),
                  ),
                for (final note in detail.notes)
                  if (_noteText(note) case final text?)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        context.tr(text),
                        style: TextStyle(
                          fontSize: 13,
                          color: c.textMuted,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
              ] else if (loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: CircularProgressIndicator.adaptive()),
                )
              else
                Text(
                  context.tr(
                    'Desktop does not list the agents yet: update it to see who did the work.',
                  ),
                  style: TextStyle(fontSize: 13, color: c.textMuted),
                ),
              if (summary.context case final memory?) ...[
                const SizedBox(height: 18),
                _MainMemory(context: memory, role: (detail?.summary ?? summary).contextRole),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String? _noteText(String note) => switch (note) {
    'legacy-turns' => 'Turns from before this view have no per-agent total.',
    'unreported-subagents' => 'Some sub-agents reported no usage.',
    'ledger-only' => "The main agent's tokens come from the provider's ledger.",
    _ => null,
  };
}

class _AgentRow extends StatelessWidget {
  final AgentUsage agent;
  final List<AgentUsage> all;

  /// The agent whose conversation the foot of the sheet measures: its row does not repeat it.
  final String? footAgent;
  const _AgentRow({required this.agent, this.all = const [], this.footAgent});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final baseName = switch (agent.role) {
      'main' => context.tr('Main agent'),
      'intent' => context.tr('Intent agent'),
      'others' => context.trf('{n} more sub-agents', {'n': agent.count ?? 0}),
      'unitemized' => context.tr('Not itemized'),
      _ =>
        (agent.description?.trim().isNotEmpty ?? false)
            ? agent.description!.trim()
            : context.tr('Sub-agent'),
    };
    final name = sharesAgent(agent, all) && agent.provider != null ? '$baseName · ${providerName(agent.provider!)}' : baseName;
    final details = [
      // The model names the provider; without one, the provider itself.
      ?(agent.model ??
          (agent.provider != null && agent.role != 'unitemized' && agent.role != 'others' ? providerName(agent.provider!) : null)),
      if (agent.role == 'delegated' && agent.provider != null)
        context.trf('on {provider}', {'provider': providerName(agent.provider!)}),
      if (agent.usd != null)
        '${agent.estimated ? '≈ ' : ''}${formatUsd(context, agent.usd!)}',
    ].join(' · ');
    // Its own conversation, while it has one of its own to show: the mission's agent and an Intent's always, a sub-agent while it runs.
    final memory = agent.id != footAgent && (agent.live || agent.role == 'main' || agent.role == 'intent') ? agent.context : null;
    return Padding(
      key: ValueKey('usage-agent-${agent.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: usageRoleColor(context, agent.role),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (agent.live) ...[
                Text(
                  context.tr('running'),
                  style: TextStyle(fontSize: 12, color: c.success),
                ),
                const SizedBox(width: 8),
              ],
              Text(
                agent.processedTokens != null
                    ? compactTokens(agent.processedTokens!)
                    : '—',
                style: const TextStyle(
                  fontSize: 15,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (details.isNotEmpty || memory?.percent != null)
            Padding(
              padding: const EdgeInsets.only(left: 18, top: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.textMuted),
                    ),
                  ),
                  if (memory?.percent case final percent?) ...[
                    SizedBox(
                      width: 44,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: (percent / 100).clamp(0, 1).toDouble(),
                          minHeight: 3,
                          color: memory!.high
                              ? usageLevelColor(context, memory.level)
                              : c.primary,
                          backgroundColor: c.textMuted.withValues(alpha: .2),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${percent.round()}%',
                      key: ValueKey('usage-agent-memory-${agent.id}'),
                      style: TextStyle(
                        fontSize: 12,
                        color: memory.high
                            ? usageLevelColor(context, memory.level)
                            : c.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// How large the conversation of the agent at work is (an Intent's while one
/// runs, else the mission's own): what decides when the provider compacts.
class _MainMemory extends StatelessWidget {
  final UsageContext context;

  /// Whose conversation it is (`main`, `intent`); null when Desktop does not say.
  final String? role;
  const _MainMemory({required this.context, this.role});

  @override
  Widget build(BuildContext ctx) {
    final c = ctx.colors;
    final memory = context;
    final tone = memory.high ? usageLevelColor(ctx, memory.level) : c.primary;
    return Column(
      key: const ValueKey('usage-main-memory'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                switch (role) {
                  'intent' => ctx.trf('{agent}: conversation size now', {'agent': ctx.tr('Intent agent')}),
                  'main' => ctx.trf('{agent}: conversation size now', {'agent': ctx.tr('Main agent')}),
                  _ => ctx.tr('Conversation size now'),
                },
                key: const ValueKey('usage-memory-title'),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (memory.known)
              Text(
                '${memory.percent!.round()}%',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: memory.high ? tone : c.textPrimary,
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (memory.known) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (memory.percent! / 100).clamp(0, 1).toDouble(),
              minHeight: 6,
              color: tone,
              backgroundColor: c.textMuted.withValues(alpha: .2),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            ctx.trf('{used} of {window} tokens', {
              'used': compactTokens(memory.used!),
              'window': compactTokens(memory.window!),
            }),
            style: TextStyle(fontSize: 13, color: c.textMuted),
          ),
        ],
        const SizedBox(height: 4),
        Text(
          ctx.tr(
            memory.known
                ? (memory.high
                      ? 'The conversation is filling the model\'s memory; answers may lose detail as it fills.'
                      : 'How much of its window the conversation fills right now. Every reply re-reads it, nearly all from cache, so it is not added to the totals above.')
                : 'Not measured yet: the next turn will tell.',
          ),
          style: TextStyle(fontSize: 13, color: c.textMuted, height: 1.35),
        ),
        if (memory.compacted)
          Text(
            ctx.tr('The provider already compacted it once.'),
            style: TextStyle(fontSize: 13, color: c.textMuted),
          ),
      ],
    );
  }
}
