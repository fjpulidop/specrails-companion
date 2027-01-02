import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/missions/header_pill.dart';
import 'package:specrails_companion/features/project/project_shell.dart';

import 'support/quota_client.dart';

const _claude = {
  'provider': 'claude',
  'plan': 'Ultra',
  'windows': [
    {'label': 'weekly', 'model': 'Fable', 'usedPct': 100},
    {'label': 'weekly', 'usedPct': 79, 'resetsAt': '2099-12-25T13:00:00Z'},
    {'label': 'session', 'usedPct': 29},
  ],
};

Map<String, dynamic> _claudeWithExpiredModel() => {
  'provider': 'claude',
  'observedAt': DateTime.now().toUtc().toIso8601String(),
  'freshness': 'stale',
  'windows': [
    {'label': 'weekly', 'usedPct': 79},
    {'label': 'weekly', 'model': 'Fable', 'usedPct': 100, 'resetsAt': '2020-01-01T10:00:00Z'},
  ],
};

Map<String, dynamic> _codex(int value) => {
  'provider': 'codex',
  'windows': [
    {'label': 'session', 'usedPct': value},
  ],
};

final _button = find.byKey(const ValueKey('ai-quotas'));
Finder _inside(Finder root, String text) => find.descendant(of: root, matching: find.text(text));
Finder _inPanel(String text) => _inside(find.byType(BottomSheet), text);

Widget _app(QuotaClient client, {String? active, bool project = false, MobileCapabilities caps = quotaCapabilities}) =>
    ProviderScope(
      overrides: [
        mcpClientProvider.overrideWithValue(client),
        mobileCapabilitiesProvider.overrideWith((ref) async => caps),
        projectProvidersProvider('p').overrideWith((ref) async => []),
      ],
      child: MaterialApp(
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildAppTheme(),
        home: project
            ? const ProjectShell(projectId: 'p', projectName: 'Companion', listOnly: true)
            : Scaffold(
                body: Center(
                  child: MissionHeaderPill(
                    born: true,
                    usage: null,
                    context: null,
                    more: () {},
                    quotaScope: (project: 'p', active: active, computer: null),
                  ),
                ),
              ),
      ),
    );

Future<void> _open(WidgetTester tester) async {
  await tester.tap(_button);
  await tester.pumpAndSettle();
  expect(_inPanel('Cuotas de IA'), findsOneWidget);
}

