import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme.dart';
import 'core/notifications.dart';
import 'data/prefs_cache.dart';
import 'data/providers.dart';
import 'data/rpc_channel.dart';
import 'features/welcome/welcome_flow.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  NotificationService.instance.init();
  // Read-through cache so a reload keeps the last-synced desktop data on screen
  // (best-effort — the app still works if the store is unavailable).
  RpcReadCache? cache;
  try {
    cache = await PrefsCache.create();
  } catch (_) {/* ignore */}
  runApp(ProviderScope(
    overrides: [if (cache != null) rpcCacheProvider.overrideWithValue(cache)],
    child: const CompanionApp(),
  ));
}

class CompanionApp extends ConsumerStatefulWidget {
  const CompanionApp({super.key});
  @override
  ConsumerState<CompanionApp> createState() => _CompanionAppState();
}

class _CompanionAppState extends ConsumerState<CompanionApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // iOS suspends LAN sockets in the background; when the user returns, force an
    // immediate reconnect instead of waiting out the WS backoff timer. This is
    // the missing caller for ConnectionManager.kick() — without it a phone that
    // was backgrounded across a desktop restart never re-attempts promptly.
    _lifecycle = AppLifecycleListener(
      // On resume (e.g. back from background), silently re-establish the live
      // link via the signaling mailbox.
      onResume: () => ref.read(desktopProvider.notifier).tryReconnect().ignore(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Specrails',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      // Splash (desktop loading animation) → Welcome (Pairing | Demo) / Home.
      home: const SplashGate(),
    );
  }
}
