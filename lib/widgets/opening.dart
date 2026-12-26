import 'package:flutter/widgets.dart';

/// Something in a page is opened by the person: told when it begins, and when
/// it is as tall as it will be. Who moves the page keeps still what they read,
/// and brings all of it into view.
class Opening extends Notification {
  /// What it is, with the words that open it.
  final BuildContext what;
  final bool isOver;
  const Opening._(this.what, {required this.isOver});

  static void begins(State what) => Opening._(what.context, isOver: false).dispatch(what.context);
  static void ends(State what) => Opening._(what.context, isOver: true).dispatch(what.context);

  /// It is all there in the next frame.
  static void atOnce(State what) {
    begins(what);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (what.mounted) ends(what);
    });
  }
}
