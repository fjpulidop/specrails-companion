import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/turn_lines.dart';
import 'package:specrails_companion/widgets/opening.dart';

import 'page.dart';

final _start = DateTime.utc(2026, 12, 25, 10);
TurnWork work(List<WorkDone> did, {int running = 0, int failed = 0, int asked = 0, Duration? lasted}) => TurnWork(
  startedAt: _start,
  endedAt: lasted == null ? null : _start.add(lasted),
  calls: did.fold(running, (sum, one) => sum + one.n),
  running: running,
  failed: failed,
  asked: asked,
  did: did,
);
WorkDone done(String kind, int n, {int added = 0, int removed = 0}) => (kind: kind, n: n, added: added, removed: removed);

void main() {
  group('the work between two things it says', () {
    testWidgets('says each kind in the order it was first done, the lines it changed and how long it took', (tester) async {
      await showOnPhone(tester, WorkLine(work: work([done('edit', 1, added: 24, removed: 3), done('read', 4), done('run', 2)], lasted: const Duration(seconds: 34))), width: 780);
      expect(wordsSeen(tester), 'Edited 1 file +24 −3 · read 4 files · ran 2 commands · 34s');
      await showOnPhone(tester, WorkLine(work: work([done('read', 1), done('something-new', 2)], asked: 1, failed: 1, lasted: const Duration(milliseconds: 300))), width: 780);
      expect(wordsSeen(tester), 'Read 1 file · used 2 tools · 1 asked for your OK · 1 failed');
      // The same second that Desktop says.
      await showOnPhone(tester, WorkLine(work: work([done('read', 1)], lasted: const Duration(milliseconds: 33600))), width: 780);
      expect(wordsSeen(tester), 'Read 1 file · 34s');
    });

    testWidgets('only what failed has a colour of its own', (tester) async {
      await showOnPhone(tester, WorkLine(work: work([done('edit', 1, added: 24, removed: 3)], failed: 1)), width: 780);
      final coloured = <String?>[];
      tester.widget<Text>(find.descendant(of: find.byType(WorkLine), matching: find.byType(Text))).textSpan!.visitChildren((span) {
        if (span is TextSpan && span.text != null && span.style?.color != null) coloured.add(span.text);
        return true;
      });
      expect(coloured, ['1\u00a0failed']);
    });

    testWidgets('while a call runs it says which one and, from two seconds on, for how long', (tester) async {
      final since = DateTime.now().subtract(const Duration(seconds: 3));
      await showOnPhone(tester, WorkLine(work: work([done('read', 2)], running: 1), now: MissionCall('Bash', startedAt: _start, heardAt: since)));
      expect(wordsSeen(tester), matches(r'^Read 2 files · Terminal  \ds$'));
      await showOnPhone(tester, WorkLine(work: work([done('read', 2)], running: 3), now: MissionCall('Bash', heardAt: DateTime.now())));
      expect(wordsSeen(tester), 'Read 2 files · Terminal +2');
      // By what it does, and not by the name it does it with.
      await showOnPhone(tester, WorkLine(work: work([done('read', 2)], running: 1), now: MissionCall.fromJson(const {'tool': 'mcp__specrails__specrails_integrations', 'do': 'search'}, heardAt: DateTime.now())));
      expect(wordsSeen(tester), 'Read 2 files · Searching');
    });

    testWidgets('it is the same element, as tall open as closed', (tester) async {
      final did = [done('read', 12), done('search', 3), done('edit', 4, added: 240, removed: 31), done('run', 9)];
      final heights = <double>{};
      for (final line in [
        WorkLine(work: work([did.first], running: 1), now: const MissionCall('Read')),
        WorkLine(work: work(did, running: 1), now: MissionCall('Bash', heardAt: DateTime.now().subtract(const Duration(minutes: 2)))),
      ]) {
        await showOnPhone(tester, line);
        heights.add(tester.getSize(find.byType(WorkLine)).height);
      }
      final element = tester.element(find.byType(WorkLine)), open = heights.last;
      await showOnPhone(tester, WorkLine(work: work([did.first], lasted: const Duration(seconds: 9))));
      expect(tester.element(find.byType(WorkLine)), element);
      expect(tester.getSize(find.byType(WorkLine)).height, open);
      expect(heights.first, lessThan(open), reason: 'it was one line before it was two');
    });

    testWidgets('what failed and the time are always read, in every language and with large text', (tester) async {
      final all = work([for (final kind in workKinds.keys) done(kind, 24, added: kind == 'edit' ? 1240 : 0, removed: kind == 'edit' ? 318 : 0)], failed: 7, asked: 2, lasted: const Duration(minutes: 12, seconds: 41));
      for (final language in languageNames.keys) {
        for (final scale in [1.0, 2.0]) {
          // A letter of the tests is twice as wide as a real one.
          await showOnPhone(tester, WorkLine(work: all), language: language, width: 2 * 340, scale: scale);
          final seen = wordsSeen(tester);
          expect(seen, contains('12m 41s'), reason: '$language $scale: $seen');
          expect(seen, contains('7'), reason: '$language $scale: $seen');
          expect(seen, contains('…'), reason: '$language $scale: $seen');
          if (scale == 1) expect(tester.getSize(find.byType(WorkLine)).height, lessThan(8 + 2 * 13 * 1.35 + 2), reason: '$language: two lines: $seen');
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('a screen reader hears what was done, and not a clock', (tester) async {
      final semantics = tester.ensureSemantics();
      await showOnPhone(tester, WorkLine(work: work([done('read', 2)], running: 1), now: MissionCall('Bash', heardAt: DateTime.now().subtract(const Duration(seconds: 8)))));
      expect(find.bySemanticsLabel('Read 2 files, Terminal'), findsOneWidget);
      await showOnPhone(tester, WorkLine(work: work([done('read', 2), done('run', 1)], failed: 1, lasted: const Duration(seconds: 8))));
      expect(find.bySemanticsLabel('Read 2 files, ran 1 command, 1 failed, 8s'), findsOneWidget);
      expect(tester.getSemantics(find.byType(WorkLine)).getSemanticsData().flagsCollection.isLiveRegion, isFalse);
      semantics.dispose();
    });
  });

  group('the clock', () {
    testWidgets('goes second by second, and stops with the page out of sight', (tester) async {
      final since = DateTime.now().subtract(const Duration(seconds: 4));
      var builds = 0;
      await showOnPhone(tester, EverySecond(since: since, builder: (_, gone) => Text('${gone?.inSeconds} ${builds++}')));
      final before = builds;
      await tester.pump(const Duration(seconds: 1));
      // Its seconds are the computer's, which may have been slow to get here.
      expect(builds, inInclusiveRange(before + 1, before + 2));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      final hidden = builds;
      await tester.pump(const Duration(seconds: 5));
      expect(builds, hidden, reason: 'nobody looks at it');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(builds, hidden + 1);
      await showOnPhone(tester, EverySecond(since: null, builder: (_, gone) => Text('$gone ${builds++}')));
      final still = builds;
      await tester.pump(const Duration(seconds: 5));
      expect(builds, still);
    });

    testWidgets('a computer a little ahead does not count backwards', (tester) async {
      Duration? seen;
      await showOnPhone(
        tester,
        EverySecond(
          since: DateTime.now().add(const Duration(seconds: 9)),
          builder: (_, gone) {
            seen = gone;
            return const SizedBox();
          },
        ),
      );
      expect(seen, Duration.zero);
    });

    testWidgets('a second counts when it is over', (tester) async {
      Duration? seen;
      await showOnPhone(
        tester,
        EverySecond(
          since: DateTime.now().subtract(const Duration(milliseconds: 4700)),
          builder: (_, gone) {
            seen = gone;
            return const SizedBox();
          },
        ),
      );
      expect(seen, const Duration(seconds: 4));
    });
  });

  group('the end of a turn that did not end by itself', () {
    TurnEnd end(String status, String code, {String? provider, String? detail}) =>
        TurnEnd(status: status, code: code, provider: provider, detail: detail, startedAt: _start, endedAt: _start.add(const Duration(seconds: 41)));

    testWidgets('says who ended it and after how long', (tester) async {
      for (final (status, code, words) in [
        ('stopped', 'stopped', 'You stopped it · 41s'),
        ('stopped', 'other_computer', 'Another computer went on with it · 41s'),
        ('failed', 'not_started', 'Codex could not be started · 41s'),
        ('failed', 'no_network', 'Connection to Codex lost · 41s'),
        ('failed', 'stop_unconfirmed', 'It did not answer when asked to stop, and may have gone on · 41s'),
        // A newer Desktop has more ways of ending: neither the person nor the agent is to blame for them.
        ('stopped', 'something-new', 'Stopped · 41s'),
        ('failed', 'something-new', 'The agent could not finish · 41s'),
        // After a full stop there is nothing but a space.
        ('failed', 'other', 'The agent turn failed. 41s'),
        ('failed', 'service_down', 'Codex’s service failed. Try again in a while. 41s'),
      ]) {
        await showOnPhone(tester, TurnEndLine(end: end(status, code, provider: 'codex')), width: 780);
        expect(wordsSeen(tester), endsWith(words));
      }
      await showOnPhone(tester, TurnEndLine(end: end('failed', 'other')), language: 'ja');
      expect(wordsSeen(tester), isNot(contains('·')));
    });

    testWidgets('keeps the words of the program folded until somebody wants them', (tester) async {
      var opened = 0;
      final said = find.text('spawn codex ENOENT'), summary = find.text('Technical details');
      final line = NotificationListener<Opening>(
        onNotification: (opening) {
          if (opening.isOver) opened++;
          return true;
        },
        child: TurnEndLine(end: end('failed', 'not_started', provider: 'codex', detail: 'spawn codex ENOENT')),
      );
      await showOnPhone(tester, line, still: true);
      expect(said, findsNothing);
      expect(tester.getSize(find.ancestor(of: summary, matching: find.byType(InkWell))).height, greaterThanOrEqualTo(36), reason: 'a finger finds it');
      await tester.tap(summary);
      await tester.pump();
      expect(said, findsOneWidget);
      expect(opened, 1);
      await tester.tap(summary);
      await tester.pump();
      expect(said, findsNothing);
      expect(opened, 1);
      await showOnPhone(tester, TurnEndLine(end: end('failed', 'not_started', provider: 'codex')));
      expect(summary, findsNothing);
    });

    testWidgets('has words for every way of ending in every language, also for one it does not know', (tester) async {
      for (final language in languageNames.keys) {
        final said = <String>{};
        const cut = {'stopped', 'budget', 'specrails_failure', 'other_computer', 'other_mission', 'something-newer'};
        const all = {
          ...cut, 'closed', 'stop_unconfirmed', 'not_installed', 'not_started', 'exited', 'no_network', 'service_down', 'signed_out', 'limit', 'refused', //
          'provider_inactivity', 'tool_inactivity', 'policy_unenforceable', 'no_answer', 'other', 'something-new',
        };
        for (final code in all) {
          await showOnPhone(tester, TurnEndLine(end: end(cut.contains(code) ? 'stopped' : 'failed', code, provider: 'claude')), language: language);
          final words = wordsSeen(tester);
          expect(words, isNot(contains('{')), reason: '$language $code');
          said.add(words.substring(words.indexOf(RegExp(r'[^\u0000-\u001f\ue000-\uf8ff ]'))));
        }
        expect(said.length, all.length, reason: 'each one is told from the others: $language');
      }
    });

    testWidgets('a screen reader hears it whole, and what it can open', (tester) async {
      final semantics = tester.ensureSemantics();
      await showOnPhone(tester, TurnEndLine(end: end('failed', 'other', detail: 'exit 1')), still: true);
      expect(find.bySemanticsLabel('The agent turn failed. 41s'), findsOneWidget);
      final more = tester.getSemantics(find.text('Technical details'));
      expect(more, isSemantics(label: 'Technical details', isButton: true, hasExpandedState: true, isExpanded: false, hasTapAction: true));
      tester.semantics.tap(find.semantics.byLabel('Technical details'));
      await tester.pump();
      expect(find.bySemanticsLabel('exit 1'), findsOneWidget);
      await showOnPhone(tester, TurnEndLine(end: end('stopped', 'stopped')));
      expect(find.bySemanticsLabel('You stopped it, 41s'), findsOneWidget);
      semantics.dispose();
    });
  });
}
