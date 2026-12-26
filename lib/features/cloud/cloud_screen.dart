import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/cloud_address.dart';
import '../../core/device.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_door.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/splash_mark.dart';
import '../pairing/pairing_screen.dart';
import 'cloud_letters.dart';
import 'cloud_sign_out.dart';
import 'cloud_words.dart';

/// The way into the cloud: from signing in until the projects can be read.
class CloudScreen extends ConsumerWidget {
  const CloudScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(cloudProvider), state = view.state;
    final paired = ref.watch(desktopProvider) != null;
    // Signed in and with nothing else to show, there is nowhere to go back to: a computer or signing out are the ways.
    final leaves = paired || !state.signedIn;
    return Scaffold(
      body: SplashBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 56,
                child: Row(
                  children: [
                    if (leaves)
                      IconButton(
                        key: const ValueKey('cloud-back'),
                        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                        icon: Icon(isApple(context) ? CupertinoIcons.chevron_back : Icons.arrow_back),
                        onPressed: () {
                          ref.read(cloudProvider.notifier).putAway();
                          ref.read(sourceChoiceProvider.notifier).choose(null);
                        },
                      ),
                    const Spacer(),
                    const LanguagePicker(),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: _step(context, ref, view)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _step(BuildContext context, WidgetRef ref, CloudView view) {
    final state = view.state;
    switch (ref.watch(cloudPlaceProvider)) {
      case CloudPlace.webOnly:
        return const _Step(
          id: 'web-only',
          icon: Icons.public,
          title: 'For now, the cloud is in the web app',
          body: 'This app does not sign in to the cloud yet. Open this address in the browser of your phone:',
          children: [_Address()],
        );
      case CloudPlace.elsewhere:
        return _Step(
          id: 'elsewhere',
          icon: Icons.open_in_browser,
          title: 'Signing in has its own address',
          body: 'It is this same app, on the only page where your cloud account works. If you want it on your Home Screen, add it from there.',
          children: [
            const _Address(),
            const SizedBox(height: 16),
            FilledButton(key: const ValueKey('cloud-open-address'), onPressed: () => openExternal(cloudAppAddress), child: const AppText('Open it')),
          ],
        );
      case CloudPlace.installFirst:
        return _Step(
          id: 'install-first',
          icon: CupertinoIcons.square_arrow_up,
          title: 'First, add the app to your Home Screen',
          body: isSignInAnswer(ref.watch(cloudAnswerProvider))
              ? 'The sign-in came back to the browser instead of the app. Open Specrails from your Home Screen and sign in there.'
              : 'On an iPhone or iPad, a browser tab forgets what it keeps after a week without a visit. The app on your Home Screen does not.',
          children: const [
            _Point('1', 'Tap Share in the bar of the browser.'),
            _Point('2', 'Choose “Add to Home Screen”.'),
            _Point('3', 'Open Specrails from your Home Screen and sign in there.'),
          ],
        );
      case CloudPlace.here:
        break;
    }
    if (view.busy) {
      return const _Step(id: 'busy', title: 'Signing in…', body: 'One moment.', children: [_Working()]);
    }
    if (!state.signedIn) return _signIn(context, ref, view);
    final out = <Widget>[
      const SizedBox(height: 28),
      // In again, from another tab: that the cloud was not told of the last time is over.
      if (cloudErrorText(context, problem: view.problem == 'not_told' ? null : view.problem) case final trouble?) _Trouble(trouble),
      if (state.account != null)
        Text(
          context.trf('Signed in as {name}', {'name': state.account!}),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: context.colors.textMuted),
        ),
      if (ref.watch(desktopProvider) == null)
        TextButton(key: const ValueKey('cloud-connect'), onPressed: () => pushScreen(context, (_) => const PairingScreen(canGoBack: true)), child: const AppText('Connect to Desktop')),
      TextButton(key: const ValueKey('cloud-sign-out'), onPressed: () => confirmCloudSignOut(context, ref), child: const AppText('Sign out')),
    ];
    if (state.needsUpdate) {
      return _Step(
        id: 'update',
        icon: Icons.system_update_alt,
        title: 'This page is out of date',
        body: 'Your projects were written by a newer Specrails. Reload the page to bring it up to date.',
        children: [
          const _Reload(),
          ...out,
        ],
      );
    }
    // Letters already on screen go on being compared: only the answer needs a connection.
    if (state.offline && (state.session == 'in' || state.toCompare.isEmpty)) {
      return _Step(
        id: 'offline',
        icon: isApple(context) ? CupertinoIcons.cloud_bolt : Icons.cloud_off_outlined,
        title: 'No connection',
        body: 'This phone cannot reach the cloud. This page goes on by itself as soon as it can.',
        children: [
          OutlinedButton(key: const ValueKey('cloud-try-again'), onPressed: () => ref.read(cloudProvider.notifier).refresh(), child: const AppText('Try again')),
          ...out,
        ],
      );
    }
    if (state.session == 'waiting') return _waiting(context, state, out);
    return _preparing(context, state, out);
  }

  Widget _signIn(BuildContext context, WidgetRef ref, CloudView view) {
    final trouble = cloudErrorText(context, error: view.error, problem: view.problem);
    return _Step(
      id: 'sign-in',
      icon: isApple(context) ? CupertinoIcons.cloud : Icons.cloud_outlined,
      title: 'Your projects, with no computer at hand',
      body: 'Sign in with the account your computers use in Settings > Profiles, and read your projects, their Specs and their missions from here.',
      children: [
        const _Point('lock', 'The cloud keeps them encrypted. Only your computers and the phones you let in can read them.'),
        const _Point('phone', 'Whoever has this phone unlocked can read them too, and ask things of the computers that accept orders from it. If you lose it, remove it on one of your computers, in Settings > Profiles, and on each one it is paired with, in Settings > Mobile.'),
        const SizedBox(height: 16),
        if (trouble != null) _Trouble(trouble),
        // An app on the Home Screen has no button of the browser to load the page again.
        if (view.problem == 'not_opened')
          const _Reload()
        else
          FilledButton(
            key: const ValueKey('cloud-sign-in'),
            onPressed: () => ref.read(cloudProvider.notifier).signIn(),
            child: const AppText('Sign in with GitHub'),
          ),
        const SizedBox(height: 4),
        TextButton(
          key: const ValueKey('cloud-privacy'),
          onPressed: () => openExternal(cloudPrivacyNotice),
          child: AppText('Privacy policy', style: TextStyle(fontSize: 13, color: context.colors.textMuted)),
        ),
      ],
    );
  }

  Widget _waiting(BuildContext context, CloudState state, List<Widget> out) {
    final confirmed = state.approvers.where((computer) => computer.compared).firstOrNull;
    if (confirmed != null) {
      return _Step(
        id: 'accept',
        icon: Icons.task_alt,
        title: 'Now let it in from the computer',
        body: context.trf('Checked here. On {computer}, say that the letters are the same and let this phone in. This page goes on by itself.', {'computer': computerName(context, confirmed)}),
        literal: true,
        children: [const _Working(), ...out],
      );
    }
    final compare = state.toCompare;
    if (compare.isEmpty) {
      return _Step(
        id: 'no-computer',
        icon: Icons.computer,
        title: 'A computer has to let this phone in',
        body: 'Open Specrails on a computer, in Settings > Profiles, signed in with this same account. The letters to compare will show here.',
        children: [const _Working(), ...out],
      );
    }
    return _Step(
      id: 'compare',
      title: 'Compare the letters',
      body: 'They prove that this phone and your computer are talking to each other, with nobody in between.',
      children: [CloudCompare(computers: compare), ...out],
    );
  }

  Widget _preparing(BuildContext context, CloudState state, List<Widget> out) {
    if (state.reading == 'first') {
      return _Step(id: 'first', title: 'Getting your projects', body: 'The first time takes a little longer.', children: [const _Working(), ...out]);
    }
    // The cloud has not said yet what there is, or all of it is here and this screen is on its way out: no computer has to prepare anything.
    if (state.reading == 'nothing' || state.reading == 'ready') {
      return _Step(id: 'opening', title: 'Getting your projects', body: 'One moment.', children: [const _Working(), ...out]);
    }
    final compare = state.toCompare;
    return _Step(
      id: 'preparing',
      title: 'Almost there',
      body: 'This phone is in. One of your computers is preparing the projects for it: keep Specrails open there.',
      children: [
        const _Working(),
        // A key is only believed from a computer the person checked on this phone.
        if (compare.isNotEmpty) ...[const SizedBox(height: 24), CloudCompare(computers: compare)],
        ...out,
      ],
    );
  }
}

/// One step of the way in: what happens, in a sentence, and what to do.
class _Step extends StatelessWidget {
  final String id, title, body;
  final IconData? icon;
  final List<Widget> children;

  /// [body] is already in the person's language (it carries a name).
  final bool literal;
  const _Step({required this.id, required this.title, required this.body, this.icon, this.children = const [], this.literal = false});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      key: ValueKey('cloud-step-$id'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (icon != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: Icon(icon, size: 44, color: c.textMuted)),
        Semantics(
          header: true,
          child: Text(context.tr(title), textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: isApple(context) ? -0.5 : 0, color: c.textPrimary)),
        ),
        const SizedBox(height: 10),
        Text(literal ? body : context.tr(body), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.4, color: c.textMuted)),
        const SizedBox(height: 20),
        ...children,
      ],
    );
  }
}

