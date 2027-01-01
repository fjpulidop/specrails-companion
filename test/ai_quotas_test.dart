import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/ai_quotas.dart';
import 'package:specrails_companion/data/mcp_client.dart';

final _now = DateTime.utc(2026, 12, 20, 10);
McpEnvelope _response(List<Object?> providers) => McpEnvelope(ok: true, data: {'providers': providers});

List<AiQuota> _quotas({
  List<Object?> usage = const [],
  List<Object?> quota = const [],
  List<String> configured = const [],
  String? active,
  bool usageFailed = false,
  bool quotaFailed = false,
}) => aiQuotas(
  usage: _response(usage),
  quota: _response(quota),
  configured: configured,
  active: active,
  now: _now,
  usageFailed: usageFailed,
  quotaFailed: quotaFailed,
);

void main() {
  const claude = {
    'provider': 'claude',
    'plan': 'ultra',
    'windows': [
      {'id': 'five_hour', 'label': 'session', 'usedPct': 50},
      {'id': 'model:Fable', 'label': 'weekly', 'model': 'Fable', 'usedPct': 100},
      {'id': 'seven_day', 'label': 'weekly', 'usedPct': 79, 'resetsAt': '2026-12-25T14:00:00+01:00'},
    ],
  };
  const codex = {
    'provider': 'codex',
    'windows': [
      {'id': 'codex:primary', 'label': 'session', 'usedPct': 81.5},
      {'id': 'codex:secondary', 'label': 'weekly', 'usedPct': 3},
    ],
  };

  test('the project compares account maxima, while the mission leads with its agent', () {
    const usage = [claude, codex];
    const quota = [
      {'provider': 'claude', 'level': 'critical', 'usedPct': 100, 'window': 'model:Fable'},
    ];
    for (final active in [null, '']) {
      final project = _quotas(usage: usage, quota: quota, active: active);
      expect(project.map((row) => row.provider), ['codex', 'claude']);
      expect(project.first.percent, 81.5);
    }
    final mission = _quotas(usage: usage, quota: quota, active: 'claude');
    final first = mission.first;
    expect((first.provider, first.plan, first.percent, first.blocked), ('claude', 'ultra', 79, false));
    expect(first.windows.map((w) => (w.label, w.model, w.percent)), [
      ('session', null, 50),
      ('weekly', null, 79),
      ('weekly', 'Fable', 100),
    ]);
    expect(first.windows[1].resetsAt, DateTime.utc(2026, 12, 25, 13).toLocal());
    expect(first.windows[1].resetsAt!.isUtc, isFalse);
    expect(mission.last.provider, 'codex');
  });

  test('says when it is not read for the sign-in of that computer, with what was read before', () {
    final rows = _quotas(usage: [
      {...claude, 'availability': 'available', 'freshness': 'stale', 'issue': {'code': 'sign-in-expired', 'retryable': true}},
      {'provider': 'codex', 'availability': 'signed-out', 'windows': const [], 'issue': {'code': 'signed-out', 'retryable': false}},
    ], configured: ['claude', 'codex']);
    expect(rows.map((row) => (row.provider, row.signIn, row.percent)), [('claude', QuotaSignIn.expired, 79), ('codex', QuotaSignIn.closed, null)]);
    for (final issue in [null, {'code': 'rate-limited', 'retryable': true}]) {
      expect(_quotas(usage: [{...claude, 'issue': issue}]).single.signIn, isNull);
    }
  });

  test('model-only limits never supply a general percentage, even without explicit names', () {
    final rows = _quotas(
      usage: [
        {
          'provider': 'claude',
          'windows': [
            for (final id in ['seven_day_opus', 'fable_weekly', 'fable_seven_day', 'model:Sonnet']) {'id': id, 'usedPct': 100},
          ],
        },
        {
          'provider': 'codex',
          'windows': [
            {'id': 'spark:primary', 'usedPct': 100},
            {'id': 'spark:secondary', 'model': 'Spark 2', 'usedPct': 90},
          ],
        },
      ],
    );
    expect(rows.map((q) => q.percent), [null, null]);
    expect(rows.first.windows.map((w) => w.model), ['Opus', 'Fable', 'Fable', 'Sonnet']);
    expect(rows.first.windows.map((w) => w.label), everyElement('weekly'));
    expect(rows.last.windows.map((w) => w.model), ['spark', 'Spark 2']);
  });

  test('available, configured, active and blocked providers appear once, empty placeholders do not', () {
    const usage = [
      {'provider': 'claude', 'availability': 'unavailable', 'windows': []},
    ];
    const quota = [
      {'provider': 'codex', 'level': 'unknown', 'usedPct': null},
    ];
    expect(_quotas(usage: usage, quota: quota), isEmpty);
    final rows = _quotas(
      usage: [
        ...usage,
        {'provider': 'gemini', 'availability': 'available'},
      ],
      quota: [
        ...quota,
        {'provider': 'other', 'rejectedIndefinitely': true},
      ],
      configured: ['claude', 'claude'],
      active: 'codex',
    );
    expect(rows.map((q) => q.provider), ['codex', 'claude', 'gemini', 'other']);
    expect(rows.map((q) => q.percent), everyElement(isNull));
    expect(_quotas(configured: ['codex', 'claude']).first.provider, 'claude');
  });

  test('zero beats missing, equal usage sorts by id, a missing active account stays first', () {
    const zero = [
      {'usedPct': 0},
    ];
    final usage = [
      {'provider': 'codex', 'windows': zero},
      {'provider': 'claude', 'windows': zero},
      {
        'provider': 'a',
        'windows': [
          null,
          {'usedPct': null},
          {'usedPct': -1},
          {'usedPct': '12'},
        ],
      },
      null,
      {'provider': '   '},
    ];
    final rows = _quotas(usage: usage);
    expect(rows.map((q) => (q.provider, q.percent)), [('claude', 0), ('codex', 0), ('a', null)]);
    final active = _quotas(usage: usage, active: 'a').first;
    expect(active.provider, 'a');
    expect(active.windows.map((w) => w.percent), everyElement(isNull));
  });

  test('a fresh account wins over an older higher reading, but stale data is still available', () {
    for (final detail in [
      {'freshness': 'stale'},
      {'observedAt': '2026-12-20T09:55:00Z'},
      {
        'windows': [
          {'usedPct': 81.5, 'resetsAt': '2026-12-20T10:00:00Z'},
        ],
      },
    ]) {
      final usage = [
        claude,
        {...codex, ...detail},
      ];
      final rows = _quotas(usage: usage);
      expect(rows.first.provider, 'claude');
      expect(rows.last.stale, isTrue);
      expect(rows.last.percentStale, isTrue);
      expect(rows.last.windows.first.resetsAt, isNull);
      expect(_quotas(usage: usage, active: 'codex').first.provider, 'codex');
      final retained = _quotas(usage: usage, usageFailed: true);
      expect(retained.map((q) => q.stale), everyElement(isTrue));
      expect(retained.first.provider, 'codex');
    }
    expect(
      _quotas(
        usage: [
          {...codex, 'observedAt': '2026-12-20T09:55:01Z'},
        ],
      ).single.stale,
      isFalse,
    );
  });

  const lowCodex = {
    'provider': 'codex',
    'windows': [
      {'label': 'weekly', 'usedPct': 12},
    ],
  };
  const expiredFable = {
    'provider': 'claude',
    'observedAt': '2026-12-20T09:59:30Z',
    'windows': [
      {'label': 'weekly', 'model': 'Fable', 'usedPct': 100, 'resetsAt': '2026-12-20T10:00:00Z'},
      {'label': 'weekly', 'usedPct': 79, 'resetsAt': '2026-12-25T10:00:00Z'},
    ],
  };

  test('a Fable reset leaves the recent Claude account figure ahead of Codex', () {
    for (final freshness in ['fresh', 'stale']) {
      final row = _quotas(
        usage: [
          lowCodex,
          {...expiredFable, 'freshness': freshness},
        ],
      ).first;
      expect((row.provider, row.percent, row.percentStale, row.stale), ('claude', 79, false, true));
      expect(row.windows.map((w) => (w.model, w.stale)), [(null, false), ('Fable', true)]);
    }
  });

  test('an expired model does not mask an unexplained stale snapshot or collection error', () {
    for (final extra in [
      {'observedAt': null},
      {'observedAt': '2026-12-20T09:54:00Z'},
      {
        'issue': {'code': 'collection-failed'},
      },
    ]) {
      final rows = _quotas(
        usage: [
          lowCodex,
          {...expiredFable, 'freshness': 'stale', ...extra},
        ],
      );
      expect(rows.first.provider, 'codex');
      expect(rows.last.percentStale, isTrue);
    }
  });

  test('cached refusal data does not demote a fresh usage reading', () {
    final row = _quotas(
      usage: [lowCodex, claude],
      quota: [
        {'provider': 'claude', 'level': 'rejected', 'rejectedIndefinitely': true},
      ],
      quotaFailed: true,
    ).first;
    expect((row.provider, row.percent, row.percentStale, row.stale, row.blocked), ('claude', 79, false, true, true));
    expect(row.windows.every((w) => !w.stale), isTrue);
  });

  test('each provider compares fresh account periods before falling back to old maxima', () {
    final usage = [
      lowCodex,
      {
        'provider': 'claude',
        'windows': [
          {'label': 'session', 'usedPct': 99, 'resetsAt': '2026-12-20T09:58:00Z'},
          {'label': 'weekly', 'usedPct': 0},
        ],
      },
    ];
    final project = _quotas(usage: usage);
    expect(project.map((q) => (q.provider, q.percent)), [('codex', 12), ('claude', 0)]);
    final active = _quotas(usage: usage, active: 'claude').first;
    expect((active.provider, active.percent, active.percentStale, active.stale), ('claude', 0, false, true));
    final retained = _quotas(usage: usage, usageFailed: true).first;
    expect((retained.provider, retained.percent, retained.percentStale), ('claude', 99, true));
  });

  test('refusals expire independently of percentages and can have no end time', () {
    final rows = _quotas(
      usage: [claude],
      quota: [
        {'provider': 'claude', 'level': 'rejected', 'usedPct': 100, 'rejectedUntil': '2026-12-20T10:00:00Z'},
        {'provider': 'codex', 'level': 'rejected', 'rejectedUntil': '2026-12-20T13:00:00+02:00'},
        {'provider': 'gemini', 'level': 'rejected', 'rejectedIndefinitely': true},
      ],
      quotaFailed: true,
    );
    expect((rows.first.percent, rows.first.blocked, rows.first.blockedUntil, rows.first.stale), (79, false, null, false));
    expect((rows[1].blocked, rows[1].blockedUntil, rows[1].stale), (true, DateTime.utc(2026, 12, 20, 11).toLocal(), true));
    expect((rows.last.blocked, rows.last.blockedUntil, rows.last.percent), (true, null, null));
  });

  test('only a limited monthly account spend contributes a percentage', () {
    for (final status in ['limited', 'unlimited', 'unknown']) {
      final row = _quotas(
        usage: [
          {
            'provider': 'claude',
            'availability': 'available',
            'spend': {'limitStatus': status, 'usedPct': 101, 'resetsAt': '2027-01-01T00:00:00Z'},
          },
        ],
      ).single;
      if (status == 'limited') {
        expect((row.windows.single.label, row.percent), ('monthly', 101));
      } else {
        expect(row.windows, isEmpty);
        expect(row.percent, isNull);
      }
    }
  });
}
