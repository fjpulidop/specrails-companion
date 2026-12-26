import 'dart:async';
import 'dart:convert' show jsonEncode;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_door.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../inbox/inbox_format.dart' show inboxAge;
import 'cloud_letters.dart';
import 'cloud_notices.dart';
import 'cloud_sign_out.dart';
import 'cloud_words.dart';
import 'order_status.dart' show OrdersScreen;

/// The cloud in the settings: whose account it is, whether the app reads from
/// it now, the computers of the account and signing out.
class CloudSettingsSection extends ConsumerWidget {
  const CloudSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, apple = isApple(context);
    ref.watch(cloudProvider.select((view) => _said(view.state)));
    final state = ref.read(cloudProvider).state;
    final paired = ref.watch(desktopProvider) != null, shown = ref.watch(sourceProvider) == DataSource.cloud;
    // A computer that is still to compare them sends the person here for its letters.
    final spells = ref.read(cloudProvider.notifier).spellsAgain;
    // Changing the source closes what is open; already there, the step that is missing is under this screen.
    void show() {
      if (shown) return Navigator.of(context).popUntil((route) => route.isFirst);
      ref.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    }

    if (!state.signedIn) {
      return AppListSection(
        header: context.tr('Cloud'),
        footer: context.tr('Read your projects from the cloud, with no computer at hand'),
        children: [
          AppListTile(
            key: const ValueKey('settings-cloud-sign-in'),
            leading: Icon(apple ? CupertinoIcons.cloud : Icons.cloud_outlined, color: c.primary),
            title: AppText('Sign in with GitHub', style: TextStyle(color: c.primary)),
            onTap: show,
          ),
        ],
      );
    }
    return AppListSection(
      header: context.tr('Cloud'),
      footer: context.tr('Signing out erases from this phone everything that came from the cloud. Your projects stay on your computers and in the cloud.'),
      children: [
        AppListTile(
          key: const ValueKey('settings-cloud-account'),
          navigates: false,
          leading: Icon(state.offline ? (apple ? CupertinoIcons.cloud_bolt : Icons.cloud_off_outlined) : (apple ? CupertinoIcons.cloud : Icons.cloud_outlined), color: state.offline ? c.warning : c.textMuted),
          title: Text(state.account ?? context.tr('Your account'), maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(state.readable ? cloudFreshness(context, state) : context.tr('This phone cannot read your projects yet')),
        ),
        if (state.needsUpdate)
          AppListTile(
            key: const ValueKey('settings-cloud-reload'),
            navigates: false,
            leading: Icon(Icons.system_update_alt, color: c.warning),
            title: AppText('This page is out of date'),
            subtitle: AppText('Reload'),
            onTap: () => ref.read(cloudHostProvider)?.reload(),
          ),
        // A computer paired with comes first; the cloud's copy is the other thing to look at.
        if (paired || !state.readable)
          AppListTile(
            key: const ValueKey('settings-cloud-use'),
            navigates: false,
            leading: Icon(
              shown ? (apple ? CupertinoIcons.checkmark_circle_fill : Icons.radio_button_checked) : (apple ? CupertinoIcons.circle : Icons.radio_button_off),
              color: shown ? c.primary : c.textMuted,
            ),
            title: AppText(state.readable ? 'Read from the cloud' : 'Finish signing in'),
            subtitle: state.readable ? AppText(shown ? 'In use' : 'Tap to switch to it') : null,
            onTap: shown && state.readable ? null : show,
          ),
        for (final computer in state.computers)
          AppListTile(
            key: ValueKey('settings-cloud-computer-${computer.id}'),
            navigates: computer.letters != null || spells,
            leading: Icon(apple ? CupertinoIcons.desktopcomputer : Icons.computer, color: c.textMuted),
            title: Text(computerName(context, computer), maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(_about(context, computer)),
            onTap: computer.letters != null || spells ? () => pushScreen(context, (_) => CloudComputerScreen(id: computer.id)) : null,
          ),
        if (ref.watch(cloudOrdersProvider) != null)
          AppListTile(
            key: const ValueKey('settings-cloud-orders'),
            leading: Icon(apple ? CupertinoIcons.list_bullet : Icons.list_alt_outlined, color: c.textMuted),
            title: AppText('What you asked for'),
            subtitle: AppText('What your computers were asked from this phone, and how it went'),
            onTap: () => pushScreen(context, (_) => const OrdersScreen()),
          ),
        if (state.notices case final notices?)
          AppListTile(
            key: const ValueKey('settings-cloud-notices'),
            leading: Icon(apple ? CupertinoIcons.bell : Icons.notifications_outlined, color: notices.on && notices.problem == 'permission' ? c.warning : c.textMuted),
            title: AppText('Notices'),
            subtitle: AppText(!notices.on ? 'Off|notices' : notices.problem == 'permission' ? 'They need your permission again' : 'On|notices'),
            onTap: () => pushScreen(context, (_) => const CloudNoticesScreen()),
          ),
        AppListTile(
          key: const ValueKey('settings-cloud-sign-out'),
          navigates: false,
          leading: Icon(apple ? CupertinoIcons.square_arrow_left : Icons.logout, color: c.danger),
          title: AppText('Sign out', style: TextStyle(color: c.danger)),
          onTap: () => confirmCloudSignOut(context, ref),
        ),
      ],
    );
  }

  /// What is said here of [state]: each look at the cloud brings another one, and most of them say the same.
  static String _said(CloudState state) => jsonEncode([
    [state.signedIn, state.account, state.readable, state.needsUpdate, '${cloudAge(state)}', state.notices?.on, state.notices?.problem],
    for (final one in state.computers) [one.id, one.name, one.platform, one.letters, one.compared, minutesSince(one.lastSeen)],
  ]);

  static String _about(BuildContext context, CloudComputer computer) => [
    ?switch (computer.platform) {
      'darwin' => 'macOS',
      'win32' => 'Windows',
      'linux' => 'Linux',
      _ => null,
    },
    if (computer.lastSeen != null) context.trf('Seen {when}', {'when': inboxAge(context, computer.lastSeen!)}),
    if (computer.compared) context.tr('Letters checked') else if (computer.letters != null) context.tr('Compare the letters'),
  ].join(' · ');
}

/// The letters of one computer, compared after this phone is in, or read again
/// because they are still to be compared on that computer.
class CloudComputerScreen extends ConsumerStatefulWidget {
  final String id;
  const CloudComputerScreen({super.key, required this.id});

