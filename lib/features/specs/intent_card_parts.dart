import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/intent_card.dart';
import '../../data/spec_models.dart' show IntentGap;
import 'spec_ui.dart';

// Small pieces the card of an Intent is made of.

/// A card that takes the person to what the gesture at its foot is about.
abstract interface class AgreeCard {
  /// They agree to what they have had in front of it: none of that is new any more.
  void agree();

  /// To what is missing (see [IntentGap.kind]), to write it.
  void goTo(String missing);

  /// To the question that nobody has answered.
  void goToQuestion();

  /// To what is not as they had it in front, [at] that part (see [InFront.says]), or to the beginning when something is
  /// gone and nothing says so. From then on they have all of it in front.
  void goToNews(String? at);

  /// To what they wrote and could not be written or, when there are no words of theirs to show, to [at].
  void goToUnwritten([String? at]);

  /// To what the reading left marked.
  void goToMarks();

  /// To the first thing that is new where they cannot see it.
  void goToUnseen();

  /// To what to be careful with, when it is on the card.
  void goToCareful();
}

/// Does [then] once what has just changed is on the screen.
void onceShown(VoidCallback then) => WidgetsBinding.instance
  ..addPostFrameCallback((_) => then())
  ..ensureVisualUpdate();

/// Brings what [place] names in front of them, once it is there.
void showPlace(GlobalKey place) => onceShown(() {
  final at = place.currentContext;
  if (at == null || !at.mounted) return;
  Scrollable.ensureVisible(at, alignment: .15, duration: MediaQuery.of(at).disableAnimations ? Duration.zero : const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
  // Whoever hears the screen goes there too.
  at.findRenderObject()?.sendSemanticsEvent(const FocusSemanticEvent());
});

/// The list it is in goes back to its beginning when what it says becomes
/// something else: an Intent they have agreed to, or one they have taken back.
class FromTheTop extends StatefulWidget {
  final Object of;
  final Widget child;
  const FromTheTop({super.key, required this.of, required this.child});

  @override
  State<FromTheTop> createState() => _FromTheTopState();
}

class _FromTheTopState extends State<FromTheTop> {
  @override
  void didUpdateWidget(FromTheTop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.of == widget.of) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.maybeOf(context)?.position.jumpTo(0);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Says beside a text that it is new, or that it was reworded, since the person last had it in front.
TextSpan? freshSpan(BuildContext context, Fresh fresh) => fresh == Fresh.no
    ? null
    : TextSpan(text: '  ${context.tr(fresh == Fresh.added ? 'New|card' : 'Changed|card')}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.colors.info));

/// One line of the card, whole, that opens to say more and to be changed.
class CardLine extends StatefulWidget {
  final String text;
  final Fresh fresh;

  /// What is [fresh] is inside, where it is said once it is open.
  final bool freshInside;

  /// Something to know of it without opening it.
  final String? note;

  /// A list to read more than to open: a dot instead of the arrow.
  final bool plain;

  /// It names what it holds, more than it says it.
  final bool quiet;

  /// It is open until they close it.
  final bool startsOpen;
  final VoidCallback? onOpened;
  final WidgetBuilder detail;
  const CardLine({super.key, required this.text, this.fresh = Fresh.no, this.freshInside = false, this.note, this.plain = false, this.quiet = false, this.startsOpen = false, this.onOpened, required this.detail});

  @override
  State<CardLine> createState() => CardLineState();
}

class CardLineState extends State<CardLine> {
  late bool _open = widget.startsOpen;

  /// Opens it from outside: what they pressed is explained in it.
  void open() {
    if (!_open) _toggle();
  }

  void _toggle() {
    setState(() => _open = !_open);
    if (_open) widget.onOpened?.call();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final still = MediaQuery.of(context).disableAnimations;
    final dot = widget.plain && !_open;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        button: true,
        expanded: _open,
        child: InkWell(
          onTap: _toggle,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 24,
                  height: MediaQuery.textScalerOf(context).scale(21),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: dot
                        ? Padding(padding: const EdgeInsets.only(left: 6), child: SizedBox.square(dimension: 5, child: DecoratedBox(decoration: BoxDecoration(color: c.textMuted, shape: BoxShape.circle))))
                        : AnimatedRotation(turns: _open ? .25 : 0, duration: still ? Duration.zero : const Duration(milliseconds: 180), child: Icon(Icons.chevron_right, size: 20, color: c.textMuted)),
                  ),
                ),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text.rich(
                      TextSpan(text: widget.text, children: [?freshSpan(context, _open && widget.freshInside ? Fresh.no : widget.fresh)]),
                      style: TextStyle(fontSize: 15, height: 1.4, color: widget.quiet && !_open ? c.textMuted : c.textPrimary),
                    ),
                    if (widget.note != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(widget.note!, style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted))),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
      AnimatedSize(
        duration: still ? Duration.zero : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topLeft,
        child: _open ? Padding(padding: const EdgeInsets.only(left: 24, bottom: 12), child: Builder(builder: widget.detail)) : const SizedBox(width: double.infinity),
      ),
    ]);
  }
}

