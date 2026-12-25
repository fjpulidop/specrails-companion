import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import '../../widgets/common.dart' show textSelectionActive;

/// Follows the end of a conversation while it grows, and lets go of it at the
/// first gesture upwards: what one reads stays where it is. It takes hold
/// again when the person comes back down to the end, or asks for it.
class FollowController extends ScrollController {
  /// With nothing it opens at the end. [center], [at] and [following] are those
  /// of another controller, to open where that one was left.
  FollowController({this.center, double at = 0, bool following = true}) : _at = at, following = ValueNotifier(following), super(initialScrollOffset: at);

  /// The item that everything is measured from: what is older goes up from it.
  String? center;

  /// Whether the end is kept in view.
  final ValueNotifier<bool> following;

  /// Where it is, also when what it moved is gone.
  double get at => hasClients && position.hasPixels ? position.pixels : _at;
  double _at;

  /// Nothing glides: the person asked for less motion.
  bool still = false;

  /// The fingers on the conversation: nothing moves under them.
  final _down = <int>{};

  /// It is the app that moves it now, not the person.
  bool _ours = false;

  /// Measures the conversation anew from near its end.
  VoidCallback? _comeCloser;

  void letGo() => following.value = false;

  /// Goes to the end and follows it from there.
  void toEnd() {
    following.value = true;
    if (hasClients && position.haveDimensions) (position as _FollowPosition)._toEnd();
  }

  void _press(PointerDownEvent event) => _down.add(event.pointer);
  void _lift(PointerEvent event) {
    _down.remove(event.pointer);
    if (_down.isEmpty && hasClients) (position as _FollowPosition)._settleSoon();
  }

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _FollowPosition(this, physics: physics, context: context, initialPixels: initialScrollOffset, oldPosition: oldPosition);

  @override
  void detach(ScrollPosition position) {
    if (position.hasPixels) _at = position.pixels;
    super.detach(position);
  }

  @override
  void dispose() {
    following.dispose();
    super.dispose();
  }
}

class _FollowPosition extends ScrollPositionWithSingleContext {
  _FollowPosition(this._owner, {required super.physics, required super.context, super.initialPixels, super.oldPosition}) : super(keepScrollOffset: false);

  final FollowController _owner;

  /// Close enough to the end to be taken to it.
  static const _near = 60.0;

  /// How long the conversation is from its centre on, which may be less than
  /// what is seen of it.
  double? _forward;
  bool _gone = false;

  bool get _sticks => _owner.following.value && _owner._down.isEmpty && !activity!.isScrolling;

