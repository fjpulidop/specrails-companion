import 'package:shared_preferences/shared_preferences.dart';

Future<String?> readSitePreference(String key) async =>
    (await SharedPreferences.getInstance()).getString(key);
Future<void> writeSitePreference(String key, String value) async {
  await (await SharedPreferences.getInstance()).setString(key, value);
}

Stream<void> sitePreferenceChanges() => const Stream.empty();
