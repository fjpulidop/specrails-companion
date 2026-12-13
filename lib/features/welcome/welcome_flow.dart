import '../shell/companion_shell.dart';
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../core/theme_preference.dart';
import '../../data/mission_models.dart' show MobileCapabilities;
import '../../data/mission_providers.dart';
import '../../data/providers.dart';
import '../../widgets/install_hint.dart';
import '../../widgets/splash_mark.dart';
import '../pairing/pairing_screen.dart';
import '../../widgets/swipe_back_route.dart';
import '../../widgets/adaptive.dart';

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
      // Load the stored pairing, holding the splash only long enough not to
      // flash (none when the system asks for reduced motion).
      final reduceMotion = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
      await Future.wait([
        ref.read(desktopProvider.notifier).loadFromStore(),
        if (!reduceMotion) Future.delayed(const Duration(milliseconds: 700)),
      ]);
      if (mounted) setState(() => _ready = true);
      // If we're paired, silently reconnect via the signaling mailbox — cached
      // data shows meanwhile, and it flips to Live if the desktop answers.
      ref.read(desktopProvider.notifier).tryReconnect().ignore();
    });
  }

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(desktopProvider);
    final demo = ref.watch(demoModeProvider);
    final Widget screen;
    if (!_ready) {
      screen = const _SplashScreen(key: ValueKey('splash'));
    } else if (conn != null && !demo && desktopTooOld(ref.watch(mobileCapabilitiesProvider).asData?.value)) {
      screen = const UpdateDesktopScreen(key: ValueKey('update-desktop'));
    } else if (conn != null || demo) {
      screen = const CompanionShell(key: ValueKey('home'));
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

/// The Desktop speaks an older protocol than this app needs (it reaches
/// everything through MCP v2 since protocol 3): nothing here would work.
bool desktopTooOld(MobileCapabilities? caps) => caps != null && caps.version < kMinDesktopProtocol;

/// The oldest Desktop protocol this app talks to: 3, the phone through MCP v2.
const kMinDesktopProtocol = 3;

/// A paired Desktop too old for this app: what to do, instead of screens
/// that would fail one by one.
class UpdateDesktopScreen extends ConsumerWidget {
  const UpdateDesktopScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const SplashMark(width: 96),
                const SizedBox(height: 28),
                AppText('Update Specrails Desktop', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                AppText(
                  'This app needs a newer Specrails Desktop. Update it on your computer (Settings ▸ Updates), then check again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, height: 1.4, color: c.textMuted),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  key: const ValueKey('update-desktop-check'),
                  onPressed: () => ref.invalidate(mobileCapabilitiesProvider),
                  child: AppText('Check again'),
                ),
              ]),
            ),
          ),
        ),
      ),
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
                    const Align(alignment: Alignment.centerRight, child: Row(mainAxisSize: MainAxisSize.min, children: [LanguagePicker(), ThemeToggle()])),
                    const InstallHint(),
                    const Spacer(flex: 2),
                    const SplashMark(width: 120),
                    const SizedBox(height: 18),
                    const Text('Specrails',
                        style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                    const SizedBox(height: 6),
                    AppText(
                      'Your missions, within reach.\nWorks with your Desktop · no Companion account.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.textMuted, height: 1.4),
                    ),
                    const Spacer(flex: 2),
                    _BigChoice(
                      icon: Icons.qr_code_scanner,
                      title: 'Connect to Desktop',
                      subtitle: 'Scan the QR Specrails Desktop shows, or type its code',
                      accent: context.colors.primary,
                      onTap: () => Navigator.of(context).push(
                        AppPageRoute(builder: (_) => const PairingScreen(canGoBack: true)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _BigChoice(
                      icon: Icons.play_circle_outline,
                      title: 'Demo',
                      subtitle: 'Explore the app with sample data — no desktop needed',
                      accent: context.colors.secondary,
                      onTap: () => Navigator.of(context).push(
                        AppPageRoute(builder: (_) => const DemoIntroScreen()),
                      ),
                    ),
                    const Spacer(flex: 2),
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        AppPageRoute(builder: (_) => const PrivacyPolicyScreen()),
                      ),
                      child: AppText('Privacy Policy',
                          style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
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
      color: context.colors.surface.withValues(alpha: 0.85),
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
                AppText(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                AppText(subtitle, style: TextStyle(fontSize: 12.5, color: context.colors.textMuted, height: 1.3)),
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
      appBar: AppNavBar(floating: true, title: const AppText('Before the demo')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const AppText('How Specrails really works',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                AppText(
                  'This app is a companion for Specrails Desktop — the dashboard that runs AI coding pipelines on your own machine.',
                  style: TextStyle(color: context.colors.textMuted, height: 1.45),
                ),
                const SizedBox(height: 20),
                const _Step(n: '1', icon: Icons.desktop_mac_outlined, title: 'Specrails Desktop runs on your computer',
                    body: 'Specrails Desktop manages your projects, specs and AI agents locally.'),
                const _Step(n: '2', icon: Icons.qr_code_2, title: 'Pairing shows a QR code',
                    body: 'Enable Mobile Access in the Specrails Desktop settings and a pairing QR appears.'),
                const _Step(n: '3', icon: Icons.phone_iphone, title: 'Scan it with this app',
                    body: 'Approve the device on Desktop. An encrypted WebRTC channel carries project data; a short-lived mailbox exchanges connection information. Network restrictions can affect connectivity.'),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: context.colors.warning.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.colors.warning.withValues(alpha: 0.35)),
                  ),
                  child: Row(children: [
                    Icon(Icons.science_outlined, color: context.colors.warning, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: AppText(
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
                  label: const AppText('Continue to the demo'),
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
            color: context.colors.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: context.colors.primary, size: 20),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$n. ${context.tr(title)}', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            AppText(body, style: TextStyle(fontSize: 13, color: context.colors.textMuted, height: 1.4)),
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

Specrails Companion controls and observes an approved Specrails Desktop. Desktop runs the agents; the phone does not run AI models.

## Connection and access

Pairing requires approval on Desktop. A short-lived signaling mailbox exchanges connection information to establish encrypted WebRTC communication. Project RPCs and live updates travel over the data channel rather than through the signaling mailbox. Network/ICE services may receive connection metadata.

Desktop validates the device token and current project grants. Missions require an all-projects grant because a pinned project is context, not an agent security boundary. Pair only devices you trust, and revoke access in Desktop when needed.

## Stored and displayed data

- **Credentials.** Native platforms use secure storage such as Keychain/Keystore; web uses the secure-storage plugin’s WebCrypto-backed browser storage. Tokens are sent to Desktop to authorize requests.
- **Read cache.** Specs, Rails and other ordinary project reads may be stored in browser/native preferences for offline viewing. Unpairing, changing Desktop identity or a permission denial clears this cache.
- **Missions.** Mission transcripts are displayed from live snapshots and are not added to the persistent read cache. The last received state can remain in memory while offline; revocation or a Desktop change clears it.
- **Project content.** Conversations and application logs may contain sensitive project information. Known filesystem/credential metadata and raw provider tool inputs are excluded from the mobile contract, but arbitrary text may still contain sensitive content.
- **Camera.** Camera access is used to scan the pairing QR code. Companion does not upload those camera frames as mission attachments.
- **Accounts and tracking.** Companion does not require its own account and does not include advertising or behavioral analytics SDKs.

The AI providers configured on Desktop have their own data policies. Consult the current privacy information on specrails.dev for the public website and connection services.

## Contact

Questions? Open an issue at github.com/fjpulidop or write to the address listed on specrails.dev.
''';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppNavBar(floating: true, title: const AppText('Privacy Policy')),
      body: const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(20),
          child: MarkdownBody(data: _policy, softLineBreak: true),
        ),
      ),
    );
  }
}
