import 'package:flutter/material.dart';

import 'common.dart' show textSelectionActive;
import 'edge_navigation.dart' show SwipeRelay;

/// A pushed screen that goes Back with a swipe right from anywhere on it, as
/// the app's own screens do (not only from the 20 pt edge iOS gives, which a
/// web view in Safari also keeps for the browser): the screen follows the
/// finger, past half the width or a flick pops it, a short drag settles.
/// Sideways gestures inside the screen (tabs, code, charts) keep theirs; a
/// text selection blocks it. The transition is the platform's own.
class AppPageRoute<T> extends MaterialPageRoute<T> {
  AppPageRoute({required super.builder, super.settings, super.maintainState, super.fullscreenDialog});

  bool get _canSwipe => !isFirst && isCurrent && !fullscreenDialog && !(navigator?.userGestureInProgress ?? true);

  bool _swiping = false;

  void _start(DragStartDetails _) {
    if (!_canSwipe || textSelectionActive.value) return;
    _swiping = true;
    navigator!.didStartUserGesture();
  }

  void _update(DragUpdateDetails d, double width) {
    if (!_swiping) return;
    controller!.value = (controller!.value - (d.primaryDelta ?? d.delta.dx) / width).clamp(0.0, 1.0);
  }

  void _end(double velocityPx, double width) {
    if (!_swiping) return;
    _swiping = false;
    final velocity = velocityPx / width;
    final stay = velocity.abs() >= 1.0 ? velocity < 0 : controller!.value > .5;
    final nav = navigator!;
    if (stay) {
      controller!.animateTo(1, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
    } else {
      nav.pop();
    }
    if (controller!.isAnimating) {
      late AnimationStatusListener done;
      done = (status) {
        nav.didStopUserGesture();
        controller!.removeStatusListener(done);
      };
      controller!.addStatusListener(done);
    } else {
      nav.didStopUserGesture();
    }
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    // The screen coming clears up as it slides in, and the one it covers
    // fades back (opacity only: smooth on a web view). A swipe back plays it
    // in reverse with the finger.
    final transition = FadeTransition(
      opacity: Tween(begin: 1.0, end: .6).animate(secondaryAnimation),
      child: FadeTransition(
        opacity: Tween(begin: .5, end: 1.0).animate(animation),
        child: super.buildTransitions(context, animation, secondaryAnimation, child),
      ),
    );
    if (isFirst) return transition;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        void end(DragEndDetails d) => _end(d.primaryVelocity ?? 0, width);
        void cancel() => _end(0, width);
        void update(DragUpdateDetails d) => _update(d, width);
        // Screens whose content claims sideways drags first (a text
        // selection area) hand them over through the relay.
        return SwipeRelay(
          onStart: _start,
          onUpdate: update,
          onEnd: end,
          onCancel: cancel,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: _start,
            onHorizontalDragUpdate: update,
            onHorizontalDragEnd: end,
            onHorizontalDragCancel: cancel,
            child: transition,
          ),
        );
      },
    );
  }
}
