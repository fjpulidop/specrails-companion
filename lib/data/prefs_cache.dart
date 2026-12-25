import 'package:shared_preferences/shared_preferences.dart';
import 'rpc_channel.dart';

/// [RpcReadCache] backed by the platform key/value store — `localStorage` on web
/// (so a reload keeps the last-synced desktop data), the native prefs store on
/// iOS/Android. Reads are synchronous (served from the in-memory snapshot loaded
/// at [create]); writes are fire-and-forget.
class PrefsCache implements RpcReadCache {
  final SharedPreferences _prefs;
  PrefsCache(this._prefs);

  static Future<PrefsCache> create() async => PrefsCache(await SharedPreferences.getInstance());

  @override
  String? read(String key) => _prefs.getString('rpc:$key');

  @override
  void write(String key, String value) => _prefs.setString('rpc:$key', value).ignore();

  @override
  void remove(String key) => _prefs.remove('rpc:$key').ignore();

  @override
  Future<void> clear() async {
    final keys = _prefs.getKeys().where((key) => key.startsWith('rpc:')).toList();
    await Future.wait(keys.map(_prefs.remove));
  }
}