  /// The end is put in view while the conversation is being laid out, so it is
  /// never seen a frame late.
  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final forward = _forward, end = forward == null ? maxScrollExtent : math.max(minScrollExtent, forward - viewportDimension);
    if (_sticks && (pixels - end).abs() > .01) {
      correctPixels(end);
      return false;
    }
    return super.applyContentDimensions(minScrollExtent, end);
  }

  @override
  void applyNewDimensions() {
    super.applyNewDimensions();
    // All of it is in view: there is nothing to drag.
    if (maxScrollExtent - minScrollExtent < .01) context.setCanDrag(false);
  }

  @override
  double setPixels(double newPixels) {
    final before = pixels, over = super.setPixels(newPixels);
    _moved(before);
    return over;
  }

  @override
  void forcePixels(double value) {
    final before = pixels;
    super.forcePixels(value);
    _moved(before);
  }

  /// The gesture counts, and not how far it went: a small step up that stays
  /// near the end lets go of it.
  void _moved(double before) {
    if (_owner._ours || !haveDimensions) return;
    if (pixels < before && pixels < maxScrollExtent - .5) {
      _owner.letGo();
    } else if (pixels > before && maxScrollExtent - pixels <= _near && !textSelectionActive.value) {
      _owner.following.value = true;
    }
  }

  @override
  void didEndScroll() {
    super.didEndScroll();
    _settleSoon();
  }

  void _toEnd() {
    goIdle();
    if (maxScrollExtent - pixels <= 2 * viewportDimension) return _settle();
    // All that is between would have to be drawn to go through it.
    _owner._comeCloser?.call();
    correctPixels(0);
  }

  void _settleSoon() => scheduleMicrotask(() {
    if (!_gone) _settle();
  });

  void _settle() {
    if (!haveDimensions || !_sticks) return;
    final gap = maxScrollExtent - pixels;
    if (gap.abs() < .5) return;
    _owner._ours = true;
    if (_owner.still || gap < 24 || gap > viewportDimension) {
      jumpTo(maxScrollExtent);
    } else {
      unawaited(animateTo(maxScrollExtent, duration: const Duration(milliseconds: 180), curve: Curves.easeOutCubic));
    }
    _owner._ours = false;
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

/// One thing of the conversation, drawn when it comes into view.
class ConversationItem {
  final String id;
  final WidgetBuilder build;

  /// What separates it from the one above, when there is something of it to see.
  final double gap;

  /// It stays in the conversation, and not only while something happens.
  final bool lasts;
  const ConversationItem(this.id, this.build, {this.gap = 0, this.lasts = false});
}

/// A conversation that opens at its end, or where it was left, without drawing
/// what goes before, however long it is: it goes down from the centre of its
/// [controller], and what is older goes up from there.
class ConversationView extends StatefulWidget {
  final FollowController controller;
  final List<ConversationItem> items;
  final EdgeInsets padding;
  const ConversationView({super.key, required this.controller, required this.items, required this.padding});
  @override
  State<ConversationView> createState() => _ConversationViewState();
}

class _ConversationViewState extends State<ConversationView> {
  /// How many of the last ones are drawn at once to open at the end.
  static const _last = 6;

  /// The place of each item.
  var _places = <String, int>{};

  /// How many times it has been measured anew.
  var _times = 0;

  @override
  void initState() {
    super.initState();
    widget.controller._comeCloser = _comeCloser;
    textSelectionActive.addListener(_selects);
  }

  @override
  void didUpdateWidget(ConversationView old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller._comeCloser = null;
    widget.controller._comeCloser = _comeCloser;
  }

  void _comeCloser() => setState(() {
    widget.controller.center = null;
    _times++;
  });

  void _selects() {
    if (textSelectionActive.value) widget.controller.letGo();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items, controller = widget.controller, padding = widget.padding;
    _places = {for (final (index, item) in items.indexed) item.id: index};
    if (!_places.containsKey(controller.center)) {
      final lasting = [for (final item in items) if (item.lasts) item], from = lasting.isEmpty ? items : lasting;
      controller.center = from.isEmpty ? null : from[math.max(0, from.length - _last)].id;
    }
    final center = controller.center, middle = _places[center] ?? 0, key = ValueKey(('from', center, _times)), sides = padding.copyWith(top: 0, bottom: 0);
    return Listener(
      onPointerDown: controller._press,
      onPointerUp: controller._lift,
      onPointerCancel: controller._lift,
      child: _FollowScrollView(
        controller: controller,
        center: key,
        // Measured anew it is another list: the one there was would draw all that is between.
        slivers: [
          SliverPadding(
            key: ValueKey(('before', center, _times)),
            padding: sides.copyWith(top: padding.top),
            sliver: _part(middle - 1, middle, step: -1),
          ),
          SliverPadding(
            key: key,
            padding: sides.copyWith(bottom: padding.bottom),
            sliver: _part(middle, items.length - middle, step: 1),
          ),
        ],
      ),
    );
  }

  /// [count] items from [first] on, going down or up. One that changes its
  /// place keeps its element.
  Widget _part(int first, int count, {required int step}) {
    final items = widget.items, places = _places;
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final item = items[first + step * index];
          return _Below(key: ValueKey(item.id), gap: item.gap, child: item.build(context));
        },
        childCount: count,
        addSemanticIndexes: false,
        findChildIndexCallback: (key) {
          final place = places[(key as ValueKey<String>).value], index = place == null ? -1 : (place - first) * step;
          return index < 0 || index >= count ? null : index;
        },
      ),
    );
  }

  @override
  void dispose() {
    textSelectionActive.removeListener(_selects);
    if (widget.controller._comeCloser == _comeCloser) widget.controller._comeCloser = null;
    super.dispose();
  }
}