/// The address, written so that it can be read and copied by hand.
class _Address extends StatelessWidget {
  const _Address();
  @override
  Widget build(BuildContext context) => SelectableText(
    Uri.parse(cloudAppAddress).host,
    key: const ValueKey('cloud-address'),
    textAlign: TextAlign.center,
    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: context.colors.textPrimary),
  );
}

/// A line of the explanation, with its number or its sign.
class _Point extends StatelessWidget {
  final String mark, text;
  const _Point(this.mark, this.text);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sign = switch (mark) {
      'lock' => Icon(isApple(context) ? CupertinoIcons.lock : Icons.lock_outline, size: 20, color: c.textMuted),
      'phone' => Icon(isApple(context) ? CupertinoIcons.device_phone_portrait : Icons.phone_iphone, size: 20, color: c.textMuted),
      _ => Text(mark, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.textMuted)),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 32, child: Align(alignment: Alignment.topLeft, child: sign)),
          Expanded(child: Text(context.tr(text), style: TextStyle(fontSize: 15, height: 1.4, color: c.textPrimary))),
        ],
      ),
    );
  }
}

class _Trouble extends StatelessWidget {
  final String text;
  const _Trouble(this.text);
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text, key: const ValueKey('cloud-trouble'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.4, color: context.colors.danger)),
    ),
  );
}

class _Reload extends ConsumerWidget {
  const _Reload();
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      FilledButton(key: const ValueKey('cloud-reload'), onPressed: () => ref.read(cloudHostProvider)?.reload(), child: const AppText('Reload'));
}

class _Working extends StatelessWidget {
  const _Working();
  @override
  Widget build(BuildContext context) => const Center(child: Padding(padding: EdgeInsets.symmetric(vertical: 8), child: CircularProgressIndicator.adaptive()));
}
