import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../core/theme.dart';

/// Only a drag through the reading surface folds the dock. Changes to the
/// viewport, live chat auto-follow and scrolling inside the dock do not.
class DockController extends ValueNotifier<bool> {
  DockController() : super(false);

  /// It is folded for what is being read, and not because they pressed it.
  bool _isForReading = false;

  @override
  set value(bool folded) {
    _isForReading = false;
    super.value = folded;
  }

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

  /// The same in a conversation, which is read up and down and answered at its
  /// end: a good way from there what it asks makes room, and there it is back.
  bool onConversation(ScrollNotification event, {required bool isAtEnd}) {
    if (event.depth != 0 || event.metrics.axis != Axis.vertical) return false;
    if (event is ScrollEndNotification && isAtEnd) backAtEnd();
    if (event is ScrollUpdateNotification && event.dragDetails != null && !value && event.metrics.extentAfter > event.metrics.viewportDimension * .3) {
      value = true;
      _isForReading = true;
    }
    return false;
  }

  void backAtEnd() {
    if (_isForReading) value = false;
  }
}

/// The summary stays anchored under the controls as they fold away.
class ActionDock extends StatelessWidget {
  // Leave room for the outside stroke and rounded corners above the viewport edge.
  static const bottomGap = 6.0;
  static const corner = 14.0;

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

  /// Said over [child], and always in view with it.
  final Widget? lead;

  /// Null: the summary is all there is.
  final Widget? child;

  /// Under [child], what is pressed: it is always seen whole, and the rest goes by above it.
  final Widget? foot;
  final bool embedded;
  const ActionDock({
    super.key,
    required this.controller,
    this.summary = '',
    this.compactSummary,
    this.icon = Icons.bolt,
    required this.tone,
    this.live,
    this.lead,
    required this.child,
    this.foot,
    this.embedded = false,
  });

  /// How much of the screen the keyboard takes. Scaffold consumes the inset
  /// when it makes the body smaller.
  static double keyboardOf(BuildContext context) {
    final view = View.of(context);
    return view.viewInsets.bottom / view.devicePixelRatio;
  }

  /// A row of buttons, and what there is over the first one.
  static const _row = 48.0, _over = 10.0;

  /// How much is seen of what does not fit in the [room] there is. Under a
  /// conversation, whole rows of buttons and half of the next one, which says
  /// that there is more. Three answers fit on any phone held upright but the smallest.
  double _most(double room) {
    if (!embedded) return (room * .34).clamp((room * .3).clamp(0, 72), 340);
    final most = math.max(room * .19, math.min(room * .25, _over + _row * 2.5));
    return _over + _row * (math.max(((most - _over) / _row - .5).floor(), 1) + .5);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final media = MediaQuery.of(context);
    final duration = media.disableAnimations ? Duration.zero : const Duration(milliseconds: 200);
    final keyboard = keyboardOf(context);
    final room = media.size.height - keyboard - media.padding.vertical;
    final fill = Color.alphaBlend(tone.withValues(alpha: .08), c.surface);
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
                  color: fill,
                  border: Border.all(color: tone.withValues(alpha: .25), strokeAlign: BorderSide.strokeAlignOutside),
                  borderRadius: BorderRadius.circular(corner),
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
                // The outline as it comes is lost over the tint.
                : OutlinedButtonTheme(
                    data: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(side: BorderSide(color: tone.withValues(alpha: .4)))),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (lead case final lead?) Padding(padding: const EdgeInsets.fromLTRB(12, _over, 12, 0), child: lead),
                        Flexible(
                          child: ConstrainedBox(
                            // What is always seen at its foot takes its room from what goes by above it.
                            constraints: BoxConstraints(maxHeight: foot == null ? double.infinity : _most(room)),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Flexible(child: _Content(most: _most(room), fill: fill, child: child!)),
                                if (foot case final foot?) Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: foot),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// What is under the summary, as tall as [most] and scrolling from there on.
/// Where it goes on beyond its edge it fades into its [fill].
class _Content extends StatefulWidget {
  final double most;
  final Color fill;
  final Widget child;
  const _Content({required this.most, required this.fill, required this.child});
  @override
  State<_Content> createState() => _ContentState();
}

class _ContentState extends State<_Content> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _AboutAsTall(
    most: widget.most,
    child: CustomPaint(
      foregroundPainter: _Edges(_scroll, widget.fill),
      child: SingleChildScrollView(
        controller: _scroll,
        primary: false,
        padding: const EdgeInsets.fromLTRB(12, ActionDock._over, 12, 0),
        child: widget.child,
      ),
    ),
  );
}

class _Edges extends CustomPainter {
  final ScrollController scroll;
  final Color fill;
  _Edges(this.scroll, this.fill) : super(repaint: scroll);

  static const _height = 22.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (!scroll.hasClients || !scroll.position.haveDimensions) return;
    void fade(double from, double to) {
      final edge = Rect.fromLTRB(0, math.min(from, to), size.width, math.max(from, to));
      canvas.drawRect(edge, Paint()..shader = LinearGradient(begin: from < to ? Alignment.topCenter : Alignment.bottomCenter, end: from < to ? Alignment.bottomCenter : Alignment.topCenter, colors: [fill, fill.withValues(alpha: 0)]).createShader(edge));
    }

    if (scroll.position.extentBefore > 1) fade(0, _height);
    if (scroll.position.extentAfter > 1) fade(size.height, size.height - _height);
  }

  @override
  bool shouldRepaint(_Edges old) => old.scroll != scroll || old.fill != fill;
}

/// As tall as its child up to [most], and a little more if that is all it
/// lacks: nothing is cut for so little.
class _AboutAsTall extends SingleChildRenderObjectWidget {
  final double most;
  const _AboutAsTall({required this.most, required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderAboutAsTall(most);
  @override
  void updateRenderObject(BuildContext context, _RenderAboutAsTall renderObject) => renderObject.most = most;
}

class _RenderAboutAsTall extends RenderProxyBox {
  _RenderAboutAsTall(this._most);

  /// The other half of a row of buttons.
  static const _little = 25.0;

  double _most;
  set most(double most) {
    if (most == _most) return;
    _most = most;
    markNeedsLayout();
  }

  Size _sized(BoxConstraints constraints, Size Function(BoxConstraints) measure) {
    final size = measure(constraints.copyWith(maxHeight: math.min(constraints.maxHeight, _most + _little)));
    return size.height < _most + _little ? size : measure(constraints.copyWith(maxHeight: math.min(constraints.maxHeight, _most)));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sized(constraints, child!.getDryLayout);

  @override
  void performLayout() => size = _sized(constraints, (constraints) => (child!..layout(constraints, parentUsesSize: true)).size);
}
