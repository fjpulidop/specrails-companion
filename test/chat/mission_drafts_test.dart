import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/missions/mission_drafts.dart';

class Store implements RpcReadCache {
  final kept = <String, String>{};
  int writes = 0;
  @override
  String? read(String key) => kept[key];
  @override
  void write(String key, String value) {
    writes++;
    kept[key] = value;
  }

  @override
  Future<void> clear() async => kept.clear();
}

void main() {
  test('what is written stays with its mission, also in the next page', () {
    final store = Store(), drafts = MissionDrafts(store);
    drafts
      ..keep('m1', 'Ship it on Friday')
      ..keep('m2', 'And the tests?')
      ..keep('m1', 'Ship it on Friday');
    expect(drafts.of('m1'), 'Ship it on Friday');
    expect(store.writes, 2, reason: 'once each');
    final next = MissionDrafts(store);
    expect([next.of('m1'), next.of('m2'), next.of('m3')], ['Ship it on Friday', 'And the tests?', '']);
    next.keep('m1', '');
    expect(MissionDrafts(store).of('m1'), '');
  });

  test('what waits for the connection is back in the box if the page is closed before it leaves', () {
    final store = Store(), drafts = MissionDrafts(store);
    drafts.keep('m1', '', waiting: ['Ship it on Friday']);
    expect(drafts.of('m1'), '', reason: 'this page shows it on its way');
    expect(MissionDrafts(store).of('m1'), 'Ship it on Friday');
    drafts.keep('m1', 'And the tests?', waiting: ['Ship it on Friday']);
    expect(MissionDrafts(store).of('m1'), 'Ship it on Friday\nAnd the tests?');
    drafts.keep('m1', 'And the tests?');
    expect(MissionDrafts(store).of('m1'), 'And the tests?');
  });

  test('where nothing is kept, only the page has it', () {
    final drafts = MissionDrafts()..keep('m1', 'Ship it on Friday');
    expect(drafts.of('m1'), 'Ship it on Friday');
    drafts.clear();
    expect(drafts.of('m1'), '');
  });
}
