import '../shell/companion_shell.dart';
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../core/theme_preference.dart';
import '../../core/notice_address.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/cloud/cloud_strip.dart';
import '../../data/cloud/notice_opening.dart';
import '../../data/inbox_providers.dart';
import '../../data/mission_models.dart' show MobileCapabilities;
import '../../data/mission_providers.dart';
import '../../data/providers.dart';
import '../../widgets/install_hint.dart';
import '../../widgets/splash_mark.dart';
import '../cloud/cloud_notices.dart';
import '../cloud/cloud_screen.dart';
import '../inbox/what_waits_in_view.dart';
import '../pairing/pairing_screen.dart';
import '../settings/settings_screen.dart';
import '../../widgets/swipe_back_route.dart';
import '../../widgets/adaptive.dart';

/// Boot gate: shows the Specrails splash (the desktop app's exact loading animation)
/// while the stored connection loads — and for at least one full animation
/// cycle so it never flashes — then fades into the right screen:
/// paired → home, demo → home, signed in to the cloud → its projects (or the
/// step that is missing to read them), otherwise → Welcome.
class SplashGate extends ConsumerStatefulWidget {
  const SplashGate({super.key});
  @override
  ConsumerState<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends ConsumerState<SplashGate> {
  bool _ready = false;

  /// Closing what was opened from the source before.
  bool _leaving = false;

  /// How long the start waits for the copy the page keeps of the cloud. Later
  /// than that it shows when it comes.
  static const _cloudWait = Duration(seconds: 4);

  /// What a notice opens, also with other screens over this one.
  late final ProviderSubscription<Opening?> _openings;

  @override
  void initState() {
    super.initState();
    _openings = ProviderScope.containerOf(context, listen: false).listen(noticeOpeningProvider, (_, opening) {
      if (opening?.at.place == NoticePlace.notices) _openNotices();
    });
    Future.microtask(() async {
      final stored = ref.read(desktopProvider.notifier).loadFromStore(), cloud = ref.read(cloudProvider.notifier).start(ref.read(cloudAnswerProvider));
      final known = Future.wait([stored, cloud]);
      if (!ref.read(noticeOpeningProvider.notifier).start(known)) ref.read(waitingStripProvider.notifier).opened(known).ignore();
      // Load the stored pairing, holding the splash only long enough not to
      // flash (none when the system asks for reduced motion).
      final reduceMotion = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
      await Future.wait([
        stored,
        cloud.timeout(_cloudWait, onTimeout: () {}),
        if (!reduceMotion) Future.delayed(const Duration(milliseconds: 700)),
      ]);
      if (mounted) {
        ref.listenManual(_homeReads, (_, _) {});
        setState(() => _ready = true);
      }
      // If we're paired, silently reconnect via the signaling mailbox — cached
      // data shows meanwhile, and it flips to Live if the desktop answers.
      ref.read(desktopProvider.notifier).tryReconnect().ignore();
    });
  }

  @override
  void dispose() {
    _openings.close();
    super.dispose();
  }

  /// After the change of source that may come with it, which closes whatever is open.
  void _openNotices() => WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      if (!mounted || ref.read(noticeOpeningProvider)?.at.place != NoticePlace.notices) return;
      if (_leaving) return _openNotices();
      ref.read(noticeOpeningProvider.notifier).landed();
      Navigator.of(context).popUntil((route) => route.isFirst);
      pushScreen(context, (_) => const SettingsScreen());
      if (ref.read(cloudProvider).state.notices != null) pushScreen(context, (_) => const CloudNoticesScreen());
    })
    ..ensureVisualUpdate();

  /// Whether what is on screen comes from the cloud, and whether there is anything to read from there.
  static final _shown = Provider<({bool cloud, bool readable})>((ref) {
    final cloud = ref.watch(sourceProvider) == DataSource.cloud;
    return (
      cloud: cloud,
      readable: cloud ? ref.watch(cloudProvider.select((view) => view.state.readable)) : ref.watch(demoModeProvider) || ref.watch(desktopProvider.select((desktop) => desktop != null)),
    );
  });

  static final _tooOld = Provider<bool>((ref) =>
      !ref.watch(_shown).cloud && ref.watch(desktopProvider) != null && !ref.watch(demoModeProvider) && desktopTooOld(ref.watch(mobileCapabilitiesProvider).asData?.value));

  /// What the home reads through, kept up to date from outside every screen:
  /// read by the home for the first time, or woken by it as it comes back from
  /// under another one, it would change in the middle of a frame.
  static final _homeReads = Provider<void>((ref) {
    ref
      ..listen(mcpClientProvider, (_, _) {})
      ..listen(mobileCapabilitiesProvider, (_, _) {});
    if (ref.watch(_shown).readable && !ref.watch(_tooOld)) ref.listen(inboxCountProvider, (_, _) {});
  });

  /// Another source, or none any more: nothing opened from the one before
  /// stays on top. The screen under it goes first: uncovered as it was, it
  /// would read everything again from the new source in the middle of a frame.
  void _leave() {
    if (_leaving || !Navigator.of(context).canPop()) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() => _leaving = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(desktopProvider);
    final demo = ref.watch(demoModeProvider);
    final shown = ref.watch(_shown), cloud = shown.cloud;
    ref.listen(_shown, (was, now) {
      // With nothing to read before, what is open is not from there: somebody
      // may be connecting a computer while the cloud opens. It closes when they have.
      if (was != null && (was.cloud || now.cloud) && (was.readable || (!now.cloud && now.readable))) _leave();
    });
    // What the last source can do says nothing about this one: until this one
    // has said it, neither shows.
    final caps = ref.watch(mobileCapabilitiesProvider);
    final switching = caps.isLoading && caps.value != null && caps.value!.fromCloud != cloud;
    if (_leaving) return const _SplashScreen();
    final Widget screen;
    if (!_ready) {
      screen = const _SplashScreen(key: ValueKey('splash'));
    } else if (cloud && !shown.readable) {
      screen = const CloudScreen(key: ValueKey('cloud'));
    } else if (switching) {
      screen = const _SplashScreen(key: ValueKey('switching'));
    } else if (cloud) {
      screen = const CompanionShell(key: ValueKey('home-cloud'));
    } else if (ref.watch(_tooOld)) {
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
    return const SaysWhatWaits(
      isQuiet: true,
      child: Scaffold(body: SplashBackdrop(child: SplashMark(width: 136))),
    );
  }
}

