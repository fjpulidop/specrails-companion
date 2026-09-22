import 'package:shared_preferences/shared_preferences.dart';

Future<String?> readThemePreference() async =>
    (await SharedPreferences.getInstance()).getString('sr-theme');
Future<void> writeThemePreference(String value) async {
  await (await SharedPreferences.getInstance()).setString('sr-theme', value);
}
