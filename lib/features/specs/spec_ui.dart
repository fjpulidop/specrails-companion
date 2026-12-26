// Small pieces the Spec's screens share: a section heading, a line with its
// mark, and the sheets that ask the person for a text.
import 'dart:async';
import 'dart:math' show max;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_providers.dart' show DataSource, cloudProvider, sourceProvider;
import '../../data/intent_providers.dart' show OnWriting, Writing;
import '../../data/providers.dart' show outOfReachProvider;
import '../../widgets/adaptive.dart';
import '../cloud/cloud_words.dart' show cloudFreshness;

/// How far from the sides of the screen what a Spec or a plan says begins.
const specMargin = 20.0;

class SpecHeading extends StatelessWidget {
  final String text;

  /// Something to know of what is under it, right after its words.
  final TextSpan? mark;
  final String? trailing;
  const SpecHeading(this.text, {super.key, this.mark, this.trailing});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: .6, color: c.textMuted);
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 6),
        child: Row(children: [
          Expanded(child: Text.rich(TextSpan(text: text.toUpperCase(), children: [?mark]), style: style)),
          if (trailing != null) Text(trailing!, style: style.copyWith(letterSpacing: 0)),
        ]),
      ),
    );
  }
}

/// The time an agent has worked, [ms] at the moment it was read. While it
/// [isGoing] it goes on by itself: its seconds in the first minute, then its minutes.
class WorkedTime extends StatefulWidget {
  final int ms;
  final bool isGoing;
  final Widget Function(BuildContext context, int ms) builder;
  const WorkedTime({super.key, required this.ms, required this.isGoing, required this.builder});

  @override
  State<WorkedTime> createState() => _WorkedTimeState();
}

class _WorkedTimeState extends State<WorkedTime> {
  Timer? _next;

  /// What it was when it began to count, and when that was.
  late int _from;
  late Duration _read;

  /// The clock of the frames, which also counts what the phone slept.
  static Duration get _clock => SchedulerBinding.instance.currentSystemFrameTimeStamp;
  int get _now => _from + (widget.isGoing ? max(0, (_clock - _read).inMilliseconds) : 0);

  @override
  void initState() {
    super.initState();
    _begin(widget.ms);
  }

  @override
  void didUpdateWidget(WorkedTime old) {
    super.didUpdateWidget(old);
    if (old.ms == widget.ms && old.isGoing == widget.isGoing) return;
    // Two readings do not agree to the second, and while it goes on it does not go back for that.
    final ahead = old.isGoing && widget.isGoing ? _now - widget.ms : 0;
    _begin(ahead > 0 && ahead < 3 * Duration.millisecondsPerSecond ? _now : widget.ms);
  }

  void _begin(int ms) {
    _from = ms;
    _read = _clock;
    _wait();
  }

  void _wait() {
    _next?.cancel();
    _next = null;
    if (!widget.isGoing) return;
    final now = _now, each = now < Duration.millisecondsPerMinute ? Duration.millisecondsPerSecond : Duration.millisecondsPerMinute;
    _next = Timer(Duration(milliseconds: each - now % each), () {
      setState(() {});
      // Counted from the frame that shows it.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _wait();
      });
    });
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now);
}

/// Whoever hears the screen gets this on its own and in its place, instead of
/// run together with every other text of the list it is in.
class ReadApart extends StatelessWidget {
  final Widget child;
  const ReadApart({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Semantics(container: true, child: child);
}

/// One line of a section: a mark that says how it stands, the text, and what
/// hangs from it.
class SpecLine extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String text;

  /// Something to know of it, right after its words.
  final TextSpan? mark;
  final List<String> under;
  final Widget? trailing;
  final Widget? below;
  final bool mono;

  /// It does not stand any more: something else took its place.
  final bool struck;
  final VoidCallback? onTap;
  const SpecLine({super.key, required this.icon, this.color, required this.text, this.mark, this.under = const [], this.trailing, this.below, this.mono = false, this.struck = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 16, color: color ?? c.textMuted)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(TextSpan(text: text, children: [?mark]), style: mono
                    ? TextStyle(fontSize: 13, height: 1.35, color: c.textPrimary, fontFamily: monoFont, fontFamilyFallback: monoFallback)
                    : TextStyle(fontSize: 14, height: 1.35, color: struck ? c.textMuted : c.textPrimary, decoration: struck ? TextDecoration.lineThrough : null)),
                for (final u in under) Padding(padding: const EdgeInsets.only(top: 2), child: Text(u, style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted))),
                ?below,
              ],
            ),
          ),
          if (trailing != null) Padding(padding: const EdgeInsets.only(left: 8), child: trailing),
        ],
      ),
    );
    return onTap == null ? ReadApart(child: row) : Pressable(onTap: onTap, child: row);
  }
}

