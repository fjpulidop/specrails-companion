import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../../widgets/common.dart';
import '../../widgets/swipe_back_route.dart';
import '../../widgets/adaptive.dart';
import '../specs/spec_words.dart' show railStandingLabel;
import 'spend_limits_screen.dart';

/// Everything "Today" reads from Desktop's MCP surface, fetched together.
class TodayData {
  final McpEnvelope overview, spend, usage, quota;
  const TodayData(this.overview, this.spend, this.usage, this.quota);
}

final todayProvider = FutureProvider.autoDispose<TodayData?>((ref) async {
  final client = ref.watch(mcpClientProvider);
  final caps = await ref.watch(mobileCapabilitiesProvider.future);
  if (client == null || caps == null || !caps.canMcp('specrails_overview', 'app')) return null;
  Future<McpEnvelope> read(String tool, String action) =>
      caps.canMcp(tool, action) ? client.call(tool, {'action': action}) : Future.value(McpEnvelope.failure('unavailable', ''));
  final results = await Future.wait([
    read('specrails_overview', 'app'),
    read('specrails_insights', 'spend'),
    read('specrails_insights', 'usage'),
    read('specrails_insights', 'quota'),
  ]);
  return TodayData(results[0], results[1], results[2], results[3]);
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

/// The glance at the top of Home: what needs the person, the Specs being built alone, the ones delivered, and today's spend.
class TodayCard extends ConsumerWidget {
  const TodayCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(todayProvider).value;
    if (data == null || !data.overview.ok) return const SizedBox.shrink();
    final counts = data.overview.data['counts'] is Map ? data.overview.data['counts'] as Map : const {};
    final spend = data.overview.data['spend'] is Map ? data.overview.data['spend'] as Map : const {};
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
              Text(usd(context, spend['todayUsd']), style: TextStyle(color: c.textMuted)),
              Icon(Icons.chevron_right, color: c.textMuted),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              stat('Need you', counts['needsYou'], (counts['needsYou'] ?? 0) == 0 ? c.textMuted : c.warning),
              stat('Being built', counts['building'], (counts['building'] ?? 0) == 0 ? c.textMuted : c.info),
              stat('Delivered|spec', counts['delivered'], c.success),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Today in full: what waits, the Specs being built alone and delivered, spend, provider usage and the spend limits.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(todayProvider);
    return Scaffold(
      appBar: AppNavBar(floating: true, title: const AppText('Today')),
      body: RefreshIndicator(
        onRefresh: () {
          ref.invalidate(spendLimitsProvider(null));
          return ref.refresh(todayProvider.future);
        },
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [EmptyState(icon: Icons.cloud_off, message: context.tr('Desktop is unreachable. Retry when connected.'))]),
          data: (data) => data == null
              ? ListView(children: [EmptyState(icon: Icons.update, message: context.tr('Update Specrails Desktop to see this here.'))])
              : ReadableWidth(child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                  if (data.overview.summary.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), child: Text(data.overview.summary)),
                  _Lane(title: 'Need you', items: data.overview.data['needsYou']),
                  _Lane(title: 'Being built', items: data.overview.data['building']),
                  _Lane(title: 'Delivered|spec', items: data.overview.data['delivered']),
                  _SpendSection(env: data.spend),
                  _LimitsSection(usage: data.usage, quota: data.quota),
                  const SpendLimitsSection(),
                ])),
        ),
      ),
    );
  }
}

Widget _header(BuildContext context, String title) => todayHeader(context, title);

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
          leading: Icon(_iconFor('${r['ref'] ?? ''}'), size: 20),
          title: Text('${r['title'] ?? r['ref'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text([r['project'], _where(context, r)].where((x) => x != null && '$x'.isNotEmpty).join(' · ')),
        ),
    ]);
  }

  /// Why it waits (an inbox item), or how its rail stands (a Spec built alone).
  static String? _where(BuildContext context, Map r) {
    if (r['standing'] is String) return railStandingLabel(context, r['standing'] as String);
    return r['why'] is String ? r['why'] as String : (r['detail'] is String ? r['detail'] as String : null);
  }

  static IconData _iconFor(String ref) {
    if (ref.startsWith('spec:')) return Icons.description_outlined;
    if (ref.startsWith('inbox:')) return Icons.notifications_none;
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
