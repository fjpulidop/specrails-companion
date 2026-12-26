import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/widgets.dart';
import '../../widgets/common.dart' show textSelectionActive;
import '../../widgets/opening.dart';

/// From its first line to where the next thing begins, or to the end of the
/// conversation if it is the last one.
typedef TextPlace = ({double top, double bottom});

/// Where a conversation that is followed goes when something comes or grows: to
/// its end. Except for a text that comes whole and does not fit: it is read
/// from its first line, so it goes on only until that line is at the top, and
/// there it lets go. What comes bit by bit is read as it comes. [top] and
/// [height] are what is seen, and [length] all of it; [whole], the texts that
/// have come whole while it was followed, in their order: what has gone by is
/// not gone back to. (The same as Desktop's, held by the same cases.)
({double top, bool isFollowing}) followed({required double top, required double height, required double length, Iterable<TextPlace> whole = const []}) {
  final end = math.max(0.0, length - height);
  for (final text in whole) {
    if (text.top >= top - _even && text.top < end && text.bottom - text.top > height) return (top: text.top, isFollowing: false);
  }
  return (top: end, isFollowing: true);
}

/// Closer than this it is the same place.
const _even = .01;

/// What comes while the end is followed.
abstract interface class Arrivals {
  /// The items of the texts that have come whole, in their order.
  Iterable<String> get whole;

  /// All that there is has been put in its place: a text that is over counts no more.
  void settled();

  /// None of those that there are counts any more.
  void forget();
}

/// Follows the end of a conversation while it grows, and lets go of it at the
/// first gesture upwards: what one reads stays where it is. It takes hold
/// again when the person comes back down to the end, or asks for it.
class FollowController extends ScrollController {
  /// With nothing it opens at the end. [center], [at] and [following] are those
  /// of another controller, to open where that one was left.
  FollowController({this.center, double at = 0, bool following = true, this.arrivals}) : _at = at, following = ValueNotifier(following), super(initialScrollOffset: at) {
    this.following.addListener(() {
      if (!this.following.value) arrivals?.forget();
    });
  }

  /// What comes, to stop at the first line of a text that is given whole.
  final Arrivals? arrivals;

  /// The item that everything is measured from: what is older goes up from it.
  String? center;

  /// Whether the end is kept in view.
  final ValueNotifier<bool> following;

  /// Whether there is more of it under what is seen.
  final goesOn = ValueNotifier(false);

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

  /// How many things there are between the centre and the item [id], and the last one.
  int? Function(String id)? _placeOf;
  int _last = -1;

  /// What covers the conversation, over it and under it.
  EdgeInsets _covered = EdgeInsets.zero;

  void letGo() => following.value = false;

  /// Follows the end again if it is still in view: what it was let go of for
  /// did not take it away.
  void _holdIfThere() {
    if (hasClients && position.haveDimensions && position.maxScrollExtent - position.pixels < .5 && !textSelectionActive.value) following.value = true;
  }

  /// Brings [what] into view with the rest of its item, moving as little as
  /// that takes, and the end with it when it is as good as there. It is read
  /// from its first line if it does not fit.
  void _show(BuildContext what) {
    final view = RenderAbstractViewport.of(what.findRenderObject()), position = this.position as _FollowPosition, end = position.maxScrollExtent;
    final whole = view.getOffsetToReveal(what.findAncestorRenderObjectOfType<_RenderBelow>()!, 1).offset + _covered.bottom + 12, first = view.getOffsetToReveal(what.findRenderObject()!, 0).offset - _covered.top;
    final rest = math.max(position.pixels, whole), to = math.min(end - rest <= _FollowPosition._near ? end : rest, first);
    if (to > end - .5) return toEnd();
    if (to - position.pixels < .5) return;
    _ours = true;
    if (still) {
      position.jumpTo(to);
      _ours = false;
    } else {
      position.animateTo(to, duration: const Duration(milliseconds: 180), curve: Curves.easeOutCubic).whenComplete(() => _ours = false);
    }
  }

  /// Goes to the end and follows it from there.
  void toEnd() {
    arrivals?.forget();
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
    goesOn.dispose();
    super.dispose();
  }
}

class _FollowPosition extends ScrollPositionWithSingleContext {
  _FollowPosition(this._owner, {required super.physics, required super.context, super.initialPixels, super.oldPosition}) : super(keepScrollOffset: false);

  final FollowController _owner;

  /// Close enough to the end to be taken to it.
  static const _near = 60.0;

  /// A view is laid out ten times at most in a frame.
  static const _mostSteps = 6;

  /// How long the conversation is from its centre on, which may be less than
  /// what is seen of it.
  double? _forward;
  bool _gone = false;

  /// The texts that have come whole, where they are. [_further]: there is one
  /// beyond what has been laid out, which ends there; and how many times it has
  /// been gone after.
  var _whole = const <TextPlace>[];
  double? _further;
  int _steps = 0;

  /// It has just stopped at the first line of a text, and whoever listens is told when the frame is over.
  bool _stopped = false;

  bool get _sticks => _owner.following.value && !_stopped && _owner._down.isEmpty && !activity!.isScrolling;

  /// Finds them in what goes down from the centre, which has just been laid out.
  void _find(RenderSliver? sliver) {
    _whole = const [];
    _further = null;
    final places = [for (final id in _owner.arrivals?.whole ?? const <String>[]) ?_owner._placeOf?.call(id)];
    if (places.isEmpty) return;
    final list = (sliver! as RenderSliverPadding).child! as RenderSliverMultiBoxAdaptor, found = <TextPlace>[];
    for (var box = list.firstChild; box != null; box = list.childAfter(box)) {
      final data = box.parentData! as SliverMultiBoxAdaptorParentData, place = data.index!, top = data.layoutOffset!, bottom = top + (box as _RenderBelow)._height;
      if (places.contains(place)) found.add((top: top, bottom: place == _owner._last ? _forward! - _owner._covered.bottom : bottom));
      if (box == list.lastChild && places.last > place) _further = bottom;
    }
    _whole = found;
  }

