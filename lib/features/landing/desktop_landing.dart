import 'package:flutter/material.dart';
import '../../core/device.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../core/theme_preference.dart';
import '../../widgets/splash_mark.dart';

/// Shown when specrails.dev/companion-app is opened on a desktop browser. The
/// companion only makes sense from a phone/tablet, so on desktop we explain the
/// pairing flow and point to the Specrails Desktop download instead.
class DesktopLandingScreen extends StatelessWidget {
  const DesktopLandingScreen({super.key});

  static const _downloadUrl = 'https://specrails.dev/download';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SplashBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 48),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 940),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Align(alignment: Alignment.centerRight, child: ThemeToggle()),
                    const SplashMark(width: 84),
                    const SizedBox(height: 22),
                    const _GradientText(
                      'Specrails Companion',
                      style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: -1),
                    ),
                    const SizedBox(height: 14),
                    AppText(
                      'Keep your missions moving from your phone or tablet.\nPair with Specrails Desktop to follow conversations, specs and live work.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.textMuted, fontSize: 16, height: 1.55),
                    ),
                    const SizedBox(height: 40),
                    const _Steps(),
                    const SizedBox(height: 40),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 16,
                      runSpacing: 14,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _DownloadButton(onTap: () => openExternal(_downloadUrl)),
                        const _PhoneHint(),
                      ],
                    ),
                    const SizedBox(height: 28),
                    AppText(
                      'Already running Specrails Desktop? Open this page on your phone to pair.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.textMuted.withValues(alpha: 0.8), fontSize: 13),
                    ),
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

class _Steps extends StatelessWidget {
  const _Steps();

  @override
  Widget build(BuildContext context) {
    const steps = [
      (
        Icons.download_rounded,
        'Get Specrails Desktop',
        'Download and open the desktop app on your Mac, Windows or Linux machine.',
      ),
      (
        Icons.qr_code_2_rounded,
        'Start pairing',
        'In the desktop: Settings → Mobile companion → “Pair web companion”. A QR appears.',
      ),
      (
        Icons.phone_iphone_rounded,
        'Scan from your phone',
        'Open this page on your phone, scan the QR and approve the connection in Desktop.',
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 720;
        final cards = [
          for (var i = 0; i < steps.length; i++)
            _StepCard(index: i + 1, icon: steps[i].$1, title: steps[i].$2, body: steps[i].$3),
        ];
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                Expanded(child: cards[i]),
                if (i < cards.length - 1) const SizedBox(width: 16),
              ],
            ],
          );
        }
        return Column(
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              cards[i],
              if (i < cards.length - 1) const SizedBox(height: 14),
            ],
          ],
        );
      },
    );
  }
}

class _StepCard extends StatelessWidget {
  final int index;
  final IconData icon;
  final String title;
  final String body;
  const _StepCard({required this.index, required this.icon, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [context.colors.primary, context.colors.secondary]),
                ),
                child: Text('$index',
                    style: TextStyle(color: Theme.of(context).colorScheme.onPrimary, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Icon(icon, color: context.colors.info, size: 22),
            ],
          ),
          const SizedBox(height: 14),
          AppText(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          AppText(body, style: TextStyle(color: context.colors.textMuted, height: 1.5, fontSize: 13.5)),
        ],
      ),
    );
  }
}

class _DownloadButton extends StatelessWidget {
  final VoidCallback onTap;
  const _DownloadButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(colors: [context.colors.primary, context.colors.secondary]),
        boxShadow: [BoxShadow(color: context.colors.primary.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.download_rounded, color: Theme.of(context).colorScheme.onPrimary, size: 20),
                SizedBox(width: 10),
                AppText('Download Specrails Desktop',
                    style: TextStyle(color: Theme.of(context).colorScheme.onPrimary, fontWeight: FontWeight.w800, fontSize: 15)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhoneHint extends StatelessWidget {
  const _PhoneHint();
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.phone_iphone_rounded, color: context.colors.textMuted, size: 18),
          SizedBox(width: 8),
          AppText('Open on your phone to use the app',
              style: TextStyle(color: context.colors.textMuted, fontWeight: FontWeight.w600, fontSize: 13.5)),
        ],
      ),
    );
  }
}

class _GradientText extends StatelessWidget {
  final String text;
  final TextStyle style;
  const _GradientText(this.text, {required this.style});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        colors: [context.colors.textPrimary, context.colors.info],
      ).createShader(bounds),
      child: Text(text, textAlign: TextAlign.center, style: style.copyWith(color: Colors.white)),
    );
  }
}
