import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/ai_quota_provider.dart';
import '../../data/ai_quotas.dart';
import '../../data/cloud/cloud_orders.dart' show OrderPlace;
import '../../data/cloud/cloud_providers.dart';
import '../../data/providers.dart';
import '../cloud/order_words.dart' show orderComputer;
import 'usage_pill.dart' show providerName;

Color _tone(BuildContext context, num? value) => switch (value) {
  null => context.colors.textMuted,
  >= 90 => context.colors.danger,
  >= 70 => context.colors.warning,
  _ => context.colors.success,
};

String _time(BuildContext context, DateTime local) => MaterialLocalizations.of(context).formatTimeOfDay(
  TimeOfDay.fromDateTime(local),
  alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
);

String _date(BuildContext context, DateTime local) =>
    '${MaterialLocalizations.of(context).formatShortDate(local)} · ${_time(context, local)}';

/// That what is shown is not of now, by saying when it is of.
String _readWords(BuildContext context, AiQuota quota) {
  if (quota.renewed) return context.tr('From the previous period');
  final at = quota.readAt;
  if (at == null) return context.tr('Out of date');
  final now = DateTime.now(), time = {'time': _time(context, at)};
  if (DateUtils.isSameDay(at, now)) return context.trf('Data from today, {time}', time);
  if (DateUtils.isSameDay(at, DateTime(now.year, now.month, now.day - 1))) {
    return context.trf('Data from yesterday, {time}', time);
  }
  return context.trf('Data from {time}', {'time': _date(context, at)});
}

String _blockLabel(BuildContext context, AiQuota quota) {
  final label = quota.blockedUntil == null
      ? context.tr('Blocked')
      : context.trf('Blocked until {time}', {'time': _date(context, quota.blockedUntil!)});
  return quota.blockStale ? '$label · ${context.tr('Out of date')}' : label;
}

class _Symbol extends StatelessWidget {
  final String? provider;
  final double size;
  const _Symbol(this.provider, this.size);

  @override
  Widget build(BuildContext context) {
    final color = context.colors.textPrimary;
    return switch (provider) {
      'claude' || 'codex' => Image.asset(
        'assets/providers/$provider.png',
        width: size,
        height: size,
        color: color,
        excludeFromSemantics: true,
      ),
      null => Icon(Icons.speed_rounded, size: size, color: color),
      _ => Text(
        providerName(provider!).characters.first,
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: size * .85, color: color),
      ),
    };
  }
}

/// Reserve the same width for 0%, 100% and a missing reading so neither
/// the title nor the menu moves as the two asynchronous reads arrive.
class AiQuotaButton extends ConsumerStatefulWidget {
  static const width = 62.0;
  final QuotaScope scope;
  const AiQuotaButton(this.scope, {super.key});

  @override
  ConsumerState<AiQuotaButton> createState() => _AiQuotaButtonState();
}

class _AiQuotaButtonState extends ConsumerState<AiQuotaButton> {
  // The sheet is a separate route. Keep its selection in sync if the first
  // snapshot arrives, or Desktop switches engine, while it is open.
  late final _scope = ValueNotifier(widget.scope);

