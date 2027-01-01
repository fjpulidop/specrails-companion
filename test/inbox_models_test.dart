import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/inbox_providers.dart' show inboxAnnouncementBody;

import 'inbox_test_support.dart';

void main() {
  Map<String, dynamic> offer(String id, String tool, Map<String, dynamic> args, {String tier = 'write', bool off = false, List<String>? needs}) =>
      {'id': id, 'label': id, 'tier': tier, if (off) 'off': true, 'needs': ?needs, 'call': {'tool': tool, 'args': args}};

  group('InboxItem.fromMcp', () {
    test('reads the detail row: project, kind, why it waits, its subject, version and every offer', () {
      final item = InboxItem.fromMcp({
        'ref': 'inbox:p1:stopped:12',
        'kind': 'stopped',
        'project': 'shop',
        'projectId': 'p1',
        'projectName': 'Shop',
        'title': 'Dark mode',
        'detail': 'The limit ran out.',
        'rule': 'budget',
        'at': '2026-10-25T10:00:00Z',
        'subject': 'spec:shop/12',
        'mission': 'mission:m7',
        'stop': {'rule': 'budget', 'reason': 'The limit ran out.'},
        'state': {
          'status': 'needs_you',
          'version': 'abc123',
          'hold': {'kind': 'stopped', 'reason': 'Stopped: the limit ran out.'},
          'offers': [
            offer('build.alone', 'specrails_specs', {'action': 'record', 'ref': 'spec:shop/12', 'options': {'op': 'start', 'mode': 'alone'}}, tier: 'ai-spawn'),
            offer('limit.raise', 'specrails_specs', {'action': 'record', 'ref': 'spec:shop/12', 'options': {'op': 'rule', 'rule': 'budget'}}, needs: ['options.value']),
            offer('open', 'specrails_specs', {'action': 'record', 'ref': 'spec:shop/12'}, tier: 'read'),
          ],
        },
      })!;
      expect(item.id, 'p1:stopped:12');
      expect(item.ref, 'inbox:p1:stopped:12');
      expect((item.projectId, item.projectName), ('p1', 'Shop'));
      expect(item.kind, InboxKind.stopped);
      expect(item.version, 'abc123');
      expect(item.why, 'Stopped: the limit ran out.', reason: 'Desktop\'s own reason, over the short detail');
      expect((item.stop!.rule, item.stop!.reason), ('budget', 'The limit ran out.'));
      expect(item.specId, 12);
      expect(item.mission, 'm7', reason: 'the mission building its Spec');
      expect(item.offers.map((o) => o.id), ['build.alone', 'limit.raise', 'open']);
      expect(item.offers[1].needs, ['options.value']);
      expect(item.primary, isNull, reason: 'Desktop recommends nothing for a stopped Spec');
      expect(item.at.toUtc(), DateTime.utc(2026, 10, 25, 10));
    });

    test('every kind Desktop sends is read; a mission row is about its mission, a limit row carries its limit', () {
      InboxKind kindOf(String kind) => InboxItem.fromMcp({'ref': 'inbox:p:$kind:x', 'kind': kind})!.kind;
      expect(['stopped', 'amendment', 'delivery', 'intent', 'start', 'chain', 'finished', 'abandoned', 'limit', 'mission', 'engine', 'missing', 'left', 'later'].map(kindOf), [
        InboxKind.stopped, InboxKind.amendment, InboxKind.delivery, InboxKind.intent, InboxKind.start, InboxKind.chain, InboxKind.finished, InboxKind.abandoned, InboxKind.limit, InboxKind.mission, InboxKind.engine, InboxKind.missing, InboxKind.left, InboxKind.other,
      ]);
      final mission = InboxItem.fromMcp({
        'ref': 'inbox:p1:mission:m:network-wait:0', 'kind': 'mission', 'title': 'Overnight importer', 'subject': 'mission:m',
        'state': {'version': 'v1', 'recommended': 'network.resume', 'offers': [offer('network.resume', 'specrails_missions', {'action': 'network_wait', 'ref': 'mission:m', 'options': {'op': 'resume'}})]},
      })!;
      expect((mission.mission, mission.specId), ('m', null));
      expect(mission.primary!.args['options'], {'op': 'resume'});
      final limit = InboxItem.fromMcp({
        'ref': 'inbox:p1:limit:project-day', 'kind': 'limit',
        'limit': {'scope': 'project', 'period': 'day', 'limitUsd': 20, 'spentUsd': 21.5, 'resetsAt': '2026-10-26T00:00:00Z'},
      })!.limit!;
      expect((limit.scope, limit.period, limit.limitUsd, limit.spentUsd), ('project', 'day', 20.0, 21.5));
      expect(InboxItem.fromMcp({'ref': 'inbox:p1:limit:app-week', 'kind': 'limit', 'limit': {'scope': 'desktop', 'period': 'week'}})!.limit!.scope, 'app');
    });

    test('an engine that Specs wait for has the name that the app gives it, and says what it needs', () {
      InboxItem of(String engine, String title, {String why = 'signin', String? command}) => InboxItem.fromMcp({
        'ref': 'inbox:p1:engine:$engine', 'kind': 'engine', 'projectId': 'p1', 'title': title, 'detail': 'API Error: 401', 'subject': 'spec:shop/7',
        'engine': {'of': engine, 'why': why, 'command': ?command},
        'state': {'version': 'v1', 'recommended': 'engine.retry', 'hold': {'kind': why, 'reason': 'Run it in a terminal on this computer, then press “Retry”.'}, 'offers': [offer('engine.retry', 'specrails_specs', {'action': 'record', 'ref': 'spec:shop/7', 'options': {'op': 'retry'}})]},
      })!;
      final claude = of('claude', 'Claude Code', command: 'claude auth login');
      expect((claude.title, claude.specId, claude.engine!.command), ('Claude', 7, 'claude auth login'));
      expect([for (final (id, title) in [('codex', 'Codex CLI'), ('gemini', 'Gemini CLI'), ('kimi', 'Kimi Code'), ('git', 'Git'), ('local-2', 'Workstation')]) of(id, title).title], ['Codex', 'Gemini', 'Kimi', 'Git', 'Workstation']);
      final needs = [claude.engine!.needs, of('codex', 'Codex CLI', why: 'engine').engine!.needs, of('git', 'Git').engine!.needs];
      expect(needs, ['Sign-in needed', 'The agent keeps failing', 'Git needs you']);
      expect(translations, hasLength(8));
      for (final MapEntry(key: language, value: words) in translations.entries) {
        expect(needs.where((key) => !words.containsKey(key)), isEmpty, reason: language);
      }
      // What only the row of the list has is kept when Desktop answers about it with less.
      final again = InboxItem.fromMcp({'ref': 'inbox:p1:engine:claude', 'kind': 'engine', 'title': 'Claude Code'})!;
      expect((again.title, again.engine), ('Claude Code', null));

      expect(inboxAnnouncementBody(claude, 'es'), 'Falta iniciar sesión · Claude');
      expect(inboxAnnouncementBody(of('git', 'Git'), 'es'), 'Git te necesita');
      expect(inboxAnnouncementBody(claude, 'xx'), 'Sign-in needed · Claude');
    });

    test('a lost connection is announced as one, in the person\'s language', () {
      final item = inboxItem('p1:mission:m', kind: InboxKind.mission, title: 'Overnight importer', subject: 'mission:m');
      expect(inboxAnnouncementBody(item, 'es'), 'Conexión perdida · Overnight importer');
      expect(inboxAnnouncementBody(item, 'xx'), 'Connection lost · Overnight importer');
      expect(inboxAnnouncementBody(inboxItem('p1:stopped:12', title: 'Dark mode'), 'es'), 'Dark mode');
    });

    test('what nobody builds any more is announced as such', () {
      final left = inboxItem('p1:abandoned:3', kind: InboxKind.abandoned, title: 'Dark theme', why: 'Studio had it and is not in the account any more.');
      expect(inboxAnnouncementBody(left, 'es'), 'Ya no la construye nadie · Dark theme');
    });

    test('an Intent is announced with what it waits for', () {
      final ready = inboxItem('p1:intent:7', kind: InboxKind.intent, title: 'Cancel a booking', why: 'It is ready and waits for your yes.');
      expect(inboxAnnouncementBody(ready, 'en'), 'Cancel a booking · It is ready and waits for your yes.');
      final asks = inboxItem('p1:intent:7', kind: InboxKind.intent, title: 'Cancel a booking', detail: 'Who else is told?', why: 'One question only you can answer holds it back.');
      expect(inboxAnnouncementBody(asks, 'en'), 'Cancel a booking · Who else is told?');
    });

    test('a yes that did not go ahead, and a plan that ended, are announced as that', () {
      InboxItem read(Map<String, dynamic> row) => InboxItem.fromMcp({'ref': 'inbox:p1:x', 'title': 'Cancel a booking', 'state': {'hold': {'kind': 'intent', 'reason': 'As Desktop says it.'}}, ...row})!;
      final lapsed = read({'kind': 'intent', 'subject': 'spec:shop/7', 'intent': {'asks': 0, 'lapsed': {'then': 'live', 'at': '2030-01-01T10:00:00Z', 'why': 'marks'}}});
      expect(inboxAnnouncementBody(lapsed, 'es'), 'Tu sí no ha seguido adelante · Cancel a booking');
      expect(inboxAnnouncementBody(read({'kind': 'finished', 'subject': 'chain:shop/K1', 'chain': {'id': 'K1', 'standing': 'done', 'done': 3, 'total': 3}}), 'es'), 'Plan terminado · Cancel a booking');
      expect(inboxAnnouncementBody(read({'kind': 'mission', 'title': 'Untitled mission', 'untitled': true, 'subject': 'mission:m1'}), 'es'), 'Conexión perdida · Misión sin título');
    });

    test('what could not start is announced with why', () {
      final saved = inboxItem('p1:start:7', kind: InboxKind.start, title: 'Cancel a booking', why: 'It is saved, but it could not start: every rail is busy.');
      expect(inboxAnnouncementBody(saved, 'en'), 'Cancel a booking · It is saved, but it could not start: every rail is busy.');
    });

    test('is tolerant: unknown kinds, missing fields and junk never throw', () {
      expect(InboxItem.fromMcp('nope'), isNull);
      expect(InboxItem.fromMcp({'ref': 1}), isNull);
      final item = InboxItem.fromMcp({'ref': 'inbox:p:from-the-future:x', 'kind': 'from-the-future', 'state': 'junk'})!;
      expect(item.kind, InboxKind.other);
      expect(item.title, 'p:from-the-future:x');
      expect(item.offers, isEmpty);
      expect(item.primary, isNull);
      expect((item.projectId, item.projectName), ('p', 'p'), reason: 'the id starts with the project');
    });
  });

  group('what an offer does on the phone', () {
    test('reads open what they read; moves run; what the phone cannot give stays on Desktop', () {
      InboxOfferUse use(String tool, Map<String, dynamic> args, {bool served = true, List<String> needs = const []}) =>
          inboxOfferUse(offerOf('x', 'x', tool, args, needs: needs), served: served);
      expect(use('specrails_specs', {'action': 'record', 'ref': 'spec:s/1'}), InboxOfferUse.openSpec);
      expect(use('specrails_missions', {'action': 'get', 'ref': 'mission:m'}), InboxOfferUse.openMission);
      expect(use('specrails_insights', {'action': 'limits', 'scope': 'app'}), InboxOfferUse.openLimits);
      expect(use('specrails_insights', {'action': 'limits_set', 'scope': 'app'}, needs: ['options.limits']), InboxOfferUse.raiseLimit);
      expect(use('specrails_specs', {'action': 'record', 'ref': 'spec:s/1', 'options': {'op': 'start', 'mode': 'alone'}}), InboxOfferUse.run);
      expect(use('specrails_specs', {'action': 'record', 'ref': 'spec:s/1', 'options': {'op': 'rule', 'rule': 'budget'}}, needs: ['options.value']), InboxOfferUse.desktop);
      expect(use('specrails_integrations', {'action': 'webhook_test'}, served: false), InboxOfferUse.desktop);
      expect(use('specrails_insights', {'action': 'limits'}, served: false), InboxOfferUse.desktop);
    });
  });

  group('InboxSnapshot', () {
    test('skips malformed rows and lists newest first, as the phone always did', () {
      final snap = InboxSnapshot.fromMcp([
        {'ref': 'inbox:p:delivery:a', 'kind': 'delivery', 'at': '2026-10-25T09:00:00Z'},
        7,
        {'ref': ''},
        {'ref': 'inbox:p:stopped:b', 'kind': 'stopped', 'at': '2026-10-25T10:00:00Z'},
      ]);
      expect(snap.items.map((i) => i.id), ['p:stopped:b', 'p:delivery:a']);
      expect(InboxSnapshot.fromMcp(const []).items, isEmpty);
    });
  });

  test('groupInbox groups by project, keeping order of first appearance and newest-first inside', () {
    final groups = groupInbox([
      inboxItem('1', projectId: 'b', projectName: 'Bravo'),
      inboxItem('2', projectId: 'a', projectName: 'Alpha'),
      inboxItem('3', projectId: 'b', projectName: 'Bravo'),
    ]);
    expect(groups.map((g) => g.projectName), ['Bravo', 'Alpha']);
    expect(groups.first.items.map((i) => i.id), ['1', '3']);
  });

  test('a snooze key moves with the state version', () {
    expect(snoozeKey(inboxItem('x', version: 'a')), isNot(snoozeKey(inboxItem('x', version: 'b'))));
  });

  test('refs: an id with characters MCP escapes round-trips', () {
    expect(inboxRefOf('p1:stopped:12'), 'inbox:p1:stopped:12');
    expect(inboxIdOf(inboxRefOf('p 1/x')), 'p 1/x');
    expect(refIdOf('spec:shop/12'), '12');
    expect(refIdOf('mission:m1'), 'm1');
  });
}
