import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'common.dart' show textSelectionActive;

/// Navigation only starts in a narrow edge gutter. Horizontal gestures inside
/// charts, code blocks, boards and text fields retain their normal meaning.
class EdgeNavigation extends StatefulWidget {
  final Widget child;
  final VoidCallback? onBack, onForward;

  /// An interactive Back: the strip reports the drag instead of deciding
  /// at the end (the owner moves the screen with the finger).
  final VoidCallback? onBackStart;
  final ValueChanged<double>? onBackUpdate;
  final ValueChanged<double>? onBackEnd;
  const EdgeNavigation({
    super.key,
    required this.child,
    this.onBack,
    this.onForward,
    this.onBackStart,
    this.onBackUpdate,
    this.onBackEnd,
  });
  @override
  State<EdgeNavigation> createState() => _EdgeNavigationState();
}

class _EdgeNavigationState extends State<EdgeNavigation> {
  double _distance = 0;
  Widget _edge(bool back, VoidCallback callback) => Positioned(
    top: 0,
    bottom: 0,
    left: back ? 0 : null,
    right: back ? null : 0,
    width: 20,
    child: back && widget.onBackUpdate != null
        ? GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (_) {
              if (!textSelectionActive.value) widget.onBackStart?.call();
            },
            onHorizontalDragUpdate: (d) {
              if (!textSelectionActive.value) {
                widget.onBackUpdate!(d.primaryDelta ?? 0);
              }
            },
            onHorizontalDragEnd: (d) {
              if (!textSelectionActive.value) {
                widget.onBackEnd?.call(d.primaryVelocity ?? 0);
              }
            },
            onHorizontalDragCancel: () {
              if (!textSelectionActive.value) widget.onBackEnd?.call(0);
            },
            child: const SizedBox.expand(),
          )
        : GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (_) => _distance = 0,
            onHorizontalDragUpdate: (d) => _distance += d.primaryDelta ?? 0,
            onHorizontalDragEnd: (d) {
              // With text selected, the edge belongs to the selection.
              if (textSelectionActive.value) return;
              final distance = back ? _distance : -_distance;
              final velocity = (d.primaryVelocity ?? 0) * (back ? 1 : -1);
              if (distance > 64 || (distance > 24 && velocity > 450)) {
                FocusManager.instance.primaryFocus?.unfocus();
                callback();
              }
            },
            child: const SizedBox.expand(),
          ),
  );
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      if (widget.onBack != null) _edge(true, widget.onBack!),
      if (widget.onForward != null) _edge(false, widget.onForward!),
    ],
  );
}

/// The app's horizontal swipe (Back, or the menu at the root), handed down
/// to screens whose own content would claim horizontal drags first.
class SwipeRelay extends InheritedWidget {
  final GestureDragStartCallback onStart;
  final GestureDragUpdateCallback onUpdate;
  final GestureDragEndCallback onEnd;
  final VoidCallback onCancel;
  const SwipeRelay({
    super.key,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
    required super.child,
  });

  static SwipeRelay? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SwipeRelay>();

  @override
  bool updateShouldNotify(SwipeRelay old) => false;
}

/// Hands [child]'s horizontal swipes to the app's navigation ([SwipeRelay])
/// while no text is selected. A text selection area claims horizontal drags
/// (to extend a selection) ahead of the app; this sits under it, so a swipe
/// over a conversation still goes Back or opens the menu.
class SwipeToNavigation extends StatelessWidget {
  final Widget child;
  const SwipeToNavigation({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final relay = SwipeRelay.maybeOf(context);
    if (relay == null) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: textSelectionActive,
      child: child,
      // The same widgets whether something is selected or not: taking one away
      // while the finger that selects is down would undo what it selected.
      builder: (context, selecting, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: selecting ? null : relay.onStart,
        onHorizontalDragUpdate: selecting ? null : relay.onUpdate,
        onHorizontalDragEnd: selecting ? null : relay.onEnd,
        onHorizontalDragCancel: selecting ? null : relay.onCancel,
        child: child,
      ),
    );
  }
}

/// A Back/Forward swipe of the app's screens in progress (−1…1 of the width,
/// as the screen follows the finger), for the header to stay put: its
/// buttons do not travel with the content, as a system navigation bar.
class SwipeHeaderScope extends InheritedWidget {
  final ValueListenable<double> drag;
  const SwipeHeaderScope({super.key, required this.drag, required super.child});

  static ValueListenable<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SwipeHeaderScope>()?.drag;

  @override
  bool updateShouldNotify(SwipeHeaderScope old) => old.drag != drag;
}

/// Keeps [child] where it is while the screen under it is swiped: it moves
/// back by as much as the screen moves. With [fade] it fades as the swipe
/// goes (the leaving screen's title). Outside a swipe it does nothing.
class SwipeFixed extends StatelessWidget {
  final Widget child;
  final bool fade;
  const SwipeFixed({super.key, required this.child, this.fade = false});

  @override
  Widget build(BuildContext context) {
    final drag = SwipeHeaderScope.maybeOf(context);
    if (drag == null) return child;
    return ValueListenableBuilder<double>(
      valueListenable: drag,
      child: child,
      builder: (context, v, child) {
        if (v == 0) return child!;
        if (fade) return Opacity(opacity: (1 - v.abs() * 1.6).clamp(0.0, 1.0), child: child);
        return Transform.translate(offset: Offset(-MediaQuery.sizeOf(context).width * v, 0), child: child);
      },
    );
  }
}
