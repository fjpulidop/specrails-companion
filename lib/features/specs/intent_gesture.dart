import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/notice_opening.dart';
import '../../data/inbox_models.dart';
import '../../data/intent_card.dart';
import '../../data/intent_change.dart';
import '../../data/intent_providers.dart';
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../today/spend_limits_screen.dart';
import 'intent_acts.dart';
import 'intent_card.dart';
import 'intent_card_parts.dart';
import 'intent_sight.dart';
import 'intent_state.dart';
import 'spec_actions.dart';
import 'spec_launch_sheet.dart';
import 'spec_ui.dart';
import 'spec_words.dart';

/// Nothing can be built in the project: none of its folders is a Git repository. While that is not known, it can.
final needsGitProvider = Provider.autoDispose.family<bool, String>((ref, pid) {
  final repositories = ref.watch(missionRepositoriesProvider(pid)).value ?? const [];
  return repositories.isNotEmpty && repositories.every((repository) => repository.kind != 'git');
});

/// What a mission is building with the person: it builds one Spec at a time.
int? builtLiveIn(WidgetRef ref, String pid, String? mission, {int? besides}) => mission == null
    ? null
    : ref.watch(specSummariesProvider(pid)).value?.values.where((other) => other.id != besides && other.conversationId == mission && other.state == 'building' && !other.alone).firstOrNull?.id;

/// Why part of the gesture is off, and where pressing it takes the person, when it is somewhere.
typedef AgreeOff = ({String why, VoidCallback? go});

/// What a gesture stands on, over the end of the screen: what has to be said [before] it, one thing under the other, and its [buttons].
class GestureFrame extends StatelessWidget {
  final List<Widget> before;
  final Widget Function(BuildContext context, double width) buttons;
  const GestureFrame({super.key, required this.before, required this.buttons});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: mostGestureLetters,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 784),
          child: SafeArea(
            top: false,
            child: Container(
              key: const ValueKey('intent-gesture'),
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.border)),
              child: LayoutBuilder(builder: (context, room) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (before.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: before)),
                buttons(context, room.maxWidth),
              ])),
            ),
          ),
        ),
      ),
    );
  }
}

/// One of its buttons.
class GestureButton extends StatelessWidget {
  final String label;

  /// The one it proposes: the only solid one.
  final bool primary;

  /// It was pressed and waits: pressed again, it does not any more.
  final bool kept;

  /// It was pressed and is on its way, or another one is and nothing can be pressed meanwhile.
  final bool sending, busy;

  /// Why it is off. Pressed, it still takes them to what is missing.
  final String? off;
  final double sides, height;
  final VoidCallback? onPressed;
  const GestureButton(this.label, {super.key, this.primary = false, this.kept = false, this.sending = false, this.busy = false, this.off, this.sides = 10, this.height = 48, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final c = context.colors, faded = off != null, press = busy && !faded ? null : onPressed;
    final child = Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (sending)
        Padding(padding: const EdgeInsets.only(right: 8), child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: primary ? c.onPrimary : c.textMuted)))
      else if (kept)
        const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.schedule, size: 18)),
      Flexible(child: Text(label, maxLines: 2, textAlign: TextAlign.center)),
    ]);
    const shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12)));
    final size = Size(44, height), padding = EdgeInsets.symmetric(horizontal: sides, vertical: 8);
    final letters = primary ? Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600) : null;
    // One that waits looks like an answer they gave, and not like something to press.
    final button = primary && !kept
        ? FilledButton(
            onPressed: press,
            style: FilledButton.styleFrom(
              minimumSize: size,
              padding: padding,
              shape: shape,
              textStyle: letters,
              backgroundColor: faded ? c.textMuted.withValues(alpha: .16) : c.primary,
              foregroundColor: faded ? c.textMuted : c.onPrimary,
              disabledBackgroundColor: busy && !faded ? c.primary.withValues(alpha: sending ? .8 : .3) : c.textMuted.withValues(alpha: .16),
              disabledForegroundColor: busy && !faded ? c.onPrimary : c.textMuted,
            ),
            child: child,
          )
        : OutlinedButton(
            onPressed: press,
            style: OutlinedButton.styleFrom(
              minimumSize: size,
              padding: padding,
              shape: shape,
              textStyle: letters,
              foregroundColor: faded ? c.textMuted : c.textPrimary,
              disabledForegroundColor: c.textMuted,
              backgroundColor: kept ? c.primary.withValues(alpha: .1) : null,
              side: BorderSide(color: kept ? c.primary : c.border),
            ),
            child: child,
          );
    return MergeSemantics(child: Semantics(toggled: kept ? true : null, hint: off, child: button));
  }
}

