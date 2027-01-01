import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/features/missions/mission_event_cards.dart';
import 'package:specrails_companion/features/specs/spec_words.dart';

/// What Desktop answers with: how a rail stands, what its supervisor did, and what stopped a Spec.
const _standings = ['working', 'delivering', 'queued', 'watching-ci', 'delivered', 'stopped', 'paused-quota', 'paused-network', 'paused-provider', 'paused-signin', 'paused-engine', 'paused-limit'];
const _done = ['started', 'continued', 'warned-budget', 'warned-no-progress', 'woken-ci', 'woken-conflict', 'stopped', 'finished', 'ended-budget', 'ended-failure', 'ended-mission', 'resumed', 'rejoined'];
const _waits = ['waiting-quota', 'waiting-network', 'waiting-provider', 'waiting-signin', 'waiting-engine', 'waiting-limit', 'waiting-ci', 'waiting-queue'];
const _rules = ['budget', 'machine', 'keepTheBar', 'personOnly', 'noProgress', 'specrailsFailure', 'prClosed', 'missionElsewhere', 'missionArchived', 'person'];
const _wordless = ['budget', 'noProgress', 'specrailsFailure', 'prClosed', 'missionElsewhere', 'missionArchived'];

Future<BuildContext> _in(WidgetTester tester, String language) async {
  late BuildContext found;
  await tester.pumpWidget(MaterialApp(
    locale: Locale(language),
    supportedLocales: languageNames.keys.map(Locale.new),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Builder(builder: (context) {
      found = context;
      return const SizedBox();
    }),
  ));
  return found;
}

void main() {
  for (final language in languageNames.keys) {
    testWidgets('how a rail stands, what it did and why a Spec stopped are said in $language', (tester) async {
      final context = await _in(tester, language), table = translations[language]!, known = table.values.toSet();
      final said = {
        for (final standing in _standings) standing: railStandingLabel(context, standing),
        for (final code in [..._done, ..._waits]) code: logLineText(context, RailLogLine(code: code)),
        for (final rule in _rules) 'rule $rule': ruleLabel(context, rule),
        for (final rule in _wordless) 'why $rule': stopDetail(context, SpecStop(rule: rule)),
      };
      for (final MapEntry(key: code, value: words) in said.entries) {
        expect(known, contains(words), reason: code);
      }
      // Some say more than their own words: what was said, or from when to when.
      String filled(String key, Map<String, String> values) => values.entries.fold(table[key]!, (text, value) => text.replaceAll('{${value.key}}', value.value));
      final from = DateTime(2026, 3, 2, 1, 10), to = DateTime(2026, 3, 2, 3, 40);
      final lost = {'from': cardTime(context, from), 'to': cardTime(context, to)}, span = '${from.toUtc().toIso8601String()}/${to.toUtc().toIso8601String()}';
      expect(logLineText(context, RailLogLine(code: 'slept', detail: span)), filled('The computer slept from {from} to {to}.', lost));
      expect(logLineText(context, RailLogLine(code: 'closed', detail: span)), filled('Specrails was closed from {from} to {to}.', lost));
      const refused = 'remote: Permission denied.';
      expect(logLineText(context, const RailLogLine(code: 'waiting-delivery', detail: refused)), filled('Its work is finished, but it could not be delivered: {said}', {'said': refused}));
      expect(stopSaid(context, const SpecStop(rule: 'specrailsFailure', said: refused)), filled('Its last turn failed: {said}', {'said': refused}));
      final later = DateTime.now().add(const Duration(minutes: 5));
      expect(nextTry(context, (next: later, said: null)), filled('Next try at {time}', {'time': cardTime(context, later)}));
    });
  }

  testWidgets('what was said of a wait goes under its line, unless the line says it already', (tester) async {
    final context = await _in(tester, 'en');
    RailLogLine line(String code) => RailLogLine(code: code, detail: 'API Error: 529 Overloaded');
    for (final code in ['waiting-quota', 'waiting-network', 'waiting-provider', 'waiting-signin', 'waiting-engine']) {
      expect(saidUnder(line(code)), 'API Error: 529 Overloaded', reason: code);
    }
    for (final code in ['waiting-delivery', 'waiting-limit']) {
      expect(logLineText(context, line(code)), endsWith(' API Error: 529 Overloaded'), reason: code);
      expect(saidUnder(line(code)), isNull, reason: code);
    }
    // Of the time that was lost there are only its hours.
    expect(saidUnder(const RailLogLine(code: 'slept', detail: '2026-03-02T01:10:00Z/2026-03-02T03:40:00Z')), isNull);
  });

  testWidgets('the hour of the next try is said while it is to come: it may take minutes, and no other is known until it ends', (tester) async {
    final context = await _in(tester, 'en'), now = DateTime.now();
    expect(nextTry(context, (next: now.add(const Duration(minutes: 5)), said: null)), startsWith('Next try at '));
    expect(nextTry(context, (next: now.subtract(const Duration(seconds: 1)), said: null)), isNull);
    // Nobody tries anything until the person signs in.
    expect(nextTry(context, (next: null, said: 'API Error: 401')), isNull);
    expect(nextTry(context, null), isNull);
  });
}
