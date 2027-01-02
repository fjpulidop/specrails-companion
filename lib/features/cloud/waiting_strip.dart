import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_strip.dart';
import '../../data/cloud/notice_opening.dart';
import '../../data/inbox_models.dart';
import '../../data/newer_page.dart';
import '../inbox/inbox_format.dart';
import '../inbox/news_format.dart';
import '../inbox/what_waits_in_view.dart';
import 'news_strip.dart';

/// Over the whole app, what the person has not seen. An iPhone may only open the app when a notice is tapped,
/// without saying which, and what comes while the app is being used is nowhere else on most of its screens.
///
/// Nothing under it moves but what asks to ([BelowStrip]), and it takes no tap until it is all there: a finger on its way touches what it was going to touch.
/// While what it would say is on the screen by itself, it is not there: it would cover what it repeats.
class WaitingStripOver extends ConsumerStatefulWidget {
  final Widget child;
  const WaitingStripOver({super.key, required this.child});

  @override
  ConsumerState<WaitingStripOver> createState() => _WaitingStripOverState();
}

class _WaitingStripOverState extends ConsumerState<WaitingStripOver> {
  static const _entrance = Duration(milliseconds: 400);
  final _box = GlobalKey();

  /// Nothing under it says what waits, as of the last frame.
  bool _isNews = false;
  bool _looks = false;

  /// Whatever moves on the screen makes a frame, so it is looked at after each one, only while there is something to say.
  void _look() {
    if (_looks) return;
    _looks = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _looks = false;
      if (!mounted) return;
      final row = ref.read(waitingStripProvider), isNews = row != null && !ref.read(whatWaitsListsProvider).has(row);
      if (isNews != _isNews) setState(() => _isNews = isNews);
      if (row != null) _look();
    });
  }

  /// What a script that says what is new has to say.
  Widget? _news() {
    final news = ref.watch(newsStripProvider), one = news.length == 1 ? news.single : null;
    if (news.isEmpty) return null;
    return _Strip(
      key: ValueKey(Object.hashAllUnordered([for (final one in news) one.key])),
      icon: one == null ? inboxKindIcon(InboxKind.other) : newsIcon(one),
      color: one == null ? inboxKindColor(context, InboxKind.other) : newsColor(context, one),
      text: one == null ? context.trf('{n} updates from your agents', {'n': news.length}) : newsLine(context, one),
      action: one == null ? 'See' : 'Open',
      onAction: () {
        ref.read(newsStripProvider.notifier).close();
        ref.read(noticeOpeningProvider.notifier).openNews(one);
      },
      onClose: ref.read(newsStripProvider.notifier).close,
    );
  }

  /// With one from before, what it can be known of by its list of what waits.
  Widget? _waiting() {
    final row = ref.watch(waitingStripProvider), strip = ref.read(waitingStripProvider.notifier);
    if (row == null) return null;
    _look();
    if (!_isNews) return null;
    return _Strip(
      key: ValueKey(row.id),
      icon: inboxKindIcon(row.kind),
      color: inboxKindColor(context, row.kind),
      text: context.trf('Waiting for you: {title}', {'title': row.engine?.needsOf(row.title, context.tr) ?? inboxTitle(context, row)}),
      action: 'Open',
      onAction: () {
        strip.close();
        ref.read(noticeOpeningProvider.notifier).openRow(row);
      },
      onClose: strip.close,
    );
  }

  /// There is a newer page at this address. What waits for the person is said before.
  Widget? _newer() {
    if (!ref.watch(newerPageProvider)) return null;
    final page = ref.read(newerPageProvider.notifier);
    return _Strip(
      key: const ValueKey('newer-page'),
      icon: Icons.refresh_rounded,
      color: context.colors.info,
      text: context.tr('There is a new version of Companion.'),
      action: 'Reload',
      onAction: page.load,
      onClose: page.close,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strip = _news() ?? _waiting() ?? _newer();
    final reduce = MediaQuery.disableAnimationsOf(context);
    // Beside the menu of a wide screen, never over it.
    final side = MediaQuery.sizeOf(context).width >= 900 ? Alignment.topRight : Alignment.topCenter;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned(
          left: 0,
          right: 0,
          top: MediaQuery.paddingOf(context).top + 60,
          child: SafeArea(
            top: false,
            bottom: false,
            child: NotificationListener<SizeChangedLayoutNotification>(
              onNotification: (_) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  // One that says only what waits is there because no list of it is in view: it does not push it further away.
                  if (mounted) ref.read(_stripHeightProvider.notifier).measured(ref.read(newsStripProvider).isEmpty ? 0 : _box.currentContext!.size!.height);
                });
                return true;
              },
              child: SizeChangedLayoutNotifier(
                key: _box,
                child: AnimatedSwitcher(
                  duration: _entrance,
                  reverseDuration: const Duration(milliseconds: 160),
                  layoutBuilder: (current, previous) => Stack(alignment: side, children: [...previous, ?current]),
                  transitionBuilder: (child, animation) => AnimatedBuilder(
                    animation: animation,
                    child: child,
                    builder: (context, child) {
                      final shown = reduce ? 1.0 : Curves.easeOutCubic.transform(animation.value);
                      return IgnorePointer(
                        ignoring: animation.status != AnimationStatus.completed,
                        child: Opacity(opacity: shown, child: Transform.translate(offset: Offset(0, -12 * (1 - shown)), child: child)),
                      );
                    },
                  ),
                  child: strip ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// How tall it is while it is there.
class _StripHeight extends Notifier<double> {
  @override
  double build() => 0;
  void measured(double height) => state = height;
}

final _stripHeightProvider = NotifierProvider<_StripHeight, double>(_StripHeight.new);

/// Around what is first under the nav bar, where it would be covered: it goes down with the strip and comes back when
/// that is gone. While it moves it takes no tap: the finger was on its way to something else.
class BelowStrip extends ConsumerWidget {
  final Widget child;
  const BelowStrip({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final height = ref.watch(_stripHeightProvider), room = height == 0 ? 0.0 : height + 8;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: room),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : _WaitingStripOverState._entrance,
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, top, child) => IgnorePointer(ignoring: top != room, child: Padding(padding: EdgeInsets.only(top: top), child: child)),
    );
  }
}

class _Strip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text, action;
  final VoidCallback onAction, onClose;
  const _Strip({super.key, required this.icon, required this.color, required this.text, required this.action, required this.onAction, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final open = TextButton(key: const ValueKey('strip-open'), onPressed: onAction, child: AppText(action));
    // With large letters the button goes under the words, which would have no room beside it.
    final isLarge = MediaQuery.textScalerOf(context).scale(10) > 13;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Semantics(
          container: true,
          liveRegion: true,
          child: Material(
            key: const ValueKey('waiting-strip'),
            color: c.surfaceAlt,
            elevation: 8,
            shadowColor: Colors.black.withValues(alpha: .5),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.border, width: 0.5)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 20, color: color),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          // What happened takes a line or two before the title.
                          child: Text(
                            text,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, height: 1.3, color: c.textPrimary),
                          ),
                        ),
                      ),
                      if (!isLarge) open,
                      // No bubble with its name: there is nothing over the app to draw it on.
                      MergeSemantics(
                        child: Semantics(
                          label: context.tr('Dismiss'),
                          child: IconButton(key: const ValueKey('strip-close'), onPressed: onClose, icon: Icon(Icons.close_rounded, size: 18, color: c.textMuted)),
                        ),
                      ),
                    ],
                  ),
                  if (isLarge) open,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
