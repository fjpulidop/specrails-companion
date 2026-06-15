import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Host-side driver for the screenshot integration test.
/// Writes each takeScreenshot('name.png') to docs/play-store/screenshots/.
Future<void> main() async {
  await integrationDriver(
    onScreenshot: (String name, List<int> bytes, [Map<String, Object?>? args]) async {
      final dir = Directory('docs/play-store/screenshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      File('${dir.path}/$name').writeAsBytesSync(bytes);
      stdout.writeln('saved screenshot: ${dir.path}/$name (${bytes.length} bytes)');
      return true;
    },
  );
}
