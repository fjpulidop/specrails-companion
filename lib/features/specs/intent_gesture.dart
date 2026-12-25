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
import 'intent_state.dart';
import 'spec_actions.dart';
import 'spec_launch_sheet.dart';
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

/// The one gesture, always in reach at the foot of the screen: agree and build
/// it, leave it to build alone, or only save it. What has to be said before is
/// right above.
class AgreeBar extends StatelessWidget {
  /// The one it proposes and the rest: `live`, `alone` or `save`.
  final String primary;
  final List<String> others;

  /// Its words when they are not the usual ones (a whole plan).
  final String? primaryLabel;

  /// What it may collide with, and whether that is new to them.
  final Map<String, Fresh> careful;

  /// Questions that go with their recommended answer.
  final int recommended;

  /// What came of the last press.
  final String? notice;
  final Agreement? agreement;
  final String stage;

  /// Nothing of the gesture can be done; it can only be saved; it cannot be built with them here.
  final AgreeOff? off, offToBuild, offLive;
  final ValueChanged<String> onPress;
  final VoidCallback? onLimits;
  const AgreeBar({super.key, required this.primary, required this.others, this.primaryLabel, this.careful = const {}, this.recommended = 0, this.notice, this.agreement, required this.stage, this.off, this.offToBuild, this.offLive, required this.onPress, this.onLimits});

  String? get _pressed => switch (agreement) {
    KeptPress(:final then) || SendingPress(:final then) => then,
    _ => null,
  };

  /// They can still think better of it: once it is sent, or while what they typed is written, it is on its way.
  bool get _waits => switch (agreement) {
    KeptPress(:final held) => held != null || stage == 'checking',
    _ => false,
  };

