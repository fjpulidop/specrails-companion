import '../../widgets/common.dart';
import '../../core/localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../core/theme_preference.dart';
import '../../data/providers.dart';
import '../welcome/welcome_flow.dart';
import '../pairing/pairing_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = ref.watch(desktopProvider);
    final demo = ref.watch(demoModeProvider);
    return Scaffold(
      appBar: AppBar(title: const AppText('Settings')),
      body: ReadableWidth(child: ListView(
        children: [
          _section(context, 'Language'),
          const ListTile(title: AppText('Language'), trailing: LanguagePicker()),
          _section(context, 'Appearance'),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto), label: AppText('System')),
              ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined), label: AppText('Light')),
              ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), label: AppText('Dark')),
            ], selected: {ref.watch(themeModeProvider)},
            onSelectionChanged: (value) => ref.read(themeModeProvider.notifier).set(value.first),
          )),
          _section(context, 'Specrails Desktop'),
          _row(context, 'Name', demo ? context.tr('Specrails Demo') : (desktop?.hubName ?? '—')),
          _row(context, 'Instance', demo ? '—' : _short(desktop?.hubInstanceId)),
          _row(context, 'Device id', demo ? '—' : _short(desktop?.deviceId)),
          if (!demo) ...[
            _section(context, 'Paired Desktops'),
            ...?ref.watch(pairedDesktopsProvider).value?.map((d) {
              final active = d.hubInstanceId == desktop?.hubInstanceId;
              return ListTile(
                key: ValueKey('paired-${d.hubInstanceId}'),
                leading: Icon(active ? Icons.radio_button_checked : Icons.radio_button_off, color: active ? context.colors.primary : context.colors.textMuted),
                title: Text(d.hubName),
                subtitle: AppText(active ? 'In use' : 'Tap to switch to it'),
                onTap: active
                    ? null
                    : () async {
                        await ref.read(desktopProvider.notifier).switchTo(d);
                        if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                      },
                trailing: active
                    ? null
                    : IconButton(
                        tooltip: context.tr('Forget this Desktop'),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => ref.read(desktopProvider.notifier).forget(d),
                      ),
              );
            }),
            ListTile(
              key: const ValueKey('pair-another'),
              leading: const Icon(Icons.add_link),
              title: const AppText('Pair another Desktop'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PairingScreen(canGoBack: true))),
            ),
          ],
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: demo
                ? OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: context.colors.warning, side: BorderSide(color: context.colors.warning)),
                    icon: const Icon(Icons.logout),
                    label: const AppText('Exit demo mode'),
                    onPressed: () {
                      ref.read(demoModeProvider.notifier).set(false);
                      Navigator.of(context).popUntil((r) => r.isFirst);
                    },
                  )
                : OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: context.colors.danger, side: BorderSide(color: context.colors.danger)),
                    icon: const Icon(Icons.link_off),
                    label: const AppText('Unpair this device'),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: context.colors.surface,
                          title: const AppText('Unpair?'),
                          content: const AppText('This device will forget Specrails Desktop. You can pair again with a new QR.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const AppText('Cancel')),
                            FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: context.colors.danger),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const AppText('Unpair'),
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
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: AppText(
              'iOS pauses local connections in the background. Keep the app open to get live updates and alerts.',
              style: TextStyle(color: context.colors.textMuted, fontSize: 12),
            ),
          ),
          _section(context, 'About'),
          ListTile(
            leading: Icon(Icons.privacy_tip_outlined, color: context.colors.textMuted),
            title: const AppText('Privacy Policy'),
            trailing: Icon(Icons.chevron_right, color: context.colors.textMuted),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PrivacyPolicyScreen()),
            ),
          ),
        ],
      )),
    );
  }

  static String _short(String? v) {
    if (v == null || v.isEmpty) return '—';
    if (v.length < 16) return v;
    return '${v.substring(0, 8)}…${v.substring(v.length - 8)}';
  }

  static Widget _section(BuildContext context, String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(context.tr(t).toUpperCase(), style: TextStyle(color: context.colors.textMuted, fontSize: 12, letterSpacing: 1)),
      );

  static Widget _row(BuildContext context, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 110, child: AppText(k, style: TextStyle(color: context.colors.textMuted))),
            Expanded(child: Text(v, style: const TextStyle(fontFamily: 'monospace'))),
          ],
        ),
      );
}
