import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/notifications.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/outcome_notifications.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';

class _Transport implements PeerTransport {
  final _msg = StreamController<Map<String, dynamic>>.broadcast();
  final _state = StreamController<PeerState>.broadcast();
  final sent = <Map<String, dynamic>>[];
  @override
  Stream<Map<String, dynamic>> get messages => _msg.stream;
  @override
  Stream<PeerState> get state => _state.stream;
  @override
  bool get isOpen => true;
  @override
  DateTime? get lastHeard => null;
  @override
  void send(Map<String, dynamic> msg) => sent.add(msg);
  @override
  Future<void> dispose() async {}
  void emit(Map<String, dynamic> m) => _msg.add(m);
}

void main() {
  late ConnectionManager mgr;
  late _Transport transport;
  late List<({String title, String body, String? projectId})> shown;
  late ProviderContainer container;

  setUp(() {
    mgr = ConnectionManager();
    transport = _Transport();
    mgr.adopt(transport);
    shown = [];
    container = ProviderContainer(overrides: [
      connectionManagerProvider.overrideWithValue(mgr),
      projectsProvider.overrideWith((ref) async => [Project(id: 'p1', name: 'Shop', providers: const ['claude']), Project(id: 'p2', name: 'Blog', providers: const ['claude'])]),
      languageProvider.overrideWith(() => _Lang('es')),
      jobOutcomeSinkProvider.overrideWithValue(({required String title, required String body, String? projectId}) => shown.add((title: title, body: body, projectId: projectId))),
    ]);
  });

  tearDown(() {
    container.dispose();
    mgr.dispose();
  });

  Future<void> emit(Map<String, dynamic> frame) async {
    transport.emit(frame);
    await Future<void>.delayed(Duration.zero);
  }

  test('a rail or loop that finishes in ANY project is announced, in the app language', () async {
    await container.read(projectsProvider.future);
    container.read(jobOutcomeAnnouncerProvider);
    await emit({'type': 'rail.job_completed', 'projectId': 'p2', 'jobId': 'j9', 'status': 'completed'});
    await emit({'type': 'loop.run_completed', 'projectId': 'p1', 'loopRunId': 'lr1', 'status': 'max-iterations'});
    await emit({'type': 'loop.run_completed', 'projectId': 'p1', 'loopRunId': 'lr2', 'status': 'stalled'});
    await emit({'type': 'rail.job_started', 'projectId': 'p1', 'jobId': 'j1'});
    expect(shown.length, 3);
    expect(shown[0].title, startsWith('✅'));
    expect(shown[0].body, contains('Blog'));
    expect(shown[0].projectId, 'p2', reason: 'tapping it opens that project');
    expect(shown[1].title, startsWith('✅'), reason: 'max-iterations is a successful end');
    expect(shown[2].title, startsWith('⚠️'));
    expect(shown[0].title, isNot(contains('Rail finished')), reason: 'translated to Spanish');
  });

  test('an outcome notification payload names its project', () {
    expect(projectFromPayload('project:p2'), 'p2');
    expect(projectFromPayload('inbox:x'), isNull);
    expect(projectFromPayload('project:'), isNull);
  });

  test('the app-wide subscription asks for the rail topic of every project', () {
    mgr.subscribeInbox({'p1', 'p2'});
    mgr.subscribe({'p1'}, {'queue'});
    final sub = transport.sent.lastWhere((m) => m['type'] == 'subscribe');
    expect(sub['projects'], containsAll(['p1', 'p2']));
    expect(sub['topics'], containsAll(['queue', 'inbox', 'rails']));
  });
}

class _Lang extends LanguagePreference {
  _Lang(this.value);
  final String value;
  @override
  String build() => value;
}
