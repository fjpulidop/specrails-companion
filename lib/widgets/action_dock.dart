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

  /// Of a dock with nothing but its summary.
  static const lineHeight = 36.0;

  /// How the summary is written.
  static TextStyle words(BuildContext context) => TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: context.colors.textPrimary);

  final DockController controller;
  final String summary;
  final String? compactSummary;
  final IconData icon;
  final Color tone;

  /// What goes on now, in place of the icon and the summary.
  final Widget? live;

  /// Null: the summary is all there is.
  final Widget? child;
  final bool embedded;
  const ActionDock({
    super.key,
    required this.controller,
    this.summary = '',
    this.compactSummary,
    this.icon = Icons.bolt,
    required this.tone,
    this.live,
    required this.child,
    this.embedded = false,
  });

  /// How much of the screen the keyboard takes. Scaffold consumes the inset
  /// when it makes the body smaller.
  static double keyboardOf(BuildContext context) {
    final view = View.of(context);
    return view.viewInsets.bottom / view.devicePixelRatio;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final media = MediaQuery.of(context);
    final duration = media.disableAnimations ? Duration.zero : const Duration(milliseconds: 200);
    final keyboard = keyboardOf(context);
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
              // Typing leaves only the summary: nothing else in it is needed to write.
              final compact = content == null || folded || keyboard > 0;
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
                        button: content != null,
                        expanded: content == null ? null : !compact,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: content == null
                              ? null
                              : () {
                                  if (compact) FocusManager.instance.primaryFocus?.unfocus();
                                  controller.value = !compact;
                                },
                          child: Container(
                            key: const ValueKey('dock-summary'),
                            constraints: BoxConstraints(minHeight: content == null ? lineHeight : 48),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            child: Row(
                              children: [
                                if (live case final live?)
                                  Expanded(child: live)
                                else ...[
                                  Icon(icon, size: 18, color: tone),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      compact ? compactSummary ?? summary : summary,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: words(context),
                                    ),
                                  ),
                                ],
                                if (content != null)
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
            child: child == null
                ? null
                : ConstrainedBox(
                    // A phone on its side leaves little: a row of buttons is seen whole
                    // all the same, and the edge of the next one says that there is more.
                    constraints: BoxConstraints(maxHeight: (room * (embedded ? .19 : .34)).clamp((room * .3).clamp(0, 72), 340)),
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                      // The outline as it comes is lost over the tint.
                      child: OutlinedButtonTheme(
                        data: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(side: BorderSide(color: tone.withValues(alpha: .4)))),
                        child: child!,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
