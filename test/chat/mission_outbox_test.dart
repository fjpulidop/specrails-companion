import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/mission_drafts.dart';
import 'package:specrails_companion/data/mission_outbox.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';

import '../connection_manager_test.dart' show FakeTransport;

final _outOfReach = MissionRequestException(408, 'timeout'), _notNow = MissionRequestException(409, 'Not now');

class _Agents extends MissionRepository {
  _Agents() : super(RpcChannel((_) {}));

  /// What was asked to go, and of that what arrived, each with its id.
  final tried = <String>[], told = <String, String>{};

  /// What comes back instead of a yes: for all, or by the words of a message.
  Object? refuses;
  final refusesOne = <String, Object>{};

  /// What the answer waits for.
  Completer<void>? answers;

  @override
  Future<void> send(String pid, String cid, String text, String queueId, {String mode = 'queue', List<String> attachmentIds = const [], String? questionId}) async {
    tried.add(text);
    final error = refuses ?? refusesOne[text];
    if (answers case final wait?) await wait.future;
    if (error != null) throw error;
    told[text] = queueId;
  }
}

class _Store implements RpcReadCache {
  final kept = <String, String>{};
  @override
  String? read(String key) => kept[key];
  @override
  void write(String key, String value) => kept[key] = value;
  @override
  void remove(String key) => kept.remove(key);
  @override
  Future<void> clear() async => kept.clear();
}

OutgoingMessage _message(String text, {String mission = 'm1', bool choice = false}) => OutgoingMessage(id: 'id of $text', project: 'p', mission: mission, text: text, choice: choice);

