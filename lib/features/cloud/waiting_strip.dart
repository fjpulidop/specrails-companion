import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_strip.dart';
import '../../data/cloud/notice_opening.dart';
import '../../data/inbox_models.dart';
import '../../data/inbox_providers.dart';
import '../inbox/inbox_format.dart';
import '../inbox/what_waits_in_view.dart';

/// Over the whole app, the newest thing that began to wait while the person did not see it. An iPhone may only open
/// the app when a notice is tapped, without saying which.
///
/// Nothing under it moves, and it takes no tap until it is all there: a finger on its way touches what it was going to touch.
/// While a list that says what waits is in view, it is not there: it would cover what it repeats.
class WaitingStripOver extends ConsumerStatefulWidget {
  final Widget child;
  const WaitingStripOver({super.key, required this.child});

  @override
  ConsumerState<WaitingStripOver> createState() => _WaitingStripOverState();
}

class _WaitingStripOverState extends ConsumerState<WaitingStripOver> {
  static const _entrance = Duration(milliseconds: 400);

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
      final hasRow = ref.read(waitingStripProvider) != null, isNews = hasRow && !ref.read(whatWaitsListsProvider).isAnyInView;
      if (isNews != _isNews) setState(() => _isNews = isNews);
      if (hasRow) _look();
    });
  }

  @override
  Widget build(BuildContext context) {
    final row = ref.watch(waitingStripProvider);
    if (row != null) {
      _look();
      // It goes as soon as what it says does not wait any more.
      ref.listen(visibleInboxProvider, (_, rows) {
        if (!rows.any((one) => one.id == row.id)) ref.read(waitingStripProvider.notifier).close();
      });
    }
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
              child: row == null || !_isNews ? const SizedBox.shrink() : _Strip(row, key: ValueKey(row.id)),
            ),
          ),
        ),
      ],
    );
  }
}

class _Strip extends ConsumerWidget {
  final InboxItem row;
  const _Strip(this.row, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, strip = ref.read(waitingStripProvider.notifier);
    final open = TextButton(
      key: const ValueKey('strip-open'),
      onPressed: () {
        strip.close();
        ref.read(noticeOpeningProvider.notifier).openRow(row);
      },
      child: AppText('Open'),
    );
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
                      Icon(inboxKindIcon(row.kind), size: 20, color: inboxKindColor(context, row.kind)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            context.trf('Waiting for you: {title}', {'title': inboxTitle(context, row)}),
                            maxLines: 2,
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
                          child: IconButton(key: const ValueKey('strip-close'), onPressed: strip.close, icon: Icon(Icons.close_rounded, size: 18, color: c.textMuted)),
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
