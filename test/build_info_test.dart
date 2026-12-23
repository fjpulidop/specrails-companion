import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/build_info.dart';

void main() {
  test('production shows only its version', () {
    expect(
      BuildInfo.labelFor(channel: 'production', version: '1.2.0', commit: '1a2b3c4'),
      '1.2.0',
    );
  });

  test('so does the demo on a web page', () {
    expect(
      BuildInfo.labelFor(channel: 'demo', version: '1.2.0', commit: '1a2b3c4'),
      '1.2.0',
    );
  });

  test('and the app at the address of the cloud', () {
    expect(
      BuildInfo.labelFor(channel: 'cloud', version: '1.2.0', commit: '1a2b3c4'),
      '1.2.0',
    );
    expect(BuildInfo.isCloud, isFalse);
  });

  test('staging shows its channel and commit', () {
    expect(
      BuildInfo.labelFor(channel: 'staging', version: '1.2.0', commit: '1a2b3c4'),
      '1.2.0 · staging · 1a2b3c4',
    );
  });

  test('a build that passes nothing is a development build', () {
    expect(BuildInfo.label, 'dev');
    expect(BuildInfo.isStaging, isFalse);
  });
}
