import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/mission_models.dart';

import '../../core/breakpoints.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../core/notice_address.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart' show OrderPlace;
import '../../data/cloud/cloud_providers.dart';
import '../../data/cloud/notice_opening.dart';
import '../../data/connection_manager.dart';
import '../../data/inbox_providers.dart';
import '../../data/mission_drafts.dart';
import '../../data/mission_outbox.dart';
import '../../data/mission_providers.dart';
import '../../data/mission_repository.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/schedule_providers.dart' show schedulesProvider;
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../../widgets/menu_back_icon.dart';
import '../../widgets/splash_mark.dart';
import '../inbox/inbox_format.dart';
import '../today/continuity_banner.dart';
import '../inbox/inbox_screen.dart';
import '../inbox/what_waits_in_view.dart';
import '../specs/spec_chain.dart' show openChainScreen;
import '../specs/spec_screen.dart';
import '../cloud/cloud_notice.dart';
import '../cloud/news_strip.dart';
import '../cloud/order_status.dart' show ComparePlace;
import '../cloud/order_words.dart';
import '../cloud/waiting_strip.dart';
import '../code/code_explorer_screen.dart';
import '../missions/all_missions_screen.dart';
import '../schedule/schedule_screen.dart';
import '../search/global_search.dart';
import '../missions/missions_screen.dart';
import '../missions/mission_actions.dart';
import '../missions/mission_attachments.dart';
import '../missions/model_picker.dart';
import '../project/project_live.dart';
import '../project/project_shell.dart';
import '../settings/settings_screen.dart';
import '../../widgets/edge_navigation.dart';

/// What the main area shows. One at a time: the app has a single navigation,
/// the side menu, and everything else opens in the main area.
enum _Kind { compose, mission, project, inbox, schedule, all }

class _View {
  final _Kind kind;
  final String? projectId, projectName, missionId;

  /// A project's section: 0 Missions, 1 Board, 2 Analytics.
  final int section;
  const _View(this.kind, {this.projectId, this.projectName, this.missionId, this.section = 0});

  @override
  bool operator ==(Object other) =>
      other is _View && other.kind == kind && other.projectId == projectId && other.missionId == missionId && other.section == section;

  @override
  int get hashCode => Object.hash(kind, projectId, missionId, section);
}

/// A mission in the menu's Recents.
class _Recent {
  final String id, title, projectId, projectName;
  final bool running;

  /// When something last happened in it, if it is known.
  final DateTime? at;
  const _Recent(this.id, this.title, this.projectId, this.projectName, this.running, {this.at});
}

/// The app after pairing, shaped like a chat app: the conversation fills the
/// screen; a side menu (the round button, or a swipe from the left) lists
/// projects, recent missions and the rest of Specrails, and pushes the chat
/// aside while open. On wide screens the menu stays beside the chat.
class CompanionShell extends ConsumerStatefulWidget {
  const CompanionShell({super.key});
  @override
  ConsumerState<CompanionShell> createState() => _CompanionShellState();
}

class _CompanionShellState extends ConsumerState<CompanionShell> with TickerProviderStateMixin {
  late final AnimationController _menu;

  /// A swipe Back (positive) or Forward (negative) in progress: how far the
  /// screen follows the finger, as a fraction of the width (−1…1).
  late final AnimationController _backDrag;

  /// The menu button folding into Back (toward 1) or Forward (toward −1)
  /// while such a swipe runs; 0 is the menu.
  late final AnimationController _morph;
  _View _view = const _View(_Kind.compose);
  List<_Recent> _recents = const [];
  bool _loadingRecents = false;
  int _recentsEpoch = 0;

  static const _menuFraction = .84;

  /// Wide screens: whether the side menu shows beside the main area. The
  /// person's choice is kept; opening a mission where the room is short
  /// folds it away, and its button brings it back.
  bool _sidebar = true;
  static const _sidebarKey = 'shell.sidebar';

  // In landscape the cutout and rounded corners can consume over 100 points.
  // Choose the split layout by usable width, including during sidebar toggles.
  double get _usableWidth => MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal;
  static const _splitWidth = 900.0;

  /// Width under which opening a mission folds the side menu away.
  static const _roomForThree = 1280.0;

  /// Projects known to have no missions yet: their first screen on a wide
  /// tablet is a new mission there, not an empty pane.
  final Set<String> _emptyProjects = {};

  void _setSidebar(bool shown, {bool remember = true}) {
    if (_sidebar == shown) return;
    setState(() => _sidebar = shown);
    if (shown) unawaited(_loadRecents());
    if (remember) unawaited(SharedPreferences.getInstance().then((p) => p.setBool(_sidebarKey, shown)).then((_) {}, onError: (_) {}));
  }

  /// A project's missions loaded beside its list. On a wide tablet the
  /// project's Missions opens on the newest one (no empty pane); with none,
  /// on a new mission there.
  void _missionsLoaded(String projectId, String projectName, List<Mission> missions) {
    if (!mounted) return;
    final v = _view;
    final landing = v.kind == _Kind.project && v.projectId == projectId && v.section == 0;
    if (missions.isEmpty) {
      if (_emptyProjects.add(projectId)) setState(() {});
      return;
    }
    if (_emptyProjects.remove(projectId)) setState(() {});
    final width = _usableWidth;
    if (!landing || width < _splitWidth) return;
    // In place of the landing, not after it: Back skips the empty step.
    setState(() {
      _view = _View(_Kind.mission, projectId: projectId, projectName: projectName, missionId: missions.first.id);
      if (width < _roomForThree) _sidebar = false;
    });
  }

  @override
  void initState() {
    super.initState();
    _menu = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
    // The strip would be over the first places of the menu, and what waits is one of them.
    _menu.addStatusListener((status) {
      if (status != AnimationStatus.dismissed) ref.read(newsStripProvider.notifier).movedOn();
    });
    _backDrag = AnimationController(lowerBound: -1, upperBound: 1, value: 0, vsync: this, duration: const Duration(milliseconds: 220));
    _morph = AnimationController(lowerBound: -1, upperBound: 1, value: 0, vsync: this, duration: const Duration(milliseconds: 260));
    _morph.addListener(() => navigationMorph.value = _morph.value);
    Future.microtask(_loadRecents);
    unawaited(SharedPreferences.getInstance().then((p) {
      final shown = p.getBool(_sidebarKey);
      if (shown != null && mounted) setState(() => _sidebar = shown);
    }, onError: (_) {}));
    _gone = missionsGone.stream.listen(_letGo);
    _source = ref.read(sourceProvider);
    // Also with another screen over this one. Never while this one is being built.
    final container = ProviderScope.containerOf(context, listen: false);
    _openings = container.listen(noticeOpeningProvider, (_, opening) {
      if (opening != null) WidgetsBinding.instance..addPostFrameCallback((_) => _openBrought())..ensureVisualUpdate();
    }, fireImmediately: true);
    _moves = container.listen(missionsMovedProvider, (_, moved) {
      // Out of sight, they are read when it shows.
      if (_usableWidth >= _splitWidth ? _sidebar : _menu.value > 0) unawaited(_loadRecents(moved));
    });
  }

  StreamSubscription<String>? _gone;

  /// What this home reads from. With another source there is another home.
  late final DataSource _source;
  late final ProviderSubscription<Opening?> _openings;
  late final ProviderSubscription<Set<String>> _moves;

