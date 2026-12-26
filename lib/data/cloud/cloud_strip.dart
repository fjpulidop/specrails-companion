import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../inbox_models.dart';
import '../inbox_providers.dart';
import 'cloud_door.dart' show CloudDoor;
import 'cloud_providers.dart';

/// The newest thing that began to wait for the person while they did not see
/// the page, for the strip that says so. Only of the cloud: a computer
/// connected directly tells its own. And only with a script that does not say
/// itself what has not been seen ([CloudDoor.saysNews]).
class WaitingStrip extends Notifier<InboxItem?> {
  /// What already waited when the page was last seen. Null: there is nothing to compare with.
  Set<String>? _known;

  /// It is being looked for, and the page is not in front.
  bool _looks = false, _isHidden = false;
  int _turn = 0;
  ProviderSubscription<List<InboxItem>>? _waits;

  @override
  InboxItem? build() {
    ref.listen(sourceProvider, (_, _) => _say(null));
    // It was looked for out of reach. Now what is new is here.
    ref.listen(cloudProvider.select((view) => view.state.offline), (_, isOffline) {
      if (_looks && !isOffline) _look(_known!, first: Future.value()).ignore();
    });
    return null;
  }

  /// The page was just opened, and not by a notice: whatever waits is news.
  Future<void> opened(Future<void> known) => _look(const {}, first: known);

  void hidden() {
    _isHidden = true;
    // What is being looked for is still to be said: it goes on counting from before.
    if (_looks) return;
    _known = ref.read(sourceProvider) == DataSource.cloud && ref.read(cloudProvider).state.readable ? {for (final row in ref.read(visibleInboxProvider)) ...snoozeKeys(row)} : null;
  }

  /// The app is in front again: the cloud is looked at, and then what is new, if the page was hidden.
  Future<void> back() async {
    _isHidden = false;
    final refreshed = ref.read(cloudProvider.notifier).refresh(), known = _known;
    known == null ? await refreshed : await _look(known, first: refreshed);
  }

  /// A notice is being opened: it says it already.
  void skip() {
    close();
    _known = null;
  }

  /// The person went to another screen, and it is not to be in the way there. What waits is still in Needs you.
  void movedOn() => _say(null);

  void close() {
    _turn++;
    _looks = false;
    _say(null);
  }

  /// It goes as soon as what it says does not wait any more.
  void _say(InboxItem? row) {
    _waits?.close();
    _waits = row == null
        ? null
        : ref.listen(visibleInboxProvider, (_, rows) {
            if (!rows.any((one) => one.id == row.id)) close();
          });
    state = row;
  }

  Future<void> _look(Set<String> known, {required Future<void> first}) async {
    final turn = ++_turn;
    bool isOn() => ref.mounted && turn == _turn;
    _known = known;
    _looks = true;
    await first;
    if (!isOn()) return;
    final isReadable = await ref.read(cloudProvider.notifier).untilReadable().timeout(cloudPatience, onTimeout: () => false);
    if (isOn() && isReadable && ref.read(sourceProvider) == DataSource.cloud) await ref.read(inboxProvider.notifier).refresh();
    if (!isOn()) return;
    final isHere = isReadable && ref.read(sourceProvider) == DataSource.cloud && !ref.read(cloudProvider.notifier).saysNews;
    // Newest first.
    final news = isHere ? ref.read(visibleInboxProvider).where((row) => !snoozeKeys(row).any(known.contains)).firstOrNull : null;
    // Out of reach, the copy is the one of before, and a phone that wakes up may take a moment to have a connection: it is looked for again when the cloud answers.
    if (isHere && news == null && ref.read(cloudProvider).state.offline) return;
    _looks = false;
    _known = null;
    if (!isHere) return;
    // With nothing new, what it was saying still stands.
    _say(news ?? state);
    if (_isHidden) hidden();
  }
}

final waitingStripProvider = NotifierProvider<WaitingStrip, InboxItem?>(WaitingStrip.new);
