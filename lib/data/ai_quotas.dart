import 'mcp_client.dart';

class QuotaWindow {
  final String label;
  final String? model;
  final num? percent;
  final DateTime? resetsAt;
  final bool stale;

  const QuotaWindow({required this.label, this.model, this.percent, this.resetsAt, this.stale = false});
}

/// [closed]: nobody is signed in there. [expired]: they are, and the agent renews it by itself when it works.
enum QuotaSignIn { closed, expired }

class AiQuota {
  final String provider;
  final String? plan;

  /// Highest fresh account reading, falling back to the highest older reading.
  final num? percent;
  final bool percentStale;

  /// Meters and refusals come from independent reads and may age separately.
  final bool usageStale, blockStale, blocked;
  bool get stale => usageStale || blockStale;
  final DateTime? blockedUntil;
  final List<QuotaWindow> windows;

  /// When its computer read them, or last saw that they were still so. Null when it does not say.
  final DateTime? readAt;

  /// They were read a moment ago, but a period has ended since: what is old is of that period.
  final bool renewed;

  /// Why it is not read now, when it is for the sign-in of that computer. Null: it is not for that.
  final QuotaSignIn? signIn;

  const AiQuota({
    required this.provider,
    this.plan,
    this.percent,
    this.percentStale = false,
    this.usageStale = false,
    this.blockStale = false,
    this.blocked = false,
    this.blockedUntil,
    this.windows = const [],
    this.readAt,
    this.renewed = false,
    this.signIn,
  });
}

String? _text(Object? value) => value is String && value.trim().isNotEmpty ? value.trim() : null;
DateTime? _local(Object? value) => value is String ? DateTime.tryParse(value)?.toLocal() : null;
Iterable<Map> _rows(Object? value) => value is List ? value.whereType<Map>() : const [];

Map<String, Map> _providers(McpEnvelope response) => {
  if (response.ok)
    for (final row in _rows(response.data['providers'])) ?_text(row['provider']): row,
};

/// Desktop normally supplies a model name. Some windows observed during a
/// turn carry only the subscription reader's original bucket id.
String? _model(String provider, String id, String? name) {
  if (name == null) {
    if (id.startsWith('model:')) {
      name = _text(id.substring('model:'.length));
    } else if (provider == 'claude') {
      if (id == 'fable_weekly' || id == 'fable_seven_day') return 'Fable';
      if (id.startsWith('seven_day_')) name = _text(id.substring('seven_day_'.length));
    } else if (provider == 'codex') {
      final group = RegExp(r'^(.+):(primary|secondary)$').firstMatch(id)?.group(1);
      if (group != 'codex') name = group;
    }
  }
  if (provider == 'claude' && name != null) return name[0].toUpperCase() + name.substring(1);
  return name;
}

String _label(Map row, String id) {
  final label = _text(row['label']);
  if (label != null) return label;
  if (row['minutes'] == 300 || id == 'five_hour' || id == '5h') return 'session';
  if (row['minutes'] == 43200) return 'monthly';
  if (row['minutes'] == 10080 || id == 'week' || id.startsWith('seven_day') || id.startsWith('fable_') || id.startsWith('model:')) {
    return 'weekly';
  }
  return 'window';
}

/// Joins the two specrails_insights reads. The first entry is the indicator
/// and the remaining entries are the other providers to show in the sheet.
/// The quota summary includes model limits and refusals in usedPct, so only
/// usage windows can supply an account percentage.
List<AiQuota> aiQuotas({
  required McpEnvelope usage,
  required McpEnvelope quota,
  required List<String> configured,
  String? active,
  required DateTime now,
  bool usageFailed = false,
  bool quotaFailed = false,
}) {
  final meters = _providers(usage);
  final limits = _providers(quota);
  final current = _text(active);
  final known = {for (final id in configured) ?_text(id), ?current};
  final result = <AiQuota>[];
  for (final provider in {...known, ...meters.keys, ...limits.keys}) {
    final meter = meters[provider];
    final limit = limits[provider];
    final until = _local(limit?['rejectedUntil']);
    final indefinite = limit?['rejectedIndefinitely'] == true;
    final blocked = indefinite || (until != null ? until.isAfter(now) : limit?['level'] == 'rejected');
    final spend = meter?['spend'];
    final windows = [
      ..._rows(meter?['windows']),
      if (spend is Map && spend['limitStatus'] == 'limited') {...spend, 'label': 'monthly'},
    ].map((row) => (row, _local(row['resetsAt']))).toList();

    // Desktop marks a whole snapshot stale when any one window expires.
    // Isolate that case only for a recent, successful observation.
    final expired = windows.any((w) => w.$2?.isAfter(now) == false);
    final observed = _local(meter?['observedAt']);
    final old = observed != null && now.difference(observed) >= const Duration(minutes: 5);
    final isolatedReset = expired && observed != null && !observed.isAfter(now) && !old && meter?['issue'] == null;
    final usageStale = old || (usageFailed && meter != null) || (meter?['freshness'] == 'stale' && !isolatedReset);

    final general = <QuotaWindow>[], models = <QuotaWindow>[];
    num? freshMax, staleMax;
    for (final (row, reset) in windows) {
      final id = _text(row['id']) ?? '';
      final model = _model(provider, id, _text(row['model']));
      final raw = row['usedPct'];
      final percent = raw is num && raw.isFinite && raw >= 0 ? raw : null;
      final elapsed = reset != null && !reset.isAfter(now);
      final period = QuotaWindow(
        label: _label(row, id),
        model: model,
        percent: percent,
        resetsAt: elapsed ? null : reset,
        stale: usageStale || elapsed,
      );
      if (model != null) {
        models.add(period);
      } else {
        general.add(period);
        if (percent == null) continue;
        if (period.stale) {
          if (staleMax == null || percent > staleMax) staleMax = percent;
        } else if (freshMax == null || percent > freshMax) {
          freshMax = percent;
        }
      }
    }
    // Both endpoints list placeholders for engines that may not be installed.
    if (!known.contains(provider) && meter?['availability'] != 'available' && windows.isEmpty && !blocked && limit?['usedPct'] is! num) {
      continue;
    }
    result.add(
      AiQuota(
        provider: provider,
        plan: _text(meter?['plan']),
        percent: freshMax ?? staleMax,
        percentStale: freshMax == null && staleMax != null,
        usageStale: usageStale || expired,
        blockStale: quotaFailed && blocked,
        blocked: blocked,
        blockedUntil: blocked && !indefinite ? until : null,
        windows: [...general, ...models],
        readAt: observed,
        renewed: expired && !usageStale,
        signIn: switch (meter?['issue']) {
          {'code': 'sign-in-expired'} => QuotaSignIn.expired,
          _ => meter?['availability'] == 'signed-out' ? QuotaSignIn.closed : null,
        },
      ),
    );
  }

  int rank(AiQuota row) {
    if (row.provider == current) return 0;
    if (row.percent == null) return 3;
    return row.percentStale ? 2 : 1;
  }

  result.sort((a, b) {
    final priority = rank(a).compareTo(rank(b));
    if (priority != 0) return priority;
    final usage = (b.percent ?? 0).compareTo(a.percent ?? 0);
    return usage != 0 ? usage : a.provider.compareTo(b.provider);
  });
  return result;
}