/// What an open line says of it, one under the other.
class CardDetail extends StatelessWidget {
  final List<Widget> children;
  final double gap;
  const CardDetail({super.key, required this.children, this.gap = 8});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final (index, child) in children.indexed) Padding(padding: EdgeInsets.only(top: index == 0 ? 0 : gap), child: child)],
  );
}

/// Something said about a line, under it.
class CardSaid extends StatelessWidget {
  final String text;
  final bool strong;
  final Fresh fresh;
  const CardSaid(this.text, {super.key, this.strong = false, this.fresh = Fresh.no});

  @override
  Widget build(BuildContext context) => ReadApart(child: Text.rich(TextSpan(text: text, children: [?freshSpan(context, fresh)]), style: TextStyle(fontSize: 14, height: 1.4, color: strong ? context.colors.textPrimary : context.colors.textMuted)));
}

const _said = 'It used to say: {text}';

/// Under something of the card that says something else [now]: what it said. [reads]: how that is read, where it is kept another way.
Widget? saidBefore(BuildContext context, String? before, {required String now, String Function(String before)? reads, String sentence = _said}) =>
    before == null || before == now || before.trim().isEmpty ? null : CardSaid(context.trf(sentence, {'text': (reads?.call(before) ?? before).trim()}));

/// The same of what is always in sight: until they have read what it says now.
Widget? sinceRead(BuildContext context, Map<String, SeenPart> seen, CardPart? part, {String Function(String before)? reads, String sentence = _said}) =>
    part != null && freshOf(seen, part) == Fresh.changed ? saidBefore(context, seen[part.key]!.text, now: part.text, reads: reads, sentence: sentence) : null;

/// What can be done about a line, side by side while there is room.
class CardActions extends StatelessWidget {
  final List<Widget> children;
  const CardActions({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: children);
}

/// Something quiet that can be done where it is said.
class CardQuiet extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  const CardQuiet(this.label, {super.key, this.onPressed, this.icon});

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 8), foregroundColor: context.colors.textPrimary);
    return icon == null ? TextButton(onPressed: onPressed, style: style, child: Text(label)) : TextButton.icon(onPressed: onPressed, style: style, icon: Icon(icon, size: 18), label: Text(label));
  }
}

/// A text of the card that is changed by pressing it, or asked for in its own place while it is empty.
class CardText extends StatelessWidget {
  final String text;

  /// What goes there, while there is nothing.
  final String asks;
  final TextStyle style;
  final Fresh fresh;

  /// Null: it is only read here.
  final VoidCallback? onEdit;
  const CardText(this.text, {super.key, required this.asks, required this.style, this.fresh = Fresh.no, this.onEdit});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (text.trim().isEmpty) {
      return onEdit == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: OutlinedButton.icon(
                onPressed: onEdit,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), foregroundColor: c.textMuted, side: BorderSide(color: c.border), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(asks),
              ),
            );
    }
    final body = Text.rich(TextSpan(text: text, children: [
      ?freshSpan(context, fresh),
      if (onEdit != null) ..._mark(holdsLock ? Icons.lock_outline : Icons.edit_outlined, c.textMuted),
    ]), style: style);
    if (onEdit == null) return ReadApart(child: Padding(padding: const EdgeInsets.only(bottom: 4), child: body));
    return Semantics(
      button: true,
      hint: context.tr('Edit'),
      child: InkWell(onTap: onEdit, borderRadius: BorderRadius.circular(10), child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 44), child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: body)))),
    );
  }

  bool get holdsLock => text.contains('[path]');

  /// An icon written as one letter more, so that it goes with the last word and never alone to a line of its own.
  static List<TextSpan> _mark(IconData icon, Color color) => [
    const TextSpan(text: '\u00A0'),
    TextSpan(
      text: String.fromCharCode(icon.codePoint),
      semanticsLabel: '',
      // What is left out here is taken from the text around it: its weight too, which would thicken the drawing.
      style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: 15, fontWeight: FontWeight.w400, letterSpacing: 0, height: 1, color: color),
    ),
  ];
}

/// The letters of what it does, which is read first.
TextStyle outcomeStyle(BuildContext context) => TextStyle(fontSize: 20, height: 1.3, fontWeight: FontWeight.w600, letterSpacing: -.3, color: context.colors.textPrimary);

/// A danger, said where it applies.
class CarefulLine extends StatelessWidget {
  final String text;
  final Fresh fresh;
  const CarefulLine(this.text, {super.key, this.fresh = Fresh.no});

  @override
  Widget build(BuildContext context) => SpecLine(icon: Icons.warning_amber_rounded, color: context.colors.warning, text: context.trf('Careful: {text}', {'text': text}), mark: freshSpan(context, fresh));
}