/// One line over the buttons that takes them to what it says.
class _TakesThem extends StatelessWidget {
  final String text;
  final bool isDanger;
  final VoidCallback onTap;
  const _TakesThem(this.text, {super.key, this.isDanger = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(children: [
            if (isDanger) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(Icons.warning_amber_rounded, size: 16, color: c.warning)),
            Expanded(child: Text(text, style: TextStyle(fontSize: 14, height: 1.35, fontWeight: isDanger ? null : FontWeight.w600, color: isDanger ? c.textPrimary : c.info))),
            Icon(isDanger ? Icons.keyboard_arrow_up : Icons.unfold_more, size: 20, color: c.textMuted),
          ]),
        ),
      ),
    );
  }
}

/// The one gesture, always in reach at the foot of the screen: agree and build
/// it, leave it to build alone, or only save it. What has to be said before is
/// right above, and all of it in sight.
class AgreeBar extends StatelessWidget {
  /// The one it proposes and the rest: `live`, `alone` or `save`.
  final String primary;
  final List<String> others;

  /// Its words when they are not the usual ones (a whole plan).
  final String? primaryLabel;

  /// What it may collide with, and whether that is new to them.
  final Map<String, Fresh> careful;

  /// The same when there is too much of it to be here: how much of it is on the card, and the way there.
  final AgreeOff? carefulAbove;

  /// Questions that go with their recommended answer.
  final int recommended;

  /// What came of the last press.
  final String? notice;

  /// What they pressed: it waits, and they can still think better of it, or it is on its way.
  final String? waits, sending;

  /// Why it waits, when it is not for the reading.
  final String? waitsFor;
  final String stage;

  /// Nothing of the gesture can be done; it can only be saved; it cannot be built with them here.
  final AgreeOff? off, offToBuild, offLive;

  /// With little room only the main button stays over the card, and the rest of them are this, at its end.
  final bool onCard;
  final ValueChanged<String> onPress;
  final VoidCallback? onLimits, onNews;
  const AgreeBar({super.key, required this.primary, required this.others, this.primaryLabel, this.careful = const {}, this.carefulAbove, this.recommended = 0, this.notice, this.waits, this.sending, this.waitsFor, required this.stage, this.off, this.offToBuild, this.offLive, this.onCard = false, required this.onPress, this.onLimits, this.onNews});

  AgreeOff? _offOf(String then) => off ?? (then == 'save' ? null : offToBuild ?? (then == 'live' ? offLive : null));

