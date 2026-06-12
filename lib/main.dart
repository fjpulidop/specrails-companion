import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme.dart';
import 'core/notifications.dart';
import 'features/welcome/welcome_flow.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  NotificationService.instance.init();
  runApp(const ProviderScope(child: CompanionApp()));
}

class CompanionApp extends StatelessWidget {
  const CompanionApp({super.key});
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
