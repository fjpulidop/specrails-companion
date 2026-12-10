import 'dart:async';

import '../../data/mcp_client.dart';
import '../../data/models.dart';

/// What a search hit is, in the order the results list them.
enum SearchKind { project, mission, spec, run, file }

/// One thing the search found, with what opening it needs.
class SearchHit {
  final SearchKind kind;
  final String title;

  /// A line under the title: where it matched, its status, its path.
  final String? detail;
  final String? projectId;
  final String? projectName;

  /// The thing's own id: mission id, spec number, run id, file path.
  final String? id;

  /// A file's repository, when Desktop says it.
  final String? repository;
  final String? status;
  const SearchHit({required this.kind, required this.title, this.detail, this.projectId, this.projectName, this.id, this.repository, this.status});
}

/// Everything a query finds, by kind; a kind whose search failed is empty.
class SearchResults {
  final String query;
  final Map<SearchKind, List<SearchHit>> byKind;
  const SearchResults(this.query, this.byKind);
  bool get isEmpty => byKind.values.every((hits) => hits.isEmpty);
  List<SearchHit> of(SearchKind kind) => byKind[kind] ?? const [];
}

List<Map> _items(McpEnvelope env) => env.ok && env.data['items'] is List ? [for (final i in env.data['items'] as List) if (i is Map) i] : const [];

/// Searches everything Desktop's MCP can search, at once: the projects (by
/// name), the missions (titles and messages), and per project its specs
/// (title, summary, body, labels, comments), its runs (their logs) and its
/// files (by name or path). Each part answers on its own: one failing (an
/// older Desktop, a tier off, a project the device may not see) leaves the
/// others.
Future<SearchResults> searchEverything(McpClient client, List<Project> projects, String query) async {
  final q = query.trim();
  if (q.isEmpty) return SearchResults(q, const {});
  final needle = q.toLowerCase();
  Project? projectOf(Object? selector) {
    final s = '${selector ?? ''}';
    return projects.where((p) => p.id == s || p.slug == s).firstOrNull;
  }

  Future<List<SearchHit>> safe(Future<List<SearchHit>> Function() run) async {
    try {
      return await run();
    } catch (_) {
      return const [];
    }
  }

  final projectHits = [
    for (final p in projects)
      if (p.name.toLowerCase().contains(needle) || (p.slug ?? '').toLowerCase().contains(needle))
        SearchHit(kind: SearchKind.project, title: p.name, projectId: p.id, projectName: p.name, detail: p.repositoryNames.length > 1 ? p.repositoryNames.join(' · ') : null),
  ];

  final missions = safe(() async {
    final env = await client.call('specrails_missions', {'action': 'search', 'query': q, 'limit': 20});
    return [
      for (final m in _items(env))
        if (m['ref'] is String)
          SearchHit(
            kind: SearchKind.mission,
            title: '${m['title'] ?? refId(m['ref'])}',
            detail: m['snippet'] is String ? m['snippet'] as String : null,
            projectId: projectOf(m['project'])?.id,
            projectName: projectOf(m['project'])?.name,
            id: refId(m['ref']),
            status: m['status'] is String ? m['status'] as String : null,
          ),
    ];
  });

  Future<List<SearchHit>> perProject(Future<List<SearchHit>> Function(Project p) run) async {
    final all = await Future.wait([for (final p in projects) safe(() => run(p))]);
    return [for (final hits in all) ...hits];
  }

  final specs = perProject((p) async {
    final env = await client.call('specrails_specs', {'action': 'search', 'project': p.id, 'query': q, 'limit': 8});
    return [
      for (final s in _items(env))
        if (s['ref'] is String)
          SearchHit(
            kind: SearchKind.spec,
            title: '#${refId(s['ref'])} · ${s['title'] ?? ''}',
            detail: s['snippet'] is String ? s['snippet'] as String : null,
            projectId: p.id,
            projectName: p.name,
            id: refId(s['ref']),
            status: s['status'] is String ? s['status'] as String : null,
          ),
    ];
  });

  final runs = perProject((p) async {
    final env = await client.call('specrails_runs', {'action': 'list', 'project': p.id, 'filter': {'q': q}, 'limit': 5});
    return [
      for (final r in _items(env))
        if (r['ref'] is String)
          SearchHit(
            kind: SearchKind.run,
            title: '${r['title'] ?? r['command'] ?? refId(r['ref'])}',
            projectId: p.id,
            projectName: p.name,
            id: refId(r['ref']),
            status: r['status'] is String ? r['status'] as String : null,
          ),
    ];
  });

  final files = perProject((p) async {
    final env = await client.call('specrails_integrations', {'action': 'code_find', 'project': p.id, 'query': q, 'limit': 8});
    return [
      for (final f in _items(env))
        if (f['path'] is String && !(f['path'] as String).startsWith('/') && f['kind'] != 'dir')
          SearchHit(
            kind: SearchKind.file,
            title: (f['path'] as String).split('/').last,
            detail: f['path'] as String,
            projectId: p.id,
            projectName: p.name,
            id: f['path'] as String,
            repository: f['repositoryId'] is String ? f['repositoryId'] as String : null,
          ),
    ];
  });

  final parts = await Future.wait([missions, specs, runs, files]);
  return SearchResults(q, {
    SearchKind.project: projectHits,
    SearchKind.mission: parts[0],
    SearchKind.spec: parts[1],
    SearchKind.run: parts[2],
    SearchKind.file: parts[3],
  });
}
