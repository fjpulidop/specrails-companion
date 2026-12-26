import 'dart:async';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/build_info.dart';
import 'core/cursor.dart';
import 'core/localization.dart';
import 'core/network_events.dart';
import 'core/site_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart' show MobileScannerPlatform;
import 'core/device.dart';
import 'core/theme.dart';
import 'core/theme_preference.dart';
import 'core/theme_store.dart';
import 'core/notifications.dart';
import 'data/cloud/cloud_providers.dart';
import 'data/cloud/cloud_senders.dart';
import 'data/cloud/notice_opening.dart';
import 'data/mission_drafts.dart';
import 'data/mission_outbox.dart';
import 'data/newer_page.dart';
import 'data/prefs_cache.dart';
import 'data/spec_notifications.dart';
import 'data/providers.dart';
import 'features/cloud/news_strip.dart';
import 'features/cloud/waiting_strip.dart';
import 'features/welcome/welcome_flow.dart';

Future<void> main() async {
  // Before anything else: what the address brought when signing in to the cloud.
  final cloudAnswer = takeCloudAnswer();
  // No browser history: the app has its own navigation, and on iPhone a swipe
  // from the left edge would otherwise go "back" in the browser (it looks like
  // a reload) instead of opening the side menu. No-op off the web.
  setUrlStrategy(null);
  WidgetsFlutterBinding.ensureInitialized();
  // The page of the cloud loads nothing from other sites: its QR reader is beside it.
  if (BuildInfo.isCloud) MobileScannerPlatform.instance.setBarcodeLibraryScriptUrl('cloud/libraries/zxing.js');
  NotificationService.instance.init();
  // Read-through cache so a reload keeps the last-synced desktop data on screen
  // (best-effort — the app still works if the store is unavailable).
  PrefsCache? cache;
  try {
    cache = await PrefsCache.create();
  } catch (_) {
    /* ignore */
  }
  ThemeMode initialTheme = ThemeMode.system;
  try {
    initialTheme = parseThemeMode(await readThemePreference());
  } catch (_) {}
  String? savedLanguage;
  try { savedLanguage = await readSitePreference(languageKey); } catch (_) {}
  final language = resolveLanguage(savedLanguage, WidgetsBinding.instance.platformDispatcher.locales);
  runApp(
    ProviderScope(
      overrides: [
        initialThemeModeProvider.overrideWithValue(initialTheme),
        initialLanguageProvider.overrideWithValue(language),
        if (cache != null) ...[rpcCacheProvider.overrideWithValue(cache), draftStoreProvider.overrideWithValue(cache.beside('written:'))],
        cloudAnswerProvider.overrideWithValue(cloudAnswer),
      ],
      child: const CompanionApp(),
    ),
  );
}

class CompanionApp extends ConsumerStatefulWidget {
  const CompanionApp({super.key, this.surround});

  /// Wraps the whole app, inside its theme (the demo on a web page uses it).
  final Widget Function(Widget app)? surround;
  @override
  ConsumerState<CompanionApp> createState() => _CompanionAppState();
}

class _CompanionAppState extends ConsumerState<CompanionApp> {
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<void>? _preferences, _network, _noNetwork, _cursor;
  late final _moves = _Moves(() {
    ref.read(noticeOpeningProvider.notifier).movedOn();
    ref.read(newsStripProvider.notifier).movedOn();
    ref.read(newerPageProvider.notifier).movedOn();
  });
  Future<void> _syncPreferences() async {
    try {
      final theme = await readThemePreference();
      final language = await readSitePreference(languageKey);
      if (!mounted) return;
      ref.read(themeModeProvider.notifier).sync(parseThemeMode(theme));
      ref.read(languageProvider.notifier).sync(resolveLanguage(language, WidgetsBinding.instance.platformDispatcher.locales));
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _preferences = sitePreferenceChanges().listen((_) => _syncPreferences());
    // A network just back: no need to wait for the next try.
    _network = networkBack().listen((_) {
      ref.read(reconnectControllerProvider)?.retryNow(verify: true, waking: true);
      ref.read(cloudProvider.notifier).refresh();
    });
    _noNetwork = networkGone().listen((_) => ref.read(reconnectControllerProvider)?.networkGone());
    _cursor = cursorTaken().listen((_) => leaveTextBox());
    // Pause retries while hidden; verify the live channel on foreground return.
    _lifecycle = AppLifecycleListener(
      // On resume (e.g. back from background), silently re-establish the live
      // link via the signaling mailbox.
      onResume: () {
        _syncPreferences();
        ref.read(reconnectControllerProvider)?.resume();
        ref.read(newsStripProvider.notifier).back();
        ref.read(newerPageProvider.notifier).look();
      },
      onHide: () {
        ref.read(reconnectControllerProvider)?.suspend();
        ref.read(newsStripProvider.notifier).hidden();
      },
      onPause: () => ref.read(reconnectControllerProvider)?.suspend(),
    );
  }

  @override
  void dispose() {
    _preferences?.cancel();
    _network?.cancel();
    _noNetwork?.cancel();
    _cursor?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(reconnectControllerProvider);
    ref.watch(specNewsAnnouncerProvider);
    ref.watch(removedSenderProvider);
    // What was sent goes whatever is on the screen.
    ref.listen(missionOutboxProvider, (_, _) {});
    return MaterialApp(
      title: 'Specrails Companion',
      locale: Locale(ref.watch(languageProvider)),
      supportedLocales: languageNames.keys.map(Locale.new).toList(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(brightness: Brightness.light, platform: appPlatform),
      darkTheme: buildAppTheme(platform: appPlatform),
      themeMode: ref.watch(themeModeProvider),
      navigatorObservers: [_moves],
      // The staging build looks like the real app, so it says what it is.
      builder: (context, child) {
        final app = WebSafeArea(child: WaitingStripOver(child: widget.surround?.call(child!) ?? child!));
        return BuildInfo.isStaging ? Banner(message: 'STAGING', location: BannerLocation.topEnd, child: app) : app;
      },
      // Splash (desktop loading animation) → Welcome (Pairing | Demo) / Home.
      home: const SplashGate(),
    );
  }
}

/// Tells when another screen opens over the one there is. A menu or a question is not one.
class _Moves extends NavigatorObserver {
  final VoidCallback onMove;
  _Moves(this.onMove);
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null && route is PageRoute) onMove();
  }
}
