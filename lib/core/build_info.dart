/// Which build this is. `scripts/build-web.mjs` passes the values with
/// `--dart-define`; a plain `flutter run` is a development build.
abstract final class BuildInfo {
  /// `production`, `staging`, `demo`, `cloud` or, when nothing is passed, `dev`.
  static const channel = String.fromEnvironment('COMPANION_CHANNEL', defaultValue: 'dev');

  /// The app version without its build number (`1.2.0`).
  static const version = String.fromEnvironment('COMPANION_VERSION');

  /// The short commit the build was made from.
  static const commit = String.fromEnvironment('COMPANION_COMMIT');

  static const isStaging = channel == 'staging';

  /// The app on a web page, linked to a Desktop demo beside it (`main_demo.dart`).
  static const isPageDemo = channel == 'demo';

  /// The app at the address that signs in to the cloud: what it loads comes from there too.
  static const isCloud = channel == 'cloud';

  /// Whether there is a cloud to sign in to. A build made before its address
  /// has anything to serve does not speak of it: it would lead nowhere.
  static const hasCloud = bool.fromEnvironment('COMPANION_CLOUD', defaultValue: true);

  /// What Settings shows: `1.2.0` in production, `1.2.0 · staging · 1a2b3c4` elsewhere.
  static String get label => labelFor(channel: channel, version: version, commit: commit);

  static String labelFor({required String channel, required String version, required String commit}) {
    final released = channel == 'production' || channel == 'demo' || channel == 'cloud';
    return [
      if (version.isNotEmpty) version,
      if (!released) channel,
      if (!released && commit.isNotEmpty) commit,
    ].join(' · ');
  }
}
