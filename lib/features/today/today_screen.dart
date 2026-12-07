import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../../widgets/common.dart';
import '../deliveries/decision_flow.dart';
import '../deliveries/deliveries_screen.dart';
import '../../widgets/swipe_back_route.dart';
import '../../widgets/adaptive.dart';

/// Everything "Today" reads from Desktop's MCP surface, fetched together.
class TodayData {
  final McpEnvelope live, spend, usage, quota, budget;
  const TodayData(this.live, this.spend, this.usage, this.quota, this.budget);
}

final todayProvider = FutureProvider.autoDispose<TodayData?>((ref) async {
  final client = ref.watch(mcpClientProvider);
  final caps = await ref.watch(mobileCapabilitiesProvider.future);
  if (client == null || caps == null || !caps.canMcp('specrails_overview', 'live')) return null;
  Future<McpEnvelope> read(String tool, String action) =>
      caps.canMcp(tool, action) ? client.call(tool, {'action': action}) : Future.value(McpEnvelope.failure('unavailable', ''));
  final results = await Future.wait([
    read('specrails_overview', 'live'),
    read('specrails_insights', 'spend'),
    read('specrails_insights', 'usage'),
    read('specrails_insights', 'quota'),
    read('specrails_insights', 'budget_get'),
  ]);
  return TodayData(results[0], results[1], results[2], results[3], results[4]);
});

/// US dollars in the app language's number format (\$4.50, 4,50 US\$…).
String usd(BuildContext context, Object? v) {
  if (v is! num) return '—';
  return formatUsd(context, v);
}

/// A provider id as people read it.
String providerName(Object? id) {
  final value = '$id';
  if (value == 'claude') return 'Claude';
  if (value == 'codex') return 'Codex';
  return value.isEmpty ? '' : value[0].toUpperCase() + value.substring(1);
}

/// Interface key for a live-board status.
String liveStatusLabel(Object? status) {
  switch ('$status') {
    case 'integrated':
      return 'Integrated';
    case 'merged':
      return 'Merged';
    case 'ready_for_review':
      return 'Ready for review';
    case 'pr_open':
    case 'pr_draft':
    case 'pr_ready':
      return 'Pull request open';
    case 'running':
    case 'working':
      return 'Running';
    case 'failed':
      return 'Failed';
    case 'discarded':
      return 'Discarded';
    case 'needs_you':
    case 'waiting':
      return 'Waiting for you';
  }
  return '$status';
}

/// The glance at the top of Home: what needs the person, what runs, what landed today, and today's spend.
class TodayCard extends ConsumerWidget {
  const TodayCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(todayProvider).value;
    if (data == null || !data.live.ok) return const SizedBox.shrink();
    final counts = data.live.data['counts'] is Map ? data.live.data['counts'] as Map : const {};
    final c = context.colors;
    Widget stat(String label, Object? n, Color color) => Expanded(
      child: Column(children: [
        Text('${n ?? 0}', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: color)),
        AppText(label, style: TextStyle(fontSize: 12, color: c.textMuted), textAlign: TextAlign.center),
      ]),
    );
    return Card(
      key: const ValueKey('today-card'),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(AppPageRoute(builder: (_) => const TodayScreen())),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const AppText('Today', style: TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(usd(context, data.live.data['costTodayUsd']), style: TextStyle(color: c.textMuted)),
              Icon(Icons.chevron_right, color: c.textMuted),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              stat('Need you', counts['needs'], (counts['needs'] ?? 0) == 0 ? c.textMuted : c.warning),
              stat('Working', counts['working'], (counts['working'] ?? 0) == 0 ? c.textMuted : c.info),
              stat('Done today', counts['done'], c.success),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Today in full: the live board, spend, provider limits and budget caps.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(todayProvider);
    return Scaffold(
      appBar: AppNavBar(floating: true, title: const AppText('Today')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(todayProvider.future),
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [EmptyState(icon: Icons.cloud_off, message: context.tr('Desktop is unreachable. Retry when connected.'))]),
          data: (data) => data == null
              ? ListView(children: [EmptyState(icon: Icons.update, message: context.tr('Update Specrails Desktop to see this here.'))])
              : ReadableWidth(child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                  if (data.live.summary.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), child: Text(data.live.summary)),
                  _Lane(title: 'Need you', items: data.live.data['needs']),
                  _Lane(title: 'Working', items: data.live.data['working']),
                  _Lane(title: 'Done today', items: data.live.data['done']),
                  _SpendSection(env: data.spend),
                  _LimitsSection(usage: data.usage, quota: data.quota),
                  _BudgetSection(env: data.budget, onChanged: () => ref.invalidate(todayProvider)),
                ])),
        ),
      ),
    );
  }
}

