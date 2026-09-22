import 'package:web/web.dart' as web;

// Same origin/key as specrails.dev, so the website's explicit choice carries over.
Future<String?> readThemePreference() async =>
    web.window.localStorage.getItem('sr-theme');
Future<void> writeThemePreference(String value) async {
  web.window.localStorage.setItem('sr-theme', value);
  web.window.dispatchEvent(web.Event('companion-theme'));
}
