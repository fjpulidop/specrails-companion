import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/cloud/cloud_door.dart';
import '../../data/cloud/cloud_news.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/cloud/cloud_strip.dart';
import '../../data/cloud/notice_opening.dart';
import '../../data/inbox_providers.dart';
import '../inbox/what_waits_in_view.dart';

/// What the strip over the app says: what the person has not seen. It looks at what is on the screen, so it is
/// also who knows what they have seen: what they had in front for a moment, there or in the strip.
///
/// With a script that says nothing of it, [WaitingStrip] says what it can: this one only passes on to it what happens.
class NewsStrip extends Notifier<List<CloudNews>> {
  /// How often it looks, while there is something that has not been seen. Everything else is counted in looks.
  static const _every = Duration(milliseconds: 250);

  /// How long a screen may take to come, before anything is said over it; how long something is in front to have been
  /// seen; and how long it says what came while the app was being used.
  static const _aBreath = 2, _aMoment = 4, _aWhile = 32;
  Timer? _clock;
  bool _isHidden = false;

  /// No look at the cloud has gone well since the page was opened or seen again, when its copy was of [_since].
  bool _comes = true;
  DateTime? _since;

  /// What had come by the end of that look. It is said until the person does something about it.
  final _came = <String>{};

  /// Not to be said until the page is seen again: a list had it, or the person closed the strip or went somewhere else.
  final _passed = <String>{};

  /// The lists of the app have been brought up to date since these are known.
  final _listed = <String>{};
  bool _isBringing = false;

  /// In looks: how long each one has been in front, how long until something may be said, and how long it has been.
  final _inFront = <String, int>{};
  int _breath = 0, _said = 0;

  @override
  List<CloudNews> build() {
    ref.onDispose(() => _clock?.cancel());
    ref.listen(cloudNewsProvider, (_, _) => _heard());
    ref.listen(cloudProvider.select((view) => (view.state.syncedAt, view.state.offline)), (_, _) => _heard());
    return const [];
  }

  @override
  bool updateShouldNotify(List<CloudNews> previous, List<CloudNews> next) => !_keysOf(previous).containsAll(_keysOf(next)) || previous.length != next.length;

  static Set<String> _keysOf(Iterable<CloudNews> news) => {for (final one in news) one.key};
  List<CloudNews> get _news => ref.read(cloudNewsProvider) ?? const [];
  List<CloudNews> get _unseen => [for (final one in _news) if (!one.seen) one];

  void _heard() {
    if (_comes) {
      // As the script says it, all of one moment: that it has looked is heard here before the list of the app has what is new.
      final CloudState(:offline, :syncedAt, :news) = ref.read(cloudProvider).state;
      _came.addAll([for (final one in news ?? const <CloudNews>[]) if (!one.seen) one.key]);
      _comes = offline || syncedAt == null || syncedAt == _since || news == null;
    }
    _bring().ignore();
    if (!_isHidden && (state.isNotEmpty || _unseen.isNotEmpty)) _clock ??= Timer.periodic(_every, (_) => _look());
  }

  /// A list on the screen may be the one to say it: they all have it before the strip speaks.
  Future<void> _bring() async {
    final fresh = _keysOf(_unseen).difference(_listed);
    if (fresh.isEmpty || _isBringing) return;
    _isBringing = true;
    try {
      // Not inside whatever is telling of them: the screens hear of this at once.
      await Future<void>.value();
      if (!ref.mounted) return;
      await ref.read(inboxProvider.notifier).refresh();
      await WidgetsBinding.instance.endOfFrame;
    } finally {
      _isBringing = false;
    }
    if (!ref.mounted) return;
    _listed.addAll(fresh);
    return _bring();
  }

  void hidden() {
    ref.read(waitingStripProvider.notifier).hidden();
    _isHidden = true;
    _stop();
  }

  void _stop() {
    _clock?.cancel();
    _clock = null;
    _inFront.clear();
  }

  /// The app is in front again. What it was saying goes on: there may have been no time to read it.
  void back() {
    ref.read(waitingStripProvider.notifier).back().ignore();
    _isHidden = false;
    _comes = true;
    _since = ref.read(cloudProvider).state.syncedAt;
    _passed.clear();
    _came
      ..clear()
      ..addAll(_keysOf(state));
    _heard();
  }

  /// The person went to another screen, and it is not to be in the way there.
  void movedOn() {
    ref.read(waitingStripProvider.notifier).movedOn();
    _breath = _aBreath;
    _passed.addAll(_keysOf(state));
    state = const [];
  }

  /// The person closed it, or opens what it says.
  void close() {
    ref.read(cloudNewsProvider.notifier).seen(_keysOf(state), byName: state.length == 1);
    movedOn();
  }

  void _look() {
    final news = _news, unseen = _unseen;
    if (unseen.isEmpty && state.isEmpty) return _stop();
    final screen = ref.read(whatWaitsListsProvider).inView;
    bool isNamed(CloudNews one) => screen.any((there) => there.names?.call(one) ?? false);
    bool isThere(CloudNews one) => isNamed(one) || screen.any((there) => there.counts?.call(one) ?? false);
    _passed.addAll(_keysOf(unseen.where(isThere)));

    // What has only begun to come is not all there is, unless there is no more to be had now.
    final isWhole = !_comes || ref.read(cloudProvider).state.offline, isFree = !ref.read(noticeOpeningProvider.notifier).isLooking && !screen.any((there) => there.isQuiet);
    _breath = !isWhole || !isFree ? _aBreath : _breath > 0 ? _breath - 1 : 0;

    final before = _keysOf(state);
    bool goesOn(CloudNews one) => before.contains(one.key) && !isThere(one);
    // While the lists take in one more, the others wait for it: they are all said together.
    bool isToSay(CloudNews one) => _breath == 0 && !_isBringing && !one.seen && !before.contains(one.key) && !_passed.contains(one.key) && _listed.contains(one.key);
    final next = [for (final one in news) if (goesOn(one) || isToSay(one)) one], now = _keysOf(next);
    _said = before.containsAll(now) ? _said + 1 : 0;
    state = _said >= _aWhile && !now.any(_came.contains) ? const [] : next;

    final named = _keysOf(unseen.where(isNamed)), told = _keysOf(state);
    _inFront.removeWhere((key, _) => !named.contains(key) && !told.contains(key));
    for (final key in named.union(told)) {
      _inFront.update(key, (looks) => looks + 1, ifAbsent: () => 0);
    }
    bool isSeen(String key) => _inFront[key]! >= _aMoment;
    ref.read(cloudNewsProvider.notifier)
      ..seen(named.where(isSeen))
      ..seen(told.where(isSeen), byName: told.length == 1);
  }
}

final newsStripProvider = NotifierProvider<NewsStrip, List<CloudNews>>(NewsStrip.new);