  @override
  Widget build(BuildContext context) {
    final c = context.colors, limits = off != null || offToBuild != null ? null : onLimits;
    if (onCard) return MediaQuery.withClampedTextScaling(maxScaleFactor: mostGestureLetters, child: Padding(padding: const EdgeInsets.only(top: 16), child: LayoutBuilder(builder: (context, room) => _others(context, room.maxWidth, limits))));
    // How much there is to be careful with is said on its own line.
    final why = (off == carefulAbove ? null : off) ?? offToBuild ?? offLive;
    final said = notice ?? (waits != null ? waitsFor ?? context.tr('Press again if you think better of it') : why?.why ?? (recommended == 0 ? null : countWords(context, recommended, 'With the recommended answer to one question', 'With the recommended answer to {count} questions')));
    final news = off != null || waits != null || sending != null ? 0 : OutOfSight.of(context);
    return GestureFrame(
      before: [
        if (careful.isNotEmpty) Column(key: const ValueKey('intent-careful'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final MapEntry(key: text, value: fresh) in careful.entries) CarefulLine(text, fresh: fresh)]),
        if (carefulAbove case final above?) _TakesThem(above.why, key: const ValueKey('intent-careful-above'), isDanger: true, onTap: above.go!),
        if (said != null) Semantics(liveRegion: true, child: Text(said, key: const ValueKey('intent-note'), style: TextStyle(fontSize: 14, height: 1.35, color: notice == null ? c.textMuted : c.textPrimary))),
        if (news > 0) Semantics(liveRegion: true, child: _TakesThem(countWords(context, news, 'One thing is new or has changed where you cannot see it', '{count} things are new or have changed where you cannot see them'), key: const ValueKey('intent-news'), onTap: onNews!)),
      ],
      buttons: (context, width) {
        if (width >= 600) {
          return Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (limits != null) TextButton(key: const ValueKey('intent-limits'), onPressed: limits, style: TextButton.styleFrom(minimumSize: const Size(44, 48), foregroundColor: c.textMuted), child: Text(context.tr('Limits…'))),
            for (final then in [...others.reversed, primary]) Flexible(child: Padding(padding: const EdgeInsets.only(left: 8), child: _button(context, then, sides: 18))),
          ]);
        }
        // One of the others stays there too once they press it.
        final pressed = waits ?? sending, more = !hasLittleRoom(context) ? _others(context, width, limits) : pressed == null || pressed == primary ? null : _button(context, pressed);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_button(context, primary), if (more != null) Padding(padding: const EdgeInsets.only(top: 8), child: more)]);
      },
    );
  }

  /// All but the one it proposes, side by side when they can be.
  Widget _others(BuildContext context, double width, VoidCallback? limits) {
    final icon = limits == null ? null : IconButton(key: const ValueKey('intent-limits'), tooltip: context.tr('Limits…'), onPressed: limits, constraints: const BoxConstraints(minWidth: 48, minHeight: 48), icon: Icon(Icons.tune, size: 20, color: context.colors.textMuted));
    if (_abreast(context, width - (icon == null ? 0 : 48)) case final abreast?) {
      return Row(children: [
        for (final (index, then) in others.indexed) Expanded(flex: abreast.shares[index], child: Padding(padding: EdgeInsets.only(left: index == 0 ? 0 : 8), child: _button(context, then, height: abreast.height))),
        ?icon,
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (index, then) in others.indexed) Padding(padding: EdgeInsets.only(top: index == 0 ? 0 : 8), child: Row(children: [Expanded(child: _button(context, then)), if (index == 0) ?icon])),
    ]);
  }

  /// What a button says. Sending one that nobody has read has it read first.
  String _label(BuildContext context, String then) => context.tr(waits == then && waitsFor == null || sending == then && stage != 'ready' ? 'As soon as it is read' : then == primary && primaryLabel != null ? primaryLabel! : agreeWords[then]!);

  /// What the others take of [width] side by side, and how high they are there.
  /// Null when one of their words would have to be cut, or they would not be
  /// read in two lines: then one goes under the other.
  ({List<int> shares, double height})? _abreast(BuildContext context, double width) {
    final style = Theme.of(context).textTheme.labelLarge, scaler = MediaQuery.textScalerOf(context), direction = Directionality.of(context);
    final texts = [for (final then in others) TextPainter(text: TextSpan(text: _label(context, then), style: style), textDirection: direction, textScaler: scaler, maxLines: 2)..layout()];
    // Around the words: the button's own sides and edges, the space before the next one, and its mark while it is pressed.
    final around = [for (final (index, then) in others.indexed) 22.0 + (index == 0 ? 0 : 8) + ((waits ?? sending) == then ? 26 : 0)];
    final whole = [for (final (index, text) in texts.indexed) text.width + around[index]], sum = whole.fold(0.0, (sum, one) => sum + one);
    var height = 48.0, fits = true;
    for (final (index, text) in texts.indexed) {
      final room = width * whole[index] / sum - around[index];
      if (room < text.minIntrinsicWidth) {
        fits = false;
      } else {
        text.layout(maxWidth: room);
        if (text.didExceedMaxLines) fits = false;
        height = max(height, text.height + 16);
      }
      text.dispose();
    }
    return fits ? (shares: [for (final one in whole) one.ceil()], height: height) : null;
  }

  Widget _button(BuildContext context, String then, {double sides = 10, double height = 48}) {
    // What waits can be taken back whatever is in its way.
    final kept = waits == then, stopped = kept ? null : _offOf(then);
    return GestureButton(
      _label(context, then),
      key: ValueKey('intent-agree-$then'),
      primary: then == primary,
      kept: kept,
      sending: sending == then,
      busy: sending != null,
      off: stopped?.why,
      sides: sides,
      height: height,
      onPressed: stopped != null ? stopped.go : () => onPress(then),
    );
  }
}