/// First-run entry: two big choices — pair with a real Specrails Desktop, or try the demo.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloud = ref.watch(cloudOfferedProvider);
    return Scaffold(
      body: SplashBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              // It fills the screen, and scrolls where the choices do not fit: a small phone, a large text.
              child: LayoutBuilder(builder: (context, size) => SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(constraints: BoxConstraints(minHeight: size.maxHeight), child: IntrinsicHeight(child: Column(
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
                      cloud ? 'Your missions, within reach.\nConnected to your computer, or through the cloud.' : 'Your missions, within reach.\nWorks with your Desktop · no Companion account.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.textMuted, height: 1.4),
                    ),
                    const SizedBox(height: 24),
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
                    if (cloud) ...[
                      _BigChoice(
                        key: const ValueKey('welcome-cloud'),
                        icon: Icons.cloud_outlined,
                        title: 'Sign in with GitHub',
                        subtitle: 'Read your projects from the cloud, with no computer at hand',
                        accent: context.colors.info,
                        onTap: () => ref.read(sourceChoiceProvider.notifier).choose(DataSource.cloud),
                      ),
                      const SizedBox(height: 14),
                    ],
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
                ))),
              )),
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
    super.key,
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
                  'This app goes with Specrails Desktop. From your phone you follow its missions, save Specs and answer what needs you.',
                  style: TextStyle(color: context.colors.textMuted, height: 1.45),
                ),
                const SizedBox(height: 20),
                const _Step(n: '1', icon: Icons.desktop_mac_outlined, title: 'Specrails Desktop runs on your computer',
                    body: 'Your projects are there, and so are the agents that build their Specs.'),
                const _Step(n: '2', icon: Icons.qr_code_2, title: 'Pairing shows a QR code',
                    body: 'On Desktop, in Settings → Mobile, turn on mobile access and choose “Pair web companion”.'),
                const _Step(n: '3', icon: Icons.phone_iphone, title: 'Scan it with this app',
                    body: 'The phone then shows a code of its own: hold it up to the computer’s camera. From then on they talk directly to each other, encrypted. On some networks they may not reach each other.'),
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
                        'The demo uses sample data. You can look around, but not start or change anything.',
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

Specrails Companion shows and controls the work of Specrails Desktop. Desktop runs the agents; the phone does not run AI models.

It reaches your projects in two ways: connected directly to a computer you paired, or, if you choose to sign in, through the cloud. The cloud is optional, and nothing goes to it unless you turn it on.

## Connected directly to a computer

