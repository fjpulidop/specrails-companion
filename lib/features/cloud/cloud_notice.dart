import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/connection_manager.dart';
import '../../data/mission_providers.dart' show cloudMissesProvider;
import '../../data/providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/splash_mark.dart';
import '../missions/status_pills.dart' show LiveDot;
import '../pairing/pairing_screen.dart';
import 'cloud_settings.dart' show CloudComputerScreen;
import 'cloud_words.dart';

/// Where the light of the link sits, when what is on screen comes from the
/// cloud: a cloud, crossed out while it cannot be reached, and with a point
/// while a computer is on a direct line. It says when it was last in step and,
/// touched, looks again.
class CloudLight extends ConsumerWidget {
  const CloudLight({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, apple = isApple(context);
    ref.watch(cloudProvider.select((view) => cloudAge(view.state)));
    final state = ref.read(cloudProvider).state;
    final words = '${context.tr('Cloud')}. ${cloudFreshness(context, state)}';
    final icon = state.offline ? (apple ? CupertinoIcons.cloud_bolt : Icons.cloud_off_outlined) : (apple ? CupertinoIcons.cloud : Icons.cloud_outlined);
    return Semantics(
      label: words,
      button: true,
      excludeSemantics: true,
      child: Tooltip(
        message: words,
        triggerMode: TooltipTriggerMode.longPress,
        child: GestureDetector(
          key: ValueKey(state.offline ? 'cloud-light-offline' : 'cloud-light'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            ref.read(cloudProvider.notifier).refresh();
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(words)));
          },
          child: SizedBox(
            width: 48,
            height: 48,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 21, color: state.offline ? c.warning : c.textMuted),
                if (liveComputers(state).isNotEmpty) Positioned(key: const ValueKey('cloud-light-live'), right: 7, bottom: 9, child: LiveDot(color: c.success)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How recent the copy is, in one line; it stands out only when the cloud is out of reach.
class CloudFreshness extends ConsumerWidget {
  final TextAlign align;
  const CloudFreshness({super.key, this.align = TextAlign.start});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(cloudProvider.select((view) => cloudAge(view.state)));
    final state = ref.read(cloudProvider).state;
    return Text(
      cloudFreshness(context, state),
      key: const ValueKey('cloud-freshness'),
      textAlign: align,
      style: TextStyle(fontSize: 13, color: state.offline ? context.colors.warning : context.colors.textMuted),
    );
  }
}

/// In place of what would write or act, where the phone only reads: why, and what to do instead.
class CloudReadingNote extends StatelessWidget {
  final String text;
  const CloudReadingNote({super.key, this.text = 'Through the cloud this phone only reads. To write or decide, use a computer or connect directly to it.'});

  @override
  Widget build(BuildContext context) => CloudNote(key: const ValueKey('cloud-reading-note'), icon: isApple(context) ? CupertinoIcons.eye : Icons.visibility_outlined, text: text);
}

/// A framed sentence, with what can be done about it under it.
class CloudNote extends StatelessWidget {
  final IconData icon;
  final String text;
  final List<Widget> actions;
  const CloudNote({super.key, required this.icon, required this.text, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: c.surfaceAlt, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.border, width: 0.5)),
      child: Column(
        // At the foot of a screen it takes only what it says.
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: c.textMuted),
              const SizedBox(width: 12),
              Expanded(child: AppText(text, style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted))),
            ],
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// What keeps the copy from being whole, and how to mend it. Nothing when it is whole.
class _CloudMissing extends ConsumerWidget {
  const _CloudMissing();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(cloudProvider.select((view) => (view.state.needsUpdate, [for (final one in view.state.toCompare) '${one.id} ${one.name}'].join('\n'))));
    final state = ref.read(cloudProvider).state;
    final notes = [
      if (state.needsUpdate)
        CloudNote(
          icon: Icons.system_update_alt,
          text: 'This page is out of date',
          actions: [TextButton(key: const ValueKey('cloud-reload'), onPressed: () => ref.read(cloudHostProvider)?.reload(), child: const AppText('Reload'))],
        ),
      if (ref.watch(cloudMissesProvider.select((misses) => misses.value ?? false)))
        CloudNote(
          key: const ValueKey('cloud-missing'),
          icon: Icons.hourglass_empty,
          text: 'Not everything is here yet. Keep Specrails open on your computers: they prepare what is missing for this phone.',
          actions: [
            // What a computer gives is only believed once its letters are checked here.
            for (final computer in state.toCompare)
              TextButton(
                key: ValueKey('cloud-compare-${computer.id}'),
                onPressed: () => pushScreen(context, (_) => CloudComputerScreen(id: computer.id)),
                child: Text('${context.tr('Compare the letters')} · ${computerName(context, computer)}', textAlign: TextAlign.center),
              ),
          ],
        ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final note in notes) Padding(padding: const EdgeInsets.only(top: 16), child: note)]);
  }
}

/// A whole screen the cloud keeps no copy of.
class CloudHasNot extends StatelessWidget {
  const CloudHasNot({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: const CloudReadingNote(text: 'The cloud does not keep this. See it on a computer, or connect this phone directly to it.'),
      ),
    ),
  );
}