/// Around the card of an Intent, or of a plan, and its gesture: what comes of
/// a press. What has to be decided first is decided here, a build with the
/// person takes them to its conversation, and when they are looking at
/// something else by then they are told there.
class AgreeHost extends ConsumerStatefulWidget {
  final AgreeTo to;

  /// The state of the card, an [AgreeCard]: it shows them what is needed.
  final GlobalKey card;

  /// Opens a mission: the one it is being built in.
  final ValueChanged<String>? onOpenMission;
  final Widget child;
  const AgreeHost({super.key, required this.to, required this.card, this.onOpenMission, required this.child});

  @override
  ConsumerState<AgreeHost> createState() => AgreeHostState();
}

class AgreeHostState extends ConsumerState<AgreeHost> {
  late final IntentAgreement _agreement;
  late final VoidCallback _detach;
  final _outOfSight = ValueNotifier(0);

  /// What they have just pressed. Pressed again at once it is the same press: a
  /// finger that taps twice never takes back what it asked for.
  String? _justPressed;
  Timer? _same;

  @override
  void initState() {
    super.initState();
    _agreement = ref.read(intentAgreementProvider(widget.to).notifier);
    _detach = _agreement.attach(_came);
  }

  @override
  void dispose() {
    _same?.cancel();
    _detach();
    _outOfSight.dispose();
    super.dispose();
  }

  bool get _isPlan => widget.to.id == null;
  AgreeCard? get _card => widget.card.currentState as AgreeCard?;

  void press(String then, {required String title}) {
    if (_justPressed == then) return;
    _same?.cancel();
    _justPressed = then;
    _same = Timer(sameTap, () => _justPressed = null);
    if (demoGuard(context, ref)) return;
    HapticFeedback.mediumImpact();
    _agreement.press(then, away: _awayWith(title));
    _card?.agree();
  }

  void Function(AgreeOutcome) _awayWith(String title) {
    final host = ScaffoldMessenger.of(context), app = ProviderScope.containerOf(context, listen: false), to = widget.to;
    return (outcome) => tellFromAway(host, app, to, outcome, title: title);
  }

  /// False when they cannot see it: under another screen it is as if it were not there.
  bool _came(AgreeOutcome outcome) {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    _tell(outcome);
    return true;
  }

  void _tell(AgreeOutcome outcome) {
    switch (outcome) {
      case Agreed(:final mission):
        HapticFeedback.mediumImpact();
        // With them, it goes on in its conversation. Otherwise they stay where they are, with what they agreed to and its way back.
        if (mission != null) widget.onOpenMission?.call(mission);
      case NeedsThem(stands: final ToDecide needs):
        _decide(needs);
      case NeedsThem(:final stands):
        HapticFeedback.heavyImpact();
        // The card says from the next frame on what it is about.
        onceShown(() {
          if (!mounted) return;
          switch (stands) {
            case ChangedMeanwhile(:final at):
              _card?.goToNews(at);
            case NotWritten(:final at):
              _card?.goToUnwritten(at);
            case LeftMarks():
              _card?.goToMarks();
            default:
              _card?.goToQuestion();
          }
        });
      case Refused(:final answer):
        HapticFeedback.heavyImpact();
        tellRefusal(ScaffoldMessenger.of(context), answer);
    }
  }

