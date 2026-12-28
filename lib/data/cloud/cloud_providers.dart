import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/build_info.dart';
import '../../core/cloud_address.dart';
import '../../core/device.dart';
import '../../core/localization.dart';
import '../../core/platform.dart';
import '../../core/translations.dart';
import '../connection_manager.dart';
import '../mission_drafts.dart';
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

/// How long the app waits for the cloud's projects when something of them was asked for.
const cloudPatience = Duration(seconds: 30);

/// The cloud as the screens see it.
class CloudView {
  final CloudState state;

  /// A sign-in is on its way: the page is leaving for it, or its answer is being checked.
  final bool busy;

  /// What did not work: `failed` (signing in), `not_opened` (the cloud's
  /// script is not there or does not start), `not_signed_out` or `not_told`
  /// (it is out, and the cloud does not know it).
  final String? problem;

  /// Why the phone was put out of the account, until the person signs in again
  /// or goes back from the screen that says it (see [CloudController.putAway]).
  final String? putOut;
  const CloudView({this.state = CloudState.out, this.busy = false, this.problem, this.putOut});

  /// Why the last sign-in did not work, or why the phone is out.
  String? get error => state.error ?? putOut;

  CloudView copyWith({CloudState? state, bool? busy, String? Function()? problem, String? Function()? putOut}) =>
      CloudView(state: state ?? this.state, busy: busy ?? this.busy, problem: problem == null ? this.problem : problem(), putOut: putOut == null ? this.putOut : putOut());
}

class CloudController extends Notifier<CloudView> {
  /// Where [CloudView.putOut] is kept: the script has nothing left of who was in by the next time the app opens.
  static const _putOutKey = 'specrails.companion.cloud-put-out';
  CloudDoor? _door;
  Future<CloudDoor?>? _opening;
  CloudTransport? _transport;

  /// The page was told to go and sign in, and is still here.
  bool _left = false;

  /// The person is signing out, and the script has not said yet that it is out.
  bool _leaving = false;

  /// Signing out goes on until the cloud was told, or could not be.
  Future<String?>? _signingOut;

  /// Those who wait for the projects (see [untilReadable]).
  final _awaiting = <Completer<bool>>[];

  @override
  CloudView build() {
    ref.onDispose(() => _door?.close());
    ref.listen(languageProvider, (_, language) => _speak(language));
    return const CloudView();
  }

  /// Opens the cloud where it may be opened. [brought]: what the address
  /// brought, already out of the history. Ends when the page's copy is at
  /// hand; the network is not waited for.
  Future<void> start([String brought = '']) async {
    final answers = isSignInAnswer(brought);
    if (answers) ref.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    if (ref.read(cloudPlaceProvider) != CloudPlace.here) return;
    if (answers) state = state.copyWith(busy: true);
    final opening = _open(), putOut = (await SharedPreferences.getInstance()).getString(_putOutKey);
    if (!ref.mounted) return;
    if (!state.state.signedIn) state = state.copyWith(putOut: () => putOut);
    final door = await opening;
    if (!answers || !ref.mounted) return;
    if (door == null) {
      state = state.copyWith(busy: false);
    } else {
      unawaited(_finish(door, brought));
    }
  }

  /// One script per page: opening it again would close the one that is open.
  Future<CloudDoor?> _open() async => _door ?? await (_opening ??= _openScript().whenComplete(() => _opening = null));

  Future<CloudDoor?> _openScript() async {
    final host = ref.read(cloudHostProvider)!;
    final page = cloudPageOf(host.page)!, language = ref.read(languageProvider), phone = cloudPhone(tablet: isTabletScreen());
    try {
      if (!host.ready) throw StateError('no script');
      final door = await host.open(
        CloudDoorOptions(
          server: page.server,
          redirectUri: page.address,
          phone: (name: translations[language]?[phone.name] ?? phone.name, platform: phone.platform),
          language: language,
          worker: 'notices-worker.js',
          onState: _heard,
          onFrame: (frame) => _transport?.receive(frame),
        ),
      );
      if (!ref.mounted) {
        door.close();
        return null;
      }
      _door = door;
      // Changed while it opened.
      if (ref.read(languageProvider) case final now when now != language) _speak(now);
      _heard(door.state);
      // Whoever was in may have left from another page of the app.
      if (!state.state.signedIn) ref.read(draftsProvider).forget(cloudMissions);
      return door;
    } catch (_) {
      _door = null;
      if (ref.mounted) state = state.copyWith(problem: () => 'not_opened');
      return null;
    }
  }

