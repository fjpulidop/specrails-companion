import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/missions/mission_feed.dart';

typedef Recorded = ({String name, List<({int t, Map<String, dynamic> frame})> frames, ({int t, Map<String, dynamic> view}) midway, Map<String, dynamic> end});

/// What Desktop sent in three real turns, with a read half way and the one at the end.
final List<Recorded> recordedTurns = [
  for (final turn in jsonDecode(File('test/chat/recorded-turns.json').readAsStringSync()) as List)
    (
      name: turn['name'] as String,
      frames: [for (final f in turn['frames'] as List) (t: f['t'] as int, frame: Map<String, dynamic>.from(f['frame'] as Map))],
      midway: (t: turn['midway']['t'] as int, view: {'messages': turn['midway']['messages'], 'live': turn['midway']['live']}),
      end: {'messages': turn['end']['messages'], 'live': turn['end']['live']},
    ),
];

const _conversation = {'id': 'mission-1', 'title': 'Cancellations'};
MissionSnapshot view(Map<String, dynamic> json) => MissionSnapshot.fromJson({'conversation': _conversation, ...json});

/// The read that follows the beginning of the turn: nothing said or done yet.
final _begun = view({
  'messages': const <Object>[],
  'live': {'isStreaming': true, 'startedAt': '2026-12-25T00:00:00.000Z', 'streamingText': '', 'turn': {'id': 'turn-1', 'origin': 'user', 'startedAt': '2026-12-25T00:00:00.000Z', 'piece': null}, 'background': null},
});

/// What is there to see: which thing, of what kind, and what it says.
List<String> seen(List<FeedRow> rows) => [
  for (final row in rows)
    '${row.message.id} ${row.message.role} ${row.isSaid ? row.text.trimRight() : row.work?.did.map((one) => '${one.kind} ${one.n}').join(', ')}',
];