  /// Something has to be decided before it can start: here when it is about how it is built alone, else where that is.
  Future<void> _decide(ToDecide stands) async {
    _agreement.clear();
    final host = ScaffoldMessenger.of(context), navigator = Navigator.of(context), pid = widget.to.pid, needs = stands.needs;
    void say(String text, {SnackBarAction? action}) => host
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action, persist: false, duration: const Duration(seconds: 10)));
    if (needs.limit) {
      say(
        context.tr('A spending limit is used up. Raise it, or wait until it resets'),
        action: SnackBarAction(
          label: context.tr('Change the limit'),
          onPressed: () {
            if (navigator.mounted) pushScreen(navigator.context, (_) => SpendLimitsScreen(projectId: pid));
          },
        ),
      );
    } else if (needs.repositories) {
      _card?.goTo('repositories');
      say(context.tr('It does not say which repositories its work changes.'));
    } else if (needs.commands) {
      say(context.tr('It would run commands written on another computer. Look at them and accept them on the computer that will run them, and press again'));
    } else if (needs.place case final place?) {
      final reason = context.trf('Every rail is busy ({running} of {most}). It will start when one is free', {'running': place.running, 'most': place.most});
      if (!_isPlan) return launch(reason: reason);
      final away = _awayWith('');
      if (await confirmSpecAction(context, title: context.tr('Build the plan'), body: reason, action: context.tr('Build the plan'))) _agreement.press(stands.then, decided: true, away: away);
    } else {
      tellRefusal(host, stands.answer);
    }
  }

  /// Its limits by hand and, with them, their yes.
  Future<void> launch({String? reason}) async {
    final standing = ref.read(specStandingProvider((pid: widget.to.pid, id: widget.to.id!))).value;
    if (standing == null) return;
    final away = _awayWith(standing.record.title);
    if (await showSpecLaunchSheet(context, projectId: widget.to.pid, standing: standing, reason: reason, saysYes: true)) _agreement.press('alone', decided: true, away: away);
  }

  @override
  Widget build(BuildContext context) => OutOfSight(notifier: _outOfSight, child: OnePress(child: widget.child));
}

/// What there is to be careful with in all of [records], once each, and whether that is new to them.
Map<String, Fresh> carefulOfAll(WidgetRef ref, String pid, List<SpecRecord> records) {
  final careful = <String, Fresh>{};
  for (final record in records) {
    final read = ref.watch(seenPartsProvider((pid: pid, id: record.id)));
    for (final text in carefulOf(record)) {
      final fresh = freshOf(read, carefulPart(text));
      // What one of the plan says already is not new in another.
      careful.update(text, (other) => other == Fresh.no ? other : fresh, ifAbsent: () => fresh);
    }
  }
  return careful;
}

/// The gesture under a card, in an [AgreeHost]: the same for an Intent and for a whole plan.
class AgreeGesture extends ConsumerWidget {
  final AgreeTo to;
  final String title;

  /// What they agree to: one Intent, or each of the plan.
  final List<SpecStanding> steps;
  final IntentView view;

  /// The yes that waits in Desktop: theirs too, wherever they gave it.
  final HeldYes? kept;

  /// Desktop does not answer: it is how the plan was when it last did.
  final bool isRemembered;

  /// Auto Check goes through the whole plan.
  final bool settling;
  final AgreeOff? offLive;

  /// See [AgreeBar.onCard].
  final bool onCard;
  const AgreeGesture({super.key, required this.to, required this.title, required this.steps, required this.view, this.kept, this.isRemembered = false, this.settling = false, this.offLive, this.onCard = false});