/// Over a Spec or a plan while nobody answers, as over a conversation: it is what was last received.
class OutOfReach extends ConsumerWidget {
  const OutOfReach({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloud = ref.watch(sourceProvider) == DataSource.cloud ? ref.watch(cloudProvider.select((view) => view.state)) : null;
    if (!(cloud?.offline ?? ref.watch(outOfReachProvider))) return const SizedBox.shrink();
    final c = context.colors;
    return Semantics(
      container: true,
      liveRegion: true,
      child: ColoredBox(
        color: c.info.withValues(alpha: .1),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(children: [
            Icon(Icons.info_outline, size: 15, color: c.info),
            const SizedBox(width: 8),
            Expanded(child: Text(cloud == null ? context.tr('Disconnected · showing the last received state.') : cloudFreshness(context, cloud), style: TextStyle(fontSize: 13, color: c.textPrimary))),
          ]),
        ),
      ),
    );
  }
}

/// What has not been [read]: it is on its way or, when it could not be, [words] and a way to try again.
class NotRead extends StatelessWidget {
  final AsyncValue<Object?> read;
  final String words;
  final VoidCallback onAgain;
  const NotRead(this.read, this.words, {super.key, required this.onAgain});

  @override
  Widget build(BuildContext context) => read.hasError
      ? Column(children: [
          Text(words, style: TextStyle(fontSize: 14, color: context.colors.textMuted)),
          TextButton(onPressed: onAgain, child: Text(context.tr('Try again'))),
        ])
      : const Center(child: CircularProgressIndicator());
}

/// A compact button of a Spec's row or card (44 pt to the touch).
class SpecButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool filled, danger, busy;
  final IconData? icon;

  /// It says something long, to be read whole.
  final bool whole;
  const SpecButton(this.label, {super.key, this.onPressed, this.filled = false, this.danger = false, this.busy = false, this.icon, this.whole = false});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final child = Row(mainAxisSize: MainAxisSize.min, children: [
      if (busy) ...[SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: filled ? c.onPrimary : c.textMuted)), const SizedBox(width: 8)] else if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 6)],
      Flexible(child: whole ? Text(label) : Text(label, maxLines: 2, textAlign: TextAlign.center)),
    ]);
    const shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12)));
    const padding = EdgeInsets.symmetric(horizontal: 14, vertical: 10);
    const size = Size(44, 44);
    final press = busy ? null : onPressed;
    if (filled) return FilledButton(onPressed: press, style: FilledButton.styleFrom(minimumSize: size, padding: padding, shape: shape, backgroundColor: danger ? c.danger : null, foregroundColor: danger ? c.onDanger : null), child: child);
    return OutlinedButton(onPressed: press, style: OutlinedButton.styleFrom(minimumSize: size, padding: padding, shape: shape, foregroundColor: danger ? c.danger : c.textPrimary, side: BorderSide(color: c.border)), child: child);
  }
}

/// A few choices of which one stands, one under the other.
class ChoiceGroup extends StatelessWidget {
  final String label;
  final List<Widget> children;
  const ChoiceGroup({super.key, required this.label, required this.children});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      role: SemanticsRole.radioGroup,
      label: label,
      child: DecoratedBox(
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.border)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Material(type: MaterialType.transparency, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
        ),
      ),
    );
  }
}

