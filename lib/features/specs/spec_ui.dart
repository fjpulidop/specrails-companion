// Small pieces the Spec's screens share: a section heading, a line with its
// mark, and the sheets that ask the person for a text.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/providers.dart' show outOfReachProvider;
import '../../widgets/adaptive.dart';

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
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 6),
      child: Row(children: [
        Expanded(child: Text.rich(TextSpan(text: text.toUpperCase(), children: [?mark]), style: style)),
        if (trailing != null) Text(trailing!, style: style.copyWith(letterSpacing: 0)),
      ]),
    );
  }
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
  final VoidCallback? onTap;
  const SpecLine({super.key, required this.icon, this.color, required this.text, this.mark, this.under = const [], this.trailing, this.below, this.mono = false, this.onTap});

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
                Text.rich(TextSpan(text: text, children: [?mark]), style: mono ? TextStyle(fontSize: 13, height: 1.35, color: c.textPrimary, fontFamily: monoFont, fontFamilyFallback: monoFallback) : TextStyle(fontSize: 14, height: 1.35, color: c.textPrimary)),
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
    if (!ref.watch(outOfReachProvider)) return const SizedBox.shrink();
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
            Expanded(child: Text(context.tr('Disconnected · showing the last received state.'), style: TextStyle(fontSize: 13, color: c.textPrimary))),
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

/// Letters so large that two things hardly fit side by side.
bool hasLargeLetters(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 13;

/// How a sheet ends: what it does, and leaving it as it was.
class SheetEnds extends StatelessWidget {
  final Widget done;

  /// What it does is under way: it is not left meanwhile.
  final bool busy;
  const SheetEnds(this.done, {super.key, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final leave = SpecButton(context.tr('Cancel'), onPressed: busy ? null : () => Navigator.pop(context));
    return hasLargeLetters(context)
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [done, const SizedBox(height: 8), leave])
        : Row(children: [Expanded(child: leave), const SizedBox(width: 10), Expanded(child: done)]);
  }
}

/// Asks for one text in a sheet over the keyboard. Null when the person backs out.
Future<String?> askSpecText(BuildContext context, {required String title, String initial = '', String? hint, required String action, int minLines = 2, bool allowEmpty = false}) {
  final controller = TextEditingController(text: initial);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.colors.background,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
      child: StatefulBuilder(
        builder: (ctx, setState) => SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('spec-text-field'),
              controller: controller,
              autofocus: true,
              minLines: minLines,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            SheetEnds(SpecButton(action, key: const ValueKey('spec-text-done'), filled: true, onPressed: allowEmpty || controller.text.trim().isNotEmpty ? () => Navigator.pop(ctx, controller.text.trim()) : null)),
          ],
        )),
      ),
    ),
  );
}

/// What the person wrote for a criterion: its wording, who can tell that it
/// is met, how that will be shown (when it was asked), and why it changes
/// (once the Spec is saved).
typedef CriterionDraft = ({String text, bool judgement, String reason, String? shown});

/// Asks for a criterion. [withReason]: the Spec is saved, so a change is an
/// amendment and says why. [textless]: only the reason is asked (retiring one).
/// [shown]: how it will be shown to be met, to be corrected too.
Future<CriterionDraft?> askSpecCriterion(BuildContext context, {required String title, String text = '', bool judgement = false, bool withReason = false, bool textless = false, String? shown, required String action}) {
  final wording = TextEditingController(text: text), reason = TextEditingController(), how = TextEditingController(text: shown);
  var forPerson = judgement;
  return showModalBottomSheet<CriterionDraft>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.colors.background,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
      child: StatefulBuilder(
        builder: (ctx, setState) {
          final ready = (textless || wording.text.trim().isNotEmpty) && (!withReason || reason.text.trim().isNotEmpty);
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                if (!textless) ...[
                  TextField(
                    key: const ValueKey('spec-criterion-text'),
                    controller: wording,
                    autofocus: true,
                    minLines: 2,
                    maxLines: 6,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(hintText: ctx.tr('Something that can be observed when it is done'), border: const OutlineInputBorder()),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  if (hasLargeLetters(ctx))
                    ChoiceGroup(key: const ValueKey('spec-criterion-kind'), label: title, children: [
                      ChoiceRow(text: ctx.tr('Can be checked'), chosen: !forPerson, onTap: () => setState(() => forPerson = false)),
                      ChoiceRow(text: ctx.tr('For you to judge'), chosen: forPerson, divided: true, onTap: () => setState(() => forPerson = true)),
                    ])
                  else
                    AppSegmented<bool>(
                      key: const ValueKey('spec-criterion-kind'),
                      segments: {false: ctx.tr('Can be checked'), true: ctx.tr('For you to judge')},
                      value: forPerson,
                      onChanged: (v) => setState(() => forPerson = v),
                    ),
                  const SizedBox(height: 12),
                ],
                if (shown != null) ...[
                  TextField(
                    key: const ValueKey('spec-criterion-shown'),
                    controller: how,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 300,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(labelText: ctx.tr('How it is shown'), hintText: ctx.tr('What you will do, and what you will see'), border: const OutlineInputBorder(), counterText: ''),
                  ),
                  const SizedBox(height: 12),
                ],
                if (withReason) ...[
                  TextField(
                    key: const ValueKey('spec-criterion-reason'),
                    controller: reason,
                    autofocus: textless,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(labelText: ctx.tr('Why'), hintText: ctx.tr('Why this changes'), border: const OutlineInputBorder()),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                ],
                SheetEnds(SpecButton(action, key: const ValueKey('spec-criterion-done'), filled: true, onPressed: ready ? () => Navigator.pop(ctx, (text: wording.text.trim(), judgement: forPerson, reason: reason.text.trim(), shown: shown == null ? null : how.text.trim())) : null)),
              ],
            ),
          );
        },
      ),
    ),
  );
}
