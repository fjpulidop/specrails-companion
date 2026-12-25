import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/mission_drafts.dart';
import 'package:specrails_companion/data/prefs_cache.dart';
import 'package:specrails_companion/data/providers.dart';

import '../cloud/fake_cloud.dart';

void _nothing() {}

void main() {
  test('what is written stays with its mission, whatever it is read through, and is said once', () async {
    final all = Drafts(), computer = all.begin('h1', _nothing);
    var told = 0;
    all.addListener(() => told++);
    computer
      ..keep('m1', 'Ship it on Friday')
      ..keep('m2', 'And the tests?')
      ..keep('m1', 'Ship it on Friday');
    expect(told, 0, reason: 'a screen may be being built');
    final cloud = all.begin(cloudMissions, _nothing);
    expect([cloud.of('m1'), cloud.of('m2'), cloud.of('m3')], ['Ship it on Friday', 'And the tests?', '']);
    cloud.keep('m1', '');
    expect(computer.of('m1'), '');
    await pumpEventQueue();
    expect(told, 3);
  });

  test('it goes with whose it is, and what ends later does not bring it back', () {
    final all = Drafts(), computer = all.begin('h1', _nothing)..keep('m1', 'Ship it on Friday');
    const file = PendingAttachment(id: 'f1', name: 'shop.png', type: 'image/png', size: 7);
    computer.attach('m1', file);
    expect(computer.files('m1'), [file]);
    final cloud = all.begin(cloudMissions, _nothing)..keep('m2', 'And the tests?');
    all.forget('h1');
    expect([all.of('m1'), all.of('m2')], ['', 'And the tests?']);
    computer
      ..keep('m1', 'Ship it')
      ..giveBack('m2', 'Ship it')
      ..attach('m1', file);
    expect(computer.files('m1'), isEmpty);
    expect([all.of('m1'), all.of('m2')], ['', 'And the tests?']);
    final again = all.begin('h1', _nothing);
    expect(again.of('m1'), '');
    expect(again.files('m1'), isEmpty);
    cloud.clear();
    expect(all.of('m2'), '');
    cloud.keep('m2', 'It can be read again');
    expect(all.of('m2'), 'It can be read again');
  });

  test('what did not leave goes before what was put in its box after it', () {
    final drafts = Drafts().begin('h1', _nothing)..giveBack('m1', 'Ship it on Friday');
    expect(drafts.of('m1'), 'Ship it on Friday');
    drafts
      ..keep('m1', ' ')
      ..giveBack('m1', 'Ship it on Friday');
    expect(drafts.of('m1'), 'Ship it on Friday');
    drafts
      ..keep('m1', 'And the tests?')
      ..giveBack('m1', 'Ship it on Friday');
    expect(drafts.of('m1'), 'Ship it on Friday\nAnd the tests?');
    const shop = PendingAttachment(id: 'f1', name: 'shop.png', type: 'image/png', size: 7), notes = PendingAttachment(id: 'f2', name: 'notes.txt', type: 'text/plain', size: 3);
    drafts
      ..attach('m1', notes)
      ..giveBack('m1', 'With the shop', [shop]);
    expect(drafts.files('m1'), [shop, notes]);
  });

  test('of what leaves its box, what was written meanwhile stays', () {
    final drafts = Drafts().begin('h1', _nothing)..keep('m1', 'Ship it on Friday. And the tests?');
    drafts.left('m1', 'Ship it on Friday.');
    expect(drafts.of('m1'), 'And the tests?');
    drafts.left('m1', 'Ship it on Friday.');
    expect(drafts.of('m1'), 'And the tests?');
    drafts.left('m1', 'And the tests?');
    expect(drafts.of('m1'), '');
  });

  group('on the phone', () {
    late PrefsCache store;
    setUp(() async {
      SharedPreferences.setMockInitialValues({'rpc:/v1/projects': 'what was read', 'theme': 'dark'});
      store = (await PrefsCache.create()).beside('written:');
    });

    test('all of it is there when the page opens again, each thing with whose it is', () {
      final before = Drafts(store);
      before.to('h1')
        ..keep('m1', 'Ship it on Friday\nWith the phone')
        ..attach('m1', const PendingAttachment(id: 'f1', name: 'shop.png', type: 'image/png', size: 7))
        ..fresh = (text: 'A map of the shops', project: 'p-shop', provider: 'codex', model: 'gpt-5', effort: null);
      before.to(cloudMissions)
        ..keep('m2', 'And the tests?')
        ..ask('o1', 'm2', 'Go on');
      final after = Drafts(store);
      expect([after.of('m1'), after.of('m2')], ['Ship it on Friday\nWith the phone', 'And the tests?']);
      final computer = after.to('h1'), cloud = after.to(cloudMissions);
      expect(computer.files('m1').map((file) => file.toJson()), [{'id': 'f1', 'name': 'shop.png', 'type': 'image/png', 'size': 7}]);
      expect(computer.fresh, (text: 'A map of the shops', project: 'p-shop', provider: 'codex', model: 'gpt-5', effort: null));
      expect([computer.asked, cloud.asked, cloud.fresh], [isEmpty, {'o1': (mission: 'm2', text: 'Go on')}, null]);
    });

    test('what is sent, written through somebody else or thrown away is there once, or not at all', () {
      final drafts = Drafts(store);
      drafts.to('h1').keep('m1', 'Ship it');
      drafts.to(cloudMissions).keep('m1', 'Ship it on Friday');
      expect(store.keys, ['cloud box m1']);
      drafts.to('h1')
        ..keep('m1', '')
        ..attach('m1', const PendingAttachment(id: 'f1', name: 'shop.png', type: 'image/png', size: 7))
        ..keepFiles('m1', const [])
        ..fresh = (text: 'A map', project: null, provider: null, model: null, effort: null)
        ..fresh = null;
      drafts.to(cloudMissions).ask('o1', 'm1', 'Go on');
      expect(drafts.to(cloudMissions).answered('o1'), (mission: 'm1', text: 'Go on'));
      expect(drafts.to(cloudMissions).answered('o1'), isNull);
      expect(store.keys, isEmpty);
    });

    test('whoever is forgotten leaves nothing there, not even what another page wrote; the others stay', () async {
      SharedPreferences.resetStatic();
      final page = Drafts(store), other = Drafts((await PrefsCache.create()).beside('written:'));
      page.to('h1').keep('m1', 'For Studio');
      other.to('h1').keep('m2', 'For Studio too');
      other.to('h10').keep('m3', 'For Laptop');
      page.forget('h1');
      await pumpEventQueue();
      expect(store.keys, ['h10 box m3']);
      // Unpaired with another page of the app: the next time this one opens, it goes.
      final next = Drafts(store)..to('').keep('m4', 'In the demo');
      next.keepOnly({cloudMissions, 'h1'});
      await pumpEventQueue();
      expect([next.of('m3'), next.of('m4'), store.keys], ['', 'In the demo', isEmpty]);
      final prefs = await SharedPreferences.getInstance();
      expect([prefs.getString('rpc:/v1/projects'), prefs.getString('theme')], ['what was read', 'dark']);
    });

    test('what cannot be read is of another version of the app, and does not stop the rest', () {
      store
        ..write('h1 box m1', 'Ship it on Friday')
        ..write('h1 files m1', 'not a list')
        ..write('h1 asked o1', '{}')
        ..write('h1 drawing m1', 'a line')
        ..write('nobody', 'Ship it');
      expect(Drafts(store).of('m1'), 'Ship it on Friday');
      expect(store.keys, ['h1 box m1']);
    });

    test('nothing of the demo stays on the phone', () {
      final demo = Drafts(store).to('')..keep('m1', 'Ship it on Friday');
      expect([demo.of('m1'), store.keys], ['Ship it on Friday', isEmpty]);
    });
  });

  test('a link hears once that another took its place, before that one has anything', () {
    final all = Drafts(), heard = <String>[];
    late final MissionDrafts first;
    first = all.begin('h1', () {
      heard.add('first');
      first.giveBack('m1', 'Ship it on Friday');
    });
    expect(all.begin('h1', () => heard.add('second')).of('m1'), 'Ship it on Friday');
    expect(heard, ['first']);
    all.begin('h2', _nothing);
    expect(heard, ['first', 'second']);
  });

  test('a moment in which the cloud cannot be read forgets nothing, and signing out all of it', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final cloud = FakeCloud();
    final app = ProviderContainer(overrides: [cloudHostProvider.overrideWithValue(cloud), reconnectControllerProvider.overrideWithValue(null)]);
    addTearDown(app.dispose);
    await app.read(cloudProvider.notifier).start();
    cloud.say(FakeCloud.inside());
    expect(app.read(missionsOwnerProvider), cloudMissions);
    final all = app.read(draftsProvider);
    all.begin(cloudMissions, _nothing).keep('m1', 'Ship it on Friday');
    for (final state in [{'reading': 'preparing'}, {'online': false}, <String, dynamic>{}]) {
      cloud.say(FakeCloud.inside(state));
      expect(all.of('m1'), 'Ship it on Friday', reason: '$state');
    }
    cloud.say({'session': 'out', 'error': 'removed'});
    expect(all.of('m1'), '');
  });
}