Widget _header(BuildContext context, String title) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
  child: AppText(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .4, color: context.colors.textMuted)),
);

class _Lane extends StatelessWidget {
  final String title;
  final Object? items;
  const _Lane({required this.title, required this.items});
  @override
  Widget build(BuildContext context) {
    final rows = [for (final i in (items is List ? items as List : const [])) if (i is Map) i];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _header(context, title),
      if (rows.isEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: AppText('Nothing here.', style: TextStyle(color: context.colors.textMuted))),
      for (final r in rows)
        ListTile(
          dense: true,
          leading: Icon(_iconFor('${r['kind'] ?? ''}', '${r['ref'] ?? ''}'), size: 20),
          title: Text('${r['title'] ?? r['ref'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text([r['project'], r['label'] ?? context.tr(liveStatusLabel(r['status']))].where((x) => x != null && '$x'.isNotEmpty).join(' · ')),
          onTap: '${r['ref'] ?? ''}'.startsWith('delivery:')
              ? () => Navigator.of(context).push(AppPageRoute(builder: (_) => DeliveryScreen(deliveryRef: '${r['ref']}')))
              : null,
        ),
    ]);
  }

  static IconData _iconFor(String kind, String ref) {
    if (ref.startsWith('delivery:')) return Icons.inventory_2_outlined;
    if (ref.startsWith('mission:')) return Icons.forum_outlined;
    if (kind == 'rail') return Icons.play_circle_outline;
    return Icons.circle_outlined;
  }
}

class _SpendSection extends StatelessWidget {
  final McpEnvelope env;
  const _SpendSection({required this.env});
  @override
  Widget build(BuildContext context) {
    if (!env.ok) return const SizedBox.shrink();
    final d = env.data;
    final providers = [for (final p in (d['byProvider'] is List ? d['byProvider'] as List : const [])) if (p is Map) p];
    final top = [for (final p in (d['top'] is List ? d['top'] as List : const [])) if (p is Map) p];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _header(context, 'Spend today'),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(usd(context, d['usd']), key: const ValueKey('today-spend'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
      for (final p in providers) ListTile(dense: true, title: Text(providerName(p['provider'])), trailing: Text('${usd(context, p['usd'])} · ${context.trf('{count} runs', {'count': p['runs'] ?? 0})}')),
      for (final p in top.take(5)) ListTile(dense: true, leading: const Icon(Icons.folder_outlined, size: 18), title: Text('${p['title'] ?? p['ref']}'), trailing: Text(usd(context, p['usd']))),
    ]);
  }
}

