import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/cloud_address.dart';
import 'package:specrails_companion/core/desktop_connection.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/notice_address.dart';
import 'package:specrails_companion/data/cloud/cloud_door.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/cloud/cloud_transport.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/inbox_providers.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/outcome_notifications.dart';
import 'package:specrails_companion/data/prefs_cache.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/spec_notifications.dart';
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';

import 'fake_cloud.dart';

const _desktop = DesktopConnection(token: 't', hubName: 'Studio', hubInstanceId: 'h1', deviceId: 'd1');

/// A paired Desktop that answers the same fixture, each project as its own.
class _Paired implements PeerTransport {
  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final FakeCloud _answers = FakeCloud();

  /// [capabilities]: what it says it serves, when it is not what the fixture says.
  _Paired({Map<String, dynamic>? capabilities}) {
    _answers.open(CloudDoorOptions(server: '', redirectUri: '', phone: (name: '', platform: ''), language: 'en', worker: '', onState: (_) {}, onFrame: (frame) => CloudTransport((_) {}, () => null)..messages.listen(_messages.add)..receive(frame)));
    _answers.answer = (frame) => capabilities != null && frame['path'] == '/v1/capabilities'
        ? (status: 200, json: capabilities)
        : '${frame['path']}'.endsWith('specrails_projects')
        ? (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'items': [{'ref': 'project:desk', 'id': 'p-desk', 'name': 'Only on the computer', 'providers': ['claude']}]}})
        : null;
  }
  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;
  @override
  Stream<PeerState> get state => const Stream.empty();
  @override
  bool get isOpen => true;
  @override
  DateTime? get lastHeard => null;
  @override
  void send(Map<String, dynamic> msg) {
    if (msg['type'] == 'rpc') _answers.send('{"type":"rpc","id":"${msg['id']}","method":"${msg['method']}","path":"${msg['path']}"${msg['body'] is Map ? ',"body":{"action":"${(msg['body'] as Map)['action']}"}' : ''}}');
  }

  @override
  Future<void> dispose() async {}
}

ProviderContainer _app(FakeCloud cloud, {List<dynamic> overrides = const []}) {
  final container = ProviderContainer(overrides: [cloudHostProvider.overrideWithValue(cloud), reconnectControllerProvider.overrideWithValue(null), ...overrides.cast()]);
  addTearDown(container.dispose);
  // As the screens do.
  container.listen(sourceProvider, (_, _) {});
  container.listen(projectsProvider, (_, _) {});
  return container;
}

CloudController _controller(ProviderContainer app) => app.read(cloudProvider.notifier);

