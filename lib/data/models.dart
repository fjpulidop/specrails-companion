// Hand-written DTOs for v1. The drift-proof generator (scripts/generate-mobile-
// types.mjs in the desktop repo) will replace these from server/types.ts later; the
// parsers are deliberately tolerant of camelCase/snake_case + missing fields so a
// schema tweak never crashes the app.

double? _toDouble(dynamic v) => v == null ? null : (v as num).toDouble();
int? _toInt(dynamic v) => v == null ? null : (v as num).toInt();

class Project {
  final String id;
  final String name;
  final List<String> providers;
  final List<String> repositoryNames;

  /// Desktop's short project name, used in MCP refs (`mission:<id>`, `delivery:<slug>/<id>`).
  final String? slug;

  /// The cloud profile it belongs to, where the source says it.
  final ({String id, String name})? profile;
  Project({required this.id, required this.name, required this.providers, this.repositoryNames = const [], this.slug, this.profile});
  factory Project.fromJson(Map<String, dynamic> m) => Project(
        id: (m['id'] ?? '').toString(),
        slug: m['slug'] is String ? m['slug'] as String : null,
        name: (m['name'] ?? m['slug'] ?? 'Project').toString(),
        providers: companionProviders(m['providers']),
        profile: _profile(m['profile']),
        repositoryNames: m['repositories'] is List ? (m['repositories'] as List).whereType<Map>().map((e) => '${e['name'] ?? 'Repository'}').toList() : const [],
      );

  static ({String id, String name})? _profile(Object? raw) =>
      raw is Map && raw['id'] is String && raw['name'] is String ? (id: raw['id'] as String, name: raw['name'] as String) : null;

  /// A `specrails_projects(list, view:'detail')` item: the same fields, the
  /// repositories as objects with their names.
  factory Project.fromMcp(Map<String, dynamic> m) => Project.fromJson({...m, 'id': m['id'] ?? refId(m['ref'])});
}

/// The projects under the profile they belong to, as the menu lists them: one
/// group without a name when all are in the same one, or in none.
List<({String? profile, List<Project> projects})> projectsByProfile(List<Project> projects) {
  final groups = <String?, List<Project>>{};
  for (final project in projects) {
    (groups[project.profile?.id] ??= []).add(project);
  }
  return [for (final group in groups.values) (profile: groups.length > 1 ? group.first.profile?.name : null, projects: group)];
}

/// The id a v2 ref names: its last segment, percent-decoded
/// (`spec:shop/12` → `12`, `run:shop/a%2Fb` → `a/b`, `mission:c1` → `c1`).
/// A bare id comes back as is.
String refId(Object? ref) {
  final s = '${ref ?? ''}';
  final slash = s.lastIndexOf('/');
  final colon = s.indexOf(':');
  final tail = slash >= 0 ? s.substring(slash + 1) : (colon >= 0 && RegExp(r'^[a-z]+:').hasMatch(s) ? s.substring(colon + 1) : s);
  try {
    return Uri.decodeComponent(tail);
  } catch (_) {
    return tail;
  }
}

/// A spec ref's number (`spec:shop/12` → 12), or null.
int? refNumber(Object? ref) => ref is num ? ref.toInt() : int.tryParse(refId(ref));

class Ticket {
  final int id;
  final String title;
  final String description;
  final String status;
  final String? priority;
  final List<String> labels;
  final List<String> repositoryIds;
  final String? source;
  Ticket({required this.id, required this.title, required this.description, required this.status, this.priority, required this.labels, this.repositoryIds = const [], this.source});

  /// A `specrails_specs(list)` item. The list carries no body: [description]
  /// is empty and the screens read it with `specrails_specs(get)` when shown.
  factory Ticket.fromMcp(Map<String, dynamic> m) => Ticket(
        id: _toInt(m['id']) ?? refNumber(m['ref']) ?? 0,
        title: (m['title'] ?? '').toString(),
        description: (m['body'] ?? '').toString(),
        status: (m['status'] ?? 'todo').toString(),
        priority: m['priority']?.toString(),
        labels: [for (final l in (m['labels'] is List ? m['labels'] as List : const [])) '$l'],
        repositoryIds: [for (final r in (m['repositories'] is List ? m['repositories'] as List : const [])) if (r is String) r],
        source: m['source'] is String ? m['source'] as String : null,
      );
}

