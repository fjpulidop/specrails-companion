import 'package:web/web.dart' as web;

int browserTouchPoints() => web.window.navigator.maxTouchPoints;

void openUrl(String url) {
  web.window.open(url, '_blank');
}