  /// Why nothing of it can be done, and where that is. What is on its way counts as done.
  AgreeOff? _off(BuildContext context, List<IntentActsState> acts, int unanswered, AgreeCard? Function() card) {
    final each = steps.indexed;
    if (settling || steps.any((step) => step.record.autoCheck?.running ?? false)) return (why: context.tr(autoCheckIsOnItText), go: null);
    if (each.any((step) => acts[step.$1].unwrittenIn(step.$2.record).any((change) => change.hasPlaceIn(step.$2.record)))) return (why: context.tr(notSavedText), go: () => card()?.goToUnwritten());
    final gaps = [for (final (index, step) in each) if (step.record.state == 'intent') [for (final gap in missingOf(step)) if (!acts[index].changes.fills(gap.kind)) gap]].where((gaps) => gaps.isNotEmpty).firstOrNull ?? const [];
    if (gaps.isNotEmpty || view.stage == 'incomplete' && !acts.any((acts) => acts.changes.any((change) => change.fills != null))) {
      return (why: gaps.isEmpty ? context.tr('It is not complete yet') : gaps.map((gap) => intentGapText(context, gap)).join(' '), go: () => card()?.goTo(gaps.firstOrNull?.kind ?? ''));
    }
    final isAnswering = acts.any((acts) => acts.changes.any((change) => change is SettleQuestion && change.isAnswer));
    if (unanswered > 0 || view.stage == 'asks' && !isAnswering) return (why: countWords(context, unanswered == 0 ? view.asks : unanswered, 'It waits for your answer to one question', 'It waits for your answer to {count} questions'), go: () => card()?.goToQuestion());
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPlan = to.id == null, agreement = ref.watch(intentAgreementProvider(to)), records = [for (final step in steps) step.record];
    final acts = [for (final record in records) ref.watch(intentActsProvider((pid: to.pid, id: record.id)))];
    final marks = records.fold(0, (sum, record) => sum + record.openMarks.length), stale = acts.any((acts) => acts.stale), isWriting = acts.any((acts) => acts.writing);
    int waiting(Iterable<SpecQuestion> Function(SpecRecord record) of) => records.indexed.fold(0, (sum, each) => sum + of(each.$2).where((question) => !acts[each.$1].changes.answers(question)).length);
    AgreeCard? card() => _host(context)._card;
    final careful = carefulOfAll(ref, to.pid, records), fits = carefulFits(context, careful.keys);
    final AgreeOff? above = fits ? null : (why: countWords(context, careful.length, 'One thing to be careful with, right above', '{count} things to be careful with, right above'), go: () => card()?.goToCareful());
    // A danger on the card is read there before anything goes.
    final isRead = fits || records.every((record) {
      final had = ref.watch(hadInFrontProvider(toIntent((pid: to.pid, id: record.id))));
      return carefulOf(record).every((text) => had?.containsKey(carefulPart(text).key) ?? false);
    });
    final off = _off(context, acts, waiting((record) => unansweredQuestions(record).map((placed) => placed.question)), card) ?? (isRead ? null : above);
    return AgreeBar(
      primary: isPlan ? 'alone' : 'live',
      others: isPlan ? const ['save'] : const ['alone', 'save'],
      primaryLabel: isPlan ? context.tr('Build the plan') : null,
      careful: fits ? careful : const {},
      carefulAbove: above,
      recommended: waiting((record) => untouchedQuestions(record).where((question) => recommendedOption(question) != null)),
      notice: switch (agreement) {
        _ when stale => context.tr('It has just changed. Read it again before you go on'),
        ChangedMeanwhile(:final less) => context.tr(less ? 'Something was taken out of it. Read it again before you go on' : 'It has just changed. Read it again before you go on'),
        // Their own words are on the card, and the gesture is off until something is done about them.
        NotWritten() when records.indexed.every((record) => acts[record.$1].unwrittenIn(record.$2).isEmpty) => context.tr(notWrittenText),
        LeftMarks() when off == null && marks > 0 => countWords(context, marks, 'Auto Check would still change one thing. Press again to go on with it as it is', 'Auto Check would still change {count} things. Press again to go on with it as it is'),
        _ => null,
      },
      waits: waitingOf(agreement, kept),
      waitsFor: isWriting
          ? context.tr('It waits for you to finish writing. Press again if you think better of it')
          : acts.any((acts) => acts.busy) || agreement is KeptPress && agreement.held == null && (isRemembered || steps.any((step) => step.remembered) || !const {'checking', 'unread', 'failed'}.contains(view.stage))
          ? context.tr('It goes on as soon as your computer answers. Press again if you think better of it')
          : null,
      sending: agreement is SendingPress ? agreement.then : null,
      stage: view.stage,
      off: off,
      offToBuild: ref.watch(needsGitProvider(to.pid)) ? (why: context.tr(needsGitText), go: null) : null,
      offLive: offLive,
      onCard: onCard,
      onPress: (then) => _host(context).press(then, title: title),
      onLimits: isPlan ? null : () => _host(context).launch(),
      onNews: () => card()?.goToUnseen(),
    );
  }