Pairing requires approval on Desktop. Pairing with a code and connecting again use a small mailbox at specrails.dev, where this phone and that computer leave their connection details (network addresses and identifiers) for up to 60 seconds. What you read and what you ask for travels straight between the two, encrypted, and never through the mailbox.

Desktop validates the phone’s token and its current permissions. Missions require access to all projects, because a pinned project is context, not a security boundary for the agent. Pair only phones you trust, and revoke access in Desktop when needed.

## Through the cloud

Signing in uses your GitHub account, and works only at companion.specrails.dev. Your projects reach the cloud encrypted by your computers with keys the server does not have, and are decrypted on your phone.

- **What the server can see.** Your GitHub account name, the names and kinds of your computers and phones and when they were last seen, which of your computers is at work, how many records there are, their size and when they change. When you ask a computer for something: from which phone, to which computer, when, its size, whether it is urgent and whether it was answered. If you turn on notices: which phones have them, from which computers, when a phone renews them and for which days.
- **What it cannot see.** The names of your projects, your Specs, your missions or anything written in them, nor what you ask your computers for.
- **What you ask your computers for.** It is encrypted for one computer, which does it only if you let it accept orders from this phone, in Settings > Profiles on that computer. This phone keeps a list of what you asked for and how it ended, without titles. What a message said is kept only until that computer has it.
- **Notices.** They are off until you turn them on. Your computers send them, encrypted for this phone, through the company that delivers the notifications of your browser: Apple, Google or Mozilla. That company sees that they come from Specrails, the internet address of the computer, when it sends, to which phone and which ones are about the same thing, but not what they say. Whoever holds this phone can read them, even with the screen locked, so they name nothing unless you choose names. After turning them off, signing out or removing this phone, one that was already on its way may still arrive, for up to 12 hours. A computer you remove, if somebody made it go on, could send them for up to a day, or for longer with the help of whoever runs the server; turning off that computer’s notices on this phone ends it.
- **Who can read your projects.** Your computers and the phones you let in after comparing letters. A phone keeps its copy encrypted, with a key the browser does not hand out, but whoever has it unlocked can open the app, read, and ask things of the computers that accept its orders. If you lose it, remove it on one of your computers, in Settings > Profiles: it stops receiving anything new, your computers stop doing what it asks, and what is written after that uses a new key. What it had already read cannot be taken back. If you also paired it directly with a computer, that is another way in: remove it on each of those computers too, in Settings > Mobile.
- **The page itself.** The app is a web page. Whoever serves it, or manages to change it, could change what it does, so you are trusting companion.specrails.dev as you trust an app you install.
- **Signing out** erases from this phone everything that came from the cloud and what you had written and not sent.
- **Deleting the account** is done on one of your computers, in Settings > Profiles. It deletes for good everything the server has about you, and signs out every computer and phone: this one erases its copy the next time it reaches the cloud. The daily copies of the server still have what was deleted for up to about five weeks. The company that hosts the server also makes its own copies. The server also keeps the random number that the account had and the date, to delete it again if it ever goes back to a copy, and the GitHub number of an account that was invited or blocked by hand.

## Stored and displayed data

- **Credentials.** Native platforms use secure storage such as Keychain/Keystore; web uses the secure-storage plugin’s WebCrypto-backed browser storage. Tokens are sent to Desktop to authorize requests.
- **Read cache.** With a paired computer, Specs, Rails and other ordinary project reads may be stored in browser/native preferences for offline viewing. Unpairing, changing Desktop identity or a permission denial clears this cache. What is read through the cloud is never stored there: decrypted, it lives only in memory while the app is open.
- **What you write.** What you have written to your agents and not sent is kept on this phone, not encrypted, so that closing the app does not lose it. It goes when it is sent, when you unpair that computer or it removes this phone, and when you sign out of the cloud. A photo or a file picked for a mission that has not begun is only in memory.
- **Missions.** Mission transcripts are not added to the persistent read cache. The last received state can remain in memory while offline; revocation, signing out or a change of computer clears it.
- **Project content.** Conversations and application logs may contain sensitive project information. Known filesystem/credential metadata and raw provider tool inputs are excluded from what the phone receives, but arbitrary text may still contain sensitive content.
- **Camera.** Camera access is used to scan the pairing QR code. Companion does not upload those camera frames as mission attachments.
- **Accounts and tracking.** Pairing needs no account; only the cloud does. Companion does not include advertising or behavioral analytics.

The AI providers configured on Desktop have their own data policies. The privacy policy of Specrails is at specrails.dev/privacy.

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