  /// Where it goes, when the conversation goes from [start] to [end]. They are
  /// measured from its centre, and [followed] from its first line.
  ({double to, bool isFollowing}) _goes(double start, double end) {
    final first = start + _owner._covered.top, height = viewportDimension - _owner._covered.vertical;
    final goes = followed(
      top: pixels - start,
      height: height,
      length: end - start + height,
      whole: [for (final text in _whole) (top: text.top - first, bottom: text.bottom - first)],
    );
    // It may stop at the one further on: what is between is laid out first.
    final to = goes.isFollowing && _further != null && _steps < _mostSteps ? math.min(goes.top, _further! - first) : goes.top;
    return (to: to + start, isFollowing: goes.isFollowing);
  }

  void _stop() {
    _stopped = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _stopped = false;
      if (!_gone) _owner.letGo();
    });
  }

  /// The end is put in view while the conversation is being laid out, so it is
  /// never seen a frame late.
  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final forward = _forward, end = forward == null ? maxScrollExtent : math.max(minScrollExtent, forward - viewportDimension);
    if (_sticks) {
      final goes = _goes(minScrollExtent, end);
      if ((pixels - goes.to).abs() > _even) {
        _steps++;
        correctPixels(goes.to);
        return false;
      }
      goes.isFollowing ? _owner.arrivals?.settled() : _stop();
    }
    _steps = 0;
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

  @override
  void didUpdateScrollMetrics() {
    super.didUpdateScrollMetrics();
    if (!_gone) _owner.goesOn.value = extentAfter > .5;
  }

  void _toEnd() {
    _whole = const [];
    _further = null;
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
    final goes = _goes(minScrollExtent, maxScrollExtent), gap = maxScrollExtent - pixels;
    if (!goes.isFollowing) {
      _owner._ours = true;
      jumpTo(goes.to);
      _owner._ours = false;
      return _owner.letGo();
    }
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

  /// [covered]: the part of [padding] that is under something else.
  final EdgeInsets padding, covered;
  const ConversationView({super.key, required this.controller, required this.items, required this.padding, this.covered = EdgeInsets.zero});
  @override
  State<ConversationView> createState() => _ConversationViewState();
}

class _ConversationViewState extends State<ConversationView> {
  /// How many of the last ones are drawn at once to open at the end.
  static const _last = 6;

  /// The place of each item, and the one of the centre.
  var _places = <String, int>{};
  int _middle = 0;

  /// How many times it has been measured anew.
  var _times = 0;

  @override
  void initState() {
    super.initState();
    _hold(widget.controller);
    textSelectionActive.addListener(_selects);
  }

  void _hold(FollowController controller) => controller
    .._comeCloser = _comeCloser
    .._placeOf = _placeOf;

  void _letGoOf(FollowController controller) {
    if (controller._comeCloser == _comeCloser) controller._comeCloser = null;
    if (controller._placeOf == _placeOf) controller._placeOf = null;
  }

  int? _placeOf(String id) => switch (_places[id]) {
    final place? when place >= _middle => place - _middle,
    _ => null,
  };

  @override
  void didUpdateWidget(ConversationView old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    _letGoOf(old.controller);
    _hold(widget.controller);
  }

  void _comeCloser() => setState(() {
    widget.controller.center = null;
    _times++;
  });

  void _selects() {
    textSelectionActive.value ? widget.controller.letGo() : widget.controller._holdIfThere();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items, controller = widget.controller, padding = widget.padding;
    _places = {for (final (index, item) in items.indexed) item.id: index};
    if (!_places.containsKey(controller.center)) {
      final lasting = [for (final item in items) if (item.lasts) item], from = lasting.isEmpty ? items : lasting;
      controller.center = from.isEmpty ? null : from[math.max(0, from.length - _last)].id;
    }
    final center = controller.center, middle = _middle = _places[center] ?? 0, key = ValueKey(('from', center, _times)), sides = padding.copyWith(top: 0, bottom: 0);
    controller
      .._covered = widget.covered
      .._last = items.length - 1 - middle;
    return NotificationListener<Opening>(
      onNotification: (opening) {
        opening.isOver ? controller._show(opening.what) : controller.letGo();
        return true;
      },
      child: Listener(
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
        // Each one is drawn by itself: [_Below] sees to it.
        addRepaintBoundaries: false,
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
    _letGoOf(widget.controller);
    super.dispose();
  }
}

/// Leaves [gap] above something, and nothing while there is nothing to see.
/// What is drawn again in it is drawn alone.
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
  bool get isRepaintBoundary => true;

  /// What it measures, for who looks at it from outside its list.
  double _height = 0;

  @override
  void performLayout() {
    final child = this.child!..layout(constraints, parentUsesSize: true), above = child.size.height == 0 ? 0.0 : _gap;
    (child.parentData! as BoxParentData).offset = Offset(0, above);
    size = Size(child.size.width, _height = child.size.height + above);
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
    if (offset case final _FollowPosition position) {
      position._forward = _forward;
      if (growthDirection == GrowthDirection.forward && correction == 0) position._find(child);
    }
    return correction;
  }

  @override
  void updateOutOfBandData(GrowthDirection growthDirection, SliverGeometry childLayoutGeometry) {
    super.updateOutOfBandData(growthDirection, childLayoutGeometry);
    if (growthDirection == GrowthDirection.forward) _forward += childLayoutGeometry.scrollExtent;
  }
}
