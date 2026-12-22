import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../core/translations.dart';

/// What a page that shows the app doing something by itself asks for: where a
/// thing is on the screen, and to write in the field that has the focus. It
/// presses with pointer events, as any finger would.
class PageTarget {
  const PageTarget({this.key, this.text, this.match = 'exact', this.vars = const {}, this.nth = 0});

  /// A label by its key in the app's translations, or the `ValueKey` of a widget.
  final String? key;

  /// A text as it is on the screen.
  final String? text;

  /// `exact`, `starts` or `has`.
  final String match;
  final Map<String, String> vars;

  /// Which one, when there are several; -1 is the last.
  final int nth;
}

String _label(PageTarget target, String language) {
  var label = target.text ?? translations[language]?[target.key] ?? target.key ?? '';
  target.vars.forEach((name, value) => label = label.replaceAll('{$name}', value));
  return label;
}

/// What a widget says, to the eye or to a screen reader.
Iterable<String> _says(Widget widget) => switch (widget) {
      RichText(:final text) => [text.toPlainText(includePlaceholders: false)],
      Tooltip(:final message?) => [message],
      Semantics(properties: SemanticsProperties(:final label?)) => [label],
      TextField(:final decoration?) => [?decoration.hintText, ?decoration.labelText],
      _ => const [],
    };

List<Element> _elements(Element root, PageTarget target, String language) {
  final wanted = _label(target, language);
  bool matches(String text) => switch (target.match) {
        'starts' => text.trim().startsWith(wanted),
        'has' => text.contains(wanted),
        _ => text.trim() == wanted,
      };
  final keyed = <Element>[], labelled = <Element>[];
  void visit(Element element) {
    final key = element.widget.key;
    if (target.key != null && key is ValueKey<String> && key.value == target.key) keyed.add(element);
    if (_says(element.widget).any(matches)) labelled.add(element);
    element.visitChildren(visit);
  }

  visit(root);
  return keyed.isEmpty ? labelled : keyed;
}

/// Its place on the screen, when a finger there would touch it: a page under another one is not found.
Rect? _touchable(Element element) {
  final box = element.renderObject;
  if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return null;
  final place = box.localToGlobal(Offset.zero) & box.size;
  final hit = HitTestResult();
  WidgetsBinding.instance.hitTestInView(hit, place.center, View.of(element).viewId);
  return hit.path.any((entry) => entry.target == box) ? place : null;
}

Rect? findOnScreen(Element root, PageTarget target, String language) {
  final places = <Rect>[];
  for (final element in _elements(root, target, language)) {
    final place = _touchable(element);
    // A button and the words in it are the same thing.
    if (place != null && !places.any((other) => other.overlaps(place) && (other.center - place.center).distance < 12)) places.add(place);
  }
  final index = target.nth < 0 ? places.length + target.nth : target.nth;
  return index >= 0 && index < places.length ? places[index] : null;
}

/// Scrolls until it is in sight, when it is further down. A list only builds
/// what is near: while it has not built the target yet, it goes down a page.
void revealOnScreen(Element root, PageTarget target, String language) {
  final found = _elements(root, target, language);
  if (found.isEmpty) return _pageDown(root);
  final element = found[target.nth < 0 ? found.length - 1 : target.nth.clamp(0, found.length - 1)];
  // Asked again and again until it is there: what is already moving is left alone.
  if (Scrollable.maybeOf(element)?.position.isScrollingNotifier.value ?? false) return;
  Scrollable.ensureVisible(element, alignment: .5, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
}

void _pageDown(Element root) {
  ScrollableState? front;
  void visit(Element element) {
    if (element is StatefulElement && element.state is ScrollableState) {
      final list = element.state as ScrollableState;
      final box = element.renderObject;
      if (list.axisDirection == AxisDirection.down && box is RenderBox && box.attached && box.hasSize && _onScreen(element, box)) {
        if (list.position.hasContentDimensions && list.position.extentAfter > 0) front = list;
      }
    }
    element.visitChildren(visit);
  }

  visit(root);
  final position = front?.position;
  if (position == null || position.isScrollingNotifier.value) return;
  final next = (position.pixels + position.viewportDimension * .7).clamp(position.minScrollExtent, position.maxScrollExtent);
  position.animateTo(next, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
}

/// Whether a finger in the middle of it would touch something of it.
bool _onScreen(Element element, RenderBox box) {
  final hit = HitTestResult();
  WidgetsBinding.instance.hitTestInView(hit, (box.localToGlobal(Offset.zero) & box.size).center, View.of(element).viewId);
  return hit.path.any((entry) => entry.target is RenderObject && _within(entry.target as RenderObject, box));
}

bool _within(RenderObject object, RenderObject parent) {
  for (RenderObject? at = object; at != null; at = at.parent) {
    if (identical(at, parent)) return true;
  }
  return false;
}

/// The field with the focus says [text], as if its last letter had just been typed.
void writeInFocus(String text) {
  final field = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>();
  field?.userUpdateTextEditingValue(
    TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)),
    SelectionChangedCause.keyboard,
  );
}

/// Closes every sheet, dialog and screen over the first one: from there the app
/// starts any walk.
void backToStart(Element root) {
  NavigatorState? first;
  void visit(Element element) {
    if (first != null) return;
    if (element is StatefulElement && element.state is NavigatorState) {
      first = element.state as NavigatorState;
      return;
    }
    element.visitChildren(visit);
  }

  visit(root);
  first?.popUntil((route) => route.isFirst);
}
