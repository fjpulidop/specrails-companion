import 'package:flutter/material.dart';

/// A conversation with something over its top and something over its foot: the
/// title and what is to be known, the state of the turn and the message box.
/// The [conversation] is told how much of it they cover while it is laid out,
/// so none of them moves what is read when it comes, grows or goes, and its end
/// is never under them for a frame.
class ConversationFrame extends StatelessWidget {
  final Widget head, foot;
  final Widget Function(BuildContext context, EdgeInsets covered) conversation;
  const ConversationFrame({super.key, required this.head, required this.foot, required this.conversation});

  @override
  Widget build(BuildContext context) => _alone(
    CustomMultiChildLayout(
      delegate: _Frame(),
      children: [
        LayoutId(
          id: _Part.conversation,
          child: _alone(LayoutBuilder(builder: (context, constraints) => conversation(context, (constraints as _Covered).covered))),
        ),
        LayoutId(id: _Part.head, child: _alone(head)),
        LayoutId(id: _Part.foot, child: _alone(foot)),
      ],
    ),
  );

  /// One over another, a screen reader would take them for one thing: the only
  /// button of the head would name the whole page, and the message box would
  /// change its place among the rest, and lose the cursor, while one writes.
  Widget _alone(Widget part) => Semantics(container: true, explicitChildNodes: true, child: part);
}

enum _Part { conversation, head, foot }

class _Frame extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final across = BoxConstraints(minWidth: size.width, maxWidth: size.width, maxHeight: size.height);
    final head = layoutChild(_Part.head, across).height, foot = layoutChild(_Part.foot, across).height;
    positionChild(_Part.head, Offset.zero);
    positionChild(_Part.foot, Offset(0, size.height - foot));
    layoutChild(_Part.conversation, _Covered(size, EdgeInsets.only(top: head, bottom: foot)));
    positionChild(_Part.conversation, Offset.zero);
  }

  @override
  bool shouldRelayout(_Frame old) => false;
}

/// What is covered goes with the size, so the conversation is laid out again when either changes.
class _Covered extends BoxConstraints {
  _Covered(super.size, this.covered) : super.tight();
  final EdgeInsets covered;

  @override
  bool operator ==(Object other) => other is _Covered && other.covered == covered && super == other;
  @override
  int get hashCode => Object.hash(super.hashCode, covered);
}