/// One of them: its mark is empty, a dot when it is the one taken if nobody says otherwise, or a check when it is theirs.
class ChoiceRow extends StatelessWidget {
  final String text;
  final String? tag, under;
  final IconData? icon;
  final bool chosen, theirs, divided;
  final VoidCallback? onTap;
  const ChoiceRow({super.key, required this.text, this.tag, this.under, this.icon, required this.chosen, this.theirs = false, this.divided = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          color: chosen ? c.primary.withValues(alpha: .06) : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: divided ? BoxDecoration(border: Border(top: BorderSide(color: c.border))) : null,
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(21),
                child: Center(child: icon != null ? Icon(icon, size: 20, color: c.textMuted) : Icon(theirs ? Icons.check_circle : chosen ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 20, color: chosen ? c.primary : c.textMuted)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(
                    TextSpan(text: text, children: [if (tag != null) TextSpan(text: '  $tag', style: TextStyle(fontSize: 13, color: c.textMuted))]),
                    style: TextStyle(fontSize: 15, height: 1.4, color: c.textPrimary),
                  ),
                  if (under != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(under!, style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted))),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A finger that taps twice within this has pressed once.
const sameTap = Duration(milliseconds: 600);

/// What a finger taps twice counts once, and nothing that has just come to the place of what it tapped takes the second
/// tap. In a text, that is how a word is chosen.
class OnePress extends StatefulWidget {
  final Widget child;

  /// It opens over what they pressed, and only the second tap of the finger that opened it is not for it: neither what is under it now, nor closing it.
  final bool isOver;
  const OnePress({super.key, this.isOver = false, required this.child});

  @override
  State<OnePress> createState() => _OnePressState();
}

class _OnePressState extends State<OnePress> {
  /// Every one there is, one under the other, hears every tap: also the one that opens a sheet, and the one that closes it.
  static final _all = <_OnePressState>[];
  Offset? _down, _tapped;
  Timer? _same, _opening;

  @override
  void initState() {
    super.initState();
    if (widget.isOver) _opening = Timer(sameTap, () => setState(() {}));
    if (_all.lastOrNull?._tapped case final at?) _tap(at);
    _all.add(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_hear);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_hear);
    _all.remove(this);
    _same?.cancel();
    _opening?.cancel();
    super.dispose();
  }

  void _hear(PointerEvent event) {
    if (event is PointerDownEvent) _down = event.position;
    if (event is PointerUpEvent && _down != null && (event.position - _down!).distance < kTouchSlop) _tap(event.position);
  }

  void _tap(Offset at) {
    _same?.cancel();
    _tapped = at;
    _same = Timer(sameTap, () => _tapped = null);
  }

  bool get _isOpening => _opening?.isActive ?? false;

  bool _isSecond(PointerDownEvent tap) {
    if (widget.isOver && !_isOpening) return false;
    // Of a screen that is still coming in, whatever is under the finger is not what they saw there.
    final isComingIn = ModalRoute.of(context)?.animation?.status == AnimationStatus.forward;
    if (!isComingIn && (_tapped == null || (tap.position - _tapped!).distance > kTouchSlop)) return false;
    final under = HitTestResult();
    WidgetsBinding.instance.hitTestInView(under, tap.position, tap.viewId);
    return !under.path.any((entry) => entry.target is RenderEditable);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_isOpening,
    child: RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {_SecondTap: GestureRecognizerFactoryWithHandlers<_SecondTap>(_SecondTap.new, (tap) => tap.isSecond = _isSecond)},
      child: widget.child,
    ),
  );
}

/// Takes a tap for itself, so that nothing under it hears it. Dragged, it is for what scrolls.
class _SecondTap extends OneSequenceGestureRecognizer {
  late bool Function(PointerDownEvent tap) isSecond;

  @override
  bool isPointerAllowed(PointerDownEvent event) => super.isPointerAllowed(event) && isSecond(event);

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent) resolve(GestureDisposition.accepted);
    stopTrackingIfPointerNoLongerDown(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'second tap';
}

/// Letters so large that two things hardly fit side by side.
bool hasLargeLetters(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 13;

/// Letters so large, on a screen so small, that not even what is always in reach fits whole over what is read.
bool hasLittleRoom(BuildContext context) => hasLargeLetters(context) && MediaQuery.sizeOf(context).width < 600 && MediaQuery.sizeOf(context).height < 700;

/// How a sheet ends: what it does, and leaving it as it was.
class SheetEnds extends StatelessWidget {
  final Widget done;

  /// What it does is under way: it is not left meanwhile, unless it [goesOn] without them.
  final bool busy, goesOn;
  const SheetEnds(this.done, {super.key, this.busy = false, this.goesOn = false});

  @override
  Widget build(BuildContext context) {
    final leave = SpecButton(context.tr(busy && goesOn ? 'Close' : 'Cancel'), onPressed: busy && !goesOn ? null : () => Navigator.pop(context, _leaves));
    return hasLargeLetters(context) && MediaQuery.sizeOf(context).width < 600
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [done, const SizedBox(height: 8), leave])
        : Row(children: [Expanded(child: leave), const SizedBox(width: 10), Expanded(child: done)]);
  }
}

/// A sheet over the keyboard where the person writes. With something [written] in it, a touch outside it or a drag does
/// not close it, which would throw that away. How it ends ([ends]) is always in sight.
class WriteSheet extends StatelessWidget {
  final bool written;

