import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/build_info.dart';
import '../../core/cloud_address.dart';
import '../../core/device.dart';
import '../../core/localization.dart';
import '../../core/platform.dart';
import '../../core/translations.dart';
import '../connection_manager.dart';
import '../providers.dart';
import 'cloud_door.dart';
import 'cloud_host_stub.dart' if (dart.library.js_interop) 'cloud_host_web.dart';
import 'cloud_transport.dart';

export 'cloud_host_stub.dart' if (dart.library.js_interop) 'cloud_host_web.dart' show takeCloudAnswer;

/// Where the screens read from. The two are never mixed: a computer reached
/// directly and the copy of the cloud are shown as two things, because nothing
/// proves here that both are the same computer.
enum DataSource { desktop, cloud }

/// The page around the app; null where there is none (native apps, tests).
final cloudHostProvider = Provider<CloudHost?>((ref) => cloudHost());

/// Whether signing in to the cloud is offered at all (see [BuildInfo.hasCloud]).
final cloudOfferedProvider = Provider<bool>((ref) => BuildInfo.hasCloud);

/// What this page may do with the cloud.
final cloudPlaceProvider = Provider<CloudPlace>((ref) {
  final host = ref.watch(cloudHostProvider);
  return cloudPlaceOf(host == null ? null : cloudPageOf(host.page), web: host != null, platform: appPlatform, installed: isInstalledWebApp);
});

/// What the page was opened with, when it comes back from signing in (`main`).
final cloudAnswerProvider = Provider<String>((ref) => '');

/// The link to the cloud's copy. No cache: what the script opened is kept in
/// memory only, so nothing readable is left in the browser's storage.
final cloudSessionProvider = Provider<ConnectionManager>((ref) {
  final session = ConnectionManager();
  ref.onDispose(session.dispose);
  return session;
});

/// The cloud as the screens see it.
class CloudView {
  final CloudState state;

  /// A sign-in is on its way: the page is leaving for it, or its answer is being checked.
  final bool busy;

  /// What did not work: `failed`, `no_script` (the page came without the
  /// cloud's script) or `not_signed_out`.
  final String? problem;
  const CloudView({this.state = CloudState.out, this.busy = false, this.problem});

  CloudView copyWith({CloudState? state, bool? busy, String? Function()? problem}) =>
      CloudView(state: state ?? this.state, busy: busy ?? this.busy, problem: problem == null ? this.problem : problem());
}

class CloudController extends Notifier<CloudView> {
  CloudDoor? _door;
  CloudTransport? _transport;

  @override
  CloudView build() {
    ref.onDispose(() => _door?.close());
    return const CloudView();
  }

  /// Opens the cloud where it may be opened. [answer]: what the address
  /// brought, already out of the history. Ends when the page's copy is at
  /// hand; the network is not waited for.
  Future<void> start([String answer = '']) async {
    if (answer.isNotEmpty) ref.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    if (ref.read(cloudPlaceProvider) != CloudPlace.here) return;
    final door = await _open();
    if (door == null || answer.isEmpty) return;
    state = state.copyWith(busy: true);
    unawaited(_finish(door, answer));
  }

  Future<CloudDoor?> _open() async {
    if (_door != null) return _door;
    final host = ref.read(cloudHostProvider)!;
    final page = cloudPageOf(host.page)!, language = ref.read(languageProvider), phone = cloudPhone(tablet: isTabletScreen());
    if (!host.ready) {
      state = state.copyWith(problem: () => 'no_script');
      return null;
    }
    try {
      final door = await host.open(
        CloudDoorOptions(
          server: page.server,
          redirectUri: page.address,
          phone: (name: translations[language]?[phone.name] ?? phone.name, platform: phone.platform),
          language: language,
          onState: _heard,
          onFrame: (frame) => _transport?.receive(frame),
        ),
      );
      if (!ref.mounted) {
        door.close();
        return null;
      }
      _door = door;
      _heard(door.state);
      return door;
    } catch (_) {
      if (ref.mounted) state = state.copyWith(problem: () => 'failed');
      return null;
    }
  }

  Future<void> _finish(CloudDoor door, String answer) async {
    var outcome = 'failed';
    try {
      outcome = await door.finishSignIn(answer);
    } catch (_) {/* told below */}
    if (!ref.mounted) return;
    _heard(door.state);
    state = state.copyWith(busy: false, problem: () => outcome == 'failed' && state.state.error == null ? 'failed' : null);
  }

