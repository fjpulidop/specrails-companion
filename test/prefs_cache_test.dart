import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/data/prefs_cache.dart';

void main() {
  test(
    'private read-cache eviction removes all RPC data and preserves unrelated preferences',
    () async {
      SharedPreferences.setMockInitialValues({
        'rpc:/v1/projects': 'private projects',
        'rpc:/v1/other': 'private details',
        'theme': 'dark',
      });
      final cache = await PrefsCache.create();
      expect(cache.read('/v1/projects'), 'private projects');
      await cache.clear();
      expect(cache.read('/v1/projects'), isNull);
      expect(cache.read('/v1/other'), isNull);
      expect(
        (await SharedPreferences.getInstance()).getString('theme'),
        'dark',
      );
    },
  );

  test('two sets in the same store do not mix, and emptying one reaches what another page of the app wrote', () async {
    SharedPreferences.setMockInitialValues({'rpc:/v1/projects': 'private projects', 'written:h1 a': 'one'});
    final read = await PrefsCache.create(), written = read.beside('written:');
    expect([read.keys, written.keys], [['/v1/projects'], ['h1 a']]);
    SharedPreferences.resetStatic();
    (await PrefsCache.create()).beside('written:')
      ..write('h1 b', 'two')
      ..write('h2 c', 'three');
    expect(written.read('h1 b'), isNull, reason: 'this page read the store when it opened');
    await written.removeAll('h1 ');
    expect([read.keys, written.keys], [['/v1/projects'], ['h2 c']]);
    await read.clear();
    expect([read.keys, written.keys], [isEmpty, ['h2 c']]);
  });
}