  @override
  void didUpdateWidget(AiQuotaButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scope != oldWidget.scope) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scope.value = widget.scope;
      });
    }
  }

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(aiQuotasProvider(widget.scope)).firstOrNull;
    final value = selected?.percent;
    final blocked = selected?.blocked == true;
    final stale = value == null ? selected?.usageStale == true : selected?.percentStale == true;
    final color = stale ? context.colors.textMuted : _tone(context, value);
    final label = [
      context.tr('AI quotas'),
      if (selected != null) providerName(selected.provider),
      if (value != null) '${value.round()}%' else context.tr('No data'),
      if (stale) _readWords(context, selected!),
      if (blocked) _blockLabel(context, selected!),
    ].join(', ');
    void open() {
      HapticFeedback.selectionClick();
      ref.invalidate(projectProvidersProvider(widget.scope.project));
      refreshQuotas(ref, widget.scope);
      showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: context.colors.background,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => ValueListenableBuilder(valueListenable: _scope, builder: (_, scope, _) => _QuotaSheet(scope)),
      );
    }

    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: open,
      child: InkResponse(
        key: const ValueKey('ai-quotas'),
        onTap: open,
        child: SizedBox(
          width: AiQuotaButton.width,
          height: isApple(context) ? 44 : 48,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _Symbol(selected?.provider, 17),
                      if (blocked || stale)
                        Positioned(
                          right: -3,
                          bottom: -5,
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: context.colors.surfaceAlt, shape: BoxShape.circle),
                            child: Icon(
                              blocked ? Icons.lock_rounded : Icons.schedule_rounded,
                              size: 12,
                              color: blocked ? context.colors.danger : context.colors.textMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (value != null) ...[
                    const SizedBox(width: 5),
                    AnimatedDefaultTextStyle(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      style: DefaultTextStyle.of(context).style.copyWith(
                        color: color,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.3,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      child: Text('${value.round()}%', maxLines: 1),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuotaSheet extends ConsumerWidget {
  final QuotaScope scope;
  const _QuotaSheet(this.scope);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quotas = ref.watch(aiQuotasProvider(scope));
    final loading = ref.watch(scopedQuotaReadsProvider(scope)) == null;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: const AppText(
                  'AI quotas',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 21, letterSpacing: -.5),
                ),
              ),
              if (ref.watch(quotaPlaceProvider(scope)) case final place?)
                Padding(
                  key: const ValueKey('ai-quotas-computer'),
                  padding: const EdgeInsets.only(top: 2),
                  child: _Computer(place),
                ),
              const SizedBox(height: 18),
              if (loading)
                const AppText('Loading quotas…')
              else if (quotas.isEmpty)
                const AppText('No providers available')
              else
                for (final quota in quotas) ...[
                  if (quota != quotas.first) const Divider(height: 40),
                  _ProviderSection(quota),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Whose quotas they are, and whether that computer has gone silent: then they stay as it left them.
class _Computer extends ConsumerWidget {
  final OrderPlace place;
  const _Computer(this.place);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Without the cloud, or on a direct line, how long ago the cloud heard of it says nothing.
    final isUnknown = ref.watch(cloudProvider.select((view) => view.state.offline || view.state.live.contains(place.id)));
    final isSilent = !isUnknown && place.lastSeen != null && !place.isThere(DateTime.now());
    final c = context.colors;
    return Text.rich(
      TextSpan(
        text: orderComputer(context, place.name),
        children: [
          if (isSilent) TextSpan(text: ' · ${context.tr('Not answering')}', style: TextStyle(color: c.warning)),
        ],
      ),
      style: TextStyle(color: c.textMuted, fontSize: 14),
    );
  }
}

class _ProviderSection extends StatelessWidget {
  final AiQuota quota;
  const _ProviderSection(this.quota);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final general = quota.windows.where((w) => w.model == null);
    final models = quota.windows.where((w) => w.model != null);
    final mixed = quota.windows.any((w) => w.stale) && quota.windows.any((w) => !w.stale);
    final old = mixed ? _readWords(context, quota) : null;
    final caption = TextStyle(color: c.textMuted, fontSize: 13, fontWeight: FontWeight.w500);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _Symbol(quota.provider, 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                providerName(quota.provider),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ),
            if (quota.plan case final plan?)
              Expanded(
                child: Text(plan.replaceAll('_', ' '), style: caption, textAlign: TextAlign.end),
              ),
          ],
        ),
        if (quota.blocked)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_blockLabel(context, quota), style: caption.copyWith(color: c.danger)),
          ),
        if (quota.usageStale && !mixed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_readWords(context, quota), style: caption.copyWith(color: c.warning)),
          ),
        if (quota.signIn case final signIn?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              switch (signIn) {
                QuotaSignIn.closed => context.tr('Not signed in on that computer, or the session has expired.'),
                QuotaSignIn.expired => context.trf('The session on that computer has expired. It renews by itself when {agent} works there.', {'agent': providerName(quota.provider)}),
              },
              style: caption,
            ),
          )
        else if (general.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: AppText('No data', style: caption),
          ),
        for (final period in general) _Period(period, old),
        if (models.isNotEmpty) ...[
          const SizedBox(height: 16),
          AppText('By model', style: caption),
          for (final period in models) _Period(period, old),
        ],
      ],
    );
  }
}

class _Period extends StatelessWidget {
  final QuotaWindow period;

  /// What an old one says of itself. Null: it is said once, of all of them.
  final String? old;
  const _Period(this.period, this.old);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = switch (period.label.toLowerCase()) {
      'session' || '5h' || '5-hour window' => context.tr('Session'),
      'week' || 'weekly' => context.tr('Weekly'),
      'monthly' => context.tr('Monthly'),
      'window' => context.tr('Window'),
      _ => period.label,
    };
    final value = period.percent;
    final color = _tone(context, value);
    final track = c.textMuted.withValues(alpha: .18);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  period.model == null ? label : '${period.model} · $label',
                  style: const TextStyle(fontSize: 15),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value == null ? context.tr('No data') : '${value.round()}%',
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: color,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (value != null)
            TweenAnimationBuilder<double>(
              tween: Tween(end: (value / 100).clamp(0, 1).toDouble()),
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 250),
              builder: (_, fraction, _) => LinearProgressIndicator(
                value: fraction,
                minHeight: 5,
                borderRadius: BorderRadius.circular(3),
                color: color,
                backgroundColor: track,
              ),
            )
          else
            SizedBox(
              height: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(3)),
              ),
            ),
          if (old case final old? when period.stale) ...[
            const SizedBox(height: 5),
            Text(old, style: TextStyle(color: c.warning, fontSize: 12)),
          ],
          if (period.resetsAt case final reset?) ...[
            const SizedBox(height: 5),
            Text(
              context.trf('Resets {time}', {'time': _date(context, reset)}),
              style: TextStyle(color: c.textMuted, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}
