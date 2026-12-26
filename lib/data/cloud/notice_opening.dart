import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notice_address.dart';
import '../inbox_models.dart';
import '../inbox_providers.dart';
import '../mcp_client.dart';
import '../mission_providers.dart';
import '../providers.dart';
import 'cloud_door.dart' show CloudNews;
import 'cloud_news.dart';
import 'cloud_providers.dart';
import 'cloud_strip.dart';

/// What has to be opened now. The screen of [source] does it: a change of source brings another one.
/// [gone]: what was asked for is not there any more, and this is in its place.
typedef Opening = ({NoticeAddress at, String projectName, bool gone, DataSource source});

/// Where what a row of Needs you says is seen: its Spec, its chain or its mission. With none of them, that list.
NoticeAddress placeOf(InboxItem row) {
  NoticeAddress at(NoticePlace place, String id) => NoticeAddress(place, project: row.projectId, id: id);
  return switch (row) {
    InboxItem(:final specId?) => at(NoticePlace.spec, '$specId'),
    InboxItem(:final chainId?) => at(NoticePlace.chain, chainId),
    InboxItem(:final mission?) => at(NoticePlace.mission, mission),
    _ => at(NoticePlace.inbox, row.id),
  };
}

/// What a notice opens when it is tapped. It comes as an address of the page,
/// which anybody can write: it only ever shows a screen of the person's own
/// projects, or Needs you. It asks for nothing, decides nothing, and gives
/// back what the app was reading from when there is nothing to open.
class NoticeOpening extends Notifier<Opening?> {
  /// Known who is in, and which computer the phone is paired with.
  Future<void> _known = Future.value();

  /// Of what is being looked for, or of what nobody has opened yet.
  Timer? _timer;

  /// The last one is the one that counts.
  int _turn = 0;

  /// What the app read from before it began to look.
  ({DataSource? choice})? _before;

  @override
  Opening? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  /// From the start of the page. Whether a notice opened it.
  bool start(Future<void> known) {
    final host = ref.read(cloudHostProvider);
    if (host == null) return false;
    _known = known;
    host.hearOpenings(open);
    return open(host.takeOpening());
  }

  /// [brought]: what the address has after `#open=`. False: it is not of a notice, and nothing happens.
  bool open(String brought) {
    final at = noticeAddressOf(brought);
    if (at == null) return false;
    ref.read(waitingStripProvider.notifier).skip();
    unawaited(_follow(at));
    return true;
  }

  /// A row of Needs you, from outside of it.
  void openRow(InboxItem row) => _show(placeOf(row), projectName: row.projectName);

  /// What is new, from outside of its list: [one], or the list of all when there are more.
  void openNews([CloudNews? one]) => _show(one?.where ?? const NoticeAddress(NoticePlace.inbox), projectName: one?.projectName ?? '');

  /// What was tapped is still being looked for, or its screen is about to come.
  bool get isLooking => _timer != null;

  /// It is open: nobody else has to do it.
  void landed() => _end();

  /// The person went to another screen: what was being looked for does not come over it.
  /// What they read from stays, because that is where they are now.
  void movedOn() {
    if (_timer != null) _end();
  }

  void _end() {
    _turn++;
    _timer?.cancel();
    _timer = null;
    _before = null;
    state = null;
  }

  /// For this long, and then Needs you. With no computer to go back to and nothing to read yet it goes on:
  /// that is what the page says that it does, as soon as it can.
  void _wait() {
    _timer?.cancel();
    _timer = Timer(cloudPatience, () => _mayOpen && ref.read(desktopProvider) == null && !ref.read(cloudProvider).state.readable ? _wait() : _needsYou());
  }

