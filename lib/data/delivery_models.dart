import 'mcp_client.dart';

/// A delivery row of `specrails_deliveries(list)`.
class DeliverySummary {
  final String ref;
  final String title;
  final String label;
  final String status;
  final bool needsYou;
  final int specCount;
  /// The specs it delivers, as refs: deliveries of the same specs are
  /// attempts at the same work.
  final List<String> specs;
  /// `failed` when the agents could not implement it.
  final String? outcome;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  const DeliverySummary({
    required this.ref,
    required this.title,
    required this.label,
    required this.status,
    this.needsYou = false,
    this.specCount = 0,
    this.specs = const [],
    this.outcome,
    this.createdAt,
    this.updatedAt,
  });

  bool get failed => outcome == 'failed';

  /// The specs as one key, order aside.
  String get specsKey => ([...specs]..sort()).join(',');

  static DeliverySummary? fromJson(Object? raw) {
    if (raw is! Map || raw['ref'] is! String) return null;
    return DeliverySummary(
      ref: raw['ref'] as String,
      title: '${raw['title'] ?? raw['ref']}',
      label: '${raw['label'] ?? raw['status'] ?? ''}',
      status: '${raw['status'] ?? ''}',
      needsYou: raw['needsYou'] == true,
      specCount: raw['specs'] is List ? (raw['specs'] as List).length : 0,
      specs: [for (final s in (raw['specs'] is List ? raw['specs'] as List : const [])) '$s'],
      outcome: raw['outcome'] is String ? raw['outcome'] as String : null,
      createdAt: parseDeskTime(raw['createdAt']),
      updatedAt: parseDeskTime(raw['updatedAt']),
    );
  }
}

/// Desktop times come as ISO (`…Z`) or as SQLite's `2026-12-07 12:36:33`,
/// which is UTC without saying so.
DateTime? parseDeskTime(Object? raw) {
  final text = '${raw ?? ''}'.trim();
  if (text.isEmpty) return null;
  final iso = text.replaceFirst(' ', 'T');
  final zoned = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(iso);
  return DateTime.tryParse(zoned ? iso : '${iso}Z')?.toLocal();
}

class ChangedFile {
  final String path;
  final String status;
  final int additions;
  final int deletions;
  const ChangedFile({required this.path, required this.status, this.additions = 0, this.deletions = 0});

  static ChangedFile? fromJson(Object? raw) {
    if (raw is! Map || raw['path'] is! String) return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    return ChangedFile(path: raw['path'] as String, status: '${raw['status'] ?? 'modified'}', additions: n(raw['add']), deletions: n(raw['del']));
  }
}

class DiffHunk {
  final String header;
  final List<String> lines;
  const DiffHunk(this.header, this.lines);
}

class FileDiff {
  final String path;
  final bool binary;
  final List<DiffHunk> hunks;
  final String? cursor;
  const FileDiff({required this.path, this.binary = false, this.hunks = const [], this.cursor});

  static FileDiff fromEnvelope(McpEnvelope env, String path) {
    final raw = env.data['file_diff'] is Map ? env.data['file_diff'] as Map : const {};
    return FileDiff(
      path: '${raw['path'] ?? path}',
      binary: raw['binary'] == true,
      hunks: [
        for (final h in (raw['hunks'] is List ? raw['hunks'] as List : const []))
          if (h is Map) DiffHunk('${h['header'] ?? ''}', '${h['text'] ?? ''}'.split('\n')),
      ],
      cursor: env.cursor,
    );
  }
}

/// One pull request's CI, as `get(fields: ci)` reports it.
class PrCi {
  final String? repository;
  final String? prUrl;
  final int? prNumber;
  final String state;
  final int total;
  final int pending;
  final List<String> failing;
  const PrCi({this.repository, this.prUrl, this.prNumber, this.state = 'unknown', this.total = 0, this.pending = 0, this.failing = const []});

  static PrCi? fromJson(Object? raw) {
    if (raw is! Map) return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    return PrCi(
      repository: raw['repository'] is String && (raw['repository'] as String).isNotEmpty ? raw['repository'] as String : null,
      prUrl: raw['prUrl'] is String ? raw['prUrl'] as String : null,
      prNumber: raw['prNumber'] is num ? (raw['prNumber'] as num).toInt() : null,
      state: '${raw['state'] ?? 'unknown'}',
      total: n(raw['total']),
      pending: n(raw['pending']),
      failing: [for (final f in (raw['failing'] is List ? raw['failing'] as List : const [])) '$f'],
    );
  }
}

/// One line of the review packet (how it was checked, what to look at): a code
/// and the values its sentence needs.
class ReviewFact {
  final String code;
  final Map<String, Object?> values;
  const ReviewFact(this.code, [this.values = const {}]);

  /// `{code, values}` entries, or the plain strings an older Desktop sends
  /// (`filesChanged 3/16/2`, `watch.reviewerFlag`).
  static List<ReviewFact> list(Object? raw) => [
    for (final item in (raw is List ? raw : const []))
      if (item is Map && item['code'] is String)
        ReviewFact(item['code'] as String, {
          if (item['values'] is Map)
            for (final e in (item['values'] as Map).entries) '${e.key}': e.value,
        })
      else if (item is String && item.isNotEmpty)
        _legacy(item),
  ];

