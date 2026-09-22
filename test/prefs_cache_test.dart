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
}
