import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme.dart';
import 'core/notifications.dart';
import 'data/providers.dart';
import 'features/welcome/welcome_flow.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  NotificationService.instance.init();
  runApp(const ProviderScope(child: CompanionApp()));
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
      onResume: () => ref.read(connectionManagerProvider)?.kick(),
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
