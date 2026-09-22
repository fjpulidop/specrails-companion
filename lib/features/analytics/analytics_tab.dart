import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';

/// Surface → accent colour (mirrors the desktop analytics palette).
Color _surfaceColor(BuildContext context, String s) => switch(s) {
  'job' => context.colors.info,
  'quick-spec' => context.colors.primary,
  'explore-spec' => context.colors.highlight,
  'ai-edit' => context.colors.success,
  'file-summary' => context.colors.warning,
  'smash' => context.colors.danger,
  _ => context.colors.textMuted,
};

String _compact(num n) {
  if (n >= 1e9) return '${(n / 1e9).toStringAsFixed(1)}B';
  if (n >= 1e6) return '${(n / 1e6).toStringAsFixed(1)}M';
  if (n >= 1e3) return '${(n / 1e3).toStringAsFixed(1)}k';
  return n.toStringAsFixed(0);
}

String _engineLabel(String? p) => p == null ? 'All' : (p == 'claude' ? 'Claude' : (p == 'codex' ? 'Codex' : p));

class AnalyticsTab extends ConsumerStatefulWidget {
  final String projectId;
  const AnalyticsTab({super.key, required this.projectId});
  @override
  ConsumerState<AnalyticsTab> createState() => _AnalyticsTabState();
}

class _AnalyticsTabState extends ConsumerState<AnalyticsTab> {
  String? _provider; // null = all engines

  @override
  Widget build(BuildContext context) {
    final pid = widget.projectId;
    final providers = ref.watch(projectProvidersProvider(pid)).maybeWhen(data: (l) => l, orElse: () => const <String>[]);
    final key = (pid: pid, provider: _provider);
    final spending = ref.watch(spendingProvider(key));
    return Column(
      children: [
        if (providers.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Row(
              children: [
                for (final p in <String?>[null, ...providers])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(_engineLabel(p)),
                      selected: _provider == p,
                      onSelected: (_) => setState(() => _provider = p),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => ref.invalidate(spendingProvider(key)),
            child: spending.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ListView(children: [const SizedBox(height: 120), EmptyState(icon: Icons.cloud_off, message: '$e')]),
              data: (s) => ListView(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                children: [
                  _Hero(s: s),
                  const SizedBox(height: 8),
                  _KpiRow(s: s),
                  const SizedBox(height: 16),
                  if (s.daily.any((d) => d.costUsd > 0)) _DailyChart(daily: s.daily),
                  if (s.bySurface.isNotEmpty) _Breakdown(title: 'By surface', items: s.bySurface, total: s.totalCostUsd, colored: true),
                  if (s.byModel.isNotEmpty) _Breakdown(title: 'By model', items: s.byModel, total: s.totalCostUsd, colored: false),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  final SpendingSummary s;
  const _Hero({required this.s});
  @override
  Widget build(BuildContext context) {
    final d = s.deltaPct;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Spend · last 30 days', style: TextStyle(color: context.colors.textMuted, fontSize: 13)),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text('\$${s.totalCostUsd.toStringAsFixed(2)}', style: TextStyle(color: context.colors.warning, fontSize: 36, fontWeight: FontWeight.w800)),
            const SizedBox(width: 10),
            if (d != null)
              Text('${d >= 0 ? '▲' : '▼'} ${d.abs().toStringAsFixed(0)}% vs prev',
                  style: TextStyle(color: d >= 0 ? context.colors.danger : context.colors.success, fontSize: 12)),
          ]),
        ]),
      ),
    );
  }
}

class _KpiRow extends StatelessWidget {
  final SpendingSummary s;
  const _KpiRow({required this.s});
  @override
  Widget build(BuildContext context) {
    Widget kpi(String label, String value, Color c) => Expanded(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
              child: Column(children: [
                Text(value, style: TextStyle(color: c, fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(label, style: TextStyle(color: context.colors.textMuted, fontSize: 11)),
              ]),
            ),
          ),
        );
    return Row(children: [
      kpi('runs', '${s.totalRuns}', context.colors.info),
      kpi('tokens', _compact(s.totalTokens), context.colors.highlight),
      kpi('avg/run', '\$${s.avgCostPerRun.toStringAsFixed(2)}', context.colors.primary),
      kpi('failures', '${(s.failureRate * 100).toStringAsFixed(0)}%', s.failureRate > 0 ? context.colors.danger : context.colors.success),
    ]);
  }
}

class _DailyChart extends StatelessWidget {
  final List<DailyPoint> daily;
  const _DailyChart({required this.daily});
  @override
  Widget build(BuildContext context) {
    final pts = daily.length > 30 ? daily.sublist(daily.length - 30) : daily;
    final maxV = pts.fold<double>(0, (m, p) => p.costUsd > m ? p.costUsd : m);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('DAILY · 30d', style: TextStyle(color: context.colors.textMuted, fontSize: 11, letterSpacing: 1)),
          const SizedBox(height: 12),
          SizedBox(
            height: 90,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final p in pts)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Container(
                        height: maxV > 0 ? (p.costUsd / maxV * 84).clamp(2, 84).toDouble() : 2,
                        decoration: BoxDecoration(
                          color: p.costUsd > 0 ? context.colors.warning : context.colors.surfaceAlt,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text('max \$${maxV.toStringAsFixed(2)}/day', style: TextStyle(color: context.colors.textMuted, fontSize: 10)),
        ]),
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  final String title;
  final List<SurfaceSpend> items;
  final double total;
  final bool colored;
  const _Breakdown({required this.title, required this.items, required this.total, required this.colored});
  @override
  Widget build(BuildContext context) {
    final sorted = [...items]..sort((a, b) => b.costUsd.compareTo(a.costUsd));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title.toUpperCase(), style: TextStyle(color: context.colors.textMuted, fontSize: 11, letterSpacing: 1)),
          const SizedBox(height: 12),
          for (final it in sorted) _row(context, it),
        ]),
      ),
    );
  }

  Widget _row(BuildContext context, SurfaceSpend it) {
    final frac = total > 0 ? (it.costUsd / total).clamp(0.0, 1.0) : 0.0;
    final c = colored ? _surfaceColor(context, it.surface) : context.colors.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(it.surface, style: const TextStyle(fontSize: 13))),
          Text('\$${it.costUsd.toStringAsFixed(2)} · ${it.count}', style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
        ]),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(value: frac, minHeight: 6, backgroundColor: context.colors.surfaceAlt, color: c),
        ),
      ]),
    );
  }
}