  AgreeOff? _offOf(String then) => off ?? (then == 'save' ? null : offToBuild ?? (then == 'live' ? offLive : null));

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final said = notice ?? (_waits ? context.tr('Press again if you think better of it') : (off ?? offToBuild ?? offLive)?.why ?? (recommended == 0 ? null : countWords(context, recommended, 'With the recommended answer to one question', 'With the recommended answer to {count} questions')));
    final before = [
      if (careful.isNotEmpty) Column(key: const ValueKey('intent-careful'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final MapEntry(key: text, value: fresh) in careful.entries) CarefulLine(text, fresh: fresh)]),
      if (said != null) Semantics(liveRegion: true, child: Text(said, key: const ValueKey('intent-note'), style: TextStyle(fontSize: 14, height: 1.35, color: notice == null ? c.textMuted : c.textPrimary))),
    ];
    final limits = onLimits == null || off != null || offToBuild != null ? null : onLimits;
    return MediaQuery.withClampedTextScaling(
      // The buttons and what they stand on share the screen with the card, however large its letters are.
      maxScaleFactor: 1.5,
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
              child: LayoutBuilder(builder: (context, room) {
                final Widget buttons;
                if (room.maxWidth >= 600) {
                  buttons = Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (limits != null) TextButton(key: const ValueKey('intent-limits'), onPressed: limits, style: TextButton.styleFrom(minimumSize: const Size(44, 48), foregroundColor: c.textMuted), child: Text(context.tr('Limits…'))),
                    for (final then in [...others.reversed, primary]) Flexible(child: Padding(padding: const EdgeInsets.only(left: 8), child: _button(context, then, sides: 18))),
                  ]);
                } else {
                  final icon = limits == null ? null : IconButton(key: const ValueKey('intent-limits'), tooltip: context.tr('Limits…'), onPressed: limits, constraints: const BoxConstraints(minWidth: 48, minHeight: 48), icon: Icon(Icons.tune, size: 20, color: c.textMuted));
                  final abreast = _abreast(context, room.maxWidth - (icon == null ? 0 : 48));
                  buttons = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _button(context, primary),
                    const SizedBox(height: 8),
                    if (abreast != null)
                      Row(children: [
                        for (final (index, then) in others.indexed) Expanded(flex: abreast.shares[index], child: Padding(padding: EdgeInsets.only(left: index == 0 ? 0 : 8), child: _button(context, then, height: abreast.height))),
                        ?icon,
                      ])
                    else
                      for (final (index, then) in others.indexed)
                        Padding(padding: EdgeInsets.only(top: index == 0 ? 0 : 8), child: Row(children: [Expanded(child: _button(context, then)), if (index == 0) ?icon])),
                  ]);
                }
                return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (before.isNotEmpty)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .26),
                      child: SingleChildScrollView(
                        primary: false,
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: before),
                      ),
                    ),
                  buttons,
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }

  /// What a button says. Sending one that nobody has read has it read first.
  String _label(BuildContext context, String then) => context.tr(_pressed == then && (_waits || agreement is SendingPress && stage != 'ready') ? 'As soon as it is read' : then == primary && primaryLabel != null ? primaryLabel! : agreeWords[then]!);

  /// What the others take of [width] side by side, and how high they are there.
  /// Null when one of their words would have to be cut, or they would not be
  /// read in two lines: then one goes under the other.
  ({List<int> shares, double height})? _abreast(BuildContext context, double width) {
    final style = Theme.of(context).textTheme.labelLarge, scaler = MediaQuery.textScalerOf(context), direction = Directionality.of(context);
    final texts = [for (final then in others) TextPainter(text: TextSpan(text: _label(context, then), style: style), textDirection: direction, textScaler: scaler, maxLines: 2)..layout()];
    // Around the words: the button's own sides and edges, the space before the next one, and its mark while it is pressed.
    final around = [for (final (index, then) in others.indexed) 22.0 + (index == 0 ? 0 : 8) + (_pressed == then ? 26 : 0)];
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
    final c = context.colors;
    final stopped = _offOf(then), pressed = _pressed, kept = _waits && pressed == then, busy = pressed != null && !_waits;
    final words = _label(context, then);
    final VoidCallback? press = stopped != null ? stopped.go : busy ? null : () => onPress(then);
    // Off, it still takes them to what is missing.
    final faded = stopped != null;
    final child = Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (busy && pressed == then)
        Padding(padding: const EdgeInsets.only(right: 8), child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: then == primary ? c.onPrimary : c.textMuted)))
      else if (kept)
        const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.schedule, size: 18)),
      Flexible(child: Text(words, maxLines: 2, textAlign: TextAlign.center)),
    ]);
    const shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12)));
    final size = Size(44, height), padding = EdgeInsets.symmetric(horizontal: sides, vertical: 8);
    final Widget button;
    if (then == primary) {
      button = FilledButton(
        key: ValueKey('intent-agree-$then'),
        onPressed: press,
        style: FilledButton.styleFrom(
          minimumSize: size,
          padding: padding,
          shape: shape,
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
          backgroundColor: faded ? c.textMuted.withValues(alpha: .16) : c.primary,
          foregroundColor: faded ? c.textMuted : c.onPrimary,
          disabledBackgroundColor: busy && !faded ? c.primary.withValues(alpha: pressed == then ? .8 : .3) : c.textMuted.withValues(alpha: .16),
          disabledForegroundColor: busy && !faded ? c.onPrimary : c.textMuted,
        ),
        child: child,
      );
    } else {
      button = OutlinedButton(
        key: ValueKey('intent-agree-$then'),
        onPressed: press,
        style: OutlinedButton.styleFrom(
          minimumSize: size,
          padding: padding,
          shape: shape,
          foregroundColor: faded ? c.textMuted : c.textPrimary,
          disabledForegroundColor: c.textMuted,
          backgroundColor: kept ? c.primary.withValues(alpha: .1) : null,
          side: BorderSide(color: kept ? c.primary : c.border),
        ),
        child: child,
      );
    }
    return MergeSemantics(child: Semantics(toggled: kept ? true : null, hint: faded ? stopped.why : null, child: button));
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
    super.dispose();
  }

  bool get _isPlan => widget.to.id == null;
  AgreeCard? get _card => widget.card.currentState as AgreeCard?;

  /// They press with what the card says, [seen], in front.
  void press(String then, InFront seen, {required String title}) {
    if (_justPressed == then) return;
    _same?.cancel();
    _justPressed = then;
    _same = Timer(const Duration(milliseconds: 600), () => _justPressed = null);
    if (demoGuard(context, ref)) return;
    HapticFeedback.mediumImpact();
    _card?.read();
    _agreement.press(then, seen, away: _awayWith(title));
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
            case ChangedMeanwhile():
              _card?.goToNews();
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
        context.tr('A spending limit is used up. Raise it, or wait until it starts again'),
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
      say(context.tr('It would run commands written on another computer. Look at them and accept them on the computer, and press again'));
    } else if (needs.place case final place?) {
      final reason = context.trf('Every rail is busy ({running} of {most}). It will start when one is free', {'running': place.running, 'most': place.most});
      if (!_isPlan) return launch(stands.seen, reason: reason);
      final away = _awayWith('');
      if (!await confirmSpecAction(context, title: context.tr('Build the plan'), body: reason, action: context.tr('Build the plan'))) return;
      final outcome = await _agreement.decided(stands.then, stands.seen);
      if (outcome != null && !_came(outcome)) away(outcome);
    } else {
      tellRefusal(host, stands.answer);
    }
  }

  /// Its limits by hand and, with them, the yes to what they had [seen].
  Future<void> launch(InFront seen, {String? reason}) async {
    final standing = ref.read(specStandingProvider((pid: widget.to.pid, id: widget.to.id!))).value;
    if (standing == null) return;
    final away = _awayWith(standing.record.title);
    Future<AgreeOutcome?>? yes;
    await showSpecLaunchSheet(context, projectId: widget.to.pid, standing: standing, reason: reason, agree: () => yes = _agreement.decided('alone', seen));
    // They may have closed it while it was on its way.
    final outcome = await yes;
    if (outcome != null && !_came(outcome)) away(outcome);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The gesture under a card, in an [AgreeHost]: the same for an Intent and for a whole plan.
class AgreeGesture extends ConsumerWidget {
  final AgreeTo to;
  final String title;

  /// What they agree to: one Intent, or each of the plan.
  final List<SpecRecord> records;
  final IntentView view;

  /// The yes that waits in Desktop: theirs too, wherever they gave it.
  final HeldYes? kept;
  final AgreeOff? off, offLive;
  const AgreeGesture({super.key, required this.to, required this.title, required this.records, required this.view, this.kept, this.off, this.offLive});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPlan = to.id == null, there = kept?.then;
    final agreement = ref.watch(intentAgreementProvider(to)) ?? (there == null ? null : KeptPress(there, nothingInFront, held: view.words));
    final seen = inFrontOf(records, plan: isPlan, read: view.stage != 'checking');
    final stale = [for (final record in records) ref.watch(intentActsProvider((pid: to.pid, id: record.id)).select((acts) => acts.stale))].contains(true);
    final marks = records.fold(0, (sum, record) => sum + record.openMarks.length);
    final careful = <String, Fresh>{};
    for (final record in records) {
      final read = ref.watch(seenPartsProvider((pid: to.pid, id: record.id)));
      for (final text in carefulOf(record)) {
        // What one of the plan says already is not new in another.
        careful.update(text, (fresh) => fresh == Fresh.no ? fresh : freshOf(read, carefulPart(text)), ifAbsent: () => freshOf(read, carefulPart(text)));
      }
    }
    AgreeHostState host() => context.findAncestorStateOfType<AgreeHostState>()!;
    return AgreeBar(
      primary: isPlan ? 'alone' : 'live',
      others: isPlan ? const ['save'] : const ['alone', 'save'],
      primaryLabel: isPlan ? context.tr('Build the plan') : null,
      careful: careful,
      recommended: records.fold(0, (sum, record) => sum + withRecommended(record)),
      notice: agreement is ChangedMeanwhile || stale
          ? context.tr(!stale && agreement is ChangedMeanwhile && agreement.less ? 'Something was taken out of it. Read it again before you go on' : 'It has just changed. Read it again before you go on')
          : agreement is LeftMarks && off == null && marks > 0
          ? countWords(context, marks, 'Auto Check would still change one thing. Press again to go on with it as it is', 'Auto Check would still change {count} things. Press again to go on with it as it is')
          : null,
      agreement: agreement,
      stage: view.stage,
      off: off,
      offToBuild: ref.watch(needsGitProvider(to.pid)) ? (why: context.tr(needsGitText), go: null) : null,
      offLive: offLive,
      onPress: (then) => host().press(then, seen, title: title),
      onLimits: isPlan ? null : () => host().launch(seen),
    );
  }
}

