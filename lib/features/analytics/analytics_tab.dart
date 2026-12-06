import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';

/// Surface → series colour. Graphite keeps the chrome hue-free, so the
/// non-state surfaces step through grey levels; the remaining ones reuse the
/// functional hues so every series stays distinguishable.
Color _surfaceColor(BuildContext context, String s) => switch (s) {
  'job' => context.colors.primary,
  'quick-spec' => context.colors.secondary,
  'explore-spec' => context.colors.textMuted,
  'ai-edit' => context.colors.success,
  'file-summary' => context.colors.warning,
  'smash' => context.colors.danger,
  _ => context.colors.textMuted.withValues(alpha: .55),
};

String _compact(num n) {
  if (n >= 1e9) return '${(n / 1e9).toStringAsFixed(1)}B';
  if (n >= 1e6) return '${(n / 1e6).toStringAsFixed(1)}M';
  if (n >= 1e3) return '${(n / 1e3).toStringAsFixed(1)}k';
  return n.toStringAsFixed(0);
}

String _engineLabel(String? p) => p == null
    ? 'All'
    : (p == 'claude' ? 'Claude' : (p == 'codex' ? 'Codex' : p));

class AnalyticsTab extends ConsumerStatefulWidget {
  final String projectId;
  const AnalyticsTab({super.key, required this.projectId});
  @override
  ConsumerState<AnalyticsTab> createState() => _AnalyticsTabState();
}

class _AnalyticsTabState extends ConsumerState<AnalyticsTab> {
  String? _provider; // null = all engines
  String _period = '30d';

