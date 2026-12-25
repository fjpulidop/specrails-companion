import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/mission_drafts.dart';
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
    expect(computer.attachments['m1'], [file]);
    final cloud = all.begin(cloudMissions, _nothing)..keep('m2', 'And the tests?');
    all.forget('h1');
    expect([all.of('m1'), all.of('m2')], ['', 'And the tests?']);
    computer
      ..keep('m1', 'Ship it')
      ..giveBack('m2', 'Ship it')
      ..attach('m1', file);
    expect(computer.attachments, isEmpty);
    expect([all.of('m1'), all.of('m2')], ['', 'And the tests?']);
    final again = all.begin('h1', _nothing);
    expect(again.of('m1'), '');
    expect(again.attachments, isEmpty);
    cloud.clear();
    expect(all.of('m2'), '');
    cloud.keep('m2', 'It can be read again');
    expect(all.of('m2'), 'It can be read again');
  });

  test('what did not leave goes before what was written after it', () {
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
