import 'package:flutter/material.dart';
import '../../core/device.dart';
import '../../core/theme.dart';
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
                    const SplashMark(width: 84),
                    const SizedBox(height: 22),
                    const _GradientText(
                      'Specrails Companion',
                      style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: -1),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Control your AI pipeline from your phone — paired peer-to-peer with\nSpecrails Desktop. No cloud, no accounts, nothing leaves your network.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textMuted, fontSize: 16, height: 1.55),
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
                    Text(
                      'Already running Specrails Desktop? Open this page on your phone to pair.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textMuted.withValues(alpha: 0.8), fontSize: 13),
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
        'Open this page on your phone, scan the QR, then point the desktop camera at your phone’s reply.',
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
        color: AppColors.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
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
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [AppColors.primary, AppColors.secondary]),
                ),
                child: Text('$index',
                    style: const TextStyle(color: Color(0xFF04141A), fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Icon(icon, color: AppColors.info, size: 22),
            ],
          ),
          const SizedBox(height: 14),
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(body, style: const TextStyle(color: AppColors.textMuted, height: 1.5, fontSize: 13.5)),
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
        gradient: const LinearGradient(colors: [AppColors.primary, AppColors.secondary]),
        boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 26, vertical: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.download_rounded, color: Color(0xFF04141A), size: 20),
                SizedBox(width: 10),
                Text('Download Specrails Desktop',
                    style: TextStyle(color: Color(0xFF04141A), fontWeight: FontWeight.w800, fontSize: 15)),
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
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.phone_iphone_rounded, color: AppColors.textMuted, size: 18),
          SizedBox(width: 8),
          Text('Open on your phone to use the app',
              style: TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w600, fontSize: 13.5)),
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
      shaderCallback: (bounds) => const LinearGradient(
        colors: [AppColors.textPrimary, AppColors.info],
      ).createShader(bounds),
      child: Text(text, textAlign: TextAlign.center, style: style.copyWith(color: Colors.white)),
    );
  }
}