Future<List<String>> _names(ProviderContainer app) async => [for (final project in await app.read(projectsProvider.future)) project.name];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('the door is opened for this page and its cloud, with nothing of the person in it', () async {
    final cloud = FakeCloud(), app = _app(cloud);
    await _controller(app).start();
    expect(cloud.calls, ['open']);
    final options = cloud.options!;
    expect((options.server, options.redirectUri, options.language), (cloudServer, cloudAppAddress, 'en'));
    expect(options.phone, (name: 'Android tablet', platform: 'android-web'));
    expect(app.read(sourceProvider), DataSource.desktop);
    // A second look for it is the same door.
    await _controller(app).start();
    expect(cloud.calls, ['open']);
  });

  test('it is told the language each time the app changes to another one, also while it opens', () async {
    final cloud = FakeCloud()..opening = Completer(), app = _app(cloud), opened = _controller(app).start(), language = app.read(languageProvider.notifier);
    language.sync('fr');
    cloud.opening!.complete();
    await opened;
    expect([cloud.options!.language, ...cloud.calls], ['en', 'open', 'speak fr']);
    language.sync('fr');
    await language.set('de');
    expect(cloud.calls, ['open', 'speak fr', 'speak de']);
  });

  test('at another address nothing of the cloud is opened, not even with an answer', () async {
    final cloud = FakeCloud(page: 'https://specrails.dev/companion/'), app = _app(cloud);
    await _controller(app).start('#code=c&state=s');
    await _controller(app).signIn();
    expect(cloud.calls, isEmpty);
    expect(cloud.went, isEmpty);
    // It is said on the screen of the cloud.
    expect(app.read(sourceProvider), DataSource.cloud);
    expect(app.read(cloudPlaceProvider), CloudPlace.elsewhere);
  });

  test('the answer of a sign-in is given to the script once, and what fails is said', () async {
    final cloud = FakeCloud(), app = _app(cloud);
    await _controller(app).start('#code=c&state=s');
    expect(app.read(cloudProvider).busy, isTrue);
    expect(app.read(sourceProvider), DataSource.cloud);
    await pumpEventQueue();
    expect(cloud.calls, ['open', 'finish #code=c&state=s']);
    expect((app.read(cloudProvider).busy, app.read(cloudProvider).problem), (false, null));

    final refused = FakeCloud()..finished = 'failed', other = _app(refused);
    await _controller(other).start('#error=x&state=s');
    await pumpEventQueue();
    expect(other.read(cloudProvider).problem, 'failed');
    // The script says why: that is what is shown.
    refused.say({'session': 'out', 'error': 'not_invited'});
    await _controller(other).start('#error=x&state=s');
    await pumpEventQueue();
    expect((other.read(cloudProvider).problem, other.read(cloudProvider).state.error), (null, 'not_invited'));
  });

  test('a page without the script, or a script that does not open, says so', () async {
    final without = _app(FakeCloud(ready: false));
    await _controller(without).signIn();
    expect((without.read(cloudProvider).problem, without.read(cloudProvider).busy), ('not_opened', false));
    final broken = _app(FakeCloud()..opens = false);
    await _controller(broken).signIn();
    expect((broken.read(cloudProvider).problem, broken.read(cloudProvider).busy), ('not_opened', false));
  });

  test('signing in goes to the cloud and to no other place', () async {
    final cloud = FakeCloud(), app = _app(cloud);
    await _controller(app).signIn();
    expect(cloud.went, [cloud.signInAddress]);
    expect(app.read(cloudProvider).busy, isTrue);
    // Back in the page without having signed in: it can be tried again.
    await _controller(app).refresh();
    expect(app.read(cloudProvider).busy, isFalse);
    for (final address in ['https://example.com/', 'javascript:alert(1)', 'https://cloud.specrails.dev.example.com/', '']) {
      final other = FakeCloud()..signInAddress = address, page = _app(other);
      await _controller(page).signIn();
      expect(other.went, isEmpty, reason: address);
      expect((page.read(cloudProvider).problem, page.read(cloudProvider).busy), ('failed', false), reason: address);
    }
  });

  test('one sign-in at a time: the script is opened once, and it is not offered again while the answer is checked', () async {
    final cloud = FakeCloud()..opening = Completer()..checking = Completer();
    final app = _app(cloud), controller = app.read(cloudProvider.notifier);
    final started = controller.start('#code=c&state=s');
    controller.signIn().ignore();
    cloud.opening!.complete();
    await started;
    await pumpEventQueue();
    expect(cloud.calls.where((call) => call == 'open'), hasLength(1));
    expect(cloud.went, isEmpty);

    // The app came back to the front, or the network did.
    await controller.refresh();
    expect(app.read(cloudProvider).busy, isTrue);
    await controller.signIn();
    expect(cloud.went, isEmpty);
    cloud.checking!.complete();
    await pumpEventQueue();
    expect(app.read(cloudProvider).busy, isFalse);

    // Back from the page of the cloud without having signed in: it can be tried again.
    await controller.signIn();
    expect(cloud.went, hasLength(1));
    expect(app.read(cloudProvider).busy, isTrue);
    await controller.refresh();
    expect(app.read(cloudProvider).busy, isFalse);
  });

  test('an address with something else is not a sign-in, and an answer nobody here asked for says so', () async {
    for (final brought in ['?utm_source=mail', '#anything', '?state=s', '?code=c']) {
      final cloud = FakeCloud(), app = _app(cloud);
      await app.read(cloudProvider.notifier).start(brought);
      await pumpEventQueue();
      expect((app.read(sourceProvider), app.read(cloudProvider).problem, cloud.calls.join(' ')), (DataSource.desktop, null, 'open'), reason: brought);
    }
    final cloud = FakeCloud()..finished = 'none', app = _app(cloud);
    await app.read(cloudProvider.notifier).start('#code=c&state=s');
    await pumpEventQueue();
    expect((app.read(sourceProvider), app.read(cloudProvider).problem), (DataSource.cloud, 'failed'));
  });

  test('a script that breaks while it answers does not leave the sign-in going for ever', () async {
    final cloud = FakeCloud(), app = _app(cloud);
    cloud.breaks = true;
    await app.read(cloudProvider.notifier).start('#code=c&state=s');
    await pumpEventQueue();
    expect((app.read(cloudProvider).busy, app.read(cloudProvider).problem), (false, 'not_opened'));

    final later = FakeCloud()..checking = Completer(), after = _app(later);
    await after.read(cloudProvider.notifier).start('#code=c&state=s');
    later.breaks = true;
    later.checking!.complete();
    await pumpEventQueue();
    expect((after.read(cloudProvider).busy, after.read(cloudProvider).problem), (false, 'failed'));
  });

  test('until the cloud says what can be done, nothing that writes is offered; a computer that is late offers it as always', () async {
    ({bool change, bool start}) offered(ProviderContainer app) =>
        (change: app.read(offersProvider((tool: 'specrails_specs', action: 'update'))), start: app.read(canSpecProvider('start')));
    final cloud = FakeCloud()..answer = (frame) => frame['path'] == '/v1/capabilities' ? (status: 500, json: {'error': 'x'}) : null;
    final app = _app(cloud);
    app.listen(mobileCapabilitiesProvider, (_, _) {});
    await app.read(cloudProvider.notifier).start();
    cloud.say(FakeCloud.inside());
    expect(offered(app), (change: false, start: false));
    await app.read(mobileCapabilitiesProvider.future);
    expect(offered(app), (change: false, start: false));

    final direct = _app(FakeCloud());
    await direct.read(desktopProvider.notifier).setConnection(_desktop);
    expect(offered(direct), (change: true, start: true));
  });

  test('what the computer in use can do says nothing of the cloud', () async {
    final cloud = FakeCloud()..answer = (frame) => frame['path'] == '/v1/capabilities' ? (status: 500, json: {'error': 'x'}) : null;
    final app = _app(cloud);
    app.listen(mobileCapabilitiesProvider, (_, _) {});
    await app.read(desktopProvider.notifier).pair(_desktop, _Paired(capabilities: {'protocolVersion': 5, 'features': {'missions': true, 'missionControl': true, 'mcp': {'specrails_specs': ['update']}}}));
    await app.read(mobileCapabilitiesProvider.future);
    expect((app.read(onlyReadsProvider), app.read(canSpecProvider('start'))), (false, true));
    await app.read(cloudProvider.notifier).start();
    cloud.say(FakeCloud.inside());
    app.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    expect((app.read(onlyReadsProvider), app.read(canSpecProvider('start')), app.read(offersProvider((tool: 'specrails_specs', action: 'update')))), (true, false, false));
  });

  test('projects are read only once the phone is in and everything is opened', () async {
    final cloud = FakeCloud(), app = _app(cloud);
    await _controller(app).start();
    for (final state in [
      {'session': 'waiting'},
      FakeCloud.inside({'reading': 'nothing'}),
      FakeCloud.inside({'reading': 'preparing'}),
      FakeCloud.inside({'reading': 'first'}),
      FakeCloud.inside({'reading': 'something new'}),
    ]) {
      cloud.say(state);
      expect(app.read(cloudProvider).state.readable, isFalse, reason: '$state');
      expect(app.read(connectionManagerProvider), isNull, reason: '$state');
    }
    await pumpEventQueue();
    expect(cloud.frames, isEmpty);
    cloud.say(FakeCloud.inside());
    expect(await _names(app), ['Shop', 'Garden', 'Payroll']);
    final caps = await app.read(mobileCapabilitiesProvider.future);
    expect((caps!.fromCloud, caps.control, app.read(onlyReadsProvider)), (true, false, true));
    // Out of reach it keeps answering from its copy.
    cloud.say(FakeCloud.inside({'offline': true}));
    app.invalidate(projectsProvider);
    expect(await _names(app), hasLength(3));
  });

  test('a state that cannot be read is "out", and only letters are letters', () {
    for (final json in ['', 'null', '[]', '{"session":"IN"}', '{"session":1}', '<html>']) {
      expect(CloudState.parse(json).signedIn, isFalse, reason: json);
    }
    CloudComputer computer(String letters) => CloudState.parse('{"session":"waiting","approvers":[{"id":"c","name":"Studio","letters":"$letters"}]}').approvers.single;
    expect(computer('7KQM-2XHD-9FTW-B4RC').letters, '7KQM-2XHD-9FTW-B4RC');
    for (final text in ['', 'same as yours', '<b>ABCD-1234</b>', 'abcd-1234']) {
      expect(computer(text).letters, isNull, reason: text);
    }
    // A computer already compared is not offered again.
    expect(CloudState.parse('{"session":"in","reading":"ready","computers":[{"id":"c","name":"Studio","compared":true,"letters":"ABCD-1234"}]}').toCompare, isEmpty);
  });

  test('the notices are of whoever is in, and what is not understood of them is not said', () {
    CloudNotices? read(Map<String, dynamic> state) => CloudState.parse(jsonEncode(state)).notices;
    final now = FakeCloud.notices({'on': true, 'problem': 'new', 'computers': [{'id': 'c1', 'name': ' Studio ', 'wanted': true, 'stands': 'new', 'last': {'day': 'soon', 'how': 'taken', 'test': false}}, {'name': 'No id'}, 7]});
    final notices = read({'session': 'in', 'notices': now})!;
    expect((notices.can, notices.on, notices.names, notices.problem, notices.until), ('yes', true, false, null, null));
    expect(notices.plain, (title: 'An agent is waiting for you', body: 'Open Companion to see what it needs.'));
    final only = notices.computers.single;
    expect((only.name, only.wanted, only.stands, only.accepts, only.last), ('Studio', true, '', false, null));
    expect(read({'session': 'waiting', 'notices': now}), isNull);
    expect(read({'session': 'in', 'notices': {...now, 'can': 'perhaps'}}), isNull);
    expect(read({'session': 'in'}), isNull);
  });

  test('what is new is of whoever is in; what this app has no words or no screen for is left out', () {
    List<CloudNews>? read(Object? news, {String session = 'in'}) => CloudState.parse(jsonEncode({'session': session, 'reading': 'ready', 'news': news})).news;
    final ready = FakeCloud.newsOf('Search by phone number'), one = read([ready])!.single;
    expect((one.key, one.kind, one.waits, one.seen, one.title, one.projectName), ('spec/p-shop/1#ready', 'ready', false, false, 'Search by phone number', 'Shop'));
    expect((one.where, one.at), (const NoticeAddress(NoticePlace.spec, project: 'p-shop', id: '1'), DateTime.parse('${ready['at']}').toLocal()));
    expect([for (final one in read(FakeCloud.news())!) (one.kind, one.waits, one.seen)], [('answers', false, true), ('waits_delivery', true, true), ('waits_card', true, true), ('ready', false, true), ('stopped', true, true)]);
    for (final wrong in [{...ready, 'kind': 'melted'}, {...ready, 'place': 'settings'}, {...ready, 'id': 'one'}, {...ready, 'project': 7}, {...ready}..remove('key'), 'ready', null]) {
      expect(read([wrong, ready]), hasLength(1), reason: '$wrong');
    }
    // Names are of others, and a field may be missing.
    final odd = read([{...ready, 'title': 'Delete \u202Etxt.exe', 'projectName': null, 'at': 'soon', 'seen': 'yes'}])!.single;
    expect((odd.title, odd.projectName, odd.at, odd.seen), ('Delete txt.exe', '', null, false));
    expect(read(const []), isEmpty);
    expect([read(null), read('ready'), read([ready], session: 'waiting'), read([ready], session: 'out')], everyElement(isNull));
  });

  test('a paired computer comes first, and the two are never mixed', () async {
    final cloud = FakeCloud(), app = _app(cloud);
    await _controller(app).start();
    cloud.say(FakeCloud.inside());
    expect(app.read(sourceProvider), DataSource.cloud);
    app.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    // Pairing is choosing it.
    await app.read(desktopProvider.notifier).pair(_desktop, _Paired());
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(await _names(app), ['Only on the computer']);
    final fromCloud = cloud.frames.length;
    app.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    expect(await _names(app), ['Shop', 'Garden', 'Payroll']);
    expect(cloud.frames.length, greaterThan(fromCloud));
    app.read(sourceChoiceProvider.notifier).choose(null);
    expect(await _names(app), ['Only on the computer']);
    // What the cloud says while a computer is in use is not its business.
    cloud.say({'session': 'out', 'error': 'signed_out'});
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(await _names(app), ['Only on the computer']);
    // Without a computer paired, the cloud is what is left.
    cloud.say(FakeCloud.inside());
    await app.read(desktopProvider.notifier).unpair();
    expect(app.read(sourceProvider), DataSource.cloud);
  });

  test('signing out leaves nothing read, and says when it did not finish', () async {
    final cloud = FakeCloud(), app = _app(cloud);
    await _controller(app).start();
    cloud.say(FakeCloud.inside());
    expect(await _names(app), hasLength(3));
    final before = app.read(cloudSessionProvider);
    cloud.signsOut = false;
    expect(await _controller(app).signOut(), 'not_signed_out');
    expect(app.read(cloudProvider).problem, 'not_signed_out');
    cloud.signsOut = true;
    expect(await _controller(app).signOut(), isNull);
    expect(app.read(cloudProvider).problem, isNull);
    expect(cloud.calls.where((call) => call == 'sign out'), hasLength(2));
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(app.read(cloudSessionProvider), isNot(same(before)));
    expect(before.isOnline, isFalse);
    expect(await _names(app), isEmpty);
  });

  test('signing out is out at once; the cloud may be told later, or not at all', () async {
    final cloud = FakeCloud()..telling = Completer(), app = _app(cloud);
    await _controller(app).start();
    cloud.say(FakeCloud.inside());
    app.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    expect(await _names(app), hasLength(3));
    String? said = 'nothing yet';
    final ends = _controller(app).signOut().then((how) => said = how);
    await pumpEventQueue();
    expect(said, 'nothing yet');
    expect(app.read(sourceProvider), DataSource.desktop);
    expect(await _names(app), isEmpty);
    expect(app.read(cloudProvider).problem, isNull);
    // Meanwhile the person went back to where one signs in: nobody takes them away from there.
    app.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    cloud.told = 'not_told';
    cloud.telling!.complete();
    await ends;
    expect(said, 'not_told');
    expect(app.read(cloudProvider).problem, 'not_told');
    expect(app.read(cloudProvider).state.signedIn, isFalse);
    expect(app.read(sourceProvider), DataSource.cloud);
  });

  test('signing in again waits until the cloud knows that this phone was out, and stays if it could not be told', () async {
    final cloud = FakeCloud()..telling = Completer(), app = _app(cloud);
    await _controller(app).start();
    cloud.say(FakeCloud.inside());
    final out = _controller(app).signOut(), again = _controller(app).signIn();
    await pumpEventQueue();
    expect([cloud.went, app.read(cloudProvider).busy], [isEmpty, isTrue]);
    cloud.told = 'not_told';
    cloud.telling!.complete();
    await Future.wait([out, again]);
    expect([cloud.went, app.read(cloudProvider).busy, app.read(cloudProvider).problem], [isEmpty, isFalse, 'not_told']);
    // By then the person knows, and goes on.
    await _controller(app).signIn();
    expect(cloud.went, [cloud.signInAddress]);
  });

  test('signing in again goes on by itself once the cloud knows', () async {
    final cloud = FakeCloud()..telling = Completer(), app = _app(cloud);
    await _controller(app).start();
    cloud.say(FakeCloud.inside());
    final out = _controller(app).signOut(), again = _controller(app).signIn();
    await pumpEventQueue();
    expect(cloud.went, isEmpty);
    cloud.telling!.complete();
    await Future.wait([out, again]);
    expect(cloud.went, [cloud.signInAddress]);
  });

  test('a script that says nothing of how it went is one from before, and it went well', () async {
    final cloud = FakeCloud()..told = null, app = _app(cloud);
    await _controller(app).start();
    cloud.say(FakeCloud.inside());
    expect(await _controller(app).signOut(), isNull);
    expect(app.read(cloudProvider).problem, isNull);
    expect(app.read(sourceProvider), DataSource.desktop);
  });

  test('out, but with what it kept still there: it goes back to where that is said', () async {
    final cloud = FakeCloud()..erases = false, app = _app(cloud);
    await _controller(app).start();
    cloud.say(FakeCloud.inside());
    app.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    expect(await _controller(app).signOut(), 'not_signed_out');
    expect(app.read(cloudProvider).problem, 'not_signed_out');
    expect(app.read(sourceProvider), DataSource.cloud);
  });

  test('an answer the session before asked for is not taken for one of the session that follows', () async {
    final cloud = FakeCloud(state: FakeCloud.inside()), app = _app(cloud);
    cloud.silent = true;
    await _controller(app).start();
    await pumpEventQueue();
    List<Object?> ids(Iterable<Map<String, dynamic>> frames) => [for (final frame in frames) if (frame['type'] == 'rpc') frame['id']];
    final sent = cloud.frames.length, before = ids(cloud.frames);
    expect(before, isNotEmpty);
    // A new key, and everything opens again: another session, which asks from the start.
    cloud.say(FakeCloud.inside({'reading': 'preparing'}));
    await pumpEventQueue();
    cloud.say(FakeCloud.inside());
    await pumpEventQueue();
    final after = ids(cloud.frames.skip(sent));
    expect(after, isNotEmpty);
    expect(after.toSet().intersection(before.toSet()), isEmpty);
  });

  // Removed from a computer or its account deleted, not invited any more, or not allowed to use it.
  for (final why in ['signed_out', 'not_invited', 'blocked']) {
    test('out of the cloud ($why): what was read goes and the screen says it', () async {
      final cloud = FakeCloud(), app = _app(cloud);
      await _controller(app).start();
      cloud.say(FakeCloud.inside());
      expect(await _names(app), hasLength(3));
      final before = app.read(cloudSessionProvider);
      cloud.say({'session': 'out', 'error': why});
      expect(app.read(sourceProvider), DataSource.cloud);
      expect(app.read(cloudProvider).state.error, why);
      expect(app.read(connectionManagerProvider), isNull);
      expect(app.read(cloudSessionProvider), isNot(same(before)));
      expect(before.isOnline, isFalse);
      expect(await _names(app), isEmpty);
      expect(app.read(projectsProvider).value, isEmpty);
    });
  }

  test('the lists of a project are old once something of them changes, also while it is not on show, and nothing is asked until then', () async {
    final cloud = FakeCloud(carries: true), app = _app(cloud);
    await _controller(app).start();
    cloud.say(FakeCloud.inside());
    await app.read(mobileCapabilitiesProvider.future);
    Future<List<String>> read([Map<String, dynamic>? frame]) async {
      if (frame != null) cloud.push(frame);
      await pumpEventQueue();
      final before = cloud.asked.length;
      await Future.wait([for (final list in [ticketsProvider('p-shop'), specSummariesProvider('p-shop'), specRailsProvider('p-shop'), specChainsProvider('p-shop')]) app.read(list.future)]);
      return cloud.asked.sublist(before);
    }

    const specs = ['specrails_specs record summaries', 'specrails_specs record rails', 'specrails_specs record chains'];
    expect(await read(), containsAll(['specrails_specs list', ...specs]));
    expect([await read(), await read({'type': 'spec_record_updated', 'projectId': 'p-garden'})], [isEmpty, isEmpty]);
    expect(await read({'type': 'ticket_updated', 'projectId': 'p-shop'}), ['specrails_specs list']);
    // A chain says how each of its Specs stands.
    for (final type in ['spec_record_updated', 'spec_chain_updated']) {
      expect(await read({'type': type, 'projectId': 'p-shop'}), specs);
    }
    expect(await read(), isEmpty);
  });

  test('nothing read through the cloud reaches the storage of the phone', () async {
    final cache = await PrefsCache.create();
    Future<void> read(ProviderContainer app, String pid) async {
      await app.read(projectsProvider.future);
      await app.read(ticketsProvider(pid).future);
      await app.read(specSummariesProvider(pid).future);
      await app.read(specRailsProvider(pid).future);
      await app.read(missionRepositoryProvider)!.missions(pid);
      await app.read(missionRepositoryProvider)!.snapshot(pid, 'm-export');
      await app.read(specRepositoryProvider)!.standing(pid, 3);
      await app.read(inboxProvider.notifier).refresh();
    }

    Future<String> stored() async {
      final prefs = await SharedPreferences.getInstance();
      return '${{for (final key in prefs.getKeys()) key: prefs.get(key)}} ${await const FlutterSecureStorage().readAll()}';
    }

    final cloud = FakeCloud(), app = _app(cloud, overrides: [rpcCacheProvider.overrideWithValue(cache)]);
    await _controller(app).start();
    cloud.say(FakeCloud.inside());
    await read(app, 'p-shop');
    expect(app.read(inboxProvider).snapshot.items, hasLength(1));
    expect(await stored(), '{} {}');

    // The same reads from a paired computer do leave its copy there: the check above would see one.
    final paired = ProviderContainer(overrides: [rpcCacheProvider.overrideWithValue(cache), reconnectControllerProvider.overrideWithValue(null)]);
    addTearDown(paired.dispose);
    paired.listen(projectsProvider, (_, _) {});
    await paired.read(desktopProvider.notifier).pair(_desktop, _Paired());
    await paired.read(projectsProvider.future);
    expect(await stored(), contains('Only on the computer'));
  });

  test('nothing of the cloud goes to the notifications of the phone', () async {
    final told = <String>[], cloud = FakeCloud();
    final app = _app(cloud, overrides: [
      outcomeSinkProvider.overrideWithValue(({required title, required body, projectId}) => told.add(title)),
      inboxAnnouncerProvider.overrideWithValue((InboxItem item) => told.add(item.title)),
    ]);
    app.listen(specNewsAnnouncerProvider, (_, _) {});
    app.listen(inboxProvider, (_, _) {});
    await _controller(app).start();
    cloud.say(FakeCloud.inside());
    await app.read(projectsProvider.future);
    await pumpEventQueue();
    cloud.push({'type': 'spec_record_updated', 'projectId': 'p-shop', 'summary': {'id': 3, 'state': 'delivered', 'mode': 'alone', 'title': 'Export'}});
    // A row that was not there on the first read.
    cloud.answer = (frame) => '${frame['path']}'.endsWith('specrails_inbox')
        ? (status: 200, json: {'v': 2, 'ok': true, 'summary': '', 'data': {'items': [{'ref': 'inbox:new', 'id': 'new', 'kind': 'stopped', 'projectId': 'p-shop', 'title': 'Something new', 'at': '2026-01-01T00:00:00Z'}]}})
        : null;
    await app.read(inboxProvider.notifier).refresh();
    await pumpEventQueue();
    expect(app.read(inboxProvider).snapshot.items.single.title, 'Something new');
    expect(told, isEmpty);
  });

  test('a transport carries the frames of a paired computer and drops what is not one', () async {
    final sent = <String>[], heard = <Map<String, dynamic>>[];
    final transport = CloudTransport(sent.add, () => DateTime.utc(2026));
    transport.messages.listen(heard.add);
    transport.send({'type': 'subscribe', 'topics': ['jobs']});
    transport
      ..receive('{"type":"inbox.changed"}')
      ..receive('not json')
      ..receive('[1]')
      ..receive('null');
    await pumpEventQueue();
    expect(sent, ['{"type":"subscribe","topics":["jobs"]}']);
    expect(heard, [{'type': 'inbox.changed'}]);
    expect((transport.isOpen, transport.lastHeard), (true, DateTime.utc(2026)));
    await transport.dispose();
    transport
      ..receive('{"type":"inbox.changed"}')
      ..send({'type': 'ping'});
    expect((transport.isOpen, sent.length, heard.length), (false, 1, 1));
  });

  test('the session keeps no cache of its own', () {
    final app = _app(FakeCloud());
    expect(app.read(cloudSessionProvider), isA<ConnectionManager>());
    expect(app.read(cloudSessionProvider), isNot(same(app.read(desktopSessionProvider))));
  });
}
