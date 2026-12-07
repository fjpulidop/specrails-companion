import 'package:flutter/material.dart';

import 'common.dart' show textSelectionActive;

/// Navigation only starts in a narrow edge gutter. Horizontal gestures inside
/// charts, code blocks, boards and text fields retain their normal meaning.
class EdgeNavigation extends StatefulWidget {
  final Widget child;
  final VoidCallback? onBack, onForward;
  const EdgeNavigation({
    super.key,
    required this.child,
    this.onBack,
    this.onForward,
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
    child: GestureDetector(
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
