import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/device.dart';
import '../core/localization.dart';
import '../core/theme.dart';

/// A dismissible "Add to Home Screen" hint shown on mobile web, so the companion
/// can be installed as a standalone PWA. No-op off web; remembers dismissal.
class InstallHint extends StatefulWidget {
  const InstallHint({super.key});
  @override
  State<InstallHint> createState() => _InstallHintState();
}

class _InstallHintState extends State<InstallHint> {
  static const _key = 'install-hint-dismissed';
  bool _show = false;

  @override
  void initState() {
    super.initState();
    // Already on the Home Screen: nothing to suggest.
    if (kIsWeb && !isInstalledWebApp) _maybeShow();
  }

  Future<void> _maybeShow() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted && prefs.getBool(_key) != true) setState(() => _show = true);
    } catch (_) {/* best-effort */}
  }

  Future<void> _dismiss() async {
    setState(() => _show = false);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, true);
    } catch (_) {/* best-effort */}
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    final isIos = defaultTargetPlatform == TargetPlatform.iOS;
    final text = isIos
        ? 'Add Specrails to your Home Screen — tap Share, then “Add to Home Screen”.'
        : 'Install Specrails — open your browser menu, then “Add to Home Screen”.';
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: context.colors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.primary.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.add_to_home_screen_rounded, color: context.colors.primary, size: 22),
          const SizedBox(width: 12),
          Expanded(child: AppText(text, style: const TextStyle(fontSize: 13, height: 1.35))),
          IconButton(
            icon: Icon(Icons.close_rounded, size: 18, color: context.colors.textMuted),
            visualDensity: VisualDensity.compact,
            tooltip: context.tr('Dismiss'),
            onPressed: _dismiss,
          ),
        ],
      ),
    );
  }
}