String _time(WidgetTester tester, String utc) {
  final formats = MaterialLocalizations.of(tester.element(_button));
  final local = DateTime.parse(utc).toLocal();
  return '${formats.formatShortDate(local)} · ${formats.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

void main() {
  testWidgets('project pill selects the largest account percentage and its symbol', (tester) async {
    final client = QuotaClient(usage: [_claude, _codex(86)]);
    await tester.pumpWidget(_app(client, project: true));
    await tester.pumpAndSettle();
    expect(_inside(_button, '86%'), findsOneWidget);
    expect(
      find.descendant(of: _button, matching: find.image(const AssetImage('assets/providers/codex.png'))),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('mission-actions')), findsOneWidget);
    await _open(tester);
    expect(_inPanel('Claude'), findsOneWidget);
    expect(_inPanel('Codex'), findsOneWidget);
  });

  testWidgets('Claude stays at 79% while the sheet separates Fable at 100%, with bars and local dates', (tester) async {
    final client = QuotaClient(usage: [_codex(86), _claude]);
    await tester.pumpWidget(_app(client, active: 'claude'));
    await tester.pumpAndSettle();
    expect(_inside(_button, '79%'), findsOneWidget);
    expect(
      find.descendant(of: _button, matching: find.image(const AssetImage('assets/providers/claude.png'))),
      findsOneWidget,
    );
    expect(_inside(_button, '100%'), findsNothing);
    expect(_inside(_button, '86%'), findsNothing);
    await _open(tester);
    expect(_inPanel('Ultra'), findsOneWidget);
    expect(_inPanel('Semanal'), findsOneWidget);
    expect(_inPanel('Se renueva el ${_time(tester, '2099-12-25T13:00:00Z')}'), findsOneWidget);
    final group = tester.getCenter(_inPanel('Por modelo')).dy;
    expect(tester.getCenter(_inPanel('79%')).dy, lessThan(group));
    final model = tester.getCenter(_inPanel('Fable · Semanal')).dy;
    expect(model, greaterThan(group));
    expect(tester.getCenter(_inPanel('100%')).dy, closeTo(model, 1));
    expect(tester.widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).map((bar) => bar.value), [
      .79,
      .29,
      1,
      .86,
    ]);
  });

  testWidgets('only Fable is out of date when its window expires', (tester) async {
    final client = QuotaClient(usage: [_codex(12), _claudeWithExpiredModel()]);
    await tester.pumpWidget(_app(client));
    await tester.pumpAndSettle();
    expect(_inside(_button, '79%'), findsOneWidget);
    expect(find.byIcon(Icons.schedule_rounded), findsNothing);
    await _open(tester);
    final warning = tester.getCenter(_inPanel('Del periodo anterior')).dy;
    expect(warning, greaterThan(tester.getCenter(_inPanel('Fable · Semanal')).dy));
    expect(warning, lessThan(tester.getCenter(_inPanel('Codex')).dy));
  });

  testWidgets('what is old says when it is of, once for each provider', (tester) async {
    tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
    final now = DateTime.now(), midnight = DateTime(now.year, now.month, now.day);
    // What was read today is old from five minutes on: in the first ones of a day, nothing of today is.
    final today = now.difference(midnight) < const Duration(minutes: 6) ? null : midnight;
    final client = QuotaClient(
      usage: [
        if (today != null) {..._claude, 'observedAt': today.toUtc().toIso8601String(), 'freshness': 'stale'},
        {..._codex(12), 'observedAt': DateTime(now.year, now.month, now.day - 1, 23, 10).toUtc().toIso8601String(), 'freshness': 'stale'},
        {..._codex(7), 'provider': 'gemini', 'observedAt': DateTime(2026, 1, 8, 9, 5).toUtc().toIso8601String(), 'freshness': 'stale'},
      ],
    );
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(client, active: 'codex'));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(_button).label, contains('Datos de ayer, 23:10'));
    await _open(tester);
    if (today != null) expect(_inPanel('Datos de hoy, 0:00'), findsOneWidget);
    expect(_inPanel('Datos de ayer, 23:10'), findsOneWidget);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.textContaining(RegExp(r'^Datos del .*2026 · 9:05$'))), findsOneWidget);
    expect(_inPanel('Datos desactualizados'), findsNothing);
    handle.dispose();
  });

  testWidgets('a cached block and an expired Fable window show independent warnings', (tester) async {
    const until = '2099-12-25T23:59:00Z';
    final client = QuotaClient(
      usage: [_codex(12), _claudeWithExpiredModel()],
      quota: [
        {'provider': 'claude', 'level': 'rejected', 'rejectedUntil': until},
      ],
    );
    await tester.pumpWidget(_app(client));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
    final block = 'Bloqueado hasta el ${_time(tester, until)}';
    client.quotaFailed = true;
    await _open(tester);
    expect(_inside(_button, '79%'), findsOneWidget);
    expect(_inPanel('$block · Datos desactualizados'), findsOneWidget);
    expect(_inPanel(block), findsNothing);
    final warning = tester.getCenter(_inPanel('Del periodo anterior')).dy;
    expect(warning, greaterThan(tester.getCenter(_inPanel('Fable · Semanal')).dy));
    expect(warning, lessThan(tester.getCenter(_inPanel('Codex')).dy));

    client.quotaFailed = false;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(_inPanel(block), findsOneWidget);
    expect(_inPanel('$block · Datos desactualizados'), findsNothing);
    expect(_inPanel('Del periodo anterior'), findsOneWidget);
  });

  testWidgets('missing account is actionable, zero, stale and both kinds of block stay distinct', (tester) async {
    const until = '2099-12-25T23:59:00Z';
    final client = QuotaClient(
      usage: [
        {..._codex(0), 'freshness': 'stale'},
        {
          'provider': 'claude',
          'windows': [
            {'label': 'weekly', 'model': 'Fable', 'usedPct': 100},
          ],
        },
      ],
      quota: [
        {'provider': 'codex', 'level': 'rejected', 'rejectedUntil': until},
        {'provider': 'claude', 'rejectedIndefinitely': true},
      ],
    );
    await tester.pumpWidget(_app(client, active: 'claude'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: _button, matching: find.byType(Text)), findsNothing);
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
    await _open(tester);
    expect(_inPanel('Sin datos'), findsOneWidget);
    expect(_inPanel('0%'), findsOneWidget);
    expect(_inPanel('Datos desactualizados'), findsOneWidget);
    expect(_inPanel('Bloqueado'), findsOneWidget);
    expect(_inPanel('Bloqueado hasta el ${_time(tester, until)}'), findsOneWidget);
    expect(tester.widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).last.value, 0);
  });

  testWidgets('neutral indicator opens an empty sheet without unsupported calls', (tester) async {
    final client = QuotaClient(usage: [_claude]);
    await tester.pumpWidget(_app(client, caps: const MobileCapabilities()));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.speed_rounded), findsOneWidget);
    await _open(tester);
    expect(_inPanel('No hay proveedores disponibles'), findsOneWidget);
    expect((client.usageCalls, client.quotaCalls), (0, 0));
  });

  testWidgets('the open sheet follows a late mission snapshot and subsequent provider changes', (tester) async {
    final client = QuotaClient(usage: [_claude, _codex(12)]);
    await tester.pumpWidget(_app(client));
    await tester.pumpAndSettle();
    await _open(tester);
    double top(String name) => tester.getTopLeft(_inPanel(name)).dy;
    expect(top('Claude'), lessThan(top('Codex')));
    for (final (provider, first, last) in [('codex', 'Codex', 'Claude'), ('claude', 'Claude', 'Codex')]) {
      await tester.pumpWidget(_app(client, active: provider));
      await tester.pumpAndSettle();
      expect(top(first), lessThan(top(last)));
      expect(_inside(_button, provider == 'codex' ? '12%' : '79%'), findsOneWidget);
    }
  });

  testWidgets('reconnect and reopening recover configured providers even without readings', (tester) async {
    final link = StreamController<LinkState>();
    addTearDown(link.close);
    var configured = <String>[];
    final client = QuotaClient(
      usage: [
        {'provider': 'codex', 'availability': 'unavailable', 'windows': []},
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mcpClientProvider.overrideWithValue(client),
          mobileCapabilitiesProvider.overrideWith((ref) async => quotaCapabilities),
          linkStateProvider.overrideWith((ref) => link.stream),
          projectProvidersProvider('p').overrideWith((ref) async => configured),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: MissionHeaderPill(
              quotaScope: (project: 'p', active: null, computer: null),
              usage: null,
              context: null,
              more: () {},
              born: true,
            ),
          ),
        ),
      ),
    );
    link.add(LinkState.offline);
    await tester.pumpAndSettle();
    await tester.tap(_button);
    await tester.pumpAndSettle();
    expect(_inPanel('No providers available'), findsOneWidget);
    configured = ['codex'];
    link.add(LinkState.online);
    await tester.pumpAndSettle();
    expect(_inPanel('Codex'), findsOneWidget);
    expect(_inPanel('No data'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    configured = ['codex', 'claude'];
    await tester.tap(_button);
    await tester.pumpAndSettle();
    expect(_inPanel('Claude'), findsOneWidget);
    expect(_inPanel('Codex'), findsOneWidget);
  });

  testWidgets('opening, polling and resuming update both views with one shared read', (tester) async {
    final client = QuotaClient(usage: [_codex(0)]);
    await tester.pumpWidget(_app(client, active: Mission.fromJson({}).activeProvider));
    await tester.pumpAndSettle();
    expect(_inside(_button, '0%'), findsOneWidget);
    expect((client.usageCalls, client.quotaCalls), (1, 1));
    client.usage = [_codex(11)];
    await _open(tester);
    expect(_inPanel('11%'), findsOneWidget);
    expect((client.usageCalls, client.quotaCalls), (2, 2));
    client.usage = [_codex(12)];
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(_inPanel('12%'), findsOneWidget);
    expect((client.usageCalls, client.quotaCalls), (3, 3));
    final transition = tester.binding.handleAppLifecycleStateChanged;
    transition(AppLifecycleState.inactive);
    transition(AppLifecycleState.hidden);
    transition(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 1));
    expect(client.usageCalls, 3);
    client.usage = [_codex(13)];
    transition(AppLifecycleState.hidden);
    transition(AppLifecycleState.inactive);
    transition(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(_inPanel('13%'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(_inside(_button, '13%'), findsOneWidget);
    expect((client.usageCalls, client.quotaCalls), (4, 4));
  });
}