  /// What it does is under way: nothing in it changes meanwhile.
  final bool busy;
  final List<Widget> children;
  final Widget ends;
  const WriteSheet({super.key, required this.written, this.busy = false, required this.children, required this.ends});

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !written,
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      // For a screen reader this would become another thing with the first letter, and the field in it would lose the keyboard.
      excludeFromSemantics: true,
      onVerticalDragStart: written ? (_) {} : null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 36, child: Center(child: Container(width: 32, height: 4, decoration: BoxDecoration(color: context.colors.textMuted.withValues(alpha: .4), borderRadius: BorderRadius.circular(2))))),
          Flexible(
            child: SingleChildScrollView(
              child: ExcludeFocus(
                excluding: busy,
                child: ExcludeSemantics(
                  // In a browser, a screen reader writes in a field of the page's own.
                  excluding: busy,
                  child: AbsorbPointer(absorbing: busy, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          ends,
        ]),
      ),
    ),
  );
}

/// What a sheet ends with when they leave it as it was. It ends with nothing when something else closes it.
const _leaves = #leaves;

/// Shows a [WriteSheet]. Null when they leave it as it was. [taken]: what it gives when something else closes it, like a notice that they open.
Future<T?> showWriteSheet<T>(BuildContext context, Widget sheet, {T? Function()? taken}) async {
  final end = await showModalBottomSheet<Object>(context: context, isScrollControlled: true, useSafeArea: true, backgroundColor: context.colors.background, builder: (_) => OnePress(isOver: true, child: sheet));
  return end is T ? end : end == null ? taken?.call() : null;
}

/// What a sheet tells of what is in it so far, and whether they have written any of it.
typedef _Tells<T> = void Function(T typed, {required bool isNew});

/// Asks for something in a sheet, and tells [onWriting] how that goes. What they were writing when something else closed
/// it is given too, to whoever hears that it was so.
Future<T?> _ask<T>(BuildContext context, OnWriting<T>? onWriting, Widget Function(_Tells<T> onTyped) sheet) {
  T? written;
  return showWriteSheet(context, sheet((typed, {required isNew}) {
    written = isNew ? typed : null;
    onWriting?.call(isNew ? Writing.something : Writing.nothing, written);
  }), taken: () {
    if (written == null || onWriting == null) return null;
    onWriting(Writing.left, written);
    return written;
  });
}

/// Does what they wrote in a sheet. Null once it is done, and what came in the way when it is not.
typedef Send<T> = Future<String?> Function(T typed);

/// A sheet that asks for something. With [send] it stays in front of them, with all that they wrote, until that is done.
class _AskSheet<T extends Object> extends StatefulWidget {
  final bool written;
  final List<Widget> children;
  final String name, action;

  /// Null: it cannot go as it is.
  final T? typed;
  final Send<T>? send;
  const _AskSheet(this.name, {required this.action, required this.typed, required this.send, required this.written, required this.children});

  @override
  State<_AskSheet<T>> createState() => _AskSheetState<T>();
}

class _AskSheetState<T extends Object> extends State<_AskSheet<T>> {
  bool _busy = false;
  String? _failure;

  Future<void> _end(T typed) async {
    if (widget.send case final send?) {
      final sheet = ModalRoute.of(context)!, host = ScaffoldMessenger.of(context), failed = context.tr('Update failed');
      setState(() {
        _busy = true;
        _failure = null;
      });
      String? failure;
      try {
        failure = await send(typed);
      } catch (_) {
        failure = failed; // What asked for it is not there any more.
      }
      if (!mounted || !sheet.isActive) {
        if (failure != null) host.showSnackBar(SnackBar(content: Text(failure)));
        return;
      }
      if (failure != null) {
        return setState(() {
          _busy = false;
          _failure = failure;
        });
      }
    }
    Navigator.pop(context, typed);
  }