  /// What a notice opens, or the strip that says what waits.
  void _openBrought() {
    if (!mounted) return;
    final opening = ref.read(noticeOpeningProvider);
    if (opening == null || opening.source != _source || opening.at.place == NoticePlace.notices) return;
    final (:at, :projectName, :gone, source: _) = opening;
    ref.read(noticeOpeningProvider.notifier).landed();
    Navigator.of(context).popUntil((route) => route.isFirst);
    void onOpenMission(String id) => _openMission(at.project, projectName, id);
    switch (at.place) {
      case NoticePlace.mission:
        onOpenMission(at.id);
      case NoticePlace.spec:
        _closeMenu();
        openSpecScreen(context, projectId: at.project, specId: int.parse(at.id), onOpenMission: onOpenMission);
      case NoticePlace.chain:
        _closeMenu();
        openChainScreen(context, projectId: at.project, chainId: at.id, onOpenMission: onOpenMission);
      case NoticePlace.inbox:
        _openInbox(at.id.isEmpty ? null : at.id);
      case NoticePlace.notices:
    }
    if (gone) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: AppText('It is no longer there')));
    }
  }

  /// A mission archived or trashed leaves the navigation: Back and Forward
  /// no longer lead to it (it would open as an unknown conversation), its
  /// picture goes, and if it is on show New mission takes its place.
  void _letGo(String missionId) {
    if (!mounted) return;
    bool gone(_View v) => v.kind == _Kind.mission && v.missionId == missionId;
    _history.removeWhere(gone);
    _forward.removeWhere(gone);
    for (final key in _snapshots.keys.where((k) => k.endsWith('|$missionId')).toList()) {
      _snapshots.remove(key)?.dispose();
    }
    final showing = gone(_view);
    final next = showing ? const _View(_Kind.compose) : _view;
    // Without it, the screens around it may now meet twice in a row.
    void squeeze(List<_View> list, _View edge) {
      for (var i = list.length - 1; i > 0; i--) {
        if (list[i] == list[i - 1]) list.removeAt(i);
      }
      while (list.isNotEmpty && list.last == edge) {
        list.removeLast();
      }
    }
    squeeze(_history, next);
    squeeze(_forward, next);
    unawaited(_loadRecents());
    setState(() {
      if (showing) {
        _goingBack = false;
        _goingForward = false;
        _view = next;
      }
    });
  }

  @override
  void dispose() {
    _gone?.cancel();
    _openings.close();
    _moves.close();
    _menu.dispose();
    _backDrag.dispose();
    navigationMorph.value = 0;
    _morph.dispose();
    for (final shot in _snapshots.values) {
      shot.dispose();
    }
    super.dispose();
  }

  /// Recent missions across projects: the ones at work, and then the last ones that something happened in.
  /// Those of [moved] alone, when it is said and nothing else is being read.
  Future<void> _loadRecents([Set<String>? moved]) async {
    final repo = ref.read(missionRepositoryProvider);
    if (repo == null) return;
    final epoch = ++_recentsEpoch, only = _loadingRecents ? null : moved;
    setState(() => _loadingRecents = true);
    try {
      final projects = await ref.read(projectsProvider.future);
      List<_Recent> had(Project p) => [for (final r in _recents) if (r.projectId == p.id) r];
      final all = (await Future.wait([
        for (final p in projects)
          if (only?.contains(p.id) ?? true)
            repo.missions(p.id).then((ms) => [for (final m in ms) _Recent(m.id, m.title, p.id, p.name, m.running, at: parseDesktopTime(m.updatedAt))], onError: (_) => had(p))
          else
            Future.value(had(p)),
      ])).expand((missions) => missions).toList();
      // Without a date they go last, as their project has them.
      final came = {for (final (i, r) in all.indexed) r: i}, never = DateTime(0);
      all.sort((a, b) {
        if (a.running != b.running) return a.running ? -1 : 1;
        final later = (b.at ?? never).compareTo(a.at ?? never);
        return later != 0 ? later : came[a]! - came[b]!;
      });
      if (mounted && epoch == _recentsEpoch) setState(() => _recents = all);
    } catch (_) {
      /* offline: the menu keeps what it had */
    } finally {
      if (mounted && epoch == _recentsEpoch) setState(() => _loadingRecents = false);
    }
  }

  bool get _menuOpen => _menu.value > .5;

  void _openMenu() {
    HapticFeedback.selectionClick();
    unawaited(_loadRecents());
    _animate(1);
  }

  void _closeMenu() => _animate(0);

  void _animate(double target) {
    final reduce = MediaQuery.of(context).disableAnimations;
    if (reduce) {
      _menu.value = target;
    } else {
      _menu.animateTo(target, curve: Curves.easeOutCubic, duration: const Duration(milliseconds: 300));
    }
  }

  /// The screens the person saw, oldest first: Back (a swipe from the left
  /// edge, Android's back) returns to the one they were on before, whatever
  /// the flow — not to a screen's parent.
  final _history = <_View>[];

  /// What each screen looked like when the person left it, so a swipe shows
  /// the screen it leads to under the one leaving (as iOS does) without
  /// building it mid-gesture. Only the last few are kept.
  final _snapshots = <String, ui.Image>{};
  final _stageShot = GlobalKey();
  static const _keptSnapshots = 6;

  /// Screens with the project's section icons at the bottom: a project, and a
  /// mission on a phone. With the phone on its side the mission has that height,
  /// and the project is in the menu.
  bool _hasSections(_View v) => v.kind == _Kind.project || v.kind == _Kind.mission && !Breakpoints.isLow(context);

  String _shotKey(_View v) => '${v.kind.name}|${v.projectId}|${v.missionId}';

  ui.Image? _shotOf(_View? v) => v == null ? null : _snapshots[_shotKey(v)];

  /// Keeps a picture of the screen on show before the stage moves on.
  void _capture() {
    final box = _stageShot.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty) return;
    try {
      final shot = box.toImageSync(pixelRatio: min(MediaQuery.devicePixelRatioOf(context), 2.0));
      final key = _shotKey(_view);
      _snapshots.remove(key)?.dispose();
      _snapshots[key] = shot;
      while (_snapshots.length > _keptSnapshots) {
        _snapshots.remove(_snapshots.keys.first)?.dispose();
      }
    } catch (_) {
      // No picture (the stage not painted yet): the swipe shows the background.
    }
  }

  /// The screens Back left, newest last: a swipe left returns to them, as a
  /// browser's Forward; going somewhere new clears them.
  final _forward = <_View>[];
  bool _goingBack = false;
  bool _goingForward = false;

  /// New mission is where things start, not a place to come back to: it
  /// never enters the history (Back or Forward); the menu's pencil opens it.
  static bool _kept(_View v) => v.kind != _Kind.compose;

  void _show(_View view) {
    _movedOn();
    if (view != _view) _capture();
    if (view != _view) {
      if (_kept(_view)) _history.add(_view);
      if (_history.length > 40) _history.removeAt(0);
      _forward.clear();
    }
    final width = _usableWidth;
    setState(() {
      _goingBack = false;
      _goingForward = false;
      _swipedOut = false;
      _view = view;
      // A mission wants the room: list and chat, the menu folded (not remembered).
      if (view.kind == _Kind.mission && width >= _splitWidth && width < _roomForThree) _sidebar = false;
    });
    _closeMenu();
  }

  /// What a horizontal drag does, decided when it starts: with screens to go
  /// back to (and the menu shut) a swipe right is Back, as on iOS; at the
  /// root it opens the menu. With text selected it does nothing (the
  /// selection would break).
  _Drag _drag = _Drag.none;

  /// The screen just left by a swipe: it went out with the finger, so it
  /// does not play the Back slide again.
  bool _swipedOut = false;

  /// The direction is known only once the finger moves: right is Back (with
  /// screens behind) or the menu (at the root); left is Forward (with screens
  /// ahead) or closes an open menu.
  _Drag _dragFor(double dx) {
    if (textSelectionActive.value || dx == 0) return _Drag.none;
    if (_menuOpen) return _Drag.menu;
    if (dx > 0) return _history.isNotEmpty ? _Drag.back : _Drag.menu;
    return _forward.isNotEmpty ? _Drag.back : _Drag.none;
  }

  void _backDragStart() {
    _backDrag.stop();
    _morph.stop();
  }

  /// The screen follows the finger; the menu button becomes Back in the
  /// first third of the way.
  void _backDragUpdate(double dx, double width) {
    final low = _forward.isNotEmpty ? -1.0 : 0.0;
    final high = _history.isNotEmpty ? 1.0 : 0.0;
    _backDrag.value = (_backDrag.value + dx / width).clamp(low, high);
    _morph.value = (_backDrag.value * 3).clamp(-1.0, 1.0);
  }

  /// Past half the width, or flicked right, the swipe goes back; else the
  /// screen settles where it was. Either way the button turns back into the menu.
  void _backDragEnd(double velocity) {
    final reduce = MediaQuery.of(context).disableAnimations;
    final at = _backDrag.value;
    // Past half the width, or flicked that way: Back (right) or Forward (left).
    final forward = at < 0;
    final go = forward
        ? (velocity < -450 ? true : velocity > 450 ? false : at < -.5)
        : (velocity > 450 ? true : velocity < -450 ? false : at > .5);
    if (!go || at == 0) {
      if (reduce) {
        _backDrag.value = 0;
      } else {
        _backDrag.animateTo(0, curve: Curves.easeOutCubic);
      }
      _unmorph(reduce);
      return;
    }
    void land() {
      if (!mounted) return;
      _swipedOut = true;
      forward ? _goForward() : _back();
      _backDrag.value = 0;
      _unmorph(reduce);
    }
    if (reduce) {
      land();
    } else {
      _backDrag.animateTo(forward ? -1 : 1, curve: Curves.easeOutCubic, duration: const Duration(milliseconds: 160)).whenComplete(land);
    }
  }

  // ── One horizontal swipe, from the shell or relayed by a screen ─────────
  // (a conversation's text selection claims horizontal drags before the
  // shell: it hands them over through [SwipeRelay] while nothing is selected).

  void _swipeStart(DragStartDetails d) {
    _drag = _Drag.pending;
  }

  void _swipeUpdate(DragUpdateDetails d) {
    final width = MediaQuery.sizeOf(context).width;
    if (_drag == _Drag.pending) {
      _drag = _dragFor(d.delta.dx);
      if (_drag == _Drag.pending) return;
      if (_drag == _Drag.menu) _menu.stop();
      if (_drag == _Drag.back) _backDragStart();
    }
    switch (_drag) {
      case _Drag.menu:
        _menu.value = (_menu.value + d.delta.dx / (width * _menuFraction)).clamp(0.0, 1.0);
      case _Drag.back:
        _backDragUpdate(d.delta.dx, width);
      case _Drag.none:
      case _Drag.pending:
        break;
    }
  }

  void _swipeCancel() {
    final was = _drag;
    _drag = _Drag.none;
    if (was == _Drag.menu) _animate(_menu.value > .5 ? 1 : 0);
    if (was == _Drag.back) _backDragEnd(0);
  }

  void _swipeEnd(DragEndDetails d) {
    final was = _drag;
    _drag = _Drag.none;
    if (was == _Drag.back) {
      _backDragEnd(d.primaryVelocity ?? 0);
      return;
    }
    if (was != _Drag.menu) return;
    final v = d.primaryVelocity ?? 0;
    final open = v.abs() > 200 ? v > 0 : _menu.value > .5;
    if (open && !_menuOpen) HapticFeedback.selectionClick();
    if (open) unawaited(_loadRecents());
    _animate(open ? 1 : 0);
  }

  void _unmorph(bool reduce) {
    if (reduce) {
      _morph.value = 0;
    } else {
      _morph.animateTo(0, curve: Curves.easeInOutCubic);
    }
  }

  /// What a notice was still looking for does not come over where the person goes, nor does the strip go with them.
  void _movedOn() {
    ref.read(noticeOpeningProvider.notifier).movedOn();
    ref.read(newsStripProvider.notifier).movedOn();
  }

  /// To the screen seen before; with none, the menu opens instead.
  void _back() {
    if (_history.isEmpty) {
      _openMenu();
      return;
    }
    _movedOn();
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
    _capture();
    setState(() {
      _goingBack = true;
      _goingForward = false;
      if (_kept(_view)) _forward.add(_view);
      _view = _history.removeLast();
    });
    _closeMenu();
  }

  /// Back to the screen Back just left.
  void _goForward() {
    if (_forward.isEmpty) return;
    _movedOn();
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
    _capture();
    setState(() {
      _goingBack = false;
      _goingForward = true;
      if (_kept(_view)) _history.add(_view);
      _view = _forward.removeLast();
    });
    _closeMenu();
  }


  /// The Inbox, optionally scrolled to the item the person tapped.
  void _openInbox([String? focus]) {
    _show(const _View(_Kind.inbox));
    if (focus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(inboxFocusProvider.notifier).focus(focus);
      });
    }
  }

  void _openMission(String projectId, String projectName, String missionId) =>
      _show(_View(_Kind.mission, projectId: projectId, projectName: projectName, missionId: missionId));

  Widget _menuButton({bool wide = false}) {
    // What waits on the person shows on the way in, wherever they are. With the menu beside it, its own Inbox row already says it.
    final waiting = wide && _sidebar ? 0 : ref.watch(inboxCountProvider), counted = waiting > 99 ? '99+' : '$waiting';
    final apple = isApple(context);
    final name = context.tr(!wide ? 'Menu' : _sidebar ? 'Hide sidebar' : 'Show sidebar');
    final says = waiting == 0 ? null : [name, context.tr('Needs you'), counted].join(', ');
    final button = wide
        ? _RoundButton(
            key: const ValueKey('toggle-sidebar'),
            tooltip: name,
            says: says,
            onTap: () {
              HapticFeedback.selectionClick();
              _setSidebar(!_sidebar);
            },
            icon: apple ? CupertinoIcons.sidebar_left : Icons.view_sidebar_outlined,
          )
        : _RoundButton(
      key: const ValueKey('open-menu'),
      tooltip: name,
      says: says,
      onTap: _openMenu,
      icon: apple ? CupertinoIcons.line_horizontal_3 : Icons.menu,
      // During a swipe back the menu's lines fold into Back with the finger.
      morph: _morph,
      chevron: apple,
    );
    // As big, and in the middle of the bar, with a number on it as without.
    final place = SizedBox.square(dimension: 48, child: button);
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Center(
        widthFactor: 1,
        child: waiting == 0
            ? place
            : Badge(
                key: const ValueKey('menu-badge'),
                label: ExcludeSemantics(child: Text(counted)),
                offset: const Offset(-2, 2),
                child: place,
              ),
      ),
    );
  }

  /// The main area. Going back, the screen seen before slides in from the
  /// left (as iOS's back); other moves stay instant.
  Widget _stage({required bool wide}) {
    final reduce = MediaQuery.of(context).disableAnimations;
    // A swipe from the left edge goes back. The edge strip sits over the
    // screen, so it wins over a board's or a chart's own horizontal drags.
    return EdgeNavigation(
      onBack: _history.isEmpty || _menuOpen ? null : _back,
      // The edge strip runs the same interactive swipe as the rest of the screen.
      onBackStart: _backDragStart,
      onBackUpdate: (dx) => _backDragUpdate(dx, MediaQuery.sizeOf(context).width),
      onBackEnd: _backDragEnd,
      child: AnimatedSwitcher(
      duration: (_goingBack || _goingForward) && !reduce ? const Duration(milliseconds: 280) : Duration.zero,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOutCubic,
      layoutBuilder: (current, previous) => Stack(children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final incoming = child.key == _stageKey(_view);
        if (!_goingBack && !_goingForward) return child;
        // A screen swiped away already left with the finger, and the one it
        // led to was already there underneath: no slide, no jump.
        if (_swipedOut) return incoming ? child : Offstage(child: child);
        // Back: the screen before comes in from the left; Forward mirrors it.
        final side = _goingBack ? 1.0 : -1.0;
        return incoming
            ? SlideTransition(
                position: Tween(begin: Offset(-.28 * side, 0), end: Offset.zero).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              )
            : SlideTransition(
                position: Tween(begin: Offset(side, 0), end: Offset.zero).animate(animation),
                // The screen left fades as it goes, the one coming clears up.
                child: FadeTransition(opacity: Tween(begin: .5, end: 1.0).animate(animation), child: child),
              );
      },
      child: KeyedSubtree(key: _stageKey(_view), child: _main(wide: wide)),
      ),
    );
  }

  /// One screen per place: a project's sections share it (they switch in place).
  Key _stageKey(_View v) => ValueKey('${v.kind.name}|${v.projectId}|${v.missionId}');

  Widget _main({required bool wide}) {
    final menu = _menuButton(wide: wide);
    final v = _view;
    switch (v.kind) {
      case _Kind.mission:
        final chat = SaysWhatWaits.own(NoticeAddress(NoticePlace.mission, project: v.projectId!, id: v.missionId!), child: ProjectLive(
          key: ValueKey('live-${v.projectId}'),
          projectId: v.projectId!,
          child: MissionsScreen(
            key: ValueKey('chat-${v.missionId}'),
            projectId: v.projectId!,
            projectName: v.projectName!,
            initialMissionId: v.missionId,
            detailOnly: true,
            asPage: true,
            // Wide: the menu's button sits on the list beside the chat.
            leading: wide ? const SizedBox(width: 8) : menu,
            // A branch opens as its own screen, in the history like any mission.
            onOpenMission: (id) => _openMission(v.projectId!, v.projectName!, id),
          ),
        ));
        // A wide tablet keeps the project's missions beside the chat, as
        // Mail keeps a mailbox beside the message.
        if (wide) return _beside(v, chat);
        // A mission belongs to its project: the project's places stay one tap
        // away under the composer (Missions leads back to the project's list).
        return Scaffold(
          // The chat runs under the icons: they float on the conversation.
          extendBody: true,
          backgroundColor: Colors.transparent,
          body: chat,
          bottomNavigationBar: !_hasSections(v)
              ? null
              : ProjectSectionsBar(
                  selected: 0,
                  onSelect: (i) => _show(_View(_Kind.project, projectId: v.projectId, projectName: v.projectName, section: i)),
                ),
        );
      case _Kind.project:
        if (wide && v.section == 0) {
          // Its newest mission takes the room once the list loads; with none
          // yet, a new mission there.
          final empty = _emptyProjects.contains(v.projectId);
          return _beside(
            v,
            empty
                ? _ComposeView(
                    key: ValueKey('compose-${v.projectId}'),
                    leading: const SizedBox(width: 8),
                    projectId: v.projectId,
                    onOpenInbox: _openInbox,
                    onStarted: (pid, name, cid) {
                      _openMission(pid, name, cid);
                      unawaited(_loadRecents());
                    },
                  )
                : const SizedBox.expand(),
          );
        }
        return ProjectShell(
          key: ValueKey('project-${v.projectId}'),
          projectId: v.projectId!,
          projectName: v.projectName!,
          initialSection: v.section,
          // A section the person moves to is a screen they saw: Back returns to it.
          onSection: (i) {
            if (i != _view.section) _show(_View(_Kind.project, projectId: v.projectId, projectName: v.projectName, section: i));
          },
          leading: menu,
          sectionsInMenu: wide,
          onOpenMission: (id) => _openMission(v.projectId!, v.projectName!, id),
          onMissionsLoaded: (missions) => _missionsLoaded(v.projectId!, v.projectName!, missions),
        );
      case _Kind.inbox:
        return Scaffold(
          appBar: AppNavBar(floating: true, title: AppText('Needs you'), leading: menu, actions: const [LinkPill()]),
          body: InboxScreen(onOpenMission: _openMission, onOpenSchedule: () => _show(const _View(_Kind.schedule))),
        );
      case _Kind.schedule:
        return ScheduleScreen(leading: menu, onOpenMission: _openMission);
      case _Kind.all:
        return Scaffold(
          appBar: AppNavBar(floating: true, title: AppText('Missions'), leading: menu, actions: const [LinkPill()]),
          body: const AllMissionsScreen(),
        );
      case _Kind.compose:
        return _ComposeView(
          from: v.projectId,
          leading: menu,
          onOpenInbox: _openInbox,
          onMenu: wide && _sidebar ? null : (wide ? () => _setSidebar(true) : _openMenu),
          onStarted: (pid, name, cid) {
            _openMission(pid, name, cid);
            unawaited(_loadRecents());
          },
        );
    }
  }

  /// A project's missions as a column beside [pane] (wide tablets).
  Widget _beside(_View v, Widget pane) {
    final c = context.colors;
    return Row(
      children: [
        SizedBox(
          width: 340,
          child: ProjectShell(
            key: ValueKey('list-${v.projectId}'),
            projectId: v.projectId!,
            projectName: v.projectName!,
            leading: _menuButton(wide: true),
            listOnly: true,
            current: v.kind == _Kind.mission ? v.missionId : null,
            onOpenMission: (id) => _openMission(v.projectId!, v.projectName!, id),
            onMissionsLoaded: (missions) => _missionsLoaded(v.projectId!, v.projectName!, missions),
          ),
        ),
        VerticalDivider(width: 0.5, thickness: 0.5, color: c.border),
        Expanded(child: pane),
      ],
    );
  }

  /// A recent mission's actions (long press), the same sheet a project's
  /// list opens. Archiving or trashing the open mission leaves it.
  Future<void> _organize(_Recent r) async {
    final result = await showMissionActions(context, ref, missionId: r.id, title: r.title, onUndone: () { if (mounted) _loadRecents(); });
    if (!mounted || result == null) return;
    // An archived or trashed mission leaves the navigation (and reloads the
    // list) by itself, through missionsGone.
    if (result == MissionActionResult.archived || result == MissionActionResult.trashed) return;
    await _loadRecents();
  }

  Widget _panel({required bool wide}) => _MenuPanel(
    view: _view,
    wide: wide,
    onSection: (p, i) => _show(_View(_Kind.project, projectId: p.id, projectName: p.name, section: i)),
    recents: _recents,
    loading: _loadingRecents,
    onProject: (p) => _show(_View(_Kind.project, projectId: p.id, projectName: p.name)),
    onMission: (r) => _openMission(r.projectId, r.projectName, r.id),
    onOrganize: _organize,
    onAll: () => _show(const _View(_Kind.all)),
    onInbox: () => _openInbox(),
    onSchedule: () => _show(const _View(_Kind.schedule)),
    onCompose: () => _show(_View(_Kind.compose, projectId: _view.projectId, projectName: _view.projectName)),
    onSettings: () {
      _closeMenu();
      pushScreen(context, (_) => const SettingsScreen());
    },
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(composeRequestProvider, (_, pid) {
      if (pid == null) return;
      ref.read(composeRequestProvider.notifier).clear();
      _show(_View(_Kind.compose, projectId: pid, projectName: _view.projectName));
    });
    ref.listen(linkStateProvider, (prev, next) {
      if (next.asData?.value == LinkState.online && prev?.asData?.value != LinkState.online) {
        unawaited(_loadRecents());
      }
    });
    final size = MediaQuery.sizeOf(context);
    if (_usableWidth >= _splitWidth) {
      final reduce = MediaQuery.of(context).disableAnimations;
      return SafeArea(
        top: false,
        bottom: false,
        child: Row(
          children: [
            // The menu folds away to the left (its button, top left, brings it
            // back); laid out at its full width throughout, so nothing reflows.
            AnimatedContainer(
              key: const ValueKey('shell-sidebar'),
              duration: reduce ? Duration.zero : const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              width: _sidebar ? 320.5 : 0,
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.centerRight,
                  minWidth: 320.5,
                  maxWidth: 320.5,
                  child: Row(children: [
                    SizedBox(width: 320, child: ExcludeFocus(excluding: !_sidebar, child: _panel(wide: true))),
                    VerticalDivider(width: 0.5, thickness: 0.5, color: context.colors.border),
                  ]),
                ),
              ),
            ),
            Expanded(child: _stage(wide: true)),
          ],
        ),
      );
    }
    final menuWidth = size.width * _menuFraction;
    final c = context.colors;
    return PopScope(
      canPop: !_menuOpen && _history.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_menuOpen) {
          _closeMenu();
        } else {
          _back();
        }
      },
      child: ColoredBox(
        color: c.backgroundDeep,
        child: GestureDetector(
          // Swipe right anywhere to open the menu, left to close it.
          behavior: HitTestBehavior.translucent,
          // The menu follows the finger from the first move, and a flick
          // decides by its direction (as UIKit's interactive transitions).
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: _swipeStart,
          onHorizontalDragUpdate: _swipeUpdate,
          onHorizontalDragCancel: _swipeCancel,
          onHorizontalDragEnd: _swipeEnd,
          child: Stack(
            children: [
              // The menu is painted only while it shows: closed, nothing of it
              // may show through the screen (the strip a keyboard uncovers).
              AnimatedBuilder(
                animation: _menu,
                builder: (context, child) => Offstage(offstage: _menu.value == 0, child: child),
                // Its first places are where the strip would be.
                child: SaysWhatWaits(isQuiet: true, child: RepaintBoundary(child: SizedBox(width: menuWidth, child: _panel(wide: false)))),
              ),
              // Only a translation and a fade change per frame: the chat is
              // its own layer (no repaint), its corners and edge shadow are
              // fixed while open, so the slide stays smooth on a phone's web view.
              AnimatedBuilder(
                animation: _menu,
                builder: (context, child) {
                  final t = _menu.value;
                  final moved = t > 0;
                  return Transform.translate(
                    offset: Offset(menuWidth * t, 0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(moved ? 28 : 0),
                        boxShadow: moved ? const [BoxShadow(color: Color(0x59000000), blurRadius: 14, offset: Offset(-4, 0))] : null,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(moved ? 28 : 0),
                        child: Semantics(
                          container: true,
                          child: Stack(
                            children: [
                              child!,
                              if (moved)
                                Positioned.fill(
                                  // Nothing of the screen can be pressed meanwhile: who hears it is told only this.
                                  child: BlockSemantics(
                                    child: Semantics(
                                      button: true,
                                      label: context.tr('Close the menu'),
                                      child: GestureDetector(
                                        onTap: _closeMenu,
                                        child: ColoredBox(color: Colors.black.withValues(alpha: .28 * t)),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
                // Opaque: screens that float their bars over the content leave
                // no hole for what lies under the stage.
                // Swiping back, the screen follows the finger (a translation
                // only: no relayout, no repaint).
                // Under it, the screen the swipe leads to (its picture from when
                // the person left it) comes in a little behind, dimmed, as iOS.
                child: AnimatedBuilder(
                  animation: _backDrag,
                  builder: (context, child) {
                    final v = _backDrag.value;
                    final under = v > 0 ? _shotOf(_history.lastOrNull) : v < 0 ? _shotOf(_forward.lastOrNull) : null;
                    final rest = 1 - v.abs();
                    final band = MediaQuery.paddingOf(context).top + 64;
                    // The section icons' band at the bottom stays too.
                    final foot = MediaQuery.paddingOf(context).bottom + 64;
                    return Stack(
                      children: [
                        if (under != null) ...[
                          // It clears up as it comes: from half-seen to whole.
                          Positioned.fill(
                            key: const ValueKey('swipe-underlay'),
                            child: Opacity(
                              opacity: .45 + .55 * (1 - rest),
                              child: Transform.translate(
                                offset: Offset(-size.width * .3 * rest * v.sign, 0),
                                child: RawImage(image: under, fit: BoxFit.cover, alignment: Alignment.topLeft),
                              ),
                            ),
                          ),
                          Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: .22 * rest)))),
                          // The header stays put above (the leaving screen's
                          // buttons): the picture's own header is not shown twice.
                          Positioned(left: 0, right: 0, top: 0, height: band, child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor)),
                          if (_hasSections(_view)) Positioned(left: 0, right: 0, bottom: 0, height: foot, child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor)),
                        ],
                        // The leaving screen fades as it goes (opacity and a
                        // translation only: the compositor's, smooth on a web view).
                        Transform.translate(
                          offset: Offset(size.width * v, 0),
                          // The content fades as it goes; its header band does
                          // not (the header stays, as a system bar).
                          child: ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (rect) => LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                const Color(0xFF000000),
                                const Color(0xFF000000),
                                Color.fromRGBO(0, 0, 0, 1 - .5 * v.abs()),
                                Color.fromRGBO(0, 0, 0, 1 - .5 * v.abs()),
                                Color(_hasSections(_view) ? 0xFF000000 : 0x00000000).withValues(alpha: _hasSections(_view) ? 1 : 1 - .5 * v.abs()),
                              ],
                              stops: [
                                0,
                                (band / rect.height).clamp(0.0, 1.0),
                                ((band + 24) / rect.height).clamp(0.0, 1.0),
                                ((rect.height - foot - 24) / rect.height).clamp(0.0, 1.0),
                                ((rect.height - foot) / rect.height).clamp(0.0, 1.0),
                              ],
                            ).createShader(rect),
                            child: DecoratedBox(
                            decoration: BoxDecoration(
                              boxShadow: v != 0 ? [BoxShadow(color: const Color(0x40000000), blurRadius: 14, offset: Offset(v > 0 ? -4 : 4, 0))] : null,
                            ),
                            child: child,
                          ),
                          ),
                        ),
                      ],
                    );
                  },
                  child: RepaintBoundary(key: _stageShot, child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor, child: SwipeRelay(onStart: _swipeStart, onUpdate: _swipeUpdate, onEnd: _swipeEnd, onCancel: _swipeCancel, child: SwipeHeaderScope(drag: _backDrag, child: _stage(wide: false))))),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A round floating button (menu, settings, search), as the system's
/// glass controls: it sinks under the finger.
class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool filled;
  final double size;

  /// The menu button only: drawn as lines that fold into Back with [morph].
  final Animation<double>? morph;
  final bool chevron;

  /// What a reader is told instead of [tooltip].
  final String? says;
  const _RoundButton({super.key, required this.icon, required this.tooltip, this.onTap, this.filled = false, this.size = 44, this.morph, this.chevron = true, this.says});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: tooltip,
      // Its label says it: a browser would say both.
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: says ?? tooltip,
        child: Pressable(
          onTap: onTap,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: filled ? c.primary : c.surfaceAlt,
              shape: BoxShape.circle,
              border: filled ? null : Border.all(color: c.border, width: 0.5),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .18), blurRadius: 12, offset: const Offset(0, 4))],
            ),
            child: morph == null
                ? Icon(icon, size: size * .45, color: filled ? c.onPrimary : c.textPrimary)
                : Center(
                    child: AnimatedBuilder(
                      animation: morph!,
                      builder: (context, _) => MenuBackIcon(progress: max(0.0, morph!.value), size: size * .5, color: filled ? c.onPrimary : c.textPrimary, chevron: chevron),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The side menu: projects, recent missions, the rest of Specrails; settings
/// and a new mission float at its foot.
class _MenuPanel extends ConsumerStatefulWidget {
  final _View view;

  /// Beside the main area (wide tablets): the open project's places
  /// (Missions · Board · Analytics) nest under it, as a folder's in Files.
  final bool wide;
  final void Function(Project project, int section) onSection;
  final List<_Recent> recents;
  final bool loading;
  final ValueChanged<Project> onProject;
  final ValueChanged<_Recent> onMission, onOrganize;
  final VoidCallback onAll, onInbox, onSchedule, onCompose, onSettings;
  const _MenuPanel({
    required this.view,
    required this.wide,
    required this.onSection,
    required this.recents,
    required this.loading,
    required this.onProject,
    required this.onMission,
    required this.onOrganize,
    required this.onAll,
    required this.onInbox,
    required this.onSchedule,
    required this.onCompose,
    required this.onSettings,
  });
  @override
  ConsumerState<_MenuPanel> createState() => _MenuPanelState();
}

class _MenuPanelState extends ConsumerState<_MenuPanel> {
  bool _projectsOpen = true;

  // ── Search: everything Desktop's MCP can search, in place of the menu ──
  final _query = TextEditingController();
  final _queryFocus = FocusNode();
  Timer? _debounce;
  int _searchEpoch = 0;
  SearchResults? _results;
  bool _loadingResults = false;

  bool get _searching => _query.text.trim().isNotEmpty;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  void _onQuery(String _) {
    _debounce?.cancel();
    final q = _query.text.trim();
    if (q.isEmpty) {
      setState(() {
        _results = null;
        _loadingResults = false;
      });
      return;
    }
    setState(() => _loadingResults = true);
    _debounce = Timer(const Duration(milliseconds: 300), () => _runSearch(q));
  }

  Future<void> _runSearch(String q) async {
    final client = ref.read(mcpClientProvider);
    final projects = ref.read(projectsProvider).asData?.value ?? const <Project>[];
    final epoch = ++_searchEpoch;
    if (client == null) {
      setState(() {
        _results = SearchResults(q, {
          SearchKind.project: [
            for (final p in projects)
              if (p.name.toLowerCase().contains(q.toLowerCase())) SearchHit(kind: SearchKind.project, title: p.name, projectId: p.id, projectName: p.name),
          ],
        });
        _loadingResults = false;
      });
      return;
    }
    final results = await searchEverything(client, projects, q);
    if (!mounted || epoch != _searchEpoch) return;
    setState(() {
      _results = results;
      _loadingResults = false;
    });
  }

  void _clearSearch() {
    _query.clear();
    _onQuery('');
    _queryFocus.unfocus();
  }

  Widget _searchField(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: c.surfaceAlt,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: c.border, width: 0.5),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .18), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      padding: const EdgeInsets.only(left: 14, right: 6),
      child: Row(
        children: [
          Icon(apple ? CupertinoIcons.search : Icons.search, size: 19, color: c.textMuted),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              key: const ValueKey('menu-search-field'),
              controller: _query,
              focusNode: _queryFocus,
              onChanged: _onQuery,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 17, color: c.textPrimary, letterSpacing: apple ? -0.4 : 0),
              decoration: InputDecoration(
                isCollapsed: true,
                // The pill around it is the field's shape.
                filled: false,
                border: InputBorder.none,
                // Smaller before it is cut: one word, on a small phone with large letters.
                hint: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: AppText('Search', style: TextStyle(color: c.textMuted, fontSize: 17)),
                ),
              ),
            ),
          ),
          if (_searching)
            IconButton(
              key: const ValueKey('menu-search-clear'),
              tooltip: context.tr('Clear'),
              visualDensity: VisualDensity.compact,
              icon: Icon(apple ? CupertinoIcons.xmark_circle_fill : Icons.cancel, size: 19, color: c.textMuted),
              onPressed: _clearSearch,
            ),
        ],
      ),
    );
  }

  /// The results, grouped by kind: projects, missions, specs, runs and
  /// files, each row saying where it lives.
  List<Widget> _searchResults(
    BuildContext context,
    Widget Function({required Widget child, Widget? leading, Widget? trailing, required VoidCallback onTap, VoidCallback? onLongPress, bool selected, Key? key}) row,
    Widget Function(String text, {Widget? trailing, VoidCallback? onTap}) header,
  ) {
    final c = context.colors;
    final apple = isApple(context);
    final results = _results;
    if (results == null || (_loadingResults && results.query != _query.text.trim() && results.isEmpty)) {
      return [const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))];
    }
    if (results.isEmpty) {
      return [
        if (_loadingResults) const LinearProgressIndicator(minHeight: 2),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
          child: AppText('Nothing matches.', key: const ValueKey('menu-search-empty'), textAlign: TextAlign.center, style: TextStyle(color: c.textMuted)),
        ),
      ];
    }
    IconData icon(SearchKind kind) => switch (kind) {
          SearchKind.project => apple ? CupertinoIcons.folder : Icons.folder_outlined,
          SearchKind.mission => apple ? CupertinoIcons.chat_bubble_2 : Icons.forum_outlined,
          SearchKind.spec => apple ? CupertinoIcons.doc_text : Icons.description_outlined,
          SearchKind.file => apple ? CupertinoIcons.chevron_left_slash_chevron_right : Icons.code,
        };
    String title(SearchKind kind) => context.tr(switch (kind) {
          SearchKind.project => 'Projects',
          SearchKind.mission => 'Missions',
          SearchKind.spec => 'Specs',
          SearchKind.file => 'Files',
        });
    return [
      if (_loadingResults) const LinearProgressIndicator(minHeight: 2),
      for (final kind in SearchKind.values)
        if (results.of(kind).isNotEmpty) ...[
          header(title(kind)),
          for (final hit in results.of(kind))
            row(
              key: ValueKey('search-${kind.name}-${hit.projectId}-${hit.id ?? hit.title}'),
              leading: Icon(icon(kind)),
              onTap: () => _openHit(hit),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(hit.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if ((hit.detail ?? hit.projectName) != null)
                    Text(
                      [if (hit.kind != SearchKind.project && hit.projectName != null) hit.projectName!, if (hit.detail != null) hit.detail!].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.textMuted, letterSpacing: 0),
                    ),
                ],
              ),
            ),
        ],
    ];
  }

  void _openHit(SearchHit hit) {
    final pid = hit.projectId;
    _queryFocus.unfocus();
    switch (hit.kind) {
      case SearchKind.project:
        final project = (ref.read(projectsProvider).asData?.value ?? const <Project>[]).where((p) => p.id == pid).firstOrNull;
        if (project != null) widget.onProject(project);
      case SearchKind.mission:
        if (pid == null || hit.id == null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText('This mission has no project: open it on Desktop.')));
          return;
        }
        widget.onMission(_Recent(hit.id!, hit.title, pid, hit.projectName ?? '', hit.status == 'running'));
      case SearchKind.spec:
        final number = int.tryParse(hit.id ?? '');
        if (pid == null || number == null) return;
        final name = hit.title.contains(' · ') ? hit.title.substring(hit.title.indexOf(' · ') + 3) : hit.title;
        final project = hit.projectName ?? '';
        openSpecScreen(
          context,
          projectId: pid,
          specId: number,
          ticket: Ticket(id: number, title: name, description: '', status: hit.status ?? 'todo', labels: const []),
          onOpenMission: (id) => widget.onMission(_Recent(id, '', pid, project, false)),
        );
      case SearchKind.file:
        if (pid == null || hit.id == null) return;
        pushScreen(
          context,
          (_) => hit.repository != null
              ? CodeFileScreen(projectId: pid, repository: hit.repository!, path: hit.id!)
              : CodeExplorerScreen(projectId: pid),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    final projects = ref.watch(projectsProvider).asData?.value ?? const <Project>[];
    final demo = ref.watch(demoModeProvider);
    final desktop = ref.watch(desktopProvider);
    final inbox = ref.watch(inboxCountProvider);
    final cloud = ref.watch(sourceProvider) == DataSource.cloud, onlyReads = ref.watch(onlyReadsProvider), starts = ref.watch(startsMissionsProvider), organizes = ref.watch(organizesMissionsProvider);
    // Whose cloud it is: the name of the person on GitHub. That it is the cloud, the light beside it says.
    final person = cloud ? ref.watch(cloudProvider.select((view) => view.state.account)) : null;
    // The Demo pill beside it says it is a demo.
    final title = demo ? 'Specrails' : cloud ? person ?? context.tr('Cloud') : (desktop?.hubName ?? 'Specrails');

    Widget header(String text, {Widget? trailing, VoidCallback? onTap}) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 16, 8),
        child: Row(
          children: [
            Expanded(child: Text(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.textMuted))),
            ?trailing,
          ],
        ),
      ),
    );

    Widget row({required Widget child, Widget? leading, Widget? trailing, required VoidCallback onTap, VoidCallback? onLongPress, bool selected = false, Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Material(
        color: selected ? c.surfaceAlt : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          onLongPress: onLongPress == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  onLongPress();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  if (leading != null) ...[IconTheme.merge(data: IconThemeData(color: c.textMuted, size: 22), child: leading), const SizedBox(width: 14)],
                  Expanded(
                    child: DefaultTextStyle.merge(
                      style: TextStyle(fontSize: 17, color: c.textPrimary, letterSpacing: apple ? -0.4 : 0),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: child,
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final chevron = Icon(apple ? CupertinoIcons.chevron_forward : Icons.chevron_right, size: 17, color: c.textMuted.withValues(alpha: .7));
    final recents = widget.recents.take(8).toList(), manager = onlyReads ? null : ref.watch(connectionManagerProvider);
    final isAway = manager != null && (ref.watch(steadyLinkProvider).asData?.value ?? manager.currentLink) != LinkState.online;
    // The project on show, wide: its places listed under it.
    final v = widget.view;
    bool open(Project p) => widget.wide && (v.kind == _Kind.project || v.kind == _Kind.mission) && v.projectId == p.id;
    final section = v.kind == _Kind.mission ? 0 : v.section;
    final places = [
      (apple ? CupertinoIcons.chat_bubble_2 : Icons.forum_outlined, 'Missions'),
      (apple ? CupertinoIcons.square_grid_2x2 : Icons.view_kanban_outlined, 'Board'),
      (apple ? CupertinoIcons.chart_bar : Icons.insights_outlined, 'Analytics'),
    ];

    return Material(
      color: c.backgroundDeep,
      child: SafeArea(
        right: false,
        child: Stack(
          children: [
            // No pull-to-refresh here (it reads as a web page): Recents
            // reload each time the menu opens, and follow what moves while it
            // is. Nor any bounce past the top.
            ListView(
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 110),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 12, 0),
                    child: Row(
                      children: [
                        Expanded(
                          // The light beside it says that it is the cloud and how recent it is, for whoever does not see them.
                          child: ExcludeSemantics(
                            excluding: cloud && person == null,
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: apple ? -0.6 : 0, color: c.textPrimary),
                            ),
                          ),
                        ),
                        // The only place that says what the phone reads from: everywhere else it looks the same.
                        cloud ? const CloudLight() : const LinkPill(),
                      ],
                    ),
                  ),
                  if (cloud) const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: ExcludeSemantics(child: CloudFreshness())),
                  if (_searching) ..._searchResults(context, row, header)
                  else ...[
                  // What waits on the person comes first.
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: row(
                      key: const ValueKey('menu-inbox'),
                      leading: Icon(apple ? CupertinoIcons.tray : Icons.inbox_outlined),
                      selected: widget.view.kind == _Kind.inbox,
                      onTap: widget.onInbox,
                      trailing: inbox > 0 ? Badge(label: Text(inbox > 99 ? '99+' : '$inbox')) : chevron,
                      child: const AppText('Needs you', maxLines: 4),
                    ),
                  ),
                  if (ref.watch(schedulesProvider))
                    row(
                      key: const ValueKey('menu-schedule'),
                      leading: Icon(apple ? CupertinoIcons.calendar : Icons.event_outlined),
                      selected: widget.view.kind == _Kind.schedule,
                      onTap: widget.onSchedule,
                      trailing: chevron,
                      child: const AppText('Scheduled', maxLines: 4),
                    ),
                  header(
                    context.tr('Projects'),
                    onTap: () => setState(() => _projectsOpen = !_projectsOpen),
                    trailing: AnimatedRotation(
                      turns: _projectsOpen ? 0 : .5,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(apple ? CupertinoIcons.chevron_up : Icons.expand_less, size: 16, color: c.textMuted),
                    ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: _projectsOpen
                        ? Column(
                            children: [
                              for (final group in projectsByProfile(projects)) ...[
                                if (group.profile case final profile?)
                                  Padding(
                                    key: ValueKey('menu-profile-$profile'),
                                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
                                    child: Align(
                                      alignment: AlignmentDirectional.centerStart,
                                      child: Text(profile, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.textMuted)),
                                    ),
                                  ),
                                for (final p in group.projects) ...[
                                row(
                                  key: ValueKey('menu-project-${p.id}'),
                                  leading: Icon(apple
                                      ? (open(p) ? CupertinoIcons.folder_open : CupertinoIcons.folder)
                                      : (open(p) ? Icons.folder_open_outlined : Icons.folder_outlined)),
                                  trailing: open(p) ? null : chevron,
                                  selected: !widget.wide && widget.view.kind == _Kind.project && widget.view.projectId == p.id,
                                  onTap: () => widget.onProject(p),
                                  child: Text(p.name, style: open(p) ? const TextStyle(fontWeight: FontWeight.w600) : null),
                                ),
                                if (open(p))
                                  for (final (i, place) in places.indexed)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 22),
                                      child: row(
                                        key: ValueKey('menu-section-${p.id}-$i'),
                                        leading: Icon(place.$1),
                                        selected: section == i,
                                        onTap: () => widget.onSection(p, i),
                                        child: Text(context.tr(place.$2)),
                                      ),
                                    ),
                                ],
                              ],
                            ],
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                  header(context.tr('Recents')),
                  if (recents.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                      child: widget.loading
                          ? const Align(alignment: Alignment.centerLeft, child: CircularProgressIndicator.adaptive(strokeWidth: 2))
                          : AppText(
                              isAway
                                  ? 'Connection lost. Trying again…'
                                  : starts
                                  ? 'No missions yet. Start one with the pencil.'
                                  : 'No missions yet.',
                              style: TextStyle(color: c.textMuted),
                            ),
                    ),
                  for (final r in recents)
                    row(
                      key: ValueKey('menu-mission-${r.id}'),
                      selected: widget.view.kind == _Kind.mission && widget.view.missionId == r.id,
                      onTap: () => widget.onMission(r),
                      // As in a project's mission list: a long press opens the
                      // mission's actions (rename, favorite, archive, trash).
                      onLongPress: organizes ? () => widget.onOrganize(r) : null,
                      trailing: r.running
                          ? Container(width: 9, height: 9, margin: const EdgeInsets.only(left: 8), decoration: BoxDecoration(color: c.info, shape: BoxShape.circle))
                          : null,
                      child: Text(r.title),
                    ),
                  if (widget.recents.isNotEmpty)
                    row(
                      key: const ValueKey('menu-all-missions'),
                      onTap: widget.onAll,
                      trailing: chevron,
                      child: AppText('See all', style: TextStyle(color: c.textMuted)),
                    ),
                  ],
                ],
              ),
            // The list goes out of sight before them: it is not read between them.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 88 + MediaQuery.viewInsetsOf(context).bottom,
              child: CustomPaint(painter: FadesOut(c.backgroundDeep)),
            ),
            // Settings, Search and New mission on one line: their
            // centres on the new-mission composer's beside the menu. With the
            // keyboard up (searching) the line rides on it.
            Positioned(
              left: 16,
              right: 16,
              bottom: composerRestGap + MediaQuery.viewInsetsOf(context).bottom,
              child: Row(
                children: [
                  _RoundButton(
                    key: const ValueKey('menu-settings'),
                    tooltip: context.tr('Settings'),
                    icon: apple ? CupertinoIcons.gear : Icons.settings_outlined,
                    onTap: widget.onSettings,
                    size: 52,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: _searchField(context)),
                  if (starts) ...[
                    const SizedBox(width: 10),
                    _RoundButton(
                      key: const ValueKey('menu-new-mission'),
                      tooltip: context.tr('New mission'),
                      icon: apple ? CupertinoIcons.square_pencil : Icons.edit_square,
                      onTap: widget.onCompose,
                      filled: true,
                      size: 56,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A new mission, as a fresh chat: the mark, a question, and the composer.
/// The first message creates the mission in the chosen project and opens it.
/// The new-mission composer's height and the gap under it (above the safe
/// area); the menu's round buttons line up with it.
const composerHeight = 54.0;
const composerRestGap = 8.0;

class _ComposeView extends ConsumerStatefulWidget {
  final Widget leading;

  /// The project it starts in (a project with no missions yet, wide).
  final String? projectId;

  /// The project they were in: the first one that is offered, unless what they had half written says another.
  final String? from;
  final void Function(String projectId, String projectName, String missionId) onStarted;
  final void Function([String? focus]) onOpenInbox;

  /// Shows the menu; null when it is already beside.
  final VoidCallback? onMenu;
  const _ComposeView({super.key, required this.leading, required this.onStarted, required this.onOpenInbox, this.projectId, this.from, this.onMenu});
  @override
  ConsumerState<_ComposeView> createState() => _ComposeViewState();
}

class _ComposeViewState extends ConsumerState<_ComposeView> {
  final _draft = TextEditingController();
  String? _projectId;

  /// The engine the new mission starts on (null: the project's first provider, its default model).
  ModelChoice? _choice;

  /// What is written for the new mission outlives this screen, and the page.
  late final Drafts _allDrafts;
  late MissionDrafts _drafts;

  /// Photos and files picked before the mission exists: they upload to it
  /// once it is created, and go with the first message.
  List<PickedFile> get _picked => _drafts.picked;
  bool get _sending => _drafts.isStarting;

  @override
  void initState() {
    super.initState();
    _allDrafts = ref.read(draftsProvider)..addListener(_onDrafts);
    ref.listenManual(missionOutboxProvider, (before, outbox) {
      _drafts = outbox.drafts;
      // The same computer, through another link.
      if (identical(before?.drafts, _drafts)) return;
      final fresh = _drafts.fresh;
      _projectId = widget.projectId ?? fresh?.project ?? widget.from;
      _choice = fresh?.provider == null ? null : ModelChoice(fresh!.provider!, model: fresh.model, effort: fresh.effort);
      _draft.text = fresh?.text ?? '';
    }, fireImmediately: true);
    _draft.addListener(() {
      if (_draft.text != (_drafts.fresh?.text ?? '')) _keep();
    });
  }

  /// With the project that is on the screen: by the time it is read again, another may be the first one.
  void _keep() => _drafts.fresh = _draft.text.isEmpty
      ? null
      : (text: _draft.text, project: _project(ref.read(projectsProvider).asData?.value ?? const [])?.id ?? _projectId, provider: _choice?.provider, model: _choice?.model, effort: _choice?.effort);

  void _onDrafts() => setState(() {
    final text = _drafts.fresh?.text ?? '';
    if (text != _draft.text) _draft.text = text;
  });

  List<String> _agents(Project project) => agentsToOffer(project.providers, _place(project));

  /// The one they chose, while the computer where it begins has that agent.
  ModelChoice _engine(Project project) {
    final agents = _agents(project);
    return _choice != null && agents.contains(_choice!.provider) ? _choice! : ModelChoice(agents.first);
  }

  List<OrderPlace> _places(Project project) => ref.read(missionPlacesProvider(project.id)).value ?? const [];

  /// Through the cloud, the computer where it begins. Null: with one connected directly, or when none can take it.
  OrderPlace? _place(Project project) => missionPlaceOf(_places(project), ref.read(missionComputerProvider));

  Future<void> _pickComputer(Project project) async {
    HapticFeedback.selectionClick();
    final current = _place(project), picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.colors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
      // The letters can be compared from here: what each one takes follows it.
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppListSection(
            header: context.tr('Computer'),
            children: [
              for (final place in ref.watch(missionPlacesProvider(project.id)).value ?? const <OrderPlace>[]) ...[
                AppListTile(
                  key: ValueKey('compose-computer-${place.id}'),
                  navigates: false,
                  leading: Icon(isApple(context) ? CupertinoIcons.device_laptop : Icons.laptop, color: place.why == null ? null : context.colors.textMuted),
                  title: Text(orderComputer(context, place.name)),
                  subtitle: Text(placeWhyWords(context, place) ?? placeSeenWords(context, place)),
                  trailing: place.id == current?.id ? Icon(isApple(context) ? CupertinoIcons.checkmark_alt : Icons.check, size: 20) : null,
                  onTap: place.why == null ? () => Navigator.pop(ctx, place.id) : null,
                ),
                if (!place.compared) Padding(padding: const EdgeInsets.only(left: 40), child: ComparePlace(place)),
              ],
            ],
          ),
        ),
      ),
      ),
    );
    if (picked == null || picked == current?.id || !mounted) return;
    unawaited(ref.read(missionComputerProvider.notifier).choose(picked));
    // Its models are its own: from its default again, with the same agent.
    if (_choice case final choice?) setState(() => _choice = ModelChoice(choice.provider));
    _keep();
  }

  Future<void> _pickModel(Project project) async {
    final repo = ref.read(missionRepositoryProvider);
    if (repo == null) return;
    final picked = await showModelPicker(
      context,
      repository: repo.on(_place(project)?.id),
      providers: _agents(project),
      current: _engine(project),
    );
    if (picked == null || !mounted) return;
    setState(() => _choice = picked);
    _keep();
  }

  @override
  void dispose() {
    _allDrafts.removeListener(_onDrafts);
    _draft.dispose();
    super.dispose();
  }

  Project? _project(List<Project> projects) =>
      projects.where((p) => p.id == _projectId).firstOrNull ?? projects.firstOrNull;

  Future<void> _pickProject(List<Project> projects) async {
    HapticFeedback.selectionClick();
    final current = _project(projects);
    String? picked;
    if (isApple(context)) {
      picked = await showCupertinoModalPopup<String>(
        context: context,
        builder: (ctx) => CupertinoActionSheet(
          title: AppText('Project'),
          actions: [
            for (final p in projects)
              CupertinoActionSheetAction(
                isDefaultAction: p.id == current?.id,
                onPressed: () => Navigator.pop(ctx, p.id),
                child: Text(p.name),
              ),
          ],
          cancelButton: CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
        ),
      );
    } else {
      picked = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final p in projects)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(p.name),
                trailing: p.id == current?.id ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(ctx, p.id),
              ),
          ]),
        ),
      );
    }
    // A model belongs to the project's providers: start from its default again.
    if (picked != null && mounted) {
      setState(() {
        if (picked != _projectId) _choice = null;
        _projectId = picked;
      });
      _keep();
    }
  }

  Future<void> _pick() async {
    final file = await pickAttachmentFile(context);
    if (file != null && mounted) setState(() => _picked.add(file));
  }

  Future<void> _start(Project project) async {
    final written = _draft.text, typed = written.trim(), drafts = _drafts;
    final place = _place(project), repo = ref.read(missionRepositoryProvider)?.on(place?.id);
    if ((typed.isEmpty && _picked.isEmpty) || repo == null || _sending) return;
    // A message with only attachments names them (Desktop needs some text).
    final text = typed.isNotEmpty ? typed : _picked.map((f) => '📎 ${f.name}').join('\n');
    HapticFeedback.lightImpact();
    drafts.isStarting = true;
    try {
      final engine = _engine(project);
      final id = await repo.create(project.id, provider: engine.provider, model: engine.model, effort: engine.effort);
      final ids = <String>[];
      for (final file in List.of(_picked)) {
        if (!mounted) return;
        final uploaded = await uploadAttachment(context, ref, file, tool: 'specrails_missions', target: {'ref': 'mission:$id', 'on': ?place?.id});
        if (uploaded != null) ids.add(uploaded.id);
      }
      final queueId = List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await repo.send(project.id, id, text, queueId, attachmentIds: ids);
      final now = drafts.fresh?.text ?? '';
      drafts
        ..fresh = null
        ..picked.clear();
      // What was written while it was being made goes on in its box.
      if (now.startsWith(written)) drafts.keep(id, now.substring(written.length).trimLeft());
      if (mounted) widget.onStarted(project.id, project.name, id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e is MissionRequestException ? context.tr(e.message) : '$e')));
      }
    } finally {
      drafts.isStarting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    final projects = ref.watch(projectsProvider).asData?.value ?? const <Project>[];
    final project = _project(projects);
    final places = project == null ? const <OrderPlace>[] : ref.watch(missionPlacesProvider(project.id)).value ?? const <OrderPlace>[];
    final place = missionPlaceOf(places, ref.watch(missionComputerProvider));
    final canSend = project != null && (_draft.text.trim().isNotEmpty || _picked.isNotEmpty) && !_sending;
    final canAttach = project != null && (ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_missions', 'attach') ?? false);
    final bar = SizedBox(
      height: 56,
      child: SwipeFixed(child: Row(children: [widget.leading, const Spacer(), const LinkPill()])),
    );
    final head = [
      // Before "what shall we work on": what already waits on you.
      const CloudOffer(),
      const ContinuityBanner(),
      _NeedsYou(onOpen: widget.onOpenInbox),
    ];
    // Nothing can be started through the cloud while no computer does it: no box to write in.
    if (!ref.watch(startsMissionsProvider)) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              bar,
              Expanded(child: _HomeScroll(head: head, child: CloudHome(onMenu: widget.onMenu))),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            bar,
            Expanded(
              child: _HomeScroll(
                head: head,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SplashMark(width: 72, animate: false),
                      const SizedBox(height: 18),
                      AppText(
                        'What shall we work on?',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: apple ? -0.6 : 0, color: c.textPrimary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (project != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (places.length > 1)
                      _ComposeChip(
                        key: const ValueKey('compose-computer'),
                        icon: apple ? CupertinoIcons.device_laptop : Icons.laptop,
                        label: place == null ? context.tr('Computer') : orderComputer(context, place.name),
                        expandable: true,
                        onTap: () => _pickComputer(project),
                      ),
                    _ComposeChip(
                      key: const ValueKey('compose-project'),
                      icon: apple ? CupertinoIcons.folder : Icons.folder_outlined,
                      label: project.name,
                      expandable: projects.length > 1,
                      onTap: projects.length > 1 ? () => _pickProject(projects) : null,
                    ),
                    _ComposeChip(
                      key: const ValueKey('compose-model'),
                      icon: apple ? CupertinoIcons.sparkles : Icons.auto_awesome_outlined,
                      label: modelChipLabel(context, _engine(project)),
                      expandable: true,
                      onTap: () => _pickModel(project),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: PendingAttachmentsBar(
                items: [for (final f in _picked) f.chip],
                onRemove: (a) => setState(() => _picked.removeWhere((f) => f.chip.id == a.id)),
              ),
            ),
            ComposerBottomGap(
              rest: composerRestGap,
              child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Container(
                constraints: const BoxConstraints(minHeight: composerHeight),
                padding: EdgeInsets.fromLTRB(canAttach ? 4 : 16, 4, 6, 4),
                decoration: BoxDecoration(
                  color: c.surfaceAlt,
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: c.border, width: 0.5),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // Attach inside the pill.
                    if (canAttach)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: IconButton(
                          key: const ValueKey('compose-attach'),
                          tooltip: context.tr('Attach a photo or file'),
                          onPressed: _sending ? null : _pick,
                          icon: Icon(apple ? CupertinoIcons.plus : Icons.add, size: 24, color: c.textMuted),
                        ),
                      ),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('compose-field'),
                        controller: _draft,
                        minLines: 1,
                        maxLines: 6,
                        enabled: project != null,
                        textCapitalization: TextCapitalization.sentences,
                        style: TextStyle(fontSize: apple ? 17 : 16, letterSpacing: apple ? -0.4 : 0),
                        decoration: InputDecoration(
                          hintText: context.tr('Describe a new mission…'),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          filled: false,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4, left: 6),
                      child: Tooltip(
                        message: context.tr('Send message'),
                        // Its label says it: a browser would say both.
                        excludeFromSemantics: true,
                        child: Semantics(
                          button: true,
                          enabled: canSend,
                          label: context.tr('Send message'),
                          child: Pressable(
                            onTap: canSend ? () => _start(project) : null,
                            child: AnimatedContainer(
                              key: const ValueKey('compose-send'),
                              duration: const Duration(milliseconds: 160),
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(color: canSend ? c.primary : c.surface, shape: BoxShape.circle),
                              child: _sending
                                  ? Padding(padding: const EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary))
                                  : Icon(apple ? CupertinoIcons.arrow_up : Icons.arrow_upward_rounded, size: 20, color: canSend ? c.onPrimary : c.textMuted),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ),
          ],
        ),
      ),
    );
  }
}


/// A small pill above the new-mission composer (project, model): it opens
/// its picker.
class _ComposeChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool expandable;
  final VoidCallback? onTap;
  const _ComposeChip({super.key, required this.icon, required this.label, this.expandable = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    return Semantics(
      button: onTap != null,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: c.surfaceAlt, borderRadius: BorderRadius.circular(17), border: Border.all(color: c.border, width: 0.5)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 15, color: c.textMuted),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: c.textPrimary)),
            ),
            if (expandable) ...[
              const SizedBox(width: 4),
              Icon(apple ? CupertinoIcons.chevron_down : Icons.expand_more, size: 13, color: c.textMuted),
            ],
          ]),
        ),
      ),
    );
  }
}