void main() {
  for (final turn in recordedTurns) {
    group(turn.name, () {
      final ending = seen(MissionFeed(view(turn.end)).rows);

      test('heard whole, it is what a read tells, and nothing is asked again', () {
        final feed = MissionFeed(_begun);
        final before = <String, String>{};
        for (final (t: _, :frame) in turn.frames) {
          final after = feed.hear(frame);
          expect(after, isNot(AfterNews.read), reason: '$frame');
          for (final row in feed.rows) {
            // Closing it only leaves out the spaces at its end.
            expect(row.text.trimRight(), startsWith((before[row.message.id] ?? '').trimRight()));
            before[row.message.id] = row.text;
          }
          expect(feed.rows.map((row) => row.element).toSet().length, feed.rows.length);
        }
        expect(seen(feed.rows), ending);
        expect(feed.working, isFalse);
        final elements = [for (final row in feed.rows) row.element];
        expect(feed.read(view(turn.end)), isFalse);
        expect(seen(feed.rows), ending);
        expect([for (final row in feed.rows) row.element], elements, reason: 'what draws each thing is the same to the end');
      });

      test('a read at any moment, answered at any other, neither doubles nor takes away', () {
        final half = turn.frames.where((f) => f.t <= turn.midway.t).length;
        for (var asked = 0; asked <= half; asked++) {
          for (var answered = half; answered <= turn.frames.length; answered++) {
            final feed = MissionFeed(_begun);
            final before = <String, String>{};
            void check() {
              for (final row in feed.rows) {
                expect(row.text.trimRight(), startsWith((before[row.message.id] ?? '').trimRight()), reason: 'asked at $asked, answered at $answered');
                before[row.message.id] = row.text;
              }
              expect(before.keys.toSet().difference({for (final row in feed.rows) row.message.id}), isEmpty);
            }

            for (var i = 0; i < turn.frames.length; i++) {
              if (i == asked) feed.asking();
              if (i == answered) expect(feed.read(view(turn.midway.view)), isFalse, reason: 'asked at $asked, answered at $answered');
              feed.hear(turn.frames[i].frame);
              check();
            }
            if (answered == turn.frames.length) feed.read(view(turn.midway.view));
            check();
            expect(seen(feed.rows), ending, reason: 'asked at $asked, answered at $answered');
          }
        }
      });

      test('opened in the middle, it goes on from there', () {
        final feed = MissionFeed(view(turn.midway.view));
        expect(feed.working, isTrue);
        for (final (:t, :frame) in turn.frames) {
          if (t > turn.midway.t) expect(feed.hear(frame), isNot(AfterNews.read), reason: '$frame');
        }
        expect(seen(feed.rows), ending);
      });

      test('a piece that is lost is asked for, and the text waits for it', () {
        final words = [for (final (i, f) in turn.frames.indexed) if (f.frame['event'] == 'agent_stream' && (f.frame['offset'] as int) > 0) i];
        for (final lost in words) {
          final feed = MissionFeed(_begun);
          var asks = 0;
          for (final (i, f) in turn.frames.indexed) {
            if (i == lost) continue;
            if (feed.hear(f.frame) == AfterNews.read) asks++;
          }
          expect(asks, greaterThan(0), reason: 'without the frame $lost');
          feed.read(view(turn.end));
          expect(seen(feed.rows), ending);
        }
      });
    });
  }

  group('along a turn', () {
    Map<String, dynamic> says(String id, int offset, String delta) => {
      'event': 'agent_stream', 'messageId': id, 'offset': offset, 'delta': delta,
      if (offset == 0) ...{'turnId': 'turn-1', 'origin': 'user', 'startedAt': '2026-12-25T00:00:0$id.000Z'},
    };
    Map<String, dynamic> closes(String id, int length, {bool complete = true}) => {
      'event': 'agent_message', 'complete': complete,
      'message': {'id': id, 'role': 'assistant', 'created_at': '2026-12-25 00:00:0$id.000', 'core_turn_id': 'turn-1', 'turn_origin': 'user', 'length': length},
    };
    Map<String, dynamic> work(String id, {int calls = 1, int running = 1, List<Map<String, Object>> did = const []}) => {
      'kind': 'turn-work', 'turnId': 'turn-1', 'startedAt': '2026-12-25T00:00:0$id.000Z', 'endedAt': null, 'calls': calls, 'running': running, 'failed': 0, 'asked': 0, 'did': did,
    };
    Map<String, dynamic> calls(String id, String tool, {int calls = 1, int running = 1, List<Map<String, Object>> did = const []}) => {
      'event': 'agent_tool', 'tool': tool, 'do': 'read', 'turnId': 'turn-1', 'workId': id, 'startedAt': '2026-12-25T00:00:0$id.000Z', 'work': work(id, calls: calls, running: running, did: did),
    };

    test('what it says before and after its work are two things, with the work between them', () {
      final feed = MissionFeed(_begun)
        ..hear(says('1', 0, 'I look at the notes.'))
        ..hear(closes('1', 20))
        ..hear(calls('2', 'Read'))
        ..hear({...calls('2', 'Read', running: 0, did: [{'do': 'read', 'n': 1}]), 'event': 'agent_tool_result'})
        ..hear(says('3', 0, 'They say 24 hours.'));
      expect([for (final row in feed.rows) row.isSaid ? row.text : row.work!.did.single.n], ['I look at the notes.', 1, 'They say 24 hours.']);
    });

    test('the call that runs is the newest, and none when all are over', () {
      final feed = MissionFeed(_begun)..hear(calls('2', 'Read'));
      expect(feed.rows.single.open!.now!.tool, 'Read');
      feed.hear(calls('2', 'Bash', calls: 2, running: 2));
      expect(feed.rows.single.open!.now!.tool, 'Bash');
      // An older count that comes late changes nothing.
      feed.hear(calls('2', 'Read'));
      expect(feed.rows.single.open!.now!.tool, 'Bash');
      feed.hear({...calls('2', 'Bash', calls: 2, running: 0), 'event': 'agent_tool_result'});
      expect(feed.rows.single.open!.now, isNull);
    });

    test('a message of the person in the middle stays at its time, and what was being said goes on above it', () {
      final feed = MissionFeed(_begun)..hear(says('1', 0, 'The first '));
      feed.asking();
      feed.read(view({
        'messages': [{'id': 'mine', 'role': 'user', 'content': 'And the prices?', 'created_at': '2026-12-25 00:00:02.500'}],
        'live': {'isStreaming': true, 'streamingText': 'The first ', 'turn': {'id': 'turn-1', 'origin': 'user', 'startedAt': '2026-12-25T00:00:00.000Z', 'piece': {'kind': 'said', 'id': '1', 'startedAt': '2026-12-25T00:00:01.000Z'}}},
      }));
      feed.hear(says('1', 10, 'thing.'));
      feed.hear(closes('1', 16));
      feed.hear(says('3', 0, 'The prices say nothing.'));
      expect([for (final row in feed.rows) row.text], ['The first thing.', 'And the prices?', 'The prices say nothing.']);
    });

    test('an attachment or a text that is not all here is read, and what was heard stays meanwhile', () {
      final feed = MissionFeed(_begun)..hear(says('1', 0, 'Here it is.'));
      expect(feed.hear(closes('1', 11, complete: false)), AfterNews.read);
      expect(feed.rows.single.text, 'Here it is.');
      expect(feed.hear(closes('4', 0)), AfterNews.read, reason: 'nothing of it was heard');
      expect(feed.rows, hasLength(1));
      expect((feed..hear(says('5', 0, 'One')))..hear(closes('5', 9)), isNotNull);
      expect(feed.rows.last.text, 'One', reason: 'another length: it stays until it is read');
    });

    test('what was not said by the agent, but by its provider, goes at once and does not come back with a read on its way', () {
      const error = 'The servers are overloaded.';
      final feed = MissionFeed(_begun)
        ..hear(says('1', 0, 'I look at the notes.'))
        ..hear(closes('1', 20))
        ..hear(says('2', 0, error));
      final read = view({
        'messages': [{'id': '1', 'role': 'assistant', 'content': 'I look at the notes.', 'created_at': '2026-12-25 00:00:01.000', 'core_turn_id': 'turn-1'}],
        'live': {'isStreaming': true, 'streamingText': error, 'turn': {'id': 'turn-1', 'origin': 'user', 'startedAt': '2026-12-25T00:00:00.000Z', 'piece': {'kind': 'said', 'id': '2', 'startedAt': '2026-12-25T00:00:02.000Z'}}},
      });
      feed.asking();
      expect(feed.hear({'event': 'agent_message_withdrawn', 'messageId': '2'}), AfterNews.asBefore);
      expect([for (final row in feed.rows) row.text], ['I look at the notes.']);
      feed.hear({'event': 'agent_done'});
      expect([for (final row in feed.rows) row.text], ['I look at the notes.'], reason: 'the end of its turn does not keep it');
      feed.read(read);
      expect([for (final row in feed.rows) row.text], ['I look at the notes.']);
      // Of two that write, the other goes on.
      final both = MissionFeed(_begun)
        ..hear(says('1', 0, 'Mine'))
        ..hear({'event': 'agent_stream', 'messageId': 'own', 'offset': 0, 'delta': error, 'turnId': 'turn-own', 'origin': 'subagent', 'startedAt': '2026-12-25T00:00:02.000Z'});
      expect(both.hear({'event': 'agent_message_withdrawn', 'messageId': 'own'}), AfterNews.asBefore);
      expect([for (final row in both.rows) row.text], ['Mine']);
    });

    test('what waited begins its turn when it is taken, before anything is said in it', () {
      final feed = MissionFeed(view({'messages': const <Object>[], 'live': const {'isStreaming': false, 'turn': null, 'background': null}}));
      expect(feed.working, isFalse);
      expect(feed.hear({'event': 'agent_dequeued'}), AfterNews.asBefore);
      expect(feed.working, isTrue);
      expect(feed.turn!.mine, isTrue);
    });

    test('what comes late from a turn that is over changes nothing', () {
      final feed = MissionFeed(_begun)
        ..hear(says('1', 0, 'Done.'))
        ..hear(closes('1', 5))
        ..hear({'event': 'agent_done'});
      expect(feed.working, isFalse);
      feed
        ..hear(calls('6', 'Bash'))
        ..hear(says('7', 0, 'A ghost'));
      expect(feed.rows, hasLength(1));
      expect(feed.working, isFalse);
      // But the line of its work is written again when its last call ends late.
      final card = {...work('2', running: 0, did: [{'do': 'run', 'n': 1}]), 'endedAt': '2026-12-25T00:00:09.000Z'};
      feed.hear({'event': 'agent_message', 'complete': true, 'message': {'id': '2', 'role': 'system', 'created_at': '2026-12-25 00:00:02.000', 'core_turn_id': 'turn-1', 'card': card}});
      expect(feed.rows.last.work!.did.single.n, 1);
      expect(feed.working, isFalse);
    });

    test('a turn that ended while a read was on its way does not take the next one with it', () {
      final feed = MissionFeed(_begun)..hear(says('1', 0, 'Done.'));
      feed.asking();
      feed.hear(closes('1', 5));
      feed.hear({'event': 'agent_done'});
      feed.hear({'event': 'agent_input_started'});
      feed.read(view({
        'messages': [
          {'id': '1', 'role': 'assistant', 'content': 'Done.', 'created_at': '2026-12-25 00:00:01.000', 'core_turn_id': 'turn-1'},
          {'id': 'mine', 'role': 'user', 'content': 'And now?', 'created_at': '2026-12-25 00:00:05.000'},
        ],
        'live': {'isStreaming': true, 'streamingText': '', 'turn': {'id': 'turn-2', 'origin': 'user', 'startedAt': '2026-12-25T00:00:05.000Z', 'piece': null}},
      }));
      expect(feed.isLive('turn-2'), isTrue);
      expect(feed.isLive('turn-1'), isFalse);
      expect(feed.working, isTrue);
    });

    test('a turn of the agent beside the one of the person: each says its own', () {
      final feed = MissionFeed(_begun)
        ..hear(says('1', 0, 'Mine '))
        ..hear({'event': 'agent_stream', 'messageId': 'own', 'offset': 0, 'delta': 'The helper finished.', 'turnId': 'turn-own', 'origin': 'subagent', 'startedAt': '2026-12-25T00:00:02.000Z'})
        ..hear(says('1', 5, 'goes on.'));
      expect([for (final row in feed.rows) row.text], ['Mine goes on.', 'The helper finished.']);
      feed.hear({'event': 'agent_turn_done'});
      expect(feed.isLive('turn-1'), isTrue);
      expect(feed.isLive('turn-own'), isFalse);
    });

    test('on another screen it goes on by itself from where it was', () {
      final feed = MissionFeed(_begun)..hear(says('1', 0, 'I look ')), other = MissionFeed.like(feed);
      feed.hear(says('1', 7, 'at the notes.'));
      expect(other.rows.single.text, 'I look ');
      other.hear(says('1', 7, 'at the notes.'));
      expect([other.rows.single.text, other.rows.single.element], [feed.rows.single.text, feed.rows.single.element]);
      feed.hear({'event': 'agent_done'});
      expect((feed.working, other.working), (false, true));
    });

    test('a call that is being written says so, and puts nothing in the conversation', () {
      final feed = MissionFeed(_begun)..hear({'event': 'agent_tool', 'tool': 'Write', 'turnId': 'turn-1'});
      expect(feed.rows, isEmpty);
      expect(feed.live.single.writingCall, isTrue);
      feed.hear(calls('2', 'Write'));
      expect(feed.live.single.writingCall, isFalse);
    });

    test('calls that only move the plan draw no line', () {
      final feed = MissionFeed(_begun)..hear(calls('2', 'TodoWrite', calls: 0, running: 0));
      expect(feed.rows, isEmpty);
    });

    test('how far its plan is comes in the news, whatever a read on its way says', () {
      Map<String, Object> plan(String second) => {'steps': [{'content': 'Read the rules', 'status': 'completed'}, {'content': 'Correct them', 'status': second}]};
      final read = view({...recordedTurns.first.end, 'snapshotId': 'one', 'plan': plan('pending')});
      final feed = MissionFeed(read)..asking();
      expect(feed.hear({'event': 'agent_system_row', 'plan': plan('in_progress')}), AfterNews.nothing);
      expect(feed.snapshot!.plan!.current!.text, 'Correct them');
      feed.read(read);
      expect(feed.snapshot!.plan!.current!.text, 'Correct them');
      expect(feed.hear({'event': 'agent_system_row'}), AfterNews.asBefore, reason: 'what that row is, only a read tells');
    });

    test('a lost connection of the provider is known until something else is heard', () {
      final feed = MissionFeed(_begun)..hear({'event': 'agent_session_notice', 'code': 'provider.retrying'});
      expect(feed.retrying, isTrue);
      feed.hear({'event': 'agent_usage'});
      expect(feed.retrying, isTrue);
      feed.hear(says('1', 0, 'Back.'));
      expect(feed.retrying, isFalse);
    });

    test('a lost connection of the provider is read by whoever comes in the middle of it', () {
      final read = view({
        'messages': const <Object>[],
        'live': {'isStreaming': true, 'turn': {'id': 'turn-1', 'origin': 'user', 'startedAt': null, 'isRetrying': true, 'piece': null}},
      });
      final feed = MissionFeed(read);
      expect(feed.retrying, isTrue);
      feed.asking();
      feed.hear(says('1', 0, 'Back.'));
      feed.read(read);
      expect(feed.retrying, isFalse, reason: 'what was heard after asking is later than the answer');
    });

    test('a very long answer stops growing where Desktop stops sending it', () {
      final feed = MissionFeed(view({
        'messages': const <Object>[],
        'live': {'isStreaming': true, 'streamingText': 'A long', 'textTruncated': true, 'turn': {'id': 'turn-1', 'origin': 'user', 'startedAt': null, 'piece': {'kind': 'said', 'id': '1', 'startedAt': '2026-12-25T00:00:01.000Z'}}},
      }));
      expect(feed.hear(says('1', 90, 'far')), AfterNews.nothing);
      expect(feed.rows.single.text, 'A long');
    });
  });

  group('what the person sends', () {
    const asks = {'id': '7', 'role': 'user', 'content': 'And the prices?', 'created_at': '2026-12-25 00:00:03.000'};
    MissionSnapshot after({List<Object> messages = const [], List<Object> pending = const []}) => view({...recordedTurns.first.end, 'messages': messages, 'pendingMessages': pending});

    test('is the same thing while it waits here, in the computer and in the conversation', () {
      final feed = MissionFeed(after())..sends('sent-1', 'And the prices?');
      feed.read(after(pending: [{'queueId': 'sent-1', 'text': 'And the prices?', 'deliveryMode': 'queue'}]));
      expect(feed.rows, isEmpty);
      feed.read(after(messages: [{...asks, 'queue_id': 'sent-1'}]));
      expect((feed.rows.single.element, feed.rows.single.message.id), ('sent-1', '7'));
      feed.read(after(messages: [asks]));
      expect(feed.rows.single.element, 'sent-1');
      expect(MissionFeed.like(feed).rows.single.element, 'sent-1');
    });

    test('what became of it comes in the news, whatever a read on its way says', () {
      final feed = MissionFeed(after(messages: [asks]))..asking();
      expect(feed.hear({'event': 'agent_input_receipt', 'messageId': '7', 'receipt': 'read'}), AfterNews.nothing);
      expect(feed.rows.single.message.receipt, 'read');
      feed.read(after(messages: [asks]));
      expect(feed.rows.single.message.receipt, 'read');
      expect(feed.hear({'event': 'agent_input_receipt', 'messageId': '8', 'receipt': 'read'}), AfterNews.asBefore);
      feed.asking();
      expect(feed.hear({'event': 'agent_input_receipt', 'messageId': '8', 'receipt': 'read'}), AfterNews.nothing);
      feed.read(after(messages: [asks, {...asks, 'id': '8'}]));
      expect(feed.rows.last.message.receipt, 'read');
      expect(feed.hear({'event': 'agent_input_receipt'}), AfterNews.asBefore);
    });

    test('a Desktop that does not say which one it was: the new one that says the same', () {
      final feed = MissionFeed(after(messages: [asks]))..sends('sent-1', 'And the prices?');
      feed.read(after(messages: [asks]));
      expect(feed.rows.single.element, '7', reason: 'that one was there before');
      feed.read(after(messages: [asks, {...asks, 'id': '8'}]));
      expect([for (final row in feed.rows) row.element], ['7', 'sent-1']);
      feed.read(after(messages: [asks, {...asks, 'id': '8'}, {...asks, 'id': '9'}]));
      expect([for (final row in feed.rows) row.element], ['7', 'sent-1', '9']);
    });

    test('one that waits in the computer is not the one that says the same before it', () {
      final waits = {'queueId': 'sent-2', 'text': 'And the prices?', 'deliveryMode': 'queue'};
      final feed = MissionFeed(after(pending: [waits]))..sends('sent-1', 'And the prices?');
      feed.read(after(messages: [asks], pending: [waits]));
      expect(feed.rows.single.element, 'sent-1');
      feed.read(after(messages: [asks, {...asks, 'id': '8'}]));
      expect(feed.rows.last.element, 'sent-2');
    });

    test('one that did not go is not looked for, and nothing began', () {
      final feed = MissionFeed(after())..sends('sent-1', 'And the prices?');
      expect([feed.begin(), feed.begin()], [true, false]);
      feed
        ..forget('sent-1')
        ..notBegun();
      expect(feed.working, isFalse);
      feed.read(after(messages: [asks]));
      expect(feed.rows.single.element, '7');
    });
  });

  group('with a Desktop that keeps a whole turn in one message', () {
    MissionSnapshot older({List<Map<String, Object?>> messages = const [], bool running = true, String text = '', String? own, String? tool}) => view({
      'messages': messages,
      'live': {'isStreaming': running, 'streamingText': text, 'tool': ?tool, if (own != null) 'background': {'text': own}},
    });
    Map<String, dynamic> says(String delta) => {'event': 'agent_stream', 'delta': delta};
    const stored = {'id': 'm1', 'role': 'assistant', 'content': 'Hello there, all of you.', 'created_at': '2026-12-25 00:00:01', 'core_turn_id': 'turn-1'};

    test('its words are not doubled whatever moment a read is answered', () {
      const words = ['Hello ', 'there, ', 'the ', 'the ', 'same ', 'word ', 'twice.'];
      final whole = words.join();
      for (var asked = 0; asked <= words.length; asked++) {
        for (var told = asked; told <= words.length; told++) {
          for (var answered = told; answered <= words.length; answered++) {
            final feed = MissionFeed(older());
            var before = '';
            for (var i = 0; i <= words.length; i++) {
              if (i == asked) feed.asking();
              if (i == answered) feed.read(older(text: words.take(told).join()));
              if (i < words.length) feed.hear(says(words[i]));
              final now = feed.rows.firstOrNull?.text ?? '';
              expect(now, startsWith(before));
              expect(whole, startsWith(now));
              before = now;
            }
            expect(before, whole, reason: 'asked at $asked, told up to $told, answered at $answered');
          }
        }
      }
    });

    test('opened in the middle, the words on their way are not doubled', () {
      // The read was answered with "Hello there, " and the words heard next had been gathered before it.
      final feed = MissionFeed(older(text: 'Hello there, '))
        ..hear(says('there, all '))
        ..hear(says('of you.'));
      expect(feed.rows.single.text, 'Hello there, all of you.');
    });

    test('its message takes the element of the text that was growing', () {
      final feed = MissionFeed(older())
        ..hear(says('Hello there, '))
        ..hear(says('all of you.'));
      final element = feed.rows.single.element;
      feed.hear({'event': 'agent_done'});
      expect(feed.working, isFalse);
      expect(feed.rows.single.element, element);
      feed
        ..asking()
        ..read(older(messages: [stored], running: false));
      expect(feed.rows.single.message.id, 'm1');
      expect(feed.rows.single.element, element);
      // And keeps it in the next reads.
      feed.read(older(messages: [stored], running: false));
      expect(feed.rows.single.element, element);
    });

    test('its end heard while a read is on its way', () {
      final feed = MissionFeed(older())..hear(says('Hello there, '));
      final element = feed.rows.single.element;
      feed
        ..asking()
        ..hear(says('all of you.'))
        ..hear({'event': 'agent_done'})
        ..read(older(text: 'Hello there, '));
      expect(feed.working, isFalse);
      expect(feed.rows.single.text, 'Hello there, all of you.');
      feed.read(older(messages: [stored], running: false));
      expect(feed.rows.single.element, element);
    });

    test('what a message of the person cuts is a message, and it goes on in another', () {
      final feed = MissionFeed(older())..hear(says('Hello there, all of you.'));
      final element = feed.rows.single.element;
      feed
        ..asking()
        ..read(older(messages: [stored, const {'id': 'mine', 'role': 'user', 'content': 'And me?', 'created_at': '2026-12-25 00:00:03'}], text: ''))
        ..hear(says('And you.'));
      expect([for (final row in feed.rows) row.text], ['Hello there, all of you.', 'And me?', 'And you.']);
      expect(feed.rows.first.element, element);
      expect(feed.rows.last.element, isNot(element));
    });

    test('a turn the agent began on its own is heard the same way', () {
      final feed = MissionFeed(older(running: false, own: 'The helper '));
      expect((feed.working, feed.answers), (true, false), reason: 'it is not the answer to anything the person can stop');
      feed.hear(says('finished.'));
      expect(feed.rows.single.text, 'The helper finished.');
      final heard = MissionFeed(older(running: false))
        ..hear({'event': 'agent_turn_started'})
        ..hear({'event': 'agent_tool', 'tool': 'Read'})
        ..hear(says('The helper finished.'));
      expect((heard.live.length, heard.answers), (1, false));
      heard.hear({'event': 'agent_turn_done'});
      expect((heard.working, heard.rows.single.text), (false, 'The helper finished.'));
    });

    test('its tools ask for a read later, as other news do', () {
      final feed = MissionFeed(older());
      expect(feed.hear({'event': 'agent_tool', 'tool': 'Read'}), AfterNews.asBefore);
      expect(feed.rows, isEmpty);
      expect(feed.inPieces, isFalse);
    });

    test('the tool that runs is the one that was heard, and none once it is over', () {
      final feed = MissionFeed(older())..hear({'event': 'agent_tool', 'tool': 'Bash'});
      expect(feed.turn!.call!.tool, 'Bash');
      feed.hear({'event': 'agent_tool_result', 'tool': 'Bash'});
      expect(feed.turn!.works, isFalse);
      // A read tells the last one, which was heard to end.
      feed.read(older(tool: 'Bash'));
      expect(feed.turn!.works, isFalse);
      // After a cut that is not known any more: the last one is the best guess.
      feed
        ..missed()
        ..read(older(tool: 'Bash'));
      expect(feed.turn!.call!.tool, 'Bash');
      feed.hear(says('It is done.'));
      expect(feed.turn!.works, isFalse, reason: 'it speaks: the tool is over');
    });
  });
}