/// The gesture of one Intent. Nothing while there is nothing to agree to, or from where it cannot be done.
class IntentGesture extends ConsumerWidget {
  final SpecKey to;
  final GlobalKey<IntentCardState> card;
  const IntentGesture({super.key, required this.to, required this.card});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final standing = ref.watch(specStandingProvider(to)).value, view = standing?.summary.intent;
    if (standing == null || view == null || standing.elsewhere != null || !ref.watch(canSpecProvider('agree')) || isBeingLookedAt(standing)) return const SizedBox.shrink();
    final record = standing.record, gaps = missingOf(standing), unanswered = unansweredQuestions(record).length;
    final building = builtLiveIn(ref, to.pid, record.conversationId, besides: record.id);
    return AgreeGesture(
      to: toIntent(to),
      title: record.title,
      records: [record],
      view: view,
      kept: standing.kept,
      off: record.autoCheck?.running ?? false
          ? (why: context.tr(autoCheckIsOnItText), go: null)
          : view.stage == 'incomplete'
          ? (why: gaps.map((gap) => intentGapText(context, gap)).join(' '), go: gaps.isEmpty ? null : () => card.currentState?.goTo(gaps.first.kind))
          : view.stage == 'asks' || unanswered > 0
          ? (why: waitsForAnswers(context, unanswered == 0 ? view.asks : unanswered), go: () => card.currentState?.goToQuestion())
          : null,
      offLive: building == null ? null : (why: missionBuildsText(context, building), go: null),
    );
  }
}

String waitsForAnswers(BuildContext context, int count) => countWords(context, count, 'It waits for your answer to one question', 'It waits for your answer to {count} questions');

/// What came of a press when its card is not in front any more: a few words and the way back to it.
void tellFromAway(ScaffoldMessengerState host, ProviderContainer app, AgreeTo to, AgreeOutcome outcome, {required String title}) {
  if (!host.mounted) return;
  final context = host.context, name = title.isEmpty ? '#${to.id ?? to.chain}' : title;
  final what = switch (outcome) {
    Agreed(:final notStarted?) => context.trf('It is saved, but it could not start: {reason}', {'reason': notStarted}),
    Agreed(then: 'live') => context.tr('Building it with you'),
    Agreed(then: 'alone') => context.tr('On a rail'),
    Agreed() => context.tr('Saved|spec'),
    NeedsThem(stands: ChangedMeanwhile()) => context.tr('An Intent changed while it was being read'),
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