  @override
  ConsumerState<CloudComputerScreen> createState() => _CloudComputerScreenState();
}

class _CloudComputerScreenState extends ConsumerState<CloudComputerScreen> {
  /// It had been compared, and its letters are being spelled, which takes a while, or are here.
  bool _spelling = false;
  CloudComputer? _again;

  CloudComputer? _known(CloudView view) => view.state.computers.where((c) => c.id == widget.id).firstOrNull;

  @override
  void initState() {
    super.initState();
    final computer = _known(ref.read(cloudProvider));
    if (computer != null && computer.letters == null) unawaited(_spell(computer));
  }

  Future<void> _spell(CloudComputer computer) async {
    _spelling = true;
    final again = await ref.read(cloudProvider.notifier).spelled(computer);
    if (!mounted) return;
    setState(() {
      _spelling = false;
      _again = again;
    });
  }

  @override
  Widget build(BuildContext context) {
    final known = ref.watch(cloudProvider.select(_known)), computer = known == null || known.letters != null ? known : _again ?? known;
    return Scaffold(
      appBar: AppNavBar(floating: true, title: Text(computer == null ? context.tr('Compare the letters') : computerName(context, computer))),
      body: ReadableWidth(
        maxWidth: 440,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (computer != null && _spelling)
              const Padding(key: ValueKey('cloud-computer-spelling'), padding: EdgeInsets.symmetric(vertical: 80), child: Center(child: CircularProgressIndicator.adaptive()))
            else if (computer == null || computer.letters == null)
              EmptyState(
                key: const ValueKey('cloud-computer-done'),
                icon: computer == null ? Icons.computer : Icons.task_alt,
                message: computer == null ? 'That computer is no longer there. Look for it again in a moment.' : 'Letters checked',
              )
            else
              CloudCompare(computers: [computer], onSame: () => setState(() => _again = null)),
          ],
        ),
      ),
    );
  }
}