/// Leaves [gap] above something, and nothing while there is nothing to see.
class _Below extends SingleChildRenderObjectWidget {
  final double gap;
  const _Below({super.key, required this.gap, required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBelow(gap);
  @override
  void updateRenderObject(BuildContext context, _RenderBelow renderObject) => renderObject.gap = gap;
}

class _RenderBelow extends RenderShiftedBox {
  _RenderBelow(this._gap) : super(null);

  double _gap;
  set gap(double gap) {
    if (gap == _gap) return;
    _gap = gap;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child!..layout(constraints, parentUsesSize: true), above = child.size.height == 0 ? 0.0 : _gap;
    (child.parentData! as BoxParentData).offset = Offset(0, above);
    size = Size(child.size.width, child.size.height + above);
  }
}

class _FollowScrollView extends CustomScrollView {
  const _FollowScrollView({required super.controller, required super.center, required super.slivers});

  @override
  Widget buildViewport(BuildContext context, ViewportOffset offset, AxisDirection axisDirection, List<Widget> slivers) =>
      _FollowViewport(axisDirection: axisDirection, offset: offset, slivers: slivers, center: center, clipBehavior: clipBehavior);
}

class _FollowViewport extends Viewport {
  _FollowViewport({required super.axisDirection, required super.offset, required super.slivers, required super.center, required super.clipBehavior});

  @override
  RenderViewport createRenderObject(BuildContext context) => _RenderFollowViewport(
    axisDirection: axisDirection,
    crossAxisDirection: crossAxisDirection ?? Viewport.getDefaultCrossAxisDirection(context, axisDirection),
    offset: offset,
    clipBehavior: clipBehavior,
  );
}

/// Tells its position how long the conversation is from its centre on.
class _RenderFollowViewport extends RenderViewport {
  _RenderFollowViewport({required super.axisDirection, required super.crossAxisDirection, required super.offset, required super.clipBehavior});

  double _forward = 0;

  @override
  double layoutChildSequence({
    required RenderSliver? child,
    required double scrollOffset,
    required double overlap,
    required double layoutOffset,
    required double remainingPaintExtent,
    required double mainAxisExtent,
    required double crossAxisExtent,
    required GrowthDirection growthDirection,
    required RenderSliver? Function(RenderSliver child) advance,
    required double remainingCacheExtent,
    required double cacheOrigin,
  }) {
    if (growthDirection == GrowthDirection.forward) _forward = 0;
    final correction = super.layoutChildSequence(
      child: child,
      scrollOffset: scrollOffset,
      overlap: overlap,
      layoutOffset: layoutOffset,
      remainingPaintExtent: remainingPaintExtent,
      mainAxisExtent: mainAxisExtent,
      crossAxisExtent: crossAxisExtent,
      growthDirection: growthDirection,
      advance: advance,
      remainingCacheExtent: remainingCacheExtent,
      cacheOrigin: cacheOrigin,
    );
    if (offset case final _FollowPosition position) position._forward = _forward;
    return correction;
  }

  @override
  void updateOutOfBandData(GrowthDirection growthDirection, SliverGeometry childLayoutGeometry) {
    super.updateOutOfBandData(growthDirection, childLayoutGeometry);
    if (growthDirection == GrowthDirection.forward) _forward += childLayoutGeometry.scrollExtent;
  }
}
