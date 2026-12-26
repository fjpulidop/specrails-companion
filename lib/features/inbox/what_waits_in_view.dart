import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notice_address.dart';
import '../../data/cloud/cloud_door.dart';
import '../../data/cloud/notice_opening.dart' show placeOf;
import '../../data/inbox_models.dart';

/// What is on screen that says what waits for the person, or what happened. Whoever is about to
/// say it over them asks here first, and neither knows the other.
class WhatWaitsLists {
  final _all = <_SaysWhatWaitsState>{};

  /// The ones that the person has in front. As of the last frame: to be asked after one, not while the screen is built.
  List<SaysWhatWaits> get inView => [for (final one in _all) if (one._isInView) one.widget];

  /// One of them is a list of what waits, or the screen of what [row] is about.
  bool has(InboxItem row) => inView.any((one) => one.counts != null || one.here == placeOf(row));
}

final whatWaitsListsProvider = Provider<WhatWaitsLists>((_) => WhatWaitsLists());

/// Around what says something of what the person may not have seen: a list, a row, or its own screen.
class SaysWhatWaits extends ConsumerStatefulWidget {
  /// What it is about by name. Once the person has had it in front for a moment, that is seen.
  final bool Function(CloudNews one)? names;

  /// For a list: all that it has or leads to, also what is not named on the screen. It is not said over it.
  final bool Function(CloudNews one)? counts;

  /// Of a mission, a Spec or a chain: its own screen.
  final NoticeAddress? here;

  /// Nothing at all is said over it.
  final bool isQuiet;
  final Widget child;
  const SaysWhatWaits({super.key, this.names, this.counts, this.here, this.isQuiet = false, required this.child});

  /// The screen of what is [here]: a mission, a Spec or a chain.
  SaysWhatWaits.own(NoticeAddress here, {Key? key, required Widget child}) : this(key: key, names: (one) => one.where == here, here: here, child: child);

  /// A row of what waits.
  SaysWhatWaits.row(InboxItem row, {Key? key, required Widget child}) : this(key: key, names: (one) => one.waits && one.where == placeOf(row), child: child);
  @override
  ConsumerState<SaysWhatWaits> createState() => _SaysWhatWaitsState();
}

class _SaysWhatWaitsState extends ConsumerState<SaysWhatWaits> {
  late final WhatWaitsLists _lists;

  @override
  void initState() {
    super.initState();
    _lists = ref.read(whatWaitsListsProvider).._all.add(this);
  }

  @override
  void dispose() {
    _lists._all.remove(this);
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