  void _speak(String language) {
    try {
      _door?.speak(language);
    } catch (_) {/* the notices go on in the one of before */}
  }

  Future<void> _finish(CloudDoor door, String answer) async {
    var done = false;
    try {
      done = await door.finishSignIn(answer) == 'done';
      _heard(door.state);
    } catch (_) {
      done = false;
    }
    if (!ref.mounted) return;
    // Not done and no reason given: also an answer this page did not ask for.
    state = state.copyWith(busy: false, problem: () => done || state.state.signedIn || state.state.error != null ? null : 'failed');
  }

  void _heard(CloudState next) {
    if (!ref.mounted) return;
    final before = state.state, wasIn = before.signedIn;
    if (wasIn && !next.signedIn) {
      ref.read(draftsProvider).forget(cloudMissions);
    } else if (wasIn && next.account != before.account) {
      // Another page of the app signed out and in as somebody else.
      ref.read(draftsProvider).to(cloudMissions).clear();
    }
    // Signed out from somewhere else: said on screen, not only by projects that are gone.
    final putOut = next.signedIn ? null : wasIn ? next.error : state.putOut;
    if (putOut != state.putOut) _keepPutOut(putOut).ignore();
    state = state.copyWith(state: next, putOut: () => putOut);
    if (next.readable) {
      _transport ??= _connect();
    } else {
      _disconnect();
    }
    if (next.readable || !next.inside) {
      for (final one in _awaiting) {
        one.complete(next.readable);
      }
      _awaiting.clear();
    }
    // Signed out from here: at once, and only once. Telling the cloud may take a while more, and by then the person may be at something else.
    if (_leaving && !next.signedIn) {
      _leaving = false;
      ref.read(sourceChoiceProvider.notifier).choose(null);
    }
  }

  Future<void> _keepPutOut(String? why) async {
    final prefs = await SharedPreferences.getInstance();
    await (why == null ? prefs.remove(_putOutKey) : prefs.setString(_putOutKey, why));
  }

