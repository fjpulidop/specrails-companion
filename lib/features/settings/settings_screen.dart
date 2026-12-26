import '../../widgets/common.dart';
import '../../core/localization.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../widgets/adaptive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/build_info.dart';
import '../../core/theme.dart';
import '../../core/theme_preference.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/providers.dart';
import '../cloud/cloud_settings.dart';
import '../welcome/welcome_flow.dart';
import '../pairing/pairing_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = ref.watch(desktopProvider);
    final demo = ref.watch(demoModeProvider);
    final fromCloud = ref.watch(sourceProvider) == DataSource.cloud;
    final pairing = ref.watch(pairingOfferedProvider);
    final apple = isApple(context);
    final c = context.colors;
    // Under its name where both do not fit, as with very large letters.
    Widget info(String k, String v) => AppListTile(
      navigates: false,
      title: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [AppText(k), Text(v, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.textMuted, fontFeatures: const [FontFeature.tabularFigures()]))],
      ),
    );
    return Scaffold(
      appBar: AppNavBar(floating: true, title: AppText('Settings')),
      body: ReadableWidth(child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          AppListSection(
            header: context.tr('Appearance'),
            children: [
              const ListTile(title: AppText('Language'), trailing: LanguagePicker()),
              AppChoiceTile(
                title: context.tr('Theme'),
                width: 230,
                choice: AppSegmented<ThemeMode>(
                  key: const ValueKey('theme-mode'),
                  segments: {
                    ThemeMode.system: context.tr('System'),
                    ThemeMode.light: context.tr('Light'),
                    ThemeMode.dark: context.tr('Dark'),
                  },
                  value: ref.watch(themeModeProvider),
                  onChanged: (v) => ref.read(themeModeProvider.notifier).set(v),
                ),
              ),
            ],
          ),
          if (demo || desktop != null) AppListSection(
            header: context.tr('Specrails Desktop'),
            children: [
              info('Name', demo ? context.tr('Specrails Demo') : (desktop?.hubName ?? '—')),
              info('Instance', demo ? '—' : _short(desktop?.hubInstanceId)),
              info('Device id', demo ? '—' : _short(desktop?.deviceId)),
            ],
          ),
          if (!demo)
            AppListSection(
              header: context.tr('Paired Desktops'),
              children: [
                ...?ref.watch(pairedDesktopsProvider).value?.map((d) {
                  final current = d.hubInstanceId == desktop?.hubInstanceId;
                  final active = current && !fromCloud;
                  return AppListTile(
                    key: ValueKey('paired-${d.hubInstanceId}'),
                    navigates: false,
                    leading: Icon(
                      active ? (apple ? CupertinoIcons.checkmark_circle_fill : Icons.radio_button_checked) : (apple ? CupertinoIcons.circle : Icons.radio_button_off),
                      color: active ? c.primary : c.textMuted,
                    ),
                    title: Text(d.hubName),
                    subtitle: AppText(active ? 'In use' : 'Tap to switch to it'),
                    onTap: active
                        ? null
                        : () async {
                            ref.read(sourceChoiceProvider.notifier).choose(null);
                            await ref.read(desktopProvider.notifier).switchTo(d);
                            // Coming from the cloud, the change of source closes this already.
                            if (context.mounted && !fromCloud) Navigator.of(context).popUntil((r) => r.isFirst);
                          },
                    trailing: current
                        ? null
                        : IconButton(
                            tooltip: context.tr('Forget this Desktop'),
                            icon: Icon(apple ? CupertinoIcons.trash : Icons.delete_outline, color: c.danger),
                            onPressed: () => ref.read(desktopProvider.notifier).forget(d),
                          ),
                  );
                }),
                if (pairing) AppListTile(
                  key: const ValueKey('pair-another'),
                  leading: Icon(apple ? CupertinoIcons.qrcode_viewfinder : Icons.add_link, color: c.primary),
                  title: AppText(desktop == null ? 'Connect to Desktop' : 'Pair another Desktop', style: TextStyle(color: c.primary)),
                  onTap: () => pushScreen(context, (_) => const PairingScreen(canGoBack: true)),
                ),
              ],
            ),
          if (!demo && ref.watch(cloudOfferedProvider)) const CloudSettingsSection(),
          if (demo || (desktop != null && pairing)) AppListSection(
            footer: context.tr('iOS pauses local connections in the background. Keep the app open to get live updates and alerts.'),
            children: [
              AppListTile(
                navigates: false,
                leading: Icon(demo ? (apple ? CupertinoIcons.square_arrow_left : Icons.logout) : (apple ? CupertinoIcons.link : Icons.link_off), color: demo ? c.warning : c.danger),
                title: AppText(demo ? 'Exit demo mode' : 'Unpair this device', style: TextStyle(color: demo ? c.warning : c.danger)),
                onTap: demo
                    ? () {
                        ref.read(demoModeProvider.notifier).set(false);
                        Navigator.of(context).popUntil((r) => r.isFirst);
                      }
                    : () => _unpair(context, ref),
              ),
            ],
          ),
          AppListSection(
            header: context.tr('About'),
            children: [
              AppListTile(
                leading: Icon(apple ? CupertinoIcons.hand_raised : Icons.privacy_tip_outlined, color: c.textMuted),
                title: const AppText('Privacy Policy'),
                onTap: () => pushScreen(context, (_) => const PrivacyPolicyScreen()),
              ),
              AppListTile(
                key: const ValueKey('licenses'),
                leading: Icon(apple ? CupertinoIcons.doc_text : Icons.description_outlined, color: c.textMuted),
                title: const AppText('Licenses'),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Specrails Companion',
                  applicationVersion: BuildInfo.label,
                  applicationLegalese: '© 2026 Javier Pulido · FSL-1.1-MIT',
                ),
              ),
              if (BuildInfo.label.isNotEmpty)
                AppListTile(
                  key: const ValueKey('version'),
                  navigates: false,
                  leading: Icon(apple ? CupertinoIcons.info : Icons.info_outline, color: c.textMuted),
                  title: const AppText('Version'),
                  subtitle: Text(BuildInfo.label),
                ),
            ],
          ),
        ],
      )),
    );
  }

  /// Unpair, after the system's own confirmation (destructive action sheet on iOS).
  Future<void> _unpair(BuildContext context, WidgetRef ref) async {
    bool? ok;
    if (isApple(context)) {
      ok = await showCupertinoModalPopup<bool>(
        context: context,
        builder: (ctx) => CupertinoActionSheet(
          title: AppText('Unpair?'),
          message: AppText('This device will forget Specrails Desktop. You can pair again with a new QR.'),
          actions: [
            CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: AppText('Unpair')),
          ],
          cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, false), child: AppText('Cancel')),
        ),
      );
    } else {
      ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const AppText('Unpair?'),
          content: const AppText('This device will forget Specrails Desktop. You can pair again with a new QR.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const AppText('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: AppText('Unpair', style: TextStyle(color: context.colors.danger))),
          ],
        ),
      );
    }
    if (ok == true) {
      await ref.read(desktopProvider.notifier).unpair();
      // Signed in to the cloud, its projects come next and that closes this already.
      if (context.mounted && ref.read(sourceProvider) == DataSource.desktop) Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  static String _short(String? v) {
    if (v == null || v.isEmpty) return '—';
    if (v.length < 16) return v;
    return '${v.substring(0, 8)}…${v.substring(v.length - 8)}';
  }

}
