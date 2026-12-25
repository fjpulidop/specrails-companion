import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The lists on screen that say what waits for the person. Whoever is about to
/// say it over them asks here first, and neither knows the other.
class WhatWaitsLists {
  final _lists = <_SaysWhatWaitsState>{};

  /// The person has one of them in front. As of the last frame: to be asked after one, not while the screen is built.
  bool get isAnyInView => _lists.any((list) => list._isInView);
}

final whatWaitsListsProvider = Provider<WhatWaitsLists>((_) => WhatWaitsLists());

/// Around a list that says what waits for the person.
class SaysWhatWaits extends ConsumerStatefulWidget {
  final Widget child;
  const SaysWhatWaits({super.key, required this.child});
  @override
  ConsumerState<SaysWhatWaits> createState() => _SaysWhatWaitsState();
}

class _SaysWhatWaitsState extends ConsumerState<SaysWhatWaits> {
  late final WhatWaitsLists _all;

  @override
  void initState() {
    super.initState();
    _all = ref.read(whatWaitsListsProvider).._lists.add(this);
  }

  @override
  void dispose() {
    _all._lists.remove(this);
    super.dispose();
  }

  /// Half of it at least is on the screen: neither scrolled away, nor under
  /// another screen, nor pushed aside by a menu.
  bool get _isInView {
    // A screen that is wholly under another one is not painted, and its animations wait.
    if (!mounted || !TickerMode.valuesOf(context).enabled) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return false;
    var seen = Offset.zero & box.size;
    RenderObject child = box;
    for (var parent = box.parent; parent != null; parent = parent.parent) {
      if (!parent.paintsChild(child)) return false;
      if (parent is RenderView) {
        seen = seen.intersect(Offset.zero & parent.size);
        break;
      }
      final place = Matrix4.identity();
      parent.applyPaintTransform(child, place);
      seen = MatrixUtils.transformRect(place, seen);
      if (parent.describeApproximatePaintClip(child) case final clip?) seen = seen.intersect(clip);
      if (seen.isEmpty) return false;
      child = parent;
    }
    return !seen.isEmpty && seen.width * seen.height * 2 >= box.size.width * box.size.height;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
