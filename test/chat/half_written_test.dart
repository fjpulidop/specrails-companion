import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/mission_drafts.dart';
import 'package:specrails_companion/data/mission_outbox.dart';
import 'package:specrails_companion/data/prefs_cache.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';
import 'package:specrails_companion/features/welcome/welcome_flow.dart';
import 'package:specrails_companion/main.dart';

import '../cloud/fake_cloud.dart';
import '../picker_test_support.dart';

const _studio = DesktopConnection(token: 't1', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd1');
const _laptop = DesktopConnection(token: 't2', hubName: 'Laptop', hubInstanceId: 'h2', deviceId: 'd2');

const _full = (status: 409, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'conflict', 'message': 'The queue is full.'}});

/// Two missions that the computer and the cloud's copy both have.
typedef _Mission = ({String project, String id});
final _Mission _weekend = (project: FakeCloud.project, id: FakeCloud.mission);
const _Mission _export = (project: 'p-shop', id: 'm-export');

/// Another computer has it, and the one paired with takes nothing for it.
const _taken = (status: 409, json: {'v': 2, 'ok': false, 'summary': '', 'error': {'code': 'conflict', 'message': 'This mission is on your computer Laptop: here it can only be read.'}});

/// A computer paired with: it has what the cloud's copy has, and takes what is said to its missions.
class _Computer implements PeerTransport {
  final _messages = StreamController<Map<String, dynamic>>.broadcast(), _state = StreamController<PeerState>.broadcast();
  final _has = FakeCloud(opened: true, carries: true);

  /// What it was told, in order, and the files that came with each one.
  final told = <String>[], files = <List<String>>[];

  /// The missions it made: in which project and on what.
  final made = <String>[];

  /// Whether it shows its missions to this phone.
  bool missions = true;

  /// The other computer that has [_export], as this one tells it, and the last thing its agent said.
  Map<String, Object>? elsewhere;
  String? reply;

  /// The missions it was asked to go on with.
  final goesOn = <String>[];

  /// What a file on its way up waits for.
  Completer<void>? uploads;

  /// What the answer to a message waits for, and the answer when it is not a yes: to all, or to some by their words.
  Completer<void>? takes;
  ({int status, Object? json})? refuses;
  final refusesOne = <String, ({int status, Object? json})>{};

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;
  @override
  Stream<PeerState> get state => _state.stream;
  @override
  bool get isOpen => true;
  @override
  DateTime? get lastHeard => null;

  /// What the cloud's copy has, as the computer that has it says it.
  ({int status, Object? json}) _usual(Map<String, dynamic> frame) {
    final usual = _has.usual(frame);
    if (usual.json case {'data': {'conversation': final Map mission, 'messages': final List messages}}) {
      final json = usual.json as Map, there = mission['id'] == _export.id ? elsewhere : null;
      return (
        status: usual.status,
        json: {
          ...json,
          'data': {
            ...json['data'] as Map,
            'conversation': {...mission, 'elsewhere': there},
            if (reply != null) 'messages': [messages.first, {...messages[1] as Map, 'content': reply}],
          },
          if (there != null && there['coming'] != true)
            'state': {
              'offers': [
                {
                  'id': 'continue_here', 'label': 'Continue here', //
                  'call': {'tool': 'specrails_projects', 'args': {'action': 'profiles', 'ref': 'mission:${mission['id']}', 'options': {'op': 'continue_mission'}}},
                },
              ],
            },
        },
      );
    }
    return usual;
  }

  /// It says that something of [_export] changed.
  void tells() => emit({'type': 'mission.updated', 'projectId': _export.project, 'conversationId': _export.id, 'event': 'changed'});

