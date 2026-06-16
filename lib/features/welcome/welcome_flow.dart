import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/device.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../widgets/install_hint.dart';
import '../../widgets/splash_mark.dart';
import '../home/home_screen.dart';
import '../landing/desktop_landing.dart';
import '../pairing/pairing_screen.dart';

/// Boot gate: shows the Specrails splash (the desktop app's exact loading animation)
/// while the stored connection loads — and for at least one full animation
/// cycle so it never flashes — then fades into the right screen:
/// paired → home, demo → home, otherwise → Welcome.
class SplashGate extends ConsumerStatefulWidget {
  const SplashGate({super.key});
  @override
  ConsumerState<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends ConsumerState<SplashGate> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      // Load the stored pairing AND give the splash one full 2.4s pill cycle.
      await Future.wait([
        ref.read(desktopProvider.notifier).loadFromStore(),
        Future.delayed(const Duration(milliseconds: 2600)),
      ]);
      if (mounted) setState(() => _ready = true);
      // If we're paired, silently reconnect via the signaling mailbox — cached
      // data shows meanwhile, and it flips to Live if the desktop answers.
      ref.read(desktopProvider.notifier).tryReconnect().ignore();
    });
  }

  @override
  Widget build(BuildContext context) {
    // A desktop browser can't use the companion (pairing is from a phone) —
    // show the explainer landing + download link instead of the app.
    if (isDesktopWeb) return const DesktopLandingScreen();
    final conn = ref.watch(desktopProvider);
    final demo = ref.watch(demoModeProvider);
    final Widget screen;
    if (!_ready) {
      screen = const _SplashScreen(key: ValueKey('splash'));
    } else if (conn != null || demo) {
      screen = const HomeScreen(key: ValueKey('home'));
    } else {
      screen = const WelcomeScreen(key: ValueKey('welcome'));
    }
    // Mirror the desktop app's 220ms ease-out splash fade.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeOut,
      child: screen,
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: SplashBackdrop(child: SplashMark(width: 136)),
    );
  }
}

/// First-run entry: two big choices — pair with a real Specrails Desktop, or try the demo.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SplashBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const InstallHint(),
                    const Spacer(flex: 2),
                    const SplashMark(width: 120),
                    const SizedBox(height: 18),
                    const Text('Specrails',
                        style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                    const SizedBox(height: 6),
                    const Text(
                      'Your AI pipeline, in your pocket.\n100% local — no cloud, no accounts.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textMuted, height: 1.4),
                    ),
                    const Spacer(flex: 2),
                    _BigChoice(
                      icon: Icons.qr_code_scanner,
                      title: 'Pairing',
                      subtitle: 'Scan the QR shown by Specrails Desktop',
                      accent: AppColors.primary,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const PairingScreen(canGoBack: true)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _BigChoice(
                      icon: Icons.play_circle_outline,
                      title: 'Demo',
                      subtitle: 'Explore the app with sample data — no desktop needed',
                      accent: AppColors.secondary,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const DemoIntroScreen()),
                      ),
                    ),
                    const Spacer(flex: 2),
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const PrivacyPolicyScreen()),
                      ),
                      child: const Text('Privacy Policy',
                          style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BigChoice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;
  const _BigChoice({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent.withValues(alpha: 0.45), width: 1.2),
          ),
          child: Row(children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: accent, size: 28),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(subtitle, style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.3)),
              ]),
            ),
            Icon(Icons.chevron_right, color: accent),
          ]),
        ),
      ),
    );
  }
}

/// Pre-demo explainer: what pairing is for, then "Continue" enters the demo.
class DemoIntroScreen extends ConsumerWidget {
  const DemoIntroScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Before the demo')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text('How Specrails really works',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                const Text(
                  'This app is a companion for Specrails Desktop — the dashboard that runs AI coding pipelines on your own machine.',
                  style: TextStyle(color: AppColors.textMuted, height: 1.45),
                ),
                const SizedBox(height: 20),
                const _Step(n: '1', icon: Icons.desktop_mac_outlined, title: 'Specrails Desktop runs on your computer',
                    body: 'Specrails Desktop manages your projects, specs and AI agents locally.'),
                const _Step(n: '2', icon: Icons.qr_code_2, title: 'Pairing shows a QR code',
                    body: 'Enable Mobile Access in the Specrails Desktop settings and a pairing QR appears.'),
                const _Step(n: '3', icon: Icons.phone_iphone, title: 'Scan it with this app',
                    body: 'Phone and computer talk directly over your Wi-Fi — encrypted, certificate-pinned, 100% local. Nothing ever leaves your network.'),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
                  ),
                  child: const Row(children: [
                    Icon(Icons.science_outlined, color: AppColors.warning, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'The demo uses sample data. Everything is browsable, but actions (launching rails, creating specs…) are disabled.',
                        style: TextStyle(fontSize: 12.5, height: 1.4),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Continue to the demo'),
                  onPressed: () {
                    ref.read(demoModeProvider.notifier).set(true);
                    Navigator.of(context).popUntil((r) => r.isFirst);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final String n;
  final IconData icon;
  final String title;
  final String body;
  const _Step({required this.n, required this.icon, required this.title, required this.body});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: AppColors.primary, size: 20),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$n. $title', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(body, style: const TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.4)),
          ]),
        ),
      ]),
    );
  }
}

/// In-app copy of the privacy policy (the canonical version lives on
/// specrails.dev — App Store Connect links there).
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const _policy = '''
# Privacy Policy — Specrails

**Specrails does not collect, store, or transmit any personal data.**

## What the app does

Specrails is a companion app for Specrails Desktop, a tool that runs on your own computer. The app connects directly to your computer over your local Wi-Fi network.

## Data

- **No accounts.** The app has no sign-up, login, or user profiles.
- **No analytics.** The app contains no analytics, tracking, or advertising SDKs.
- **No cloud.** All communication happens directly between your phone and your computer on your local network, encrypted with TLS and certificate pinning. Nothing is sent to us or to any third party.
- **Local storage only.** The pairing credential is stored in your device's secure keychain and never leaves the device. You can remove it at any time (Settings → Unpair).
- **Camera.** The camera is used only to scan the pairing QR code shown by Specrails Desktop. No images are stored or transmitted.

## Contact

Questions? Open an issue at github.com/fjpulidop or write to the address listed on specrails.dev.
''';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy Policy')),
      body: const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(20),
          child: MarkdownBody(data: _policy, softLineBreak: true),
        ),
      ),
    );
  }
}