/// The first screen of the app when it reads from the cloud and nothing can be
/// started from it: what can be done here, and how to get to the rest. As high
/// as it needs, for the screen that scrolls it.
class CloudHome extends ConsumerWidget {
  /// Opens the menu, where the projects are; null when it is already beside.
  final VoidCallback? onMenu;
  const CloudHome({super.key, this.onMenu});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, apple = isApple(context);
    final paired = ref.watch(desktopProvider);
    final empty = ref.watch(projectsProvider).asData?.value.isEmpty ?? false, asks = ref.watch(cloudOrdersProvider) != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          key: const ValueKey('cloud-home'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: SplashMark(width: 72, animate: false)),
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: AppText(
                empty ? 'Nothing in the cloud yet' : 'Reading from the cloud',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: apple ? -0.6 : 0, color: c.textPrimary),
              ),
            ),
            const SizedBox(height: 6),
            const CloudFreshness(align: TextAlign.center),
            const SizedBox(height: 16),
            AppText(
              empty
                  ? 'On one of your computers, put a project in a cloud profile, in Settings > Profiles. It will show up here.'
                  : asks
                  ? 'Your projects, their Specs and their missions are here, even with your computers off. From a Spec, a chain or a mission you can ask one of your computers to do something, if it accepts orders from this phone.'
                  : 'Your projects, their Specs and their missions are here, even with your computers off. To start or decide something, use a computer or connect this phone directly to it.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.4, color: c.textMuted),
            ),
            const _CloudMissing(),
            const SizedBox(height: 24),
            if (onMenu != null && !empty) ...[
              FilledButton(key: const ValueKey('cloud-home-menu'), onPressed: onMenu, child: const AppText('See your projects')),
              const SizedBox(height: 8),
            ],
            if (paired == null)
              OutlinedButton(
                key: const ValueKey('cloud-home-connect'),
                onPressed: () => pushScreen(context, (_) => const PairingScreen(canGoBack: true)),
                child: const AppText('Connect to Desktop'),
              )
            else
              OutlinedButton(
                key: const ValueKey('cloud-home-desktop'),
                onPressed: () => ref.read(sourceChoiceProvider.notifier).choose(DataSource.desktop),
                child: Text(context.trf('Use {computer}', {'computer': paired.hubName}), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
        ),
      ),
    );
  }
}

/// While the computer paired with does not answer, the cloud's copy is one tap
/// away. It is offered, never swapped in: the two may not show the same.
class CloudOffer extends ConsumerWidget {
  const CloudOffer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(demoModeProvider) || ref.watch(sourceProvider) != DataSource.desktop) return const SizedBox.shrink();
    if (!ref.watch(cloudProvider.select((view) => view.state.readable))) return const SizedBox.shrink();
    final manager = ref.watch(connectionManagerProvider);
    if (manager == null || (ref.watch(steadyLinkProvider).asData?.value ?? manager.currentLink) == LinkState.online) return const SizedBox.shrink();
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('cloud-offer'),
          onTap: () => ref.read(sourceChoiceProvider.notifier).choose(DataSource.cloud),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(isApple(context) ? CupertinoIcons.cloud : Icons.cloud_outlined, size: 22, color: c.textMuted),
                const SizedBox(width: 12),
                Expanded(child: AppText('Your computer does not answer. See the copy in the cloud', style: TextStyle(fontSize: 15, color: c.textPrimary))),
                Icon(isApple(context) ? CupertinoIcons.chevron_forward : Icons.chevron_right, size: 17, color: c.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