  @override
  void send(Map<String, dynamic> frame) {
    if (frame['type'] != 'rpc') return;
    final body = frame['body'];
    final isMessage = body is Map && body['action'] == 'send', isFile = body is Map && body['action'] == 'attach', isNew = body is Map && body['action'] == 'create';
    if (isNew) made.add([body['project'], body['provider'], ?body['model']].join(' '));
    if (body case {'action': 'profiles', 'ref': final String mission, 'options': {'op': 'continue_mission'}}) {
      goesOn.add(mission);
      elsewhere = null;
      return scheduleMicrotask(() => emit({'type': 'rpc_result', 'id': frame['id'], 'status': 200, 'json': const {'v': 2, 'ok': true, 'summary': '', 'data': <String, Object?>{}}}));
    }
    if (isMessage) {
      told.add('${body['message']}');
      files.add([...?(body['options'] as Map)['attachmentIds'] as List?]);
    }
    final answer = isMessage
        ? refuses ?? refusesOne[body['message']] ?? (status: 200, json: const {'v': 2, 'ok': true, 'summary': '', 'data': <String, Object?>{}})
        : isFile
        ? (status: 200, json: const {'v': 2, 'ok': true, 'summary': '', 'data': {'attachmentId': 'f1'}})
        : isNew
        ? (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'ref': 'mission:${_export.id}'}})
        : frame['path'] == '/v1/capabilities'
        ? (
            status: 200,
            json: {
              'protocolVersion': 5,
              'features': {
                'missions': missions, 'missionControl': true, 'repositories': true, //
                'mcp': const {'specrails_missions': ['list', 'get', 'send', 'attach'], 'specrails_projects': ['list', 'get', 'profiles'], 'specrails_inbox': ['list']},
              },
            },
          )
        : _usual(frame);
    void say() => emit({'type': 'rpc_result', 'id': frame['id'], 'status': answer.status, 'json': answer.json});
    final waits = isMessage ? takes : isFile ? uploads : null;
    waits != null ? waits.future.then((_) => say()) : scheduleMicrotask(say);
  }

  void emit(Map<String, dynamic> frame) => _messages.isClosed ? null : _messages.add(frame);

  /// The link is lost.
  void drops() => _state.add(PeerState.failed);

  @override
  Future<void> dispose() async {
    await _messages.close();
    await _state.close();
  }
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _wait(WidgetTester tester, [int times = 10]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

FakeCloud _in() => FakeCloud(opened: true, carries: true, state: FakeCloud.inside());

/// The app with [cloud] (signed out without one) and, linked, the computer it is paired with.
Future<ProviderContainer> _start(WidgetTester tester, {FakeCloud? cloud, _Computer? computer}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  FlutterSecureStorage.setMockInitialValues({if (computer != null) 'specrails-companion.desktop': jsonEncode(_studio.toJson())});
  final cache = await PrefsCache.create();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cloudHostProvider.overrideWithValue(cloud ?? FakeCloud(opened: true, carries: true)),
      cloudAnswerProvider.overrideWithValue(''),
      cloudOfferedProvider.overrideWithValue(true),
      initialLanguageProvider.overrideWithValue('en'),
      reconnectControllerProvider.overrideWithValue(null),
      rpcCacheProvider.overrideWithValue(cache),
      draftStoreProvider.overrideWithValue(cache.beside('written:')),
    ],
    child: const CompanionApp(),
  ));
  await _wait(tester, 14);
  final app = ProviderScope.containerOf(tester.element(find.byType(SplashGate)));
  if (computer != null) await _link(tester, app, computer);
  return app;
}

Future<void> _link(WidgetTester tester, ProviderContainer app, _Computer computer) async {
  app.read(desktopSessionProvider).adopt(computer);
  await _wait(tester);
}

/// Under whatever is open.
NavigatorState _pages(WidgetTester tester) => Navigator.of(tester.element(find.byType(SplashGate, skipOffstage: false)));

/// Opens [mission] as a tap on it does: in a screen of its own, in place of the one that was open.
Future<void> _open(WidgetTester tester, _Mission mission) async {
  await _close(tester);
  _pages(tester).push(MaterialPageRoute<void>(builder: (_) => MissionsScreen(projectId: mission.project, projectName: 'Shop', initialMissionId: mission.id, detailOnly: true, asPage: true)));
  await _wait(tester, 12);
}

Future<void> _close(WidgetTester tester) async {
  _pages(tester).popUntil((page) => page.isFirst);
  await _wait(tester);
}

Future<void> _write(WidgetTester tester, String text) async {
  await tester.enterText(_key('mission-composer'), text);
  await tester.pump();
}

Future<void> _send(WidgetTester tester) async {
  await tester.tap(_key('mission-send'));
  await _wait(tester, 4);
}

String _box(WidgetTester tester) => tester.widget<TextField>(_key('mission-composer')).controller!.text;

/// The phone closes the page.
Future<void> _shut(WidgetTester tester) => tester.pumpWidget(const SizedBox());