  @override
  Widget build(BuildContext context) {
    final pid = widget.projectId;
    final providers = ref
        .watch(projectProvidersProvider(pid))
        .maybeWhen(data: (l) => l, orElse: () => const <String>[]);
    final key = (pid: pid, provider: _provider, period: _period);
    final spending = ref.watch(spendingProvider(key));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: SegmentedButton<String>(
            key: const ValueKey('analytics-period'),
            segments: [
              for (final p in const ['7d', '30d', '90d'])
                ButtonSegment(value: p, label: Text(context.trf('{days} days', {'days': p.replaceAll('d', '')}))),
            ],
            selected: {_period},
            onSelectionChanged: (s) => setState(() => _period = s.first),
          ),
        ),
        if (providers.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final p in <String?>[null, ...providers])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(
                        p == null ? context.tr('All') : _engineLabel(p),
                      ),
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
              error: (e, _) => ListView(
                children: [
                  const SizedBox(height: 120),
                  EmptyState(icon: Icons.cloud_off, message: '$e'),
                ],
              ),
              data: (s) => ListView(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppText(
                          'Your project, at a glance',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          context.trf('Activity and AI usage · last {days} days', {'days': _period.replaceAll('d', '')}),
                          style: TextStyle(color: context.colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  _Hero(s: s, days: _period.replaceAll('d', '')),
                  const SizedBox(height: 8),
                  _KpiRow(s: s),
                  const SizedBox(height: 16),
                  if (s.daily.isNotEmpty) _DailyChart(daily: s.daily),
                  if (s.totalRuns == 0 && s.daily.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: AppText(
                        'Your activity will appear here after the first run.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  if (s.bySurface.isNotEmpty)
                    _Breakdown(
                      title: 'By surface',
                      items: s.bySurface,
                      total: s.totalCostUsd,
                      colored: true,
                    ),
                  if (s.byModel.isNotEmpty)
                    _Breakdown(
                      title: 'By model',
                      items: s.byModel,
                      total: s.totalCostUsd,
                      colored: false,
                    ),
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
  final String days;
  const _Hero({required this.s, this.days = '30'});
  @override
  Widget build(BuildContext context) {
    final c = context.colors, d = s.deltaPct;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            c.primary.withValues(alpha: .18),
            c.secondary.withValues(alpha: .08),
          ],
        ),
        border: Border.all(color: c.primary.withValues(alpha: .25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_outlined, color: c.primary, size: 20),
              const SizedBox(width: 8),
              const Expanded(child: AppText('AI spend')),
            ],
          ),
          const SizedBox(height: 14),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '\$${s.totalCostUsd.toStringAsFixed(2)}',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 44,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.5,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                context.trf('Last {days} days · USD', {'days': days}),
                style: TextStyle(color: c.textMuted, fontSize: 12),
              ),
              if (d != null)
                Text(
                  '${d >= 0 ? '↑' : '↓'} ${d.abs().toStringAsFixed(0)}% ${context.tr('vs previous period')}',
                  style: TextStyle(
                    color: d >= 0 ? c.warning : c.success,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KpiRow extends StatelessWidget {
  final SpendingSummary s;
  const _KpiRow({required this.s});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget kpi(
      String label,
      String value,
      IconData icon,
      Color tone,
      double width,
    ) => SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: tone),
            const SizedBox(height: 12),
            Text(
              value,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            AppText(label, style: TextStyle(color: c.textMuted, fontSize: 12)),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: LayoutBuilder(
        builder: (context, size) {
          final width = (size.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              kpi(
                'Runs',
                '${s.totalRuns}',
                Icons.play_circle_outline,
                c.primary,
                width,
              ),
              kpi(
                'Tokens',
                _compact(s.totalTokens),
                Icons.bolt_outlined,
                c.secondary,
                width,
              ),
              kpi(
                'Average per run',
                '\$${s.avgCostPerRun.toStringAsFixed(2)}',
                Icons.toll_outlined,
                c.primary,
                width,
              ),
              kpi(
                'Failure rate',
                s.totalRuns == 0
                    ? '—'
                    : '${(s.failureRate * 100).toStringAsFixed(0)}%',
                Icons.monitor_heart_outlined,
                s.failureRate > 0 ? c.danger : c.success,
                width,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DailyChart extends StatefulWidget {
  final List<DailyPoint> daily;
  const _DailyChart({required this.daily});
  @override
  State<_DailyChart> createState() => _DailyChartState();
}

class _DailyChartState extends State<_DailyChart> {
  int? selected;
  @override
  void didUpdateWidget(covariant _DailyChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.daily != widget.daily) selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final pts = widget.daily.length > 90
        ? widget.daily.sublist(widget.daily.length - 90)
        : widget.daily;
    if (pts.isEmpty) return const SizedBox.shrink();
    final maxV = pts.fold<double>(0, (m, p) => p.costUsd > m ? p.costUsd : m);
    final index = (selected ?? pts.length - 1).clamp(0, pts.length - 1),
        point = pts[index],
        c = context.colors;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppText(
              'Daily activity',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            const SizedBox(height: 4),
            AppText(
              'Touch or slide to explore',
              style: TextStyle(color: c.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(point.date, style: TextStyle(color: c.textMuted)),
                ),
                Text(
                  '\$${point.costUsd.toStringAsFixed(2)}',
                  style: TextStyle(
                    color: c.primary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, bounds) {
                void pick(double x) => setState(
                  () => selected = (x / bounds.maxWidth * pts.length)
                      .floor()
                      .clamp(0, pts.length - 1),
                );
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (e) => pick(e.localPosition.dx),
                  onHorizontalDragUpdate: (e) => pick(e.localPosition.dx),
                  child: SizedBox(
                    height: 130,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 0; i < pts.length; i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: Container(
                                height: maxV > 0
                                    ? (pts[i].costUsd / maxV * 124).clamp(
                                        3,
                                        124,
                                      )
                                    : 3,
                                decoration: BoxDecoration(
                                  color: i == index
                                      ? c.primary
                                      : c.primary.withValues(alpha: .2),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(5),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (pts.length > 1)
              Slider(
                value: index.toDouble(),
                min: 0,
                max: (pts.length - 1).toDouble(),
                divisions: pts.length - 1,
                label: '${point.date} · \$${point.costUsd.toStringAsFixed(2)}',
                semanticFormatterCallback: (v) =>
                    '${pts[v.round()].date}: ${pts[v.round()].costUsd.toStringAsFixed(2)} USD',
                onChanged: (v) => setState(() => selected = v.round()),
              ),
          ],
        ),
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  final String title;
  final List<SurfaceSpend> items;
  final double total;
  final bool colored;
  const _Breakdown({
    required this.title,
    required this.items,
    required this.total,
    required this.colored,
  });
  @override
  Widget build(BuildContext context) {
    final sorted = [...items]..sort((a, b) => b.costUsd.compareTo(a.costUsd));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(
              title,
              style: TextStyle(
                color: context.colors.textMuted,
                fontSize: 11,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 12),
            for (final it in sorted) _row(context, it),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, SurfaceSpend it) {
    final frac = total > 0 ? (it.costUsd / total).clamp(0.0, 1.0) : 0.0;
    final c = colored
        ? _surfaceColor(context, it.surface)
        : context.colors.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(it.surface, style: const TextStyle(fontSize: 13)),
              ),
              Text(
                '\$${it.costUsd.toStringAsFixed(2)} · ${(frac * 100).toStringAsFixed(0)}%',
                style: TextStyle(color: context.colors.textMuted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 6,
              backgroundColor: context.colors.surfaceAlt,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}