  Future<void> _follow(NoticeAddress at) async {
    final turn = ++_turn;
    bool isOn() => ref.mounted && turn == _turn;
    state = null;
    _wait();
    await _known;
    if (!isOn()) return;
    if (!_mayOpen) return _forget();
    if (at.place == NoticePlace.notices) {
      _giveBack();
      return _show(at);
    }
    _before ??= (choice: ref.read(sourceChoiceProvider));
    ref.read(sourceChoiceProvider.notifier).choose(DataSource.cloud);
    final cloud = ref.read(cloudProvider.notifier), isReadable = await cloud.untilReadable();
    if (!isOn()) return;
    if (!isReadable) return _forget();
    // However long that took, there is as long as ever to find it.
    _wait();
    var found = await _find(at);
    // A notice may be of something that this copy does not have yet.
    if (isOn() && found.there != true) {
      await cloud.refresh();
      if (isOn()) found = await _find(at);
    }
    if (!isOn()) return;
    found.there == true ? _show(at, projectName: found.projectName) : _needsYou(gone: found.there == false);
  }

  bool get _mayOpen => !ref.read(demoModeProvider) && ref.read(cloudProvider).state.inside;

  /// As if nobody had tapped anything. With no computer to go back to, the cloud says itself why it is not there.
  void _forget() {
    if (ref.read(desktopProvider) != null) _giveBack();
    _end();
  }

  /// The one of before, unless the person has chosen another one meanwhile.
  void _giveBack() {
    final before = _before;
    _before = null;
    if (before != null && ref.read(sourceChoiceProvider) == DataSource.cloud) ref.read(sourceChoiceProvider.notifier).choose(before.choice);
  }

  void _needsYou({bool gone = false}) {
    if (!_mayOpen) return _forget();
    _giveBack();
    _show(const NoticeAddress(NoticePlace.inbox), gone: gone);
  }

  void _show(NoticeAddress at, {String projectName = '', bool gone = false}) {
    _end();
    final source = ref.read(sourceProvider);
    // The settings are there whatever is read. Anything else needs something to be read from.
    if (at.place != NoticePlace.notices && !(source == DataSource.cloud ? ref.read(cloudProvider).state.readable : ref.read(demoModeProvider) || ref.read(desktopProvider) != null)) return;
    state = (at: at, projectName: projectName, gone: gone, source: source);
    // If the screen that opens it does not come, it does not wait for ever.
    _timer = Timer(cloudPatience, _end);
  }

  /// Whether it is there, by what the copy answers. Null: it cannot be known, because something could not be read.
  Future<({bool? there, String projectName})> _find(NoticeAddress at) async {
    ({bool? there, String projectName}) not(bool? there) => (there: there, projectName: '');
    try {
      if (at.place == NoticePlace.inbox) {
        await ref.read(inboxProvider.notifier).refresh();
        return not(ref.read(visibleInboxProvider).isNotEmpty || (ref.read(cloudNewsProvider)?.any((one) => !one.waits) ?? false) ? true : null);
      }
      final mcp = ref.read(mcpClientProvider);
      if (mcp == null) return not(null);
      final project = (await ref.read(projectsProvider.future)).where((one) => one.id == at.project).firstOrNull;
      if (project != null && await _has(mcp, at)) return (there: true, projectName: project.name);
      final isWhole = !ref.read(cloudProvider).state.offline && await cloudMisses(mcp) == false;
      return not(isWhole ? false : null);
    } catch (_) {
      return not(null);
    }
  }

  /// Asked for as its own screen does: that it is of that project is looked at there.
  Future<bool> _has(McpClient mcp, NoticeAddress at) async {
    final env = switch (at.place) {
      NoticePlace.mission => await mcp.read('specrails_missions', {'action': 'get', 'ref': 'mission:${at.id}', 'project': at.project, 'options': {'view': 'mobile', 'cards': 'all'}}),
      // By its card and not by what was done of it, which one in the trash has too.
      NoticePlace.spec => await mcp.read('specrails_specs', {'action': 'get', 'project': at.project, 'ref': at.id}),
      _ => await mcp.read('specrails_specs', {'action': 'record', 'project': at.project, 'options': {'op': 'chains'}}),
    };
    if (!env.ok && env.errorCode != 'not_found') throw StateError('not read');
    if (!env.ok || at.place != NoticePlace.chain) return env.ok;
    return env.data['chains'] is List && (env.data['chains'] as List).any((one) => one is Map && one['id'] == at.id);
  }
}

final noticeOpeningProvider = NotifierProvider<NoticeOpening, Opening?>(NoticeOpening.new);