void main() {
  late _Agents agents;
  late ConnectionManager link;
  late Drafts drafts;
  late _Store store;
  MissionOutbox open({_Agents? by, String owner = 'h1'}) {
    final outbox = MissionOutbox(by ?? agents, all: drafts, owner: owner, link: link, store: store);
    addTearDown(outbox.close);
    return outbox;
  }

  List<String> waiting(MissionOutbox outbox) => [for (final one in outbox.messages) if (one.waiting) one.text];

  /// The page opens, with nothing but what the phone keeps, and no link yet.
  void starts() {
    link = ConnectionManager();
    drafts = Drafts();
    addTearDown(link.dispose);
  }

  setUp(() {
    agents = _Agents();
    store = _Store();
    starts();
    link.adopt(FakeTransport());
  });

  testWidgets('each goes when the one before has arrived, and stays until the conversation has it', (tester) async {
    final outbox = open(), heard = <String>[];
    outbox.follow((message, error) => heard.add('${message.text}: ${message.sent ? 'arrived' : message.leaving ? 'leaves' : 'is here'}'));
    agents.answers = Completer();
    outbox
      ..send(_message('Ship it on Friday')).ignore()
      ..send(_message('With the notes', mission: 'm2')).ignore();
    await tester.pump();
    expect(agents.tried, ['Ship it on Friday']);
    agents.answers!.complete();
    await tester.pump();
    expect(agents.told, {'Ship it on Friday': 'id of Ship it on Friday', 'With the notes': 'id of With the notes'});
    expect(heard, ['Ship it on Friday: is here', 'Ship it on Friday: leaves', 'With the notes: is here', 'Ship it on Friday: arrived', 'With the notes: leaves', 'With the notes: arrived']);
    expect(outbox.messages, hasLength(2));
    outbox.messages.toList().forEach(outbox.drop);
    await tester.pump(const Duration(minutes: 5));
    expect(agents.tried, hasLength(2));
  });

  group('out of reach', () {
    testWidgets('it waits with what was sent after it, and goes when the link is back', (tester) async {
      final computer = FakeTransport(), outbox = open();
      link.adopt(computer);
      computer.emitState(PeerState.failed);
      await tester.pump();
      agents.refuses = MissionRequestException(0, 'offline');
      outbox
        ..send(_message('Ship it on Friday')).ignore()
        ..send(_message('With the notes')).ignore();
      await tester.pump();
      expect(waiting(outbox), ['Ship it on Friday', 'With the notes']);
      await tester.pump(const Duration(minutes: 5));
      expect(agents.tried, hasLength(1), reason: 'nothing is asked of a link that is not there');
      agents.refuses = null;
      link.adopt(FakeTransport());
      await tester.pump();
      expect(agents.told.keys, ['Ship it on Friday', 'With the notes']);
    });

    testWidgets('it goes through the link that takes the place of a silent one', (tester) async {
      final outbox = open();
      agents
        ..refuses = MissionRequestException(0, 'disconnected')
        ..answers = Completer();
      outbox.send(_message('Ship it on Friday')).ignore();
      link.markSilent();
      await tester.pump();
      // What was asked of the silent one has no answer, just as the other takes over.
      link.adopt(FakeTransport());
      agents
        ..refuses = null
        ..answers!.complete()
        ..answers = null;
      await tester.pump();
      expect(link.isOnline, isTrue);
      expect(agents.told, {'Ship it on Friday': 'id of Ship it on Friday'});
      expect(agents.tried, hasLength(2));
    });

    testWidgets('with the link up it is tried again by itself, each time later', (tester) async {
      final outbox = open();
      agents.refuses = _outOfReach;
      outbox.send(_message('Ship it on Friday')).ignore();
      final tries = <int>[];
      for (var second = 0; second < 90; second++) {
        await tester.pump(const Duration(seconds: 1));
        if (agents.tried.length > tries.length + 1) tries.add(second + 1);
      }
      expect(tries, [2, 6, 14, 29, 59, 89]);
      expect(waiting(outbox), ['Ship it on Friday']);
      agents.refuses = null;
      await tester.pump(const Duration(seconds: 30));
      expect(agents.told, {'Ship it on Friday': 'id of Ship it on Friday'});
    });
  });

  testWidgets('one that is refused is in its box, with why until somebody says it, and the next one goes', (tester) async {
    final outbox = open();
    agents.refusesOne['Ship it on Friday'] = _notNow;
    outbox
      ..send(_message('Ship it on Friday')).ignore()
      ..send(_message('With the notes')).ignore();
    await tester.pump();
    expect(agents.told.keys, ['With the notes']);
    expect(drafts.of('m1'), 'Ship it on Friday');
    expect(outbox.refused, {'m1': _notNow});
  });

  testWidgets('a quick reply answers now or not at all', (tester) async {
    final outbox = open(), heard = <String>[];
    outbox.follow((message, error) => error == null ? null : heard.add(message.text));
    agents
      ..refuses = _outOfReach
      ..answers = Completer();
    outbox
      ..send(_message('Ship it on Friday')).ignore()
      ..send(_message('Yes', choice: true)).ignore();
    expect(store.kept.values.single, isNot(contains('Yes')));
    agents.answers!.complete();
    await tester.pump();
    expect(heard, ['Yes']);
    agents.refuses = null;
    await tester.pump(const Duration(seconds: 2));
    expect(agents.told.keys, ['Ship it on Friday']);
    expect(drafts.of('m1'), '');
    expect(outbox.refused, isEmpty);
  });

  testWidgets('taken back it is in its box, thrown away it is nowhere, and what ends later brings neither back', (tester) async {
    final outbox = open();
    agents
      ..refuses = _outOfReach
      ..answers = Completer();
    outbox
      ..send(_message('Ship it on Friday')).ignore()
      ..send(_message('With the notes')).ignore();
    outbox
      ..takeBack(outbox.messages.first)
      ..drop(outbox.messages.last);
    expect(drafts.of('m1'), 'Ship it on Friday');
    agents
      ..answers!.complete()
      ..refuses = null;
    await tester.pump(const Duration(minutes: 1));
    expect(drafts.of('m1'), 'Ship it on Friday');
    expect(agents.tried, ['Ship it on Friday']);
    expect(store.kept, isEmpty);
  });

  group('the phone closes the page', () {
    testWidgets('what waited is there again, is the same message, and goes once', (tester) async {
      agents.refuses = _outOfReach;
      final before = open();
      await before.send(_message('Ship it on Friday'));
      before.close();
      starts();
      final after = _Agents(), outbox = open(by: after);
      expect(waiting(outbox), ['Ship it on Friday']);
      expect(outbox.messages.single.at, before.messages.single.at);
      link.adopt(FakeTransport());
      await tester.pump();
      expect(after.told, {'Ship it on Friday': 'id of Ship it on Friday'});
      expect(store.kept, isEmpty);
    });

    testWidgets('it goes with the copy of the conversations, and is only for its computer', (tester) async {
      agents.refuses = _outOfReach;
      final before = open();
      await before.send(_message('Ship it on Friday'));
      before.close();
      starts();
      expect(open(owner: 'h2').messages, isEmpty);
      starts();
      expect(open().messages, hasLength(1));
      await store.clear();
      starts();
      expect(open().messages, isEmpty);
    });

    testWidgets('what another version of the app left does not matter', (tester) async {
      store.kept['outbox:h1'] = '[{"id": 7}]';
      expect(open().messages, isEmpty);
    });
  });

  testWidgets('nothing goes to another computer: what waited is in its box, and one that was leaving if it does not arrive', (tester) async {
    final outbox = open();
    agents
      ..refuses = _outOfReach
      ..answers = Completer();
    for (final text in ['Ship it on Friday', 'With the notes', 'And the tests']) {
      outbox.send(_message(text)).ignore();
    }
    await tester.pump();
    drafts.end();
    expect(drafts.of('m1'), 'With the notes\nAnd the tests');
    link.adopt(FakeTransport());
    await tester.pump();
    agents.answers!.complete();
    await tester.pump(const Duration(minutes: 1));
    expect(agents.tried, ['Ship it on Friday']);
    expect(drafts.of('m1'), 'Ship it on Friday\nWith the notes\nAnd the tests');
    expect(store.kept, isEmpty);
  });

  testWidgets('a phone that is put out says nothing more', (tester) async {
    final outbox = open();
    agents.refuses = _outOfReach;
    outbox.send(_message('Ship it on Friday')).ignore();
    await tester.pump();
    link.markRevoked();
    await tester.pump(const Duration(minutes: 1));
    expect(agents.tried, hasLength(1));
    expect(outbox.messages, isEmpty);
    // The same, when it is the answer to a message that says it.
    starts();
    link.adopt(FakeTransport());
    final other = open()..drafts.keep('m1', 'Wait, let me look');
    agents.refuses = MissionRequestException(401, 'unauthorized');
    other.send(_message('Ship it on Friday')).ignore();
    await tester.pump(const Duration(minutes: 1));
    expect(other.messages, isEmpty);
    expect(drafts.of('m1'), '');
  });
}