class _LimitsSection extends StatelessWidget {
  final McpEnvelope usage, quota;
  const _LimitsSection({required this.usage, required this.quota});
  @override
  Widget build(BuildContext context) {
    if (!usage.ok && !quota.ok) return const SizedBox.shrink();
    final c = context.colors;
    final providers = [for (final p in (usage.data['providers'] is List ? usage.data['providers'] as List : const [])) if (p is Map) p];
    final quotas = {for (final q in (quota.data['providers'] is List ? quota.data['providers'] as List : const [])) if (q is Map) '${q['provider']}': q};
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _header(context, 'Usage limits'),
      if (providers.isEmpty && usage.summary.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(usage.summary)),
      for (final p in providers)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${providerName(p['provider'])}${p['plan'] != null ? ' · ${p['plan']}' : ''}', style: const TextStyle(fontWeight: FontWeight.w600))),
              if (quotas['${p['provider']}']?['rejectedUntil'] != null)
                Text(context.trf('Limited until {time}', {'time': _time(quotas['${p['provider']}']!['rejectedUntil'])}), style: TextStyle(color: c.danger, fontSize: 12)),
            ]),
            if (p['windows'] is! List || (p['windows'] as List).isEmpty)
              AppText('No usage data yet.', style: TextStyle(color: c.textMuted, fontSize: 12)),
            for (final w in (p['windows'] is List ? p['windows'] as List : const []))
              if (w is Map)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${w['label'] ?? w['id']}', style: const TextStyle(fontSize: 12))),
                      if (w['usedPct'] is num) Text('${(w['usedPct'] as num).round()}%', style: const TextStyle(fontSize: 12)),
                      if (w['resetsAt'] != null) Text('  ·  ${context.trf('resets {time}', {'time': _time(w['resetsAt'])})}', style: TextStyle(fontSize: 12, color: c.textMuted)),
                    ]),
                    const SizedBox(height: 4),
                    Semantics(
                      label: '${w['label'] ?? w['id']}',
                      value: w['usedPct'] is num ? '${(w['usedPct'] as num).round()}%' : null,
                      child: LinearProgressIndicator(
                        value: w['usedPct'] is num ? ((w['usedPct'] as num) / 100).clamp(0.0, 1.0) : null,
                        color: (w['usedPct'] is num && (w['usedPct'] as num) >= 90) ? c.danger : (w['usedPct'] is num && (w['usedPct'] as num) >= 70) ? c.warning : c.success,
                        backgroundColor: c.surfaceAlt,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ]),
                ),
          ]),
        ),
    ]);
  }
}

String _time(Object? iso) {
  final t = DateTime.tryParse('$iso')?.toLocal();
  if (t == null) return '$iso';
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

class _BudgetSection extends ConsumerWidget {
  final McpEnvelope env;
  final VoidCallback onChanged;
  const _BudgetSection({required this.env, required this.onChanged});

  static const _periods = ['day', 'week', 'month', 'run'];
  static String _label(String p) => switch (p) { 'day' => 'Per day', 'week' => 'Per week', 'month' => 'Per month', 'run' => 'Per run', _ => p };

  Future<void> _edit(BuildContext context, WidgetRef ref, String period, Object? current) async {
    final controller = TextEditingController(text: current is num ? current.toString() : '');
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: AppText(_label(period)),
        content: TextField(
          key: const ValueKey('budget-field'),
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(prefixText: '\$ ', hintText: ctx.tr('Empty: no limit')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: AppText('Cancel')),
          FilledButton(key: const ValueKey('budget-save'), onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: AppText('Save')),
        ],
      ),
    );
    if (value == null || !context.mounted) return;
    final number = double.tryParse(value.replaceAll(',', '.'));
    if (value.isNotEmpty && (number == null || number <= 0)) return;
    final offer = McpOffer(
      id: 'budget_set',
      label: context.tr(_label(period)),
      tool: 'specrails_insights',
      args: {'action': 'budget_set', 'scope': 'app', 'options': {'limits': {period: value.isEmpty ? null : number}}},
    );
    final result = await runMcpOffer(context, ref, offer);
    if (result?.ok == true) onChanged();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!env.ok) return const SizedBox.shrink();
    final limits = env.data['limits'] is Map ? env.data['limits'] as Map : const {};
    final canEdit = ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_insights', 'budget_set') ?? false;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _header(context, 'Budget'),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(env.summary, style: TextStyle(color: context.colors.textMuted))),
      for (final p in _periods)
        ListTile(
          key: ValueKey('budget-$p'),
          dense: true,
          title: AppText(_label(p)),
          trailing: Text(limits[p] is num ? usd(context, limits[p]) : context.tr('No limit')),
          onTap: canEdit ? () => _edit(context, ref, p, limits[p]) : null,
        ),
    ]);
  }
}