  @override
  Widget build(BuildContext context) {
    final typed = widget.typed;
    return WriteSheet(
      written: widget.written,
      busy: _busy,
      ends: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_failure case final failure?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(liveRegion: true, child: Text(failure, style: TextStyle(fontSize: 14, height: 1.35, color: context.colors.danger))),
          ),
        SheetEnds(busy: _busy, goesOn: true, SpecButton(widget.action, key: ValueKey(widget.name), filled: true, busy: _busy, onPressed: typed == null ? null : () => _end(typed))),
      ]),
      children: widget.children,
    );
  }
}

/// How much Desktop takes of what they write: how many characters or, of a list, how many in each line and how many lines.
typedef Most = ({int text, int? lines});
const Most mostTitle = (text: 200, lines: null), mostText = (text: 4000, lines: null), mostCriterion = (text: 600, lines: null), mostShown = (text: 300, lines: null), mostReason = (text: 1000, lines: null), mostList = (text: 600, lines: 30);

/// How much there is of what there may be too much of.
({int has, int most}) _measured(String text, Most most) {
  if (most.lines == null) return (has: text.trim().length, most: most.text);
  final lines = [for (final line in text.split('\n')) if (line.trim().isNotEmpty) line.trim().length];
  return lines.length > most.lines! ? (has: lines.length, most: most.lines!) : (has: lines.fold(0, max), most: most.text);
}

bool _fits(TextEditingController field, Most limit) {
  final (:has, :most) = _measured(field.text, limit);
  return has <= most;
}

/// Where they write. What is too much is said, and never cut.
class _Field extends StatelessWidget {
  final String name;
  final TextEditingController controller;
  final Most most;
  final int minLines, maxLines;
  final bool autofocus;
  final InputDecoration decoration;
  final VoidCallback onChanged;
  const _Field(this.name, {required this.controller, required this.most, required this.minLines, required this.maxLines, this.autofocus = false, required this.decoration, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final (:has, most: top) = _measured(controller.text, most);
    return TextField(
      key: ValueKey(name),
      controller: controller,
      autofocus: autofocus,
      minLines: minLines,
      maxLines: maxLines,
      textCapitalization: TextCapitalization.sentences,
      decoration: decoration.copyWith(border: const OutlineInputBorder(), errorText: has > top ? '$has / $top' : null, counterText: has <= top && has > top * .9 ? '$has / $top' : null),
      onChanged: (_) => onChanged(),
    );
  }
}

/// Asks for one text in a sheet over the keyboard. Null when the person backs out.
Future<String?> askSpecText(BuildContext context, {required String title, String initial = '', String? hint, required String action, int minLines = 2, bool allowEmpty = false, Most most = mostText, OnWriting<String>? onWriting, Send<String>? send}) =>
    _ask(context, onWriting, (onTyped) => _TextSheet(title: title, initial: initial, hint: hint, action: action, minLines: minLines, allowEmpty: allowEmpty, most: most, onTyped: onTyped, send: send));

class _TextSheet extends StatefulWidget {
  final String title, initial, action;
  final String? hint;
  final int minLines;
  final bool allowEmpty;
  final Most most;
  final _Tells<String> onTyped;
  final Send<String>? send;
  const _TextSheet({required this.title, required this.initial, this.hint, required this.action, required this.minLines, required this.allowEmpty, required this.most, required this.onTyped, this.send});

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  late final _text = TextEditingController(text: widget.initial);
  bool get _written => _text.text != widget.initial;
  String get _typed => _text.text.trim();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _AskSheet(
    'spec-text-done',
    action: widget.action,
    typed: _fits(_text, widget.most) && (widget.allowEmpty || _typed.isNotEmpty) ? _typed : null,
    send: widget.send,
    written: _written,
    children: [
      Text(widget.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      const SizedBox(height: 12),
      _Field(
        'spec-text-field',
        controller: _text,
        most: widget.most,
        autofocus: true,
        minLines: widget.minLines,
        maxLines: 8,
        decoration: InputDecoration(hintText: widget.hint),
        onChanged: () {
          setState(() {});
          widget.onTyped(_typed, isNew: _written);
        },
      ),
    ],
  );
}

/// What the person wrote for a criterion: its wording, who can tell that it
/// is met, how that will be shown (when it was asked), and why it changes
/// (once the Spec is saved).
typedef CriterionDraft = ({String text, bool judgement, String reason, String? shown});

/// Asks for a criterion. [withReason]: the Spec is saved, so a change is an
/// amendment and says why, from the [reason] they had written. [textless]: only that is asked (retiring one).
/// [shown]: how it will be shown to be met, to be corrected too.
Future<CriterionDraft?> askSpecCriterion(BuildContext context, {required String title, String text = '', bool judgement = false, String reason = '', bool withReason = false, bool textless = false, String? shown, required String action, OnWriting<CriterionDraft>? onWriting, Send<CriterionDraft>? send}) =>
    _ask(context, onWriting, (onTyped) => _CriterionSheet(title: title, text: text, judgement: judgement, reason: reason, withReason: withReason, textless: textless, shown: shown, action: action, onTyped: onTyped, send: send));

class _CriterionSheet extends StatefulWidget {
  final String title, text, reason, action;
  final bool judgement, withReason, textless;
  final String? shown;
  final _Tells<CriterionDraft> onTyped;
  final Send<CriterionDraft>? send;
  const _CriterionSheet({required this.title, required this.text, required this.judgement, required this.reason, required this.withReason, required this.textless, this.shown, required this.action, required this.onTyped, this.send});

