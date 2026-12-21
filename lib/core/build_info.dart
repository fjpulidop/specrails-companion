/// Which build this is. `scripts/build-web.mjs` passes the values with
/// `--dart-define`; a plain `flutter run` is a development build.
abstract final class BuildInfo {
  /// `production`, `staging`, `demo` or, when nothing is passed, `dev`.
  static const channel = String.fromEnvironment('COMPANION_CHANNEL', defaultValue: 'dev');

  /// The app version without its build number (`1.2.0`).
  static const version = String.fromEnvironment('COMPANION_VERSION');

  /// The short commit the build was made from.
  static const commit = String.fromEnvironment('COMPANION_COMMIT');

  static const isStaging = channel == 'staging';

  /// The app on a web page, linked to a Desktop demo beside it (`main_demo.dart`).
  static const isPageDemo = channel == 'demo';

  /// What Settings shows: `1.2.0` in production, `1.2.0 · staging · 1a2b3c4` elsewhere.
  static String get label => labelFor(channel: channel, version: version, commit: commit);

  static String labelFor({required String channel, required String version, required String commit}) {
    final released = channel == 'production' || channel == 'demo';
    return [
      if (version.isNotEmpty) version,
      if (!released) channel,
      if (!released && commit.isNotEmpty) commit,
    ].join(' · ');
  }
}
