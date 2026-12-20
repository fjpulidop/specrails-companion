import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';

class _Transport implements PeerTransport {
  final _msg = StreamController<Map<String, dynamic>>.broadcast();
  final _state = StreamController<PeerState>.broadcast();
  @override
  Stream<Map<String, dynamic>> get messages => _msg.stream;
  @override
  Stream<PeerState> get state => _state.stream;
  @override
  bool get isOpen => true;
  @override
  DateTime? get lastHeard => null;
  @override
  void send(Map<String, dynamic> msg) {}
  @override
  Future<void> dispose() async {}
  void emit(Map<String, dynamic> m) => _msg.add(m);
  void go(PeerState s) => _state.add(s);
}

/// Desktop's project list, as it stands now.
class _Repo extends DesktopRepository {
  _Repo() : super(RpcChannel((_) {}));
  List<String> names = ['Shop'];
  int reads = 0;
  @override
  Future<List<Project>> listProjects() async {
    reads++;
    return [for (final name in names) Project(id: name.toLowerCase(), name: name, providers: const ['claude'])];
  }
}

void main() {
  test('a project added or removed on Desktop shows on the phone without pairing again', () async {
    final mgr = ConnectionManager();
    final t = _Transport();
    mgr.adopt(t);
    final repo = _Repo();
    final container = ProviderContainer(overrides: [
      connectionManagerProvider.overrideWithValue(mgr),
      repoProvider.overrideWithValue(repo),
    ]);
    addTearDown(() {
      container.dispose();
      mgr.dispose();
    });
    final names = <List<String>>[];
    container.listen(projectsProvider, (_, next) => next.whenData((projects) => names.add([for (final p in projects) p.name])), fireImmediately: true);
    await container.read(projectsProvider.future);

    // Desktop registers a project: it tells every phone.
    repo.names = ['Shop', 'Tetris'];
    t.emit({'type': 'hub.project_added', 'project': {'id': 'tetris', 'name': 'Tetris'}});
    await pumpEventQueue();
    expect(await container.read(projectsProvider.future), hasLength(2));

    // And removes one.
    repo.names = ['Tetris'];
    t.emit({'type': 'hub.project_removed', 'projectId': 'shop'});
    await pumpEventQueue();
    expect((await container.read(projectsProvider.future)).map((p) => p.name), ['Tetris']);

    // Frames about something else leave the list alone.
    final reads = repo.reads;
    t.emit({'type': 'inbox.changed'});
    await pumpEventQueue();
    await container.read(projectsProvider.future);
    expect(repo.reads, reads);
    expect(names.last, ['Tetris']);
  });

  test('the list is read again when the link comes back', () async {
    final mgr = ConnectionManager();
    final t = _Transport();
    mgr.adopt(t);
    final repo = _Repo();
    final container = ProviderContainer(overrides: [
      connectionManagerProvider.overrideWithValue(mgr),
      repoProvider.overrideWithValue(repo),
    ]);
    addTearDown(() {
      container.dispose();
      mgr.dispose();
    });
    container.listen(projectsProvider, (_, _) {}, fireImmediately: true);
    await container.read(projectsProvider.future);
    final reads = repo.reads;
    t.go(PeerState.closed);
    await pumpEventQueue();
    final back = _Transport();
    mgr.adopt(back);
    await pumpEventQueue();
    await container.read(projectsProvider.future);
    expect(repo.reads, greaterThan(reads));
  });
}