  static const _legacyNames = {
    'filesChanged': ['files', 'added', 'removed'],
    'testFilesChanged': ['count'],
    'verificationPassed': ['count'],
    'verificationFailed': ['count'],
  };

  static ReviewFact _legacy(String text) {
    final space = text.indexOf(' ');
    final code = (space < 0 ? text : text.substring(0, space)).replaceFirst(RegExp(r'^(proof|watch)\.'), '');
    final names = _legacyNames[code] ?? const <String>[];
    final parts = space < 0 ? const <String>[] : text.substring(space + 1).split('/');
    return ReviewFact(code, parts.length == names.length ? Map.fromIterables(names, parts) : const {});
  }
}

/// `specrails_deliveries(get)`: the review packet summary and what can be decided.
class DeliveryDetail {
  final String ref;
  final String title;
  final String label;
  final String status;
  final String? base;
  final String? branch;
  final String? loop;
  final String? prUrl;
  final List<({String ref, String? title})> specs;
  final String variant;
  final int succeeded, failed, total;
  final List<String> whatChanged;
  final List<ReviewFact> checks;
  final List<ReviewFact> watchOut;
  final int humanChecks;
  final double? costUsd;
  final String mergeStatus;
  final int conflictFiles;
  final List<McpOffer> offers;
  final String? version;

  const DeliveryDetail({
    required this.ref,
    required this.title,
    required this.label,
    required this.status,
    this.base,
    this.branch,
    this.loop,
    this.prUrl,
    this.specs = const [],
    this.variant = 'neutral',
    this.succeeded = 0,
    this.failed = 0,
    this.total = 0,
    this.whatChanged = const [],
    this.checks = const [],
    this.watchOut = const [],
    this.humanChecks = 0,
    this.costUsd,
    this.mergeStatus = 'unknown',
    this.conflictFiles = 0,
    this.offers = const [],
    this.version,
  });

  factory DeliveryDetail.fromEnvelope(McpEnvelope env) {
    final d = env.data;
    final review = d['review'] is Map ? d['review'] as Map : const {};
    final counts = review['counts'] is Map ? review['counts'] as Map : const {};
    final merge = d['mergePreview'] is Map ? d['mergePreview'] as Map : const {};
    int n(Object? v) => v is num ? v.toInt() : 0;
    String? str(Object? v) => v is String && v.isNotEmpty ? v : null;
    return DeliveryDetail(
      ref: '${d['ref'] ?? ''}',
      title: '${d['title'] ?? d['ref'] ?? ''}',
      label: env.stateLabel ?? '${d['decision'] ?? ''}',
      status: env.stateStatus ?? '',
      base: str(d['base']),
      branch: str(d['branch']),
      loop: str(d['loop']),
      prUrl: str(d['prUrl']),
      specs: [
        for (final s in (d['specs'] is List ? d['specs'] as List : const []))
          if (s is Map) (ref: '${s['ref'] ?? ''}', title: str(s['title'])) else if (s is String) (ref: s, title: null),
      ],
      variant: '${review['variant'] ?? 'neutral'}',
      succeeded: n(counts['succeeded']),
      failed: n(counts['failed']),
      total: n(counts['total']),
      whatChanged: [
        for (final w in (review['whatChanged'] is List ? review['whatChanged'] as List : const []))
          if (w is Map && w['text'] is String && (w['text'] as String).isNotEmpty) w['text'] as String,
      ],
      checks: review['checks'] is List ? ReviewFact.list(review['checks']) : ReviewFact.list(review['verification']),
      watchOut: review['watch'] is List ? ReviewFact.list(review['watch']) : ReviewFact.list(review['watchOut']),
      humanChecks: n(review['humanChecks']),
      costUsd: review['costUsd'] is num ? (review['costUsd'] as num).toDouble() : null,
      mergeStatus: '${merge['status'] ?? 'unknown'}',
      conflictFiles: n(merge['conflictFileCount']),
      offers: env.offers,
      version: env.version,
    );
  }
}

/// A page of changed files (`get(fields: changes)`).
class ChangesPage {
  final List<ChangedFile> files;
  final int fileCount, additions, deletions;
  final String? cursor;
  final bool available;
  const ChangesPage({this.files = const [], this.fileCount = 0, this.additions = 0, this.deletions = 0, this.cursor, this.available = true});

  static ChangesPage fromEnvelope(McpEnvelope env) {
    final raw = env.data['changes'] is Map ? env.data['changes'] as Map : const {};
    final totals = raw['totals'] is Map ? raw['totals'] as Map : const {};
    int n(Object? v) => v is num ? v.toInt() : 0;
    return ChangesPage(
      files: [for (final f in (raw['files'] is List ? raw['files'] as List : const [])) ?ChangedFile.fromJson(f)],
      fileCount: n(totals['files']),
      additions: n(totals['additions']),
      deletions: n(totals['deletions']),
      cursor: env.cursor,
      available: raw['available'] != false,
    );
  }
}