  void _heard(CloudState next) {
    if (!ref.mounted) return;
    final before = state.state;
    final shown = _sourceOf(demo: ref.read(demoModeProvider), choice: ref.read(sourceChoiceProvider), paired: ref.read(desktopProvider) != null, signedIn: before.signedIn) == DataSource.cloud;
    state = state.copyWith(state: next);
    if (next.readable) {
      _transport ??= _connect();
    } else {
      _disconnect();
    }
    // Signed out from somewhere else: said on screen, not only by projects that are gone.
    if (shown && before.signedIn && !next.signedIn && next.error != null) ref.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
  }

  CloudTransport _connect() {
    final transport = CloudTransport((frame) => _door?.send(frame), () => state.state.syncedAt);
    _transport = transport;
    ref.read(cloudSessionProvider).adopt(transport);
    return transport;
  }

  /// What was read goes with the session: a new one starts with nothing.
  void _disconnect() {
    if (_transport == null) return;
    _transport = null;
    ref.read(cloudSessionProvider).reset();
    ref.invalidate(cloudSessionProvider);
  }

  /// Takes the person to sign in. The page goes away, so this only ends well by not ending.
  Future<void> signIn() async {
    if (state.busy || ref.read(cloudPlaceProvider) != CloudPlace.here) return;
    state = state.copyWith(busy: true, problem: () => null);
    final door = await _open();
    if (door == null || !ref.mounted) {
      if (ref.mounted) state = state.copyWith(busy: false);
      return;
    }
    try {
      final host = ref.read(cloudHostProvider)!;
      final address = await door.beginSignIn();
      if (!isPageOfCloud(address, cloudPageOf(host.page)!.server)) throw StateError('not an address of the cloud');
      host.go(address);
    } catch (_) {
      if (ref.mounted) state = state.copyWith(busy: false, problem: () => 'failed');
    }
  }

  /// The person read the same letters on [computer].
  Future<String> confirm(CloudComputer computer) async {
    try {
      return await _door?.confirm(computer.id, computer.letters ?? '') ?? 'not_found';
    } catch (_) {
      return 'not_found';
    }
  }

  /// One look now: the app came back, the network did, or the person asked.
  Future<void> refresh() async {
    // Back from the sign-in page without having signed in.
    if (state.busy && !state.state.signedIn) state = state.copyWith(busy: false);
    try {
      await _door?.refresh();
    } catch (_) {/* the state says it is out of reach */}
  }

  /// Signs out and wipes what the page kept. True when it is certain that nothing is left.
  Future<bool> signOut() async {
    final door = _door;
    if (door == null) return true;
    var wiped = true;
    try {
      await door.signOut();
    } catch (_) {
      wiped = false;
    }
    if (!ref.mounted) return wiped;
    _disconnect();
    _heard(door.state);
    wiped = wiped && !state.state.signedIn;
    state = state.copyWith(problem: () => wiped ? null : 'not_signed_out');
    if (wiped) ref.read(sourceChoiceProvider.notifier).choose(null);
    return wiped;
  }
}

final cloudProvider = NotifierProvider<CloudController, CloudView>(CloudController.new);

/// What the person picked, for as long as the app is open; null: the computer
/// paired with, when there is one.
class SourceChoice extends Notifier<DataSource?> {
  @override
  DataSource? build() => null;
  void choose(DataSource? source) => state = source;
}

final sourceChoiceProvider = NotifierProvider<SourceChoice, DataSource?>(SourceChoice.new);

/// Where the screens read from. A direct link shows more and does more, so it
/// comes first whenever there is one.
DataSource _sourceOf({required bool demo, required DataSource? choice, required bool paired, required bool signedIn}) => switch (choice) {
  _ when demo => DataSource.desktop,
  DataSource.cloud => DataSource.cloud,
  _ => !paired && signedIn ? DataSource.cloud : DataSource.desktop,
};

/// Where the screens read from now.
final sourceProvider = Provider<DataSource>(
  (ref) => _sourceOf(
    demo: ref.watch(demoModeProvider),
    choice: ref.watch(sourceChoiceProvider),
    paired: ref.watch(desktopProvider.select((desktop) => desktop != null)),
    signedIn: ref.watch(cloudProvider.select((view) => view.state.signedIn)),
  ),
);

/// The link of the source in use, or null when there is nothing to read from.
ConnectionManager? watchSession(Ref ref) {
  if (ref.watch(sourceProvider) == DataSource.cloud) {
    // Signed out, removed or not let in yet: what the screens held is let go too.
    return ref.watch(cloudProvider.select((view) => view.state.readable)) ? ref.watch(cloudSessionProvider) : null;
  }
  return ref.watch(desktopProvider) == null ? null : ref.watch(desktopSessionProvider);
}