/// What the first message of a new mission says, and the project that is chosen for it.
(String, String) _fresh(WidgetTester tester) =>
    (tester.widget<TextField>(_key('compose-field')).controller!.text, tester.widget<Text>(find.descendant(of: _key('compose-project'), matching: find.byType(Text))).data!);

Future<void> _writeNew(WidgetTester tester, String text) async {
  await tester.enterText(_key('compose-field'), text);
  await tester.pump();
}

Future<void> _choose(WidgetTester tester, String project) async {
  await tester.tap(_key('compose-project'));
  await _wait(tester);
  await tester.tap(find.text(project).last);
  await _wait(tester);
}

/// What the browser keeps for this page.
Future<String> _disk() async {
  final prefs = await SharedPreferences.getInstance();
  return [for (final key in prefs.getKeys()) '$key ${prefs.get(key)}'].join('\n');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final isDirect in [true, false]) {
    testWidgets('${isDirect ? 'linked to its computer' : 'through the cloud'}: what is half written waits in its own mission, and nowhere else', (tester) async {
      await _start(tester, cloud: isDirect ? null : _in(), computer: isDirect ? _Computer() : null);
      await _open(tester, _weekend);
      await _write(tester, 'Wait, let me look');
      await _open(tester, _export);
      expect(_box(tester), isEmpty);
      await _write(tester, 'And the phone');
      await _open(tester, _weekend);
      expect(_box(tester), 'Wait, let me look');
      await _write(tester, '');
      await _open(tester, _export);
      expect(_box(tester), 'And the phone');
      await _open(tester, _weekend);
      expect(_box(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('${isDirect ? 'linked to its computer' : 'through the cloud'}: what is half written outlives the page, until it is sent', (tester) async {
      var cloud = _in();
      Future<ProviderContainer> start() {
        // What was asked before is there each time the page opens.
        cloud = _in()..orders.addAll(cloud.orders);
        return _start(tester, cloud: isDirect ? null : cloud, computer: isDirect ? _Computer() : null);
      }

      await start();
      await _open(tester, _export);
      await _write(tester, 'Wait, let me look');
      await _open(tester, _weekend);
      await _write(tester, 'And the phone');
      await _shut(tester);
      await start();
      await _open(tester, _export);
      expect(_box(tester), 'Wait, let me look');
      await _send(tester);
      await _open(tester, _weekend);
      expect(_box(tester), 'And the phone');
      await _shut(tester);
      await start();
      await _open(tester, _export);
      expect(_box(tester), isEmpty);
      await _open(tester, _weekend);
      expect(_box(tester), 'And the phone');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a file that went up and was not sent outlives the page with its words', (tester) async {
    picksNotes();
    final computer = _Computer(), back = _Computer();
    await _start(tester, computer: computer);
    await _open(tester, _export);
    await tester.tap(_key('mission-attach'));
    await _wait(tester);
    await tester.tap(_key('attach-file'));
    await _wait(tester);
    await _write(tester, 'With the notes');
    await _shut(tester);
    await _start(tester, computer: back);
    await _open(tester, _export);
    expect([_box(tester), find.text('notes.txt').evaluate().length], ['With the notes', 1]);
    await _send(tester);
    expect([back.told, back.files], [['With the notes'], [['f1']]]);
    expect(await _disk(), isNot(contains('notes.txt')));
  });

  testWidgets('a message through the cloud that is not known to have arrived outlives the page, and goes back to its box if it did not', (tester) async {
    final cloud = _in();
    await _start(tester, cloud: cloud);
    await _open(tester, _export);
    await _write(tester, 'Wait, let me look');
    await _send(tester);
    expect(_box(tester), isEmpty);
    await _shut(tester);
    // With nobody looking, the time in which its computer could take it goes by.
    final later = _in()..orders.add({...cloud.orders.single, 'state': 'expired'});
    await _start(tester, cloud: later);
    await _open(tester, _export);
    expect(_box(tester), isEmpty);
    expect(find.text('“Wait, let me look”'), findsOneWidget);
    await tester.tap(_key('order-write-again-o1'));
    await _wait(tester);
    expect(_box(tester), 'Wait, let me look');
  });

  testWidgets('a new mission outlives its screen and the page, with where it was to begin', (tester) async {
    final computer = _Computer(), back = _Computer();
    var app = await _start(tester, computer: computer);
    expect(_fresh(tester), ('', 'Shop'));
    await _writeNew(tester, 'A map of the beds');
    await _choose(tester, 'Garden');
    expect(_fresh(tester), ('A map of the beds', 'Garden'));
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(find.text('Export the customer list as CSV').first);
    await _wait(tester, 12);
    expect(_key('compose-field'), findsNothing);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(_key('menu-new-mission'));
    await _wait(tester);
    expect(_fresh(tester), ('A map of the beds', 'Garden'));
    await _shut(tester);
    app = await _start(tester, computer: back);
    expect(_fresh(tester), ('A map of the beds', 'Garden'));
    // What is written while it is being made is for its next message.
    back.takes = Completer();
    await tester.tap(_key('compose-send'));
    await _wait(tester, 2);
    await tester.tap(_key('compose-send'), warnIfMissed: false);
    await _writeNew(tester, 'A map of the beds, and the paths');
    back.takes!.complete();
    await _wait(tester, 14);
    expect([back.made, back.told], [['p-garden codex'], ['A map of the beds']]);
    expect(_box(tester), ', and the paths');
    expect(app.read(missionOutboxProvider).drafts.fresh, isNull);
    expect(await _disk(), isNot(contains('A map of the beds')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new mission that could not be made is still there to be tried again, also from another screen', (tester) async {
    final computer = _Computer()..refuses = _full;
    await _start(tester, computer: computer);
    await _writeNew(tester, 'A map of the shops');
    computer.takes = Completer();
    await tester.tap(_key('compose-send'));
    await _wait(tester, 2);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(find.text('Export the customer list as CSV').first);
    await _wait(tester, 12);
    await tester.tap(_key('open-menu'));
    await _wait(tester);
    await tester.tap(_key('menu-new-mission'));
    await _wait(tester);
    // It is still being made: nobody makes it twice.
    expect(find.descendant(of: _key('compose-send'), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    await tester.tap(_key('compose-send'), warnIfMissed: false);
    computer.takes!.complete();
    await _wait(tester);
    expect(computer.made, hasLength(1));
    expect(_fresh(tester), ('A map of the shops', 'Shop'));
    expect(find.descendant(of: _key('compose-send'), matching: find.byType(CircularProgressIndicator)), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with two computers a new mission waits with the one it is for', (tester) async {
    final app = await _start(tester, computer: _Computer());
    final desktops = app.read(desktopProvider.notifier);
    await _writeNew(tester, 'A map of the shops');
    await desktops.pair(_laptop, _Computer());
    await _wait(tester, 14);
    expect(_fresh(tester), ('', 'Shop'));
    await _writeNew(tester, 'For Laptop');
    await desktops.switchTo(_studio);
    await _link(tester, app, _Computer());
    await _wait(tester);
    expect(_fresh(tester), ('A map of the shops', 'Shop'));
    await desktops.unpair();
    await _wait(tester, 14);
    expect(app.read(desktopProvider)?.hubInstanceId, _laptop.hubInstanceId);
    await _link(tester, app, _Computer());
    expect(_fresh(tester), ('For Laptop', 'Shop'));
    expect(await _disk(), isNot(contains('A map of the shops')));
  });

  testWidgets('a file still going up when its mission is closed goes with the next message', (tester) async {
    picksNotes();
    final computer = _Computer()..uploads = Completer();
    await _start(tester, computer: computer);
    await _open(tester, _export);
    await tester.tap(_key('mission-attach'));
    await _wait(tester);
    await tester.tap(_key('attach-file'));
    await _wait(tester);
    await _open(tester, _export);
    expect(find.text('notes.txt'), findsNothing);
    computer.uploads!.complete();
    await _wait(tester);
    expect(find.text('notes.txt'), findsOneWidget);
    await _open(tester, _weekend);
    expect(find.text('notes.txt'), findsNothing);
    await _open(tester, _export);
    await _write(tester, 'With the notes');
    await _send(tester);
    expect([computer.told, computer.files], [['With the notes'], [['f1']]]);
    expect(find.text('notes.txt'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a notice of another mission, tapped while writing, loses nothing', (tester) async {
    final cloud = _in();
    await _start(tester, cloud: cloud);
    await _open(tester, _export);
    await _write(tester, 'Wait, let me look');
    cloud.tap!('mission/${_weekend.project}/${_weekend.id}');
    await _wait(tester, 20);
    expect(find.textContaining('I would print them as they come'), findsWidgets);
    expect(_box(tester), isEmpty);
    await _open(tester, _export);
    expect(_box(tester), 'Wait, let me look');
  });

  testWidgets('it is the same mission through its computer and through the cloud, where a notice leads', (tester) async {
    final cloud = _in();
    final app = await _start(tester, cloud: cloud, computer: _Computer());
    await _open(tester, _export);
    await _write(tester, 'Wait, let me look');
    cloud.tap!('mission/${_weekend.project}/${_weekend.id}');
    await _wait(tester, 20);
    expect(app.read(sourceProvider), DataSource.cloud);
    await _open(tester, _export);
    expect(_box(tester), 'Wait, let me look');
    await _write(tester, 'Wait, let me look at it');
    await _close(tester);
    app.read(sourceChoiceProvider.notifier).choose(null);
    await _wait(tester);
    expect(app.read(sourceProvider), DataSource.desktop);
    await _open(tester, _export);
    expect(_box(tester), 'Wait, let me look at it');
  });

  testWidgets('signing out forgets it, also for who signs in again, and not what is written to a computer', (tester) async {
    final cloud = _in();
    final app = await _start(tester, cloud: cloud, computer: _Computer());
    await _open(tester, _weekend);
    await _write(tester, 'For its computer');
    await _close(tester);
    app.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    await _wait(tester);
    await _open(tester, _export);
    await _write(tester, 'For the cloud');
    unawaited(app.read(cloudProvider.notifier).signOut());
    await _wait(tester);
    expect(app.read(sourceProvider), DataSource.desktop);
    await _open(tester, _export);
    expect(_box(tester), isEmpty);
    await _open(tester, _weekend);
    expect(_box(tester), 'For its computer');
    await _close(tester);
    cloud.say(FakeCloud.inside());
    app.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    await _wait(tester);
    await _open(tester, _export);
    expect(_box(tester), isEmpty);
    expect(await _disk(), allOf(contains('For its computer'), isNot(contains('For the cloud'))));
  });

  testWidgets('signed out from another page while this one was closed, it is gone too; a cloud that does not open says nothing of who is in', (tester) async {
    await _start(tester, cloud: _in());
    await _open(tester, _export);
    await _write(tester, 'Wait, let me look');
    await _shut(tester);
    await _start(tester, cloud: FakeCloud(opened: true, carries: true, ready: false));
    expect(await _disk(), contains('Wait, let me look'));
    await _shut(tester);
    await _start(tester);
    expect(await _disk(), isNot(contains('Wait, let me look')));
  });

  testWidgets('a computer that has no missions to show for a while forgets nothing', (tester) async {
    final first = _Computer(), second = _Computer()..missions = false;
    final app = await _start(tester, computer: first);
    await _open(tester, _export);
    await _write(tester, 'Wait, let me look');
    first.drops();
    await _wait(tester);
    await _link(tester, app, second);
    expect(_key('mission-composer'), findsNothing);
    expect(app.read(draftsProvider).of(_export.id), 'Wait, let me look');
    second.drops();
    await _wait(tester);
    await _link(tester, app, _Computer());
    expect(_box(tester), 'Wait, let me look');
  });

  group('a mission that another computer has, linked to the one paired with', () {
    testWidgets('there is no box: it says what it takes to write, and going on with it there brings the box back as it was', (tester) async {
      final computer = _Computer();
      await _start(tester, computer: computer);
      await _open(tester, _export);
      await _write(tester, 'Wait, let me look');
      computer
        ..elsewhere = {'name': 'Laptop'}
        ..tells();
      await _wait(tester, 12);
      expect(_key('mission-composer'), findsNothing);
      expect(find.text('It is on Laptop. Here you only read it.'), findsOneWidget);
      expect(find.text('To write here, first continue the mission on Studio.\nWhat you were writing here is kept.'), findsOneWidget);
      expect(find.text('Continue here'), findsNothing);
      await tester.tap(find.text('Continue on Studio'));
      await _wait(tester, 12);
      expect(computer.goesOn, ['mission:${_export.id}']);
      expect(_key('mission-held'), findsNothing);
      expect(_box(tester), 'Wait, let me look');
      expect([computer.told, tester.takeException()], [isEmpty, isNull]);
    });

    testWidgets('a message it did not take because another one has it by now is kept, and why is said once', (tester) async {
      final computer = _Computer()
        ..takes = Completer()
        ..refuses = _taken;
      final app = await _start(tester, computer: computer);
      await _open(tester, _export);
      await _write(tester, 'Wait, let me look');
      await _send(tester);
      computer.elsewhere = {'name': 'Laptop'};
      computer.takes!.complete();
      await _wait(tester, 12);
      expect(computer.told, ['Wait, let me look']);
      expect(find.text('To write here, first continue the mission on Studio.\nWhat you were writing here is kept.'), findsOneWidget);
      expect(find.textContaining('This mission is on your computer'), findsNothing);
      expect(app.read(draftsProvider).of(_export.id), 'Wait, let me look');
      expect(tester.takeException(), isNull);
    });

    testWidgets('on its way there, it says when it can be written in', (tester) async {
      await _start(tester, computer: _Computer()..elsewhere = {'name': 'Studio', 'coming': true});
      await _open(tester, _export);
      expect(find.text('On its way to Studio.'), findsOneWidget);
      expect(find.text('You can write here as soon as it is on Studio.'), findsOneWidget);
      expect([_key('mission-composer').evaluate().length, _key('mission-continue-here').evaluate().length], [0, 0]);
    });

    testWidgets('what its agent lets choose is read, and nobody chooses it from here; nor does it matter that the other one has no name', (tester) async {
      final computer = _Computer()..reply = 'Which columns?\n```options\n["The ones on screen","All of them"]\n```';
      await _start(tester, computer: computer);
      await _open(tester, _export);
      expect(find.widgetWithText(OutlinedButton, 'All of them'), findsOneWidget);
      computer
        ..elsewhere = {'name': ''}
        ..tells();
      await _wait(tester, 12);
      expect(find.text('It is on another computer. Here you only read it.'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'All of them'), findsNothing);
      expect(find.text('All of them'), findsOneWidget);
      expect(_key('mission-held'), findsOneWidget);
    });
  });

  testWidgets('unpairing forgets it', (tester) async {
    final app = await _start(tester, computer: _Computer());
    await _open(tester, _export);
    await _write(tester, 'Wait, let me look');
    await _close(tester);
    await app.read(desktopProvider.notifier).unpair();
    await _wait(tester);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(app.read(draftsProvider).of(_export.id), isEmpty);
    expect(await _disk(), isNot(contains('Wait, let me look')));
    expect(tester.takeException(), isNull);
  });

  for (final isOpen in [true, false]) {
    testWidgets('a computer that puts this phone out takes it along${isOpen ? '' : ', also with no mission open'}', (tester) async {
      final computer = _Computer();
      final app = await _start(tester, computer: computer);
      await _open(tester, _export);
      await _write(tester, 'Wait, let me look');
      if (!isOpen) await _close(tester);
      computer.emit({'type': 'revoked'});
      await _wait(tester);
      await app.read(desktopProvider.notifier).pair(const DesktopConnection(token: 't3', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd3'), _Computer());
      await _wait(tester);
      await _open(tester, _export);
      expect(_box(tester), isEmpty);
    });
  }

  testWidgets('with two computers each has its own, and only the one that is unpaired forgets', (tester) async {
    final app = await _start(tester, computer: _Computer());
    final desktops = app.read(desktopProvider.notifier);
    await _open(tester, _weekend);
    await _write(tester, 'For Studio');
    await _close(tester);
    await desktops.pair(_laptop, _Computer());
    await _wait(tester);
    await _open(tester, _export);
    await _write(tester, 'For Laptop');
    await _close(tester);
    await desktops.switchTo(_studio);
    await _link(tester, app, _Computer());
    await desktops.forget(_laptop);
    await _open(tester, _weekend);
    expect(_box(tester), 'For Studio');
    await _close(tester);
    await desktops.pair(_laptop, _Computer());
    await _wait(tester);
    await _open(tester, _export);
    expect(_box(tester), isEmpty);
  });

  testWidgets('what waits for a computer that is not used any more is in its box again, once', (tester) async {
    final cloud = _in(), computer = _Computer();
    final app = await _start(tester, cloud: cloud, computer: computer);
    await _open(tester, _export);
    computer.drops();
    await _wait(tester);
    for (final message in ['Ship it on Friday', 'With the notes']) {
      await _write(tester, message);
      await _send(tester);
      expect(_box(tester), isEmpty);
    }
    expect(find.text('Goes out when the connection is back'), findsNWidgets(2));
    await _write(tester, 'And the tests?');
    cloud.tap!('mission/${_weekend.project}/${_weekend.id}');
    await _wait(tester, 20);
    await _open(tester, _export);
    expect(_box(tester), 'Ship it on Friday\nWith the notes\nAnd the tests?');
    await _send(tester);
    expect(cloud.sent.single['text'], 'Ship it on Friday\nWith the notes\nAnd the tests?');
    expect(_box(tester), isEmpty);
    await _close(tester);
    // Its computer is back: what went already does not go again.
    app.read(sourceChoiceProvider.notifier).choose(null);
    final back = _Computer();
    await _link(tester, app, back);
    await _open(tester, _export);
    expect(_box(tester), isEmpty);
    expect(find.text('Ship it on Friday', findRichText: true), findsNothing);
    expect([...computer.told, ...back.told], isEmpty);
  });

  for (final arrives in [true, false]) {
    testWidgets('a message still leaving when the phone goes to the cloud ${arrives ? 'is not written again' : 'and that never arrives is in its box'}', (tester) async {
      final cloud = _in(), computer = _Computer()..takes = Completer();
      await _start(tester, cloud: cloud, computer: computer);
      await _open(tester, _export);
      await _write(tester, 'Ship it on Friday');
      await _send(tester);
      cloud.tap!('mission/${_weekend.project}/${_weekend.id}');
      await _wait(tester, 20);
      await _open(tester, _export);
      expect(_box(tester), isEmpty);
      arrives ? computer.takes!.complete() : computer.drops();
      await _wait(tester);
      expect(_box(tester), arrives ? isEmpty : 'Ship it on Friday');
    });
  }

  testWidgets('of two messages in a row the second leaves too when their mission is closed before', (tester) async {
    final computer = _Computer()..takes = Completer();
    await _start(tester, computer: computer);
    await _open(tester, _export);
    for (final message in ['Ship it on Friday', 'With the notes']) {
      await _write(tester, message);
      await _send(tester);
    }
    await _close(tester);
    expect(computer.told, ['Ship it on Friday']);
    computer.takes!.complete();
    await _wait(tester);
    expect(computer.told, ['Ship it on Friday', 'With the notes']);
    await _open(tester, _export);
    expect(_box(tester), isEmpty);
    expect(computer.told, hasLength(2));
  });

  testWidgets('a message that waits leaves with any screen in front, and one that is refused says why when its mission is opened', (tester) async {
    final computer = _Computer(), back = _Computer()..refusesOne['Ship it on Friday'] = _full;
    final app = await _start(tester, computer: computer);
    await _open(tester, _export);
    computer.drops();
    await _wait(tester);
    for (final message in ['Ship it on Friday', 'With the notes']) {
      await _write(tester, message);
      await _send(tester);
    }
    await _close(tester);
    await _link(tester, app, back);
    expect(back.told, ['Ship it on Friday', 'With the notes']);
    await _open(tester, _export);
    expect(_box(tester), 'Ship it on Friday');
    final why = find.descendant(of: _key('mission-inline-error'), matching: find.text('The queue is full.'));
    expect(why, findsOneWidget);
    // Sent again it is said no more.
    back.refusesOne.clear();
    await _send(tester);
    await _wait(tester);
    expect(back.told, hasLength(3));
    expect(why, findsNothing);
  });

  testWidgets('a message on its way when another link takes the place of a dead one goes through that one', (tester) async {
    final computer = _Computer()..takes = Completer(), back = _Computer();
    final app = await _start(tester, computer: computer);
    await _open(tester, _export);
    await _write(tester, 'Ship it on Friday');
    await _send(tester);
    await _link(tester, app, back);
    await _wait(tester, 30);
    expect(app.read(desktopSessionProvider).isOnline, isTrue);
    expect(back.told, ['Ship it on Friday']);
    expect(find.text('Goes out when the connection is back'), findsNothing);
  });

  testWidgets('a message that waits outlives the page, and leaves when there is a link again', (tester) async {
    final computer = _Computer(), back = _Computer();
    await _start(tester, computer: computer);
    await _open(tester, _export);
    computer.drops();
    await _wait(tester);
    await _write(tester, 'Ship it on Friday');
    await _send(tester);
    await _write(tester, 'Wait, let me look');
    // The phone closes the page, and the person opens it again.
    await _shut(tester);
    await _start(tester, computer: back);
    expect(back.told, ['Ship it on Friday']);
    await _wait(tester);
    expect(await _disk(), isNot(contains('Ship it on Friday')));
    await _open(tester, _export);
    expect(_box(tester), 'Wait, let me look');
  });

  testWidgets('a message that waits can be written on, or thrown away', (tester) async {
    final computer = _Computer(), back = _Computer();
    final app = await _start(tester, computer: computer);
    await _open(tester, _export);
    computer.drops();
    await _wait(tester);
    final waits = find.text('Goes out when the connection is back');
    Future<void> choose(String what) async {
      await tester.tap(find.text('Ship it on Friday', findRichText: true).first);
      await _wait(tester);
      expect(find.text('Steer now'), findsNothing);
      await tester.tap(find.text(what));
      await _wait(tester);
      expect(waits, findsNothing);
    }

    await _write(tester, 'Ship it on Friday');
    await _send(tester);
    expect(waits, findsOneWidget);
    await choose('Edit');
    expect(_box(tester), 'Ship it on Friday');
    expect(tester.widget<TextField>(_key('mission-composer')).focusNode!.hasFocus, isTrue);
    await _send(tester);
    expect(waits, findsOneWidget);
    await choose('Remove queued message');
    expect(_box(tester), isEmpty);
    await _link(tester, app, back);
    await _wait(tester, 30);
    expect(back.told, isEmpty);
    expect(await _disk(), isNot(contains('Ship it on Friday')));
  });

  testWidgets('a message written again because it has not left is the same one', (tester) async {
    final computer = _Computer(), back = _Computer();
    final app = await _start(tester, computer: computer);
    await _open(tester, _export);
    computer.drops();
    await _wait(tester);
    for (var i = 0; i < 2; i++) {
      await _write(tester, 'Ship it on Friday');
      await _send(tester);
      expect(_box(tester), isEmpty);
    }
    expect(find.text('Goes out when the connection is back'), findsOneWidget);
    await _link(tester, app, back);
    await _wait(tester, 30);
    expect(back.told, ['Ship it on Friday']);
    // Once it has gone, the same words are another message.
    await _write(tester, 'Ship it on Friday');
    await _send(tester);
    expect(back.told, hasLength(2));
  });

  testWidgets('another computer hears nothing of what waited for the first', (tester) async {
    final computer = _Computer(), laptop = _Computer();
    final app = await _start(tester, computer: computer);
    await _open(tester, _export);
    computer.drops();
    await _wait(tester);
    await _write(tester, 'Ship it on Friday');
    await _send(tester);
    await _close(tester);
    await app.read(desktopProvider.notifier).pair(_laptop, laptop);
    await _wait(tester, 30);
    expect(laptop.told, isEmpty);
    await _open(tester, _export);
    expect(_box(tester), 'Ship it on Friday');
  });

  testWidgets('the box of a mission opened again follows a message that was still leaving', (tester) async {
    final cloud = _in(), leaves = Completer<void>();
    await _start(tester, cloud: cloud);
    await _open(tester, _export);
    cloud.holdsBack = (frame) => frame['method'] == 'POST' && frame['path'] == '/v1/orders' ? leaves.future : null;
    await _write(tester, 'Ship it on Friday');
    await _send(tester);
    await _open(tester, _export);
    expect(_box(tester), 'Ship it on Friday');
    leaves.complete();
    await _wait(tester);
    expect(cloud.sent.single['text'], 'Ship it on Friday');
    expect(_box(tester), isEmpty, reason: 'it has left');
  });

  testWidgets('and one that is refused after it was opened again', (tester) async {
    final computer = _Computer()
      ..takes = Completer()
      ..refuses = _full;
    await _start(tester, computer: computer);
    await _open(tester, _export);
    await _write(tester, 'Ship it on Friday');
    await _send(tester);
    await _open(tester, _export);
    expect(_box(tester), isEmpty);
    computer.takes!.complete();
    await _wait(tester);
    expect(_box(tester), 'Ship it on Friday');
  });
}