/// The home screen under its bar: [head] first, and [child] in the middle of
/// the room that is left. With none left it all scrolls together: lying down,
/// or with large letters, what waits may fill the screen by itself.
class _HomeScroll extends StatelessWidget {
  final List<Widget> head;
  final Widget child;
  const _HomeScroll({required this.head, required this.child});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) => SingleChildScrollView(
      key: const ValueKey('home-scroll'),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: room.maxHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [Column(children: head), child, const SizedBox.shrink()],
        ),
      ),
    ),
  );
}

/// "Needs you": the decisions waiting on the person, first thing on the
/// home screen — up to three, oldest wait shown, the rest one tap away.
///
/// A row opens the list at it, which has the buttons that decide. What is
/// decided with all of it in front has none there, nor has the list of the
/// cloud: a row opens what it is about.
class _NeedsYou extends ConsumerWidget {
  final void Function([String? focus]) onOpen;
  const _NeedsYou({required this.onOpen});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(visibleInboxProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    final apple = isApple(context), fromCloud = ref.watch(sourceProvider) == DataSource.cloud;
    final shown = items.take(3).toList();
    return BelowStrip(child: SaysWhatWaits(
      counts: (one) => one.waits,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Material(
          key: const ValueKey('needs-you'),
          color: c.surface,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () => onOpen(),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 6),
                  child: Row(
                    children: [
                      Container(width: 8, height: 8, decoration: BoxDecoration(color: c.warning, shape: BoxShape.circle)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.trf('{n} need you', {'n': items.length}),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.textPrimary),
                        ),
                      ),
                      if (items.length > shown.length)
                        AppText('See all', style: TextStyle(fontSize: 14, color: c.textMuted)),
                      Icon(apple ? CupertinoIcons.chevron_forward : Icons.chevron_right, size: 15, color: c.textMuted),
                    ],
                  ),
                ),
              ),
              for (final item in shown)
                SaysWhatWaits.row(item, child: InkWell(
                  key: ValueKey('needs-you-${item.id}'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    fromCloud || isDoneOnItsScreen(item) ? ref.read(noticeOpeningProvider.notifier).openRow(item) : onOpen(item.id);
                  },
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: Row(
                        children: [
                          Icon(inboxKindIcon(item.kind), size: 18, color: inboxKindColor(context, item.kind)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(inboxTitle(context, item), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.textPrimary)),
                                // Whole: a phone is narrow for some languages, and the age at its end is not split in two.
                                Text(
                                  '${inboxKindLabel(context, item)} · ${item.projectName} · ${inboxAge(context, item.at).replaceAll(' ', '\u00A0')}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: c.textMuted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )),
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    ));
  }
}

enum _Drag { none, pending, menu, back }