  static AgreeHostState _host(BuildContext context) => context.findAncestorStateOfType<AgreeHostState>()!;
}

/// The gesture of one Intent. Nothing while there is nothing to agree to, or from where it cannot be done.
class IntentGesture extends ConsumerWidget {
  final SpecKey to;
  final bool onCard;
  const IntentGesture({super.key, required this.to, this.onCard = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final standing = ref.watch(specStandingProvider(to)).value, view = standing?.summary.intent;
    if (standing == null || view == null || standing.elsewhere != null || !ref.watch(canSpecProvider('agree')) || isBeingLookedAt(standing)) return const SizedBox.shrink();
    final record = standing.record, building = builtLiveIn(ref, to.pid, record.conversationId, besides: record.id);
    return AgreeGesture(to: toIntent(to), title: record.title, steps: [standing], view: view, kept: standing.kept, offLive: building == null ? null : (why: missionBuildsText(context, building), go: null), onCard: onCard);
  }
}

const notWrittenText = 'Your last change was not saved. Look at it before you go on';

/// What came of a press when its card is not in front any more: a few words and the way back to it.
void tellFromAway(ScaffoldMessengerState host, ProviderContainer app, AgreeTo to, AgreeOutcome outcome, {required String title}) {
  if (!host.mounted) return;
  final context = host.context, name = title.isEmpty ? '#${to.id ?? to.chain}' : title;
  final what = switch (outcome) {
    Agreed(:final notStarted?) => context.trf('It is saved, but it could not start: {reason}', {'reason': notStartedText(context, notStarted)}),
    Agreed(then: 'live') => context.tr('Building it with you'),
    Agreed(then: 'alone') => context.tr('On a rail'),
    Agreed() => context.tr('Saved|spec'),
    NeedsThem(stands: ChangedMeanwhile()) => context.tr('An Intent changed while it was being read'),
    NeedsThem(stands: NotWritten()) => context.tr(notWrittenText),
    NeedsThem() => context.tr('An Intent needs you before it goes on'),
    Refused(:final answer) => agreeRefusalText(context, answer),
  };
  final mission = outcome is Agreed ? outcome.mission : null;
  final subject = mission != null ? 'mission:$mission' : to.id != null ? 'spec:${to.pid}/${to.id}' : 'chain:${to.pid}/${to.chain}';
  host
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text('$name\n$what'),
      persist: false,
      duration: const Duration(seconds: 10),
      action: SnackBarAction(
        label: context.tr('Open'),
        onPressed: () => app.read(noticeOpeningProvider.notifier).openRow(InboxItem(id: '', projectId: to.pid, projectName: '', kind: InboxKind.other, title: title, at: DateTime.now(), version: '', subject: subject)),
      ),
    ));
}
