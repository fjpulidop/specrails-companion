import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import '../core/desktop_connection.dart';
import '../core/localization.dart';
import '../core/theme_preference.dart';
import '../data/cloud/cloud_providers.dart';
import '../data/providers.dart';
import '../data/webrtc_transport.dart';

/// Paired from the start with the Desktop on the page, and only with it.
/// Nothing is read from the visitor's own pairings, and nothing is stored.
class PageDesktopNotifier extends DesktopNotifier {
  PageDesktopNotifier(this._connect);
  final PeerTransport Function() _connect;

  /// No device id: there is no mailbox to reconnect through.
  static const connection = DesktopConnection(token: 'demo', hubName: 'Specrails Desktop', hubInstanceId: 'page', deviceId: '');

  @override
  Future<void> loadFromStore() async {
    if (state != null) return;
    ref.read(desktopSessionProvider).adopt(_connect());
    state = connection;
  }

  @override
  Future<void> pair(DesktopConnection conn, PeerTransport transport) => transport.dispose();
  @override
  Future<void> setConnection(DesktopConnection conn) async {}
  @override
  Future<void> unpair() async {}
  @override
  Future<void> forget(DesktopConnection conn) async {}
}

/// The page around the demo sets the theme and the language; what the visitor
/// changes in the app lasts while the demo is open.
class _PageTheme extends ThemePreference {
  @override
  void sync(ThemeMode mode) {}
  @override
  Future<void> set(ThemeMode mode) async => state = mode;
}

class _PageLanguage extends LanguagePreference {
  @override
  void sync(String value) {}
  @override
  Future<void> set(String value) async {
    if (languageNames.containsKey(value)) state = value;
  }
}

/// A mouse on the drawn phone does what a finger does: it drags the lists, and
/// nothing explains itself when it rests on a button.
Widget touchedByMouse(Widget app) => TooltipVisibility(
      visible: false,
      child: ScrollConfiguration(
        behavior: const MaterialScrollBehavior().copyWith(dragDevices: PointerDeviceKind.values.toSet(), scrollbars: false),
        child: app,
      ),
    );

/// What makes the app the page's: everything else is the app as it is.
/// [address]: the demo's own, which may name the `theme` and the `lang`.
List<Override> pageOverrides({required Uri address, required PeerTransport Function() connect, Iterable<Locale> browser = const []}) => [
      initialThemeModeProvider.overrideWithValue(parseThemeMode(address.queryParameters['theme'])),
      initialLanguageProvider.overrideWithValue(resolveLanguage(address.queryParameters['lang'], browser)),
      themeModeProvider.overrideWith(_PageTheme.new),
      languageProvider.overrideWith(_PageLanguage.new),
      desktopProvider.overrideWith(() => PageDesktopNotifier(connect)),
      pairedDesktopsProvider.overrideWith((ref) async => const [PageDesktopNotifier.connection]),
      pairingOfferedProvider.overrideWithValue(false),
      cloudOfferedProvider.overrideWithValue(false),
    ];
