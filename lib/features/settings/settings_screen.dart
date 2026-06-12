import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../welcome/welcome_flow.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = ref.watch(desktopProvider);
    final demo = ref.watch(demoModeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          _section('Specrails Desktop'),
          _row('Name', demo ? 'Specrails Demo' : (desktop?.hubName ?? '—')),
          _row('Address', demo ? 'sample data — no desktop' : (desktop?.baseUrl ?? '—')),
          _row('Fingerprint', demo ? '—' : _shortFp(desktop?.fingerprint)),
          _row('Device id', demo ? '—' : (desktop?.deviceId ?? '—')),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: demo
                ? OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.warning, side: const BorderSide(color: AppColors.warning)),
                    icon: const Icon(Icons.logout),
                    label: const Text('Exit demo mode'),
                    onPressed: () {
                      ref.read(demoModeProvider.notifier).set(false);
                      Navigator.of(context).popUntil((r) => r.isFirst);
                    },
                  )
                : OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger, side: const BorderSide(color: AppColors.danger)),
                    icon: const Icon(Icons.link_off),
                    label: const Text('Unpair this device'),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: AppColors.surface,
                          title: const Text('Unpair?'),
                          content: const Text('This device will forget Specrails Desktop. You can pair again with a new QR.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                            FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Unpair'),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) {
                        await ref.read(desktopProvider.notifier).unpair();
                        if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                      }
                    },
                  ),
          ),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'iOS pauses local connections in the background. Keep the app open to get live updates and alerts.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ),
          _section('About'),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined, color: AppColors.textMuted),
            title: const Text('Privacy Policy'),
            trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PrivacyPolicyScreen()),
            ),
          ),
        ],
      ),
    );
  }

  static String _shortFp(String? fp) {
    if (fp == null || fp.length < 16) return fp ?? '—';
    return '${fp.substring(0, 8)}…${fp.substring(fp.length - 8)}';
  }

  static Widget _section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(t.toUpperCase(), style: const TextStyle(color: AppColors.textMuted, fontSize: 12, letterSpacing: 1)),
      );

  static Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 110, child: Text(k, style: const TextStyle(color: AppColors.textMuted))),
            Expanded(child: Text(v, style: const TextStyle(fontFamily: 'monospace'))),
          ],
        ),
      );
}
