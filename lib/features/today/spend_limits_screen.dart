import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../../widgets/decision_flow.dart';
import '../inbox/inbox_options_sheet.dart' show askLimitAmount, limitPeriodLabel;

/// The spend limits of the app (null) or of a project
/// (`specrails_insights(limits)`): what each is set to and what waits behind
/// a reached one. While one is reached no Spec is built alone and no chain
/// launches.
final spendLimitsProvider = FutureProvider.autoDispose.family<McpEnvelope?, String?>((ref, projectId) async {
  final client = ref.watch(mcpClientProvider);
  final caps = await ref.watch(mobileCapabilitiesProvider.future);
  if (client == null || caps == null || !caps.canMcp('specrails_insights', 'limits')) return null;
  return client.call('specrails_insights', {'action': 'limits', 'scope': projectId == null ? 'app' : 'project', 'project': ?projectId});
});

/// The spend limits on a screen of their own (from the inbox, a limit reached).
class SpendLimitsScreen extends ConsumerWidget {
  /// Null: the app's limits.
  final String? projectId;
  final String? projectName;
  const SpendLimitsScreen({super.key, this.projectId, this.projectName});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppNavBar(floating: true, title: Text(projectId == null ? context.tr('Spend limits') : '${context.tr('Spend limits')} · ${projectName ?? ''}')),
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(spendLimitsProvider(projectId).future),
          child: ReadableWidth(child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [SpendLimitsSection(projectId: projectId)])),
        ),
      );
}

/// What each spend limit is set to, editable when Desktop lets the phone set it.
class SpendLimitsSection extends ConsumerWidget {
  final String? projectId;
  const SpendLimitsSection({super.key, this.projectId});

  static const periods = ['day', 'week', 'month'];

  Future<void> _edit(BuildContext context, WidgetRef ref, String period, Object? current) async {
    final amount = await askLimitAmount(context, period: period, current: current is num ? current.toDouble() : null, clearable: true);
    if (amount == null || !context.mounted) return;
    final offer = McpOffer(
      id: 'limits_set',
      label: context.tr(limitPeriodLabel(period)),
      tool: 'specrails_insights',
      args: {'action': 'limits_set', 'scope': projectId == null ? 'app' : 'project', 'project': ?projectId, 'options': {'limits': {period: amount == 0 ? null : amount}}},
    );
    final result = await runMcpOffer(context, ref, offer);
    if (result?.ok == true) ref.invalidate(spendLimitsProvider(projectId));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final env = ref.watch(spendLimitsProvider(projectId)).value;
    if (env == null || !env.ok) return const SizedBox.shrink();
    final c = context.colors;
    final limits = env.data['limits'] is Map ? env.data['limits'] as Map : const {};
    final exhausted = {
      for (final cap in (env.data['caps'] is List ? env.data['caps'] as List : const []))
        if (cap is Map && cap['exhausted'] == true) '${cap['period']}',
    };
    final held = [for (final h in (env.data['held'] is List ? env.data['held'] as List : const [])) if (h is Map) h];
    final canEdit = ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_insights', 'limits_set') ?? false;
    return Column(key: const ValueKey('spend-limits'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      todayHeader(context, 'Spend limits'),
      if (env.summary.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(mcpPersonText(env.summary), style: TextStyle(color: c.textMuted))),
      for (final p in periods)
        ListTile(
          key: ValueKey('limit-$p'),
          dense: true,
          title: AppText(limitPeriodLabel(p)),
          subtitle: exhausted.contains(p) ? AppText('Reached', style: TextStyle(color: c.warning, fontWeight: FontWeight.w600)) : null,
          trailing: Text(limits[p] is num ? formatUsd(context, limits[p] as num) : context.tr('No limit')),
          onTap: canEdit ? () => _edit(context, ref, p, limits[p]) : null,
        ),
      if (held.isNotEmpty) ...[
        todayHeader(context, 'Waiting for a limit'),
        for (final h in held)
          ListTile(
            dense: true,
            leading: Icon(Icons.pause_circle_outline, size: 20, color: c.warning),
            title: Text('${h['title'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: h['detail'] is String ? Text(h['detail'] as String) : null,
          ),
      ],
    ]);
  }
}

/// A section title of Today and the spend limits.
Widget todayHeader(BuildContext context, String title) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
  child: AppText(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .4, color: context.colors.textMuted)),
);
