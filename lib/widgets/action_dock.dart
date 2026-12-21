import 'package:flutter/material.dart';
import '../core/theme.dart';

/// Only a drag through the reading surface folds the dock. Changes to the
/// viewport, live chat auto-follow and scrolling inside the dock do not.
class DockController extends ValueNotifier<bool> {
  DockController() : super(false);

  bool onScroll(ScrollNotification event) {
    if (event.depth == 0 &&
        event is ScrollUpdateNotification &&
        event.dragDetails != null &&
        event.metrics.axis == Axis.vertical &&
        (event.scrollDelta ?? 0) > 0) {
      value = true;
    }
    return false;
  }
}

/// The summary stays anchored under the controls as they fold away.
class ActionDock extends StatelessWidget {
  // Leave room for the outside stroke and rounded corners above the viewport edge.
  static const bottomGap = 6.0;

  final DockController controller;
  final String summary;
  final String? compactSummary;
  final IconData icon;
  final Color tone;
  final Widget child;
  final bool embedded;
  const ActionDock({
    super.key,
    required this.controller,
    required this.summary,
    this.compactSummary,
    required this.icon,
    required this.tone,
    required this.child,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final media = MediaQuery.of(context);
    final duration = media.disableAnimations ? Duration.zero : const Duration(milliseconds: 200);
    // Scaffold consumes the inset when resizing the body.
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    final room = media.size.height - keyboard - media.padding.vertical;
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 784),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, bottomGap),
          child: ValueListenableBuilder<bool>(
            valueListenable: controller,
            builder: (context, folded, content) {
              final compact = folded || keyboard > 0 && (!embedded || room < 350);
              return AnimatedContainer(
                duration: duration,
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: Color.alphaBlend(tone.withValues(alpha: .08), c.surface),
                  border: Border.all(color: tone.withValues(alpha: .25), strokeAlign: BorderSide.strokeAlignOutside),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: AnimatedSize(
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.bottomCenter,
                        child: Offstage(offstage: compact, child: content),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      bottom: !embedded,
                      child: Semantics(
                        button: true,
                        expanded: !compact,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (compact) FocusManager.instance.primaryFocus?.unfocus();
                            controller.value = !compact;
                          },
                          child: Container(
                            key: const ValueKey('dock-summary'),
                            constraints: const BoxConstraints(minHeight: 48),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            child: Row(
                              children: [
                                Icon(icon, size: 18, color: tone),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    compact ? compactSummary ?? summary : summary,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: c.textPrimary),
                                  ),
                                ),
                                AnimatedRotation(
                                  turns: compact ? 0 : .5,
                                  duration: duration,
                                  child: Icon(Icons.keyboard_arrow_up, color: tone),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: (room * (embedded ? .19 : .34)).clamp(0, 340)),
              child: SingleChildScrollView(primary: false, padding: const EdgeInsets.fromLTRB(12, 10, 12, 0), child: child),
            ),
          ),
        ),
      ),
    );
  }
}