  /// The person knows why the phone is out, and goes on without the cloud.
  void putAway() {
    if (state.putOut == null) return;
    _keepPutOut(null).ignore();
    state = state.copyWith(state: CloudState.out, putOut: () => null);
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
    // Leaving this page now would leave the cloud without knowing that this phone signed out: the token to say it with is only in its memory.
    // If it could not be told, it stays on screen, and the person goes on from there.
    final isTold = await _signingOut != 'not_told';
    final door = isTold && ref.mounted ? await _open() : null;
    if (door == null || !ref.mounted) {
      if (ref.mounted) state = state.copyWith(busy: false);
      return;
    }
    try {
      final host = ref.read(cloudHostProvider)!;
      final address = await door.beginSignIn();
      if (!isPageOfCloud(address, cloudPageOf(host.page)!.server)) throw StateError('not an address of the cloud');
      _left = true;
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

  /// See [CloudDoor.spellsAgain].
  bool get spellsAgain => _door?.spellsAgain ?? false;

  /// [computer] with its letters, to read them again. Null: they cannot be known here.
  Future<CloudComputer?> spelled(CloudComputer computer) async {
    try {
      final letters = await _door?.letters(computer.id);
      return letters == null ? null : CloudComputer(id: computer.id, name: computer.name, platform: computer.platform, lastSeen: computer.lastSeen, compared: computer.compared, letters: letters);
    } catch (_) {
      return null;
    }
  }

  /// True once the projects can be read. False if nobody is in, or as soon as nobody is.
  Future<bool> untilReadable() {
    final now = state.state;
    if (now.readable || !now.inside) return Future.value(now.readable);
    final wait = Completer<bool>();
    _awaiting.add(wait);
    return wait.future;
  }

  /// What the person decides about the notices, and how it went (see [CloudDoor.setNotices]).
  /// Nothing may be waited for before the script is called: a browser asks the person only inside the tap.
  Future<String> setNotices({bool? on, bool? names, Map<String, bool>? computers}) =>
      _asked((door) => door.setNotices(jsonEncode({'on': ?on, 'names': ?names, 'computers': ?computers})));

  /// Asks [computer] for one, to see that they arrive.
  Future<String> testNotices(String computer) => _asked((door) => door.testNotices(computer));

  /// See [CloudDoor.saysNews].
  bool get saysNews => _door?.saysNews ?? false;

  /// The person has had these in front (see [CloudNews.key]). What could not be told is only so while the app is open.
  void seen(Iterable<String> keys) {
    try {
      _door?.seen(jsonEncode([...keys]));
    } catch (_) {/* said again another time */}
  }

  Future<String> _asked(Future<String> Function(CloudDoor door) ask) {
    final door = _door;
    if (door == null) return Future.value('failed');
    try {
      return ask(door).catchError((_) => 'failed');
    } catch (_) {
      return Future.value('failed');
    }
  }

  /// One look now: the app came back, the network did, or the person asked.
  Future<void> refresh() async {
    // Back from the sign-in page without having signed in.
    if (_left) state = state.copyWith(busy: false);
    _left = false;
    try {
      await _door?.refresh();
    } catch (_) {/* the state says it is out of reach */}
  }

  /// Signs out and wipes what the page kept. The screens are out as soon as that
  /// is done; this ends later, with what is left to say: `not_signed_out` (it is
  /// not certain that nothing is left here), `not_told` (nothing is, and the
  /// cloud could not be told) or null.
  Future<String?> signOut() => _signingOut ??= _signOut().whenComplete(() => _signingOut = null);

  Future<String?> _signOut() async {
    final door = _door;
    if (door == null) return null;
    final choice = ref.read(sourceChoiceProvider);
    String? problem;
    _leaving = true;
    state = state.copyWith(problem: () => null);
    try {
      if (await door.signOut() == 'not_told') problem = 'not_told';
    } catch (_) {
      problem = 'not_signed_out';
    }
    if (!ref.mounted) return problem;
    if (_leaving) {
      // It ended without saying where it stands: it is asked.
      _disconnect();
      try {
        _heard(door.state);
      } catch (_) {/* not known: not certain */}
      if (_leaving) problem = 'not_signed_out';
      _leaving = false;
    }
    // Back to where it can be tried again.
    if (problem == 'not_signed_out') ref.read(sourceChoiceProvider.notifier).choose(choice);
    state = state.copyWith(problem: () => problem);
    return problem;
  }
}

final cloudProvider = NotifierProvider<CloudController, CloudView>(CloudController.new);

/// The link with the cloud, in the words of the link with a computer, so that
/// the same light says it: live, trying again, and out of reach once that lasts.
/// As with a computer, a drop that is over at once is not told.
class CloudLink extends Notifier<LinkState> {
  static const lostAfter = Duration(seconds: 15);
  Timer? _wait;

  @override
  LinkState build() {
    ref.onDispose(() => _wait?.cancel());
    ref.listen(cloudProvider.select((view) => view.state.offline), (_, offline) {
      _wait?.cancel();
      if (!offline) {
        state = LinkState.online;
      } else {
        _wait = Timer(linkShownAfter, _retrying);
      }
    });
    if (!ref.read(cloudProvider).state.offline) return LinkState.online;
    _wait = Timer(lostAfter, () => state = LinkState.offline);
    return LinkState.reconnecting;
  }

  void _retrying() {
    state = LinkState.reconnecting;
    _wait = Timer(lostAfter, () => state = LinkState.offline);
  }
}

final cloudLinkProvider = NotifierProvider<CloudLink, LinkState>(CloudLink.new);

/// What the person picked, for as long as the app is open; null: the computer
/// paired with, when there is one.
class SourceChoice extends Notifier<DataSource?> {
  @override
  DataSource? build() => null;
  void choose(DataSource? source) => state = source;
}

final sourceChoiceProvider = NotifierProvider<SourceChoice, DataSource?>(SourceChoice.new);

/// Where the screens read from now. A direct link shows more and does more, so
/// it comes first whenever there is one.
final sourceProvider = Provider<DataSource>((ref) {
  if (ref.watch(demoModeProvider)) return DataSource.desktop;
  if (ref.watch(sourceChoiceProvider) == DataSource.cloud) return DataSource.cloud;
  if (ref.watch(desktopProvider.select((desktop) => desktop != null))) return DataSource.desktop;
  // A phone that was put out goes to where why is said.
  return ref.watch(cloudProvider.select((view) => view.state.signedIn || view.putOut != null)) ? DataSource.cloud : DataSource.desktop;
});

/// The link of the source in use, or null when there is nothing to read from.
ConnectionManager? watchSession(Ref ref) {
  if (ref.watch(sourceProvider) == DataSource.cloud) {
    // Signed out, removed or not let in yet: what the screens held is let go too.
    return ref.watch(cloudProvider.select((view) => view.state.readable)) ? ref.watch(cloudSessionProvider) : null;
  }
  return ref.watch(desktopProvider) == null ? null : ref.watch(desktopSessionProvider);
}