  @override
  State<_CriterionSheet> createState() => _CriterionSheetState();
}

class _CriterionSheetState extends State<_CriterionSheet> {
  late final _wording = TextEditingController(text: widget.text), _how = TextEditingController(text: widget.shown), _reason = TextEditingController(text: widget.reason);
  late bool _forPerson = widget.judgement;
  bool get _written => _wording.text != widget.text || _how.text != (widget.shown ?? '') || _reason.text != widget.reason || _forPerson != widget.judgement;
  CriterionDraft get _typed => (text: _wording.text.trim(), judgement: _forPerson, reason: _reason.text.trim(), shown: widget.shown == null ? null : _how.text.trim());
  bool get _ready =>
      (widget.textless || _wording.text.trim().isNotEmpty && _fits(_wording, mostCriterion) && _fits(_how, mostShown)) && (!widget.withReason || _reason.text.trim().isNotEmpty && _fits(_reason, mostReason));

  @override
  void dispose() {
    for (final field in [_wording, _how, _reason]) {
      field.dispose();
    }
    super.dispose();
  }

  void _changed([VoidCallback? change]) {
    setState(change ?? () {});
    widget.onTyped(_typed, isNew: _written);
  }

  @override
  Widget build(BuildContext context) => _AskSheet(
    'spec-criterion-done',
    action: widget.action,
    typed: _ready ? _typed : null,
    send: widget.send,
    written: _written,
    children: [
      Text(widget.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      if (!widget.textless) ...[
        const SizedBox(height: 12),
        _Field('spec-criterion-text', controller: _wording, most: mostCriterion, autofocus: true, minLines: 2, maxLines: 6, decoration: InputDecoration(hintText: context.tr('Something that can be observed when it is done')), onChanged: _changed),
        const SizedBox(height: 12),
        if (hasLargeLetters(context))
          ChoiceGroup(key: const ValueKey('spec-criterion-kind'), label: widget.title, children: [
            ChoiceRow(text: context.tr('Can be checked'), chosen: !_forPerson, onTap: () => _changed(() => _forPerson = false)),
            ChoiceRow(text: context.tr('For you to judge'), chosen: _forPerson, divided: true, onTap: () => _changed(() => _forPerson = true)),
          ])
        else
          AppSegmented<bool>(
            key: const ValueKey('spec-criterion-kind'),
            segments: {false: context.tr('Can be checked'), true: context.tr('For you to judge')},
            value: _forPerson,
            onChanged: (v) => _changed(() => _forPerson = v),
          ),
      ],
      if (widget.shown != null) ...[
        const SizedBox(height: 12),
        _Field('spec-criterion-shown', controller: _how, most: mostShown, minLines: 1, maxLines: 4, decoration: InputDecoration(labelText: context.tr('How it is shown'), hintText: context.tr('What you will do, and what you will see')), onChanged: _changed),
      ],
      if (widget.withReason) ...[
        const SizedBox(height: 12),
        _Field('spec-criterion-reason', controller: _reason, most: mostReason, autofocus: widget.textless, minLines: 1, maxLines: 4, decoration: InputDecoration(labelText: context.tr('Why'), hintText: context.tr('Why this changes')), onChanged: _changed),
      ],
    ],
  );
}
