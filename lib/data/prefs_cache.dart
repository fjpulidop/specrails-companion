import 'package:shared_preferences/shared_preferences.dart';
import 'rpc_channel.dart';

/// [RpcReadCache] backed by the platform key/value store — `localStorage` on web
/// (so a reload keeps the last-synced desktop data), the native prefs store on
/// iOS/Android. Reads are synchronous (served from the in-memory snapshot loaded
/// at [create]); writes are fire-and-forget.
class PrefsCache implements RpcReadCache {
  final SharedPreferences _prefs;

  /// What tells its entries from everything else in that store.
  final String _prefix;
  PrefsCache(this._prefs, [this._prefix = 'rpc:']);

  static Future<PrefsCache> create() async => PrefsCache(await SharedPreferences.getInstance());

  /// Another one in the same store: clearing one leaves the other as it is.
  PrefsCache beside(String prefix) => PrefsCache(_prefs, prefix);

  Iterable<String> get keys => [for (final key in _prefs.getKeys()) if (key.startsWith(_prefix)) key.substring(_prefix.length)];

  @override
  String? read(String key) => _prefs.getString('$_prefix$key');

  @override
  void write(String key, String value) => _prefs.setString('$_prefix$key', value).ignore();

  @override
  void remove(String key) => _prefs.remove('$_prefix$key').ignore();

  @override
  Future<void> clear() => removeAll('');

  /// Every entry that begins with [start], also what another page of the app has written since this one opened.
  Future<void> removeAll(String start) async {
    keys.where((key) => key.startsWith(start)).forEach(remove);
    await _prefs.reload();
    await Future.wait([for (final key in keys) if (key.startsWith(start)) _prefs.remove('$_prefix$key')]);
  }
}