class SurfaceSpend {
  final String surface;
  final int count;
  final double costUsd;
  SurfaceSpend({required this.surface, required this.count, required this.costUsd});
}

class DailyPoint {
  final String date;
  final double costUsd;
  DailyPoint({required this.date, required this.costUsd});
}

/// A project's AI spend (spend only: no run counts, success rates or durations).
class SpendingSummary {
  final double totalCostUsd;
  /// Of [totalCostUsd], the part priced from the rate card (not provider-reported).
  final double estimatedUsd;
  /// Ledger rows of the window, priced or not (only tells "nothing yet" apart).
  final int totalRuns;
  final int totalTokens;
  final double? deltaPct;
  /// Spend by category (implementation, missions, specs, code, support); `surface` holds the category.
  final List<SurfaceSpend> byCategory;
  final List<SurfaceSpend> byModel;
  final List<DailyPoint> daily;
  SpendingSummary({
    required this.totalCostUsd,
    this.estimatedUsd = 0,
    required this.totalRuns,
    required this.totalTokens,
    required this.deltaPct,
    required this.byCategory,
    required this.byModel,
    required this.daily,
  });
  factory SpendingSummary.empty() => SpendingSummary(
        totalCostUsd: 0,
        totalRuns: 0,
        totalTokens: 0,
        deltaPct: null,
        byCategory: const [],
        byModel: const [],
        daily: const [],
      );
  /// `specrails_insights(spend, project, view:'detail')`.
  factory SpendingSummary.fromMcp(Map<String, dynamic> m) {
    List<Map> rows(Object? v) => [for (final e in (v is List ? v : const [])) if (e is Map) e];
    final previous = m['previous'] is Map ? m['previous'] as Map : const {};
    return SpendingSummary(
      totalCostUsd: _toDouble(m['usd']) ?? 0,
      estimatedUsd: _toDouble(m['estimatedUsd']) ?? 0,
      totalRuns: _toInt(m['runs']) ?? 0,
      totalTokens: _toInt(m['tokens']) ?? 0,
      deltaPct: _toDouble(previous['deltaPct']),
      byCategory: [for (final e in rows(m['byCategory'])) SurfaceSpend(surface: '${e['category'] ?? '—'}', count: 0, costUsd: _toDouble(e['usd']) ?? 0)],
      byModel: [for (final e in rows(m['byModel'])) SurfaceSpend(surface: '${e['model'] ?? '—'}', count: _toInt(e['runs']) ?? 0, costUsd: _toDouble(e['usd']) ?? 0)],
      daily: _everyDay(
        [for (final e in rows(m['timeline'])) DailyPoint(date: '${e['date'] ?? ''}', costUsd: _toDouble(e['usd']) ?? 0)],
        switch (m['period']) {{'name': final String name} => int.tryParse(name.replaceAll('d', '')) ?? 0, _ => 0},
      ),
    );
  }

  /// With the days in which nothing was spent: the cloud tells only the others.
  static List<DailyPoint> _everyDay(List<DailyPoint> told, int days) {
    if (told.isEmpty || told.length >= days) return told;
    final today = DateTime.now(), spent = {
      for (var i = days; i >= 0; i--) DateTime(today.year, today.month, today.day - i).toIso8601String().substring(0, 10): 0.0,
      for (final one in told) one.date: one.costUsd,
    };
    return [for (final day in spent.keys.toList()..sort()) DailyPoint(date: day, costUsd: spent[day]!)];
  }
}

/// The engines the Companion offers: Claude and Codex. Desktop may list more
/// (Gemini, Kimi…); they are not chosen from the phone.
const companionProviderIds = ['claude', 'codex'];

/// [raw] (Desktop's provider list) narrowed to [companionProviderIds], in
/// Desktop's order.
List<String> companionProviders(Object? raw) => [
  for (final p in (raw is List ? raw : const []))
    if (companionProviderIds.contains('$p')) '$p',
];
