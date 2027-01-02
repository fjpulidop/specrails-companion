import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/notice_opening.dart';
import '../../data/first_build.dart';
import '../../data/inbox_models.dart';
import '../../data/intent_card.dart';
import '../../data/intent_change.dart';
import '../../data/intent_providers.dart';
import '../../data/mcp_client.dart' show McpEnvelope;
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../data/spec_repository.dart' show SpecRepository;
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../../widgets/running_halo.dart';
import '../today/spend_limits_screen.dart';
import 'intent_acts.dart';
import 'intent_card.dart';
import 'intent_card_parts.dart';
import 'intent_sight.dart';
import 'intent_state.dart';
import 'spec_actions.dart';
import 'spec_build_gesture.dart' show placeInChain;
import 'spec_chain.dart' show showChainLaunchSheet;
import 'spec_launch_sheet.dart';
import 'spec_ui.dart';
import 'spec_words.dart';

/// Nothing can be built in the project: none of its folders is a Git repository. While that is not known, it can.
final needsGitProvider = Provider.autoDispose.family<bool, String>((ref, pid) {
  final repositories = ref.watch(missionRepositoriesProvider(pid)).value ?? const [];
  return repositories.isNotEmpty && repositories.every((repository) => repository.kind != 'git');
});

/// What a mission is building with the person, that is none of [besides]: it builds one Spec at a time.
int? builtLiveIn(WidgetRef ref, String pid, String? mission, {Iterable<int> besides = const []}) => mission == null
    ? null
    : ref.watch(specSummariesProvider(pid)).value?.values.where((other) => !besides.contains(other.id) && other.conversationId == mission && other.state == 'building' && !other.alone).firstOrNull?.id;

/// What puts right, from here, what stops part of the gesture.
typedef AgreeFix = ({String label, bool busy, VoidCallback act});

/// Why part of the gesture is off, or what came of the last press.
class AgreeOff {
  final String why;

  /// Where pressing it takes the person, when it is somewhere.
  final VoidCallback? go;
  final AgreeFix? fix;
  const AgreeOff(this.why, {this.go, this.fix});
}

/// The first commit of what has none is being made in a project.
final firstCommitProvider = NotifierProvider.autoDispose.family<FirstCommit, bool, String>(FirstCommit.new);

class FirstCommit extends Notifier<bool> {
  FirstCommit(this.pid);
  final String pid;

  @override
  bool build() => false;

  Future<void> during(Future<void> Function() commit) async {
    state = true;
    try {
      await commit();
    } finally {
      if (ref.mounted) state = false;
    }
  }
}

/// Why nothing can be built yet where these Specs would be: the project is not in Git, or nobody has committed anything
/// there. The first commit is made from here.
AgreeOff? cannotBuildYet(BuildContext context, WidgetRef ref, String pid, Iterable<SpecStanding> specs) {
  if (ref.watch(needsGitProvider(pid))) return AgreeOff(context.tr(needsGitText));
  final bare = {for (final spec in specs) for (final repository in spec.noCommits) repository.id: repository}.values;
  if (bare.isEmpty) return null;
  final hasFiles = bare.any((repository) => repository.hasFiles), busy = ref.watch(firstCommitProvider(pid));
  Future<McpEnvelope> commit(SpecRepository repo) async {
    for (final repository in bare) {
      final env = await repo.firstCommit(pid, repository.id);
      // Unless somebody did it meanwhile.
      if (!env.ok && refusalOf(env) != 'repository_has_commits') return env;
    }
    return const McpEnvelope(ok: true);
  }

  return AgreeOff(
    [context.trf('There is no commit yet in {names}, and a build starts from one.', {'names': bare.map((repository) => repository.name).join(', ')}), if (hasFiles) context.tr('An empty one leaves out the files in its folder: if the agent needs them, commit them yourself.')].join(' '),
    fix: ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_integrations', 'git_initial_commit') ?? false
        ? (label: context.tr(hasFiles ? 'Make an empty one' : 'Make the first commit'), busy: busy, act: () => ref.read(firstCommitProvider(pid).notifier).during(() => runSpecAction(context, ref, pid, commit)))
        : null,
  );
}

/// What each way of building it means, for whoever has never built anything. [plan]: how a whole plan goes.
List<AgreeWay> firstWays(BuildContext context, WidgetRef ref, String pid, {String? plan}) => !ref.watch(isFirstBuildProvider(pid))
    ? const []
    : [
        (label: agreeLabel(context, 'live', plan: plan != null), means: plan ?? context.tr(buildsWithThemText)),
        (label: agreeLabel(context, 'alone'), means: context.tr('On a rail: the agent decides whatever comes up, writes down why, and delivers on its own.')),
      ];

const buildsWithThemText = 'With you: the agent asks you whatever comes up, and delivers when you say so.';

/// What a gesture stands on, over the end of the screen: what has to be said [before] it, one thing under the other, and its [buttons].
class GestureFrame extends StatelessWidget {
  final List<Widget> before;
  final Widget Function(BuildContext context, double width)? buttons;

  /// What it is about is being looked at, and what there is to press may change by itself: the halo runs round it.
  final bool looking;
  const GestureFrame({super.key, required this.before, this.buttons, this.looking = false});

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
            child: Padding(
              key: const ValueKey('intent-gesture'),
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: RunningHalo(
                active: looking,
                radius: 18,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.border)),
                  child: LayoutBuilder(builder: (context, room) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (before.isNotEmpty) Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, buttons == null ? 0 : 10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: before)),
                    ?buttons?.call(context, room.maxWidth),
                  ])),
                ),
              ),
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

  /// What to be careful with, or what is new where they cannot see it.
  final bool isDanger, isNews;
  final Key? words;
  final VoidCallback onTap;
  const _TakesThem(this.text, {super.key, this.isDanger = false, this.isNews = false, this.words, required this.onTap});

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
            Expanded(child: Text(text, key: words, style: TextStyle(fontSize: 14, height: 1.35, fontWeight: isNews ? FontWeight.w600 : null, color: isNews ? c.info : c.textPrimary))),
            Icon(isNews ? Icons.unfold_more : Icons.keyboard_arrow_up, size: 20, color: c.textMuted),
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
  /// The one it proposes and the rest: `live`, `alone` or `save`. The limits of leaving it alone stand beside that one, the last of them.
  final String primary;
  final List<String> others;

  /// Of a whole plan.
  final bool plan;

  /// Its words when they are not the usual ones (a step out of its turn).
  final String? primaryLabel;

  /// What each way of building it means, while that has to be said here (see [firstWays]).
  final List<AgreeWay> ways;

  /// What is said when there is nothing else to say.
  final String? otherwise;

  /// What it may collide with, and whether that is new to them.
  final Map<String, Fresh> careful;

  /// The same when there is too much of it to be here: how much of it is on the card, and the way there.
  final AgreeOff? carefulAbove;

  /// Questions that go with their recommended answer.
  final int recommended;

  /// What came of the last press.
  final AgreeOff? notice;

  /// What they pressed: it waits, and they can still think better of it, or it is on its way.
  final String? waits, sending;

  /// Why it waits, when it is not for the reading.
  final String? waitsFor;

  /// It was given with a whole plan before they answered what this one asks: it goes on once they do.
  final bool untilAnswered;
  final String stage;

  /// It is being read, or Auto Check is on it.
  final bool looking;

  /// Nothing of the gesture can be done; it can only be saved; it cannot be built with them here.
  final AgreeOff? off, offToBuild, offLive;

  /// With little room only the main button stays over the card, and the rest of them are this, at its end.
  final bool onCard;
  final ValueChanged<String> onPress;
  final VoidCallback? onLimits, onNews;
  const AgreeBar({super.key, required this.primary, required this.others, this.plan = false, this.primaryLabel, this.ways = const [], this.otherwise, this.careful = const {}, this.carefulAbove, this.recommended = 0, this.notice, this.waits, this.sending, this.waitsFor, this.untilAnswered = false, required this.stage, this.looking = false, this.off, this.offToBuild, this.offLive, this.onCard = false, required this.onPress, this.onLimits, this.onNews});

  AgreeOff? _offOf(String then) => off ?? (then == 'save' ? null : offToBuild ?? (then == 'live' ? offLive : null));

  @override
  Widget build(BuildContext context) {
    final c = context.colors, limits = off != null || offToBuild != null ? null : onLimits;
    if (onCard) return MediaQuery.withClampedTextScaling(maxScaleFactor: mostGestureLetters, child: Padding(padding: const EdgeInsets.only(top: 16), child: LayoutBuilder(builder: (context, room) => _others(context, room.maxWidth, limits))));
    // How much there is to be careful with is said on its own line.
    final why = (off == carefulAbove ? null : off) ?? offToBuild ?? offLive;
    final said =
        notice ??
        (waits != null
            ? untilAnswered
                  ? AgreeOff(context.tr('You have said yes already: answer this and it goes on. Tap again if you think better of it'), go: off?.go)
                  : AgreeOff(waitsFor ?? context.tr('Tap again if you think better of it'))
            : why != null
            ? AgreeOff(why.why, fix: why.fix)
            : otherwise == null
            ? null
            : AgreeOff(otherwise!));
    // Whatever else is said, so is what goes with it.
    final goes = off == null && waits == null && sending == null, news = goes ? OutOfSight.of(context) : 0;
    const note = ValueKey('intent-note');
    return GestureFrame(
      looking: looking,
      before: [
        if (careful.isNotEmpty) Column(key: const ValueKey('intent-careful'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final MapEntry(key: text, value: fresh) in careful.entries) CarefulLine(text, fresh: fresh)]),
        if (carefulAbove case final above?) _TakesThem(above.why, key: const ValueKey('intent-careful-above'), isDanger: true, onTap: above.go!),
        if (ways.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: AgreeWays(ways)),
        if (said case AgreeOff(:final why, :final go))
          Semantics(liveRegion: true, child: go == null ? Text(why, key: note, style: TextStyle(fontSize: 14, height: 1.35, color: notice == null ? c.textMuted : c.textPrimary)) : _TakesThem(why, words: note, onTap: go)),
        if (said?.fix case final fix?) Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(top: 8), child: SpecButton(fix.label, key: const ValueKey('intent-fix'), busy: fix.busy, onPressed: fix.act))),
        if (goes && recommended > 0) Text(countWords(context, recommended, 'With one recommended answer', 'With {count} recommended answers'), key: const ValueKey('intent-recommended'), style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted)),
        if (news > 0) Semantics(liveRegion: true, child: _TakesThem(countWords(context, news, 'One thing is new or has changed where you cannot see it', '{count} things are new or have changed where you cannot see them'), key: const ValueKey('intent-news'), isNews: true, onTap: onNews!)),
      ],
      buttons: (context, width) {
        if (width >= 600) {
          return Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            for (final then in [...others, primary]) ...[
              if (limits != null && then == 'alone') TextButton(key: const ValueKey('intent-limits'), onPressed: limits, style: TextButton.styleFrom(minimumSize: const Size(44, 48), foregroundColor: c.textMuted), child: Text(context.tr('Limits…'))),
              Flexible(child: Padding(padding: const EdgeInsets.only(left: 8), child: _button(context, then, sides: 18))),
            ],
          ]);
        }
        // One of the others stays there too once they press it.
        final pressed = waits ?? sending, more = others.isEmpty ? null : !hasLittleRoom(context) ? _others(context, width, limits) : pressed == null || pressed == primary ? null : _button(context, pressed);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_button(context, primary), if (more != null) Padding(padding: const EdgeInsets.only(top: 8), child: more)]);
      },
    );
  }

  /// All but the one it proposes, side by side when they can be.
  Widget _others(BuildContext context, double width, VoidCallback? limits) {
    if (others.isEmpty) return const SizedBox.shrink();
    final icon = limits == null ? null : IconButton(key: const ValueKey('intent-limits'), tooltip: context.tr('Limits…'), onPressed: limits, constraints: const BoxConstraints(minWidth: 48, minHeight: 48), icon: Icon(Icons.tune, size: 20, color: context.colors.textMuted));
    if (_abreast(context, width - (icon == null ? 0 : 48)) case final abreast?) {
      return Row(children: [
        for (final (index, then) in others.indexed) Expanded(flex: abreast.shares[index], child: Padding(padding: EdgeInsets.only(left: index == 0 ? 0 : 8), child: _button(context, then, height: abreast.height))),
        ?icon,
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (index, then) in others.reversed.indexed) Padding(padding: EdgeInsets.only(top: index == 0 ? 0 : 8), child: Row(children: [Expanded(child: _button(context, then)), if (index == 0) ?icon])),
    ]);
  }

  /// What a button says. Sending one that nobody has read has it read first.
  String _label(BuildContext context, String then) => waits == then && untilAnswered
      ? context.tr('As soon as you answer')
      : waits == then && waitsFor == null || sending == then && stage != 'ready'
      ? context.tr('As soon as it is read')
      : then == primary && primaryLabel != null
      ? primaryLabel!
      : agreeLabel(context, then, plan: plan);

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
  /// They came from the mission it was defined in. Left alone, it goes on in another one, and that one takes its place in front of them.
  final bool isInMission;
  const AgreeHost({super.key, required this.to, required this.card, this.onOpenMission, this.isInMission = false, required this.child});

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

  /// [stops]: something has to be shown before it goes, and it is.
  void press(String then, {required String title, bool Function()? stops}) {
    if (_justPressed == then) return;
    _same?.cancel();
    _justPressed = then;
    _same = Timer(sameTap, () => _justPressed = null);
    if (demoGuard(context, ref)) return;
    HapticFeedback.mediumImpact();
    if (stops?.call() ?? false) return;
    if (then != 'save') ref.read(hasBuiltProvider.notifier).done();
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
        // The card gives way to what it is now, which nobody who does not see it would know.
        SemanticsService.sendAnnouncement(View.of(context), agreedText(context, outcome), Directionality.of(context));
        // It goes on in that conversation. From anywhere but its mission, what is left alone leaves them where they are.
        if (mission != null && (outcome.then == 'live' || widget.isInMission)) widget.onOpenMission?.call(mission);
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
  void _decide(ToDecide stands) {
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
      say(context.tr('It would run commands written on another computer. Look at them and accept them on the computer that will run them, and tap again'));
    } else if (needs.place case final place?) {
      launch(reason: context.trf('Every rail is busy ({running} of {most}). It will start when one is free', {'running': place.running, 'most': place.most}));
    } else {
      tellRefusal(host, stands.answer);
    }
  }

  /// Its limits by hand and, with them, their yes.
  Future<void> launch({String? reason}) async {
    if (_isPlan) {
      final plan = ref.read(specChainsProvider(widget.to.pid)).value?.where((chain) => chain.id == widget.to.chain).firstOrNull;
      if (plan != null) await showChainLaunchSheet(context, projectId: widget.to.pid, chain: plan, reason: reason, saysYes: _saved);
      return;
    }
    final standing = ref.read(specStandingProvider((pid: widget.to.pid, id: widget.to.id!))).value;
    if (standing == null) return;
    final away = _awayWith(standing.record.title);
    if (await showSpecLaunchSheet(context, projectId: widget.to.pid, standing: standing, reason: reason, saysYes: true)) _agreement.press('alone', decided: true, away: away);
  }

  /// Their yes to all of it, only to save it: whoever asked goes on from there. False when something else comes first, and the card says it.
  Future<bool> _saved() async {
    final came = Completer<AgreeOutcome?>(), to = widget.to;
    void done(AgreeOutcome? outcome) => came.isCompleted ? null : came.complete(outcome);
    final leave = _agreement.attach((outcome) {
      done(outcome);
      return true;
    });
    _agreement.press('save', decided: true, away: done);
    // Taken back somewhere else, nothing is told of it.
    final stands = ref.listenManual(intentAgreementProvider(to), (_, now) => now == null ? scheduleMicrotask(() => done(null)) : null);
    final outcome = await came.future;
    leave();
    stands.close();
    if (outcome is Agreed) return true;
    if (outcome != null && mounted) onceShown(() => mounted ? _tell(outcome) : null);
    return false;
  }

  @override
  Widget build(BuildContext context) => OutOfSight(notifier: _outOfSight, child: OnePress(child: widget.child));
}

/// What is said of a yes that waited in Desktop and did not go ahead (see [lapsedOn]). [marks]: how many things the reader would change in it now.
String lapsedText(BuildContext context, LapsedYes lapsed, int marks, {bool plan = false}) {
  final said = {'action': agreeLabel(context, lapsed.then, plan: plan)};
  return switch (lapsed.why) {
    'marks' when marks > 0 => countWords(context, marks, '“{action}” did not go ahead: Auto Check would still change one thing. Tap again to go on with it as it is', '“{action}” did not go ahead: Auto Check would still change {count} things. Tap again to go on with it as it is', said),
    'changed' || 'marks' => context.trf('“{action}” did not go ahead: it has changed since. Read it again before you go on', said),
    'asks' => context.trf('“{action}” did not go ahead: it has a question for you. Answer it and tap again', said),
    'unread' => context.trf('“{action}” did not go ahead: it could not be read. Tap again to have it read once more', said),
    'refused' when lapsed.refusal.code == 'to-decide' => context.trf('“{action}” did not go ahead: there is something to decide before it can start. Tap again and you will see it', said),
    'refused' when lapsed.refusal.code == 'being-built' => context.trf('“{action}” did not go ahead: this mission is building another Spec. Deliver that one first, or leave this one to build alone', said),
    'refused' => context.trf('“{action}” did not go ahead: {reason}', {...said, 'reason': notStartedText(context, lapsed.refusal)}),
    _ => lapsedInShort(context, lapsed, plan: plan),
  };
}

/// The same where there is room for a few words, with the card beside to say the rest.
String lapsedInShort(BuildContext context, LapsedYes lapsed, {bool plan = false}) => context.trf('“{action}” did not go ahead', {'action': agreeLabel(context, lapsed.then, plan: plan)});

/// What the card of a plan keeps in one line of the steps after the one it starts with, and its gesture looks at before
/// all of it goes at once. [wasOpen]: they have had it in front. [isAsked]: the last press waits for what is in it.
typedef LaterSteps = ({bool wasOpen, bool isAsked});
final laterStepsProvider = NotifierProvider.autoDispose.family<LaterStepsLine, LaterSteps, AgreeTo>(LaterStepsLine.new);

class LaterStepsLine extends Notifier<LaterSteps> {
  LaterStepsLine(this.to);
  final AgreeTo to;

  @override
  LaterSteps build() => (wasOpen: false, isAsked: false);

  void opened() => state = (wasOpen: true, isAsked: state.isAsked);
  void ask({required bool isAsked}) => state = (wasOpen: state.wasOpen, isAsked: isAsked);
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

/// What keeps an Intent, or a step of a plan by its [number], from being built: what it does not say, and how many
/// questions of it nobody has answered.
typedef _Lack = ({int id, int number, List<IntentGap> gaps, int asks});

/// The gesture under a card, in an [AgreeHost]: the same for an Intent and for a whole plan.
class AgreeGesture extends ConsumerWidget {
  final AgreeTo to;
  final String title;

  /// What they agree to: one Intent, or each of the plan.
  final List<SpecStanding> steps;
  final IntentView view;

  /// The yes that waits in Desktop, and the one that did not go ahead: theirs too, wherever they gave it.
  final HeldYes? kept;
  final LapsedYes? lapsed;

  /// Desktop does not answer: it is how the plan was when it last did.
  final bool isRemembered;

  /// Auto Check goes through the whole plan.
  final bool settling;
  final AgreeOff? offLive;

  /// Of a plan: the Spec it starts with, and how it goes on from there. Built with them, what the others lack or ask waits for their turn.
  final int? starts;
  final String? goesOn;

  /// Of a step out of its turn: why it is, and it is only left for then.
  final String? inTurn;

  /// See [AgreeBar.onCard].
  final bool onCard;
  const AgreeGesture({super.key, required this.to, required this.title, required this.steps, required this.view, this.kept, this.lapsed, this.isRemembered = false, this.settling = false, this.offLive, this.starts, this.goesOn, this.inTurn, this.onCard = false});

  bool get _isPlan => to.id == null;

  String _gapsOf(BuildContext context, _Lack lack) => [
    for (final gap in lack.gaps)
      _isPlan ? context.trf('{what}: {fields}', {'what': context.trf('Step {step}', {'step': lack.number}), 'fields': intentGapText(context, gap)}) : intentGapText(context, gap),
  ].join(' ');

  static String _asksText(BuildContext context, int count) => countWords(context, count, 'It waits for your answer to one question', 'It waits for your answer to {count} questions');

  bool get _isAutoChecked => settling || steps.any((step) => step.record.autoCheck?.running ?? false);

  /// Why nothing of it can be done, and where that is. What is on its way counts as done. [own]: what it cannot start without.
  AgreeOff? _off(BuildContext context, List<IntentActsState> acts, _Lack? own, AgreeCard? Function() card) {
    final stage = view.stageToBuild;
    if (_isAutoChecked) return AgreeOff(context.tr(autoCheckIsOnItText));
    if (steps.indexed.any((step) => acts[step.$1].isMissingIn(step.$2.record))) return AgreeOff(context.tr(notSavedText), go: () => card()?.goToUnwritten());
    if (own != null && own.gaps.isNotEmpty) return AgreeOff(_gapsOf(context, own), go: () => card()?.goTo(own.gaps.first.kind));
    if (stage == 'incomplete' && !acts.any((acts) => acts.changes.any((change) => change.fills != null))) return AgreeOff(context.tr('It is not complete yet'), go: () => card()?.goTo(''));
    final isAnswering = acts.any((acts) => acts.changes.any((change) => change is SettleQuestion && change.isAnswer));
    if ((own?.asks ?? 0) > 0 || stage == 'asks' && !isAnswering) return AgreeOff(_asksText(context, own?.asks ?? view.first?.asks ?? view.asks), go: () => card()?.goToQuestion());
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agreement = ref.watch(intentAgreementProvider(to)), records = [for (final step in steps) step.record], stage = view.stageToBuild;
    final acts = [for (final record in records) ref.watch(intentActsProvider((pid: to.pid, id: record.id)))];
    final marks = records.fold(0, (sum, record) => sum + record.openMarks.length), isWriting = acts.any((acts) => acts.writing), waits = waitingOf(agreement, kept);
    AgreeCard? card() => _host(context)._card;
    final careful = carefulOfAll(ref, to.pid, records), fits = carefulFits(context, careful.keys);
    final above = fits ? null : AgreeOff(countWords(context, careful.length, 'One thing to be careful with, right above', '{count} things to be careful with, right above'), go: () => card()?.goToCareful());
    // A danger on the card is read there before anything goes.
    final isRead = fits || records.every((record) {
      final had = ref.watch(hadInFrontProvider(toIntent((pid: to.pid, id: record.id))));
      return carefulOf(record).every((text) => had?.containsKey(carefulPart(text).key) ?? false);
    });
    final lacks = <_Lack>[
      for (final (index, step) in steps.indexed)
        if (step.record.state == 'intent')
          if ((
            id: step.record.id,
            number: index + 1,
            gaps: [for (final gap in missingOf(step)) if (!acts[index].changes.fills(gap.kind)) gap],
            asks: unansweredQuestions(step.record).where((placed) => !acts[index].changes.answers(placed.question)).length,
          ) case final lack when lack.gaps.isNotEmpty || lack.asks > 0)
            lack,
    ];
    final own = _isPlan ? lacks.where((lack) => lack.id == starts).firstOrNull : lacks.firstOrNull, others = [for (final lack in lacks) if (!identical(lack, own)) lack];
    final off = _off(context, acts, own, card) ?? (isRead ? null : above);
    // Agreeing to build it with them does not cover what a later step lacks. Left alone, or only saved, all of it goes at once.
    final whatElse = others.isEmpty
        ? null
        : others.first.gaps.isNotEmpty
        ? AgreeOff([for (final lack in others) if (lack.gaps.isNotEmpty) _gapsOf(context, lack)].join(' '), go: () => card()?.goTo(others.first.gaps.first.kind))
        : AgreeOff(_asksText(context, others.fold(0, (sum, lack) => sum + lack.asks)), go: () => card()?.goToQuestion());
    bool isAnswered(SpecRecord record, SpecQuestion question) => acts[records.indexOf(record)].changes.answers(question);
    final later = _isPlan ? [for (final (:record, :question) in askedLater(records, starts)) if (!question.settled && !isAnswered(record, question)) question] : const <SpecQuestion>[];
    bool lacksMore(String then) {
      if (!_isPlan || then == 'live' || waits == then) return false;
      final line = ref.read(laterStepsProvider(to).notifier), hadLater = ref.read(laterStepsProvider(to)).wasOpen;
      // What it takes for granted in a later step they have not had in front: once.
      final stops = whatElse != null || then != 'save' && later.isNotEmpty && !hadLater;
      line.ask(isAsked: stops);
      if (stops) whatElse == null ? card()?.goToLater() : whatElse.go!();
      return stops;
    }

    final notice = _notice(context, agreement, acts, records, marks: marks, off: off, card: card) ??
        (!_isPlan || off != null || !ref.watch(laterStepsProvider(to)).isAsked
            ? null
            : whatElse ?? (later.isEmpty ? null : AgreeOff(countWords(context, later.length, 'Left alone, it goes with that answer too. Tap again to go on', 'Left alone, it goes with those answers too. Tap again to go on'))));
    final ways = inTurn != null ? const <AgreeWay>[] : firstWays(context, ref, to.pid, plan: goesOn);
    return AgreeBar(
      primary: inTurn == null ? 'live' : 'save',
      others: inTurn == null ? const ['save', 'alone'] : const [],
      plan: _isPlan,
      primaryLabel: inTurn == null ? null : context.tr('Build it in its turn'),
      ways: waysFit(context, careful.keys, ways) ? ways : const [],
      otherwise: inTurn ?? (ways.isEmpty ? goesOn : null),
      careful: fits ? careful : const {},
      carefulAbove: above,
      recommended: [
        for (final (index, record) in records.indexed)
          if (!others.any((lack) => lack.id == record.id))
            for (final question in untouchedQuestions(record))
              if (recommendedOption(question) != null && !isAnswered(record, question) && !isAskedBefore(records.take(index), question)) question,
      ].length,
      notice: notice,
      waits: waits,
      waitsFor: isWriting
          ? context.tr('It waits for you to finish writing. Tap again if you think better of it')
          : acts.any((acts) => acts.busy) || agreement is KeptPress && agreement.held == null && (isRemembered || steps.any((step) => step.remembered) || !const {'checking', 'unread', 'failed'}.contains(stage))
          ? context.tr('It goes on as soon as your computer answers. Tap again if you think better of it')
          : null,
      untilAnswered: agreement is! KeptPress && (kept?.asks ?? false) && stage == 'asks',
      sending: agreement is SendingPress ? agreement.then : null,
      stage: stage,
      looking: stage == 'checking' || _isAutoChecked,
      off: off,
      offToBuild: cannotBuildYet(context, ref, to.pid, steps),
      offLive: inTurn == null ? offLive : null,
      onCard: onCard,
      onPress: (then) => _host(context).press(then, title: title, stops: () => lacksMore(then)),
      onLimits: _isPlan && !ref.watch(canSpecProvider('launch_chain')) ? null : () => lacksMore('alone') ? null : _host(context).launch(),
      onNews: () => card()?.goToUnseen(),
    );
  }

  /// What came of the last press, wherever they gave it, or of something they did, and where that is.
  AgreeOff? _notice(BuildContext context, Agreement? agreement, List<IntentActsState> acts, List<SpecRecord> records, {required int marks, required AgreeOff? off, required AgreeCard? Function() card}) {
    if (lapsedOn(agreement, kept, lapsed) case final lapsed?) {
      return AgreeOff(lapsedText(context, lapsed, marks, plan: _isPlan), go: switch (lapsed.why) {
        'marks' when marks > 0 => () => card()?.goToMarks(),
        'changed' || 'marks' => () => card()?.goToNews(null),
        'asks' => off?.go,
        _ => null,
      });
    }
    if (agreement case ChangedMeanwhile(:final at, :final less)) return AgreeOff(context.tr(less ? 'Something was taken out of it. Read it again before you go on' : 'It has just changed. Read it again before you go on'), go: () => card()?.goToNews(at));
    final unwritten = [for (final (index, record) in records.indexed) for (final change in acts[index].unwrittenIn(record)) (record: record, change: change)];
    if (unwritten.any((left) => !left.change.hasPlaceIn(left.record))) return AgreeOff(context.tr('What you were writing is above: what it was about has gone'), go: () => card()?.goToUnwritten());
    if (acts.any((acts) => acts.stale)) return AgreeOff(context.tr('It has just changed. Read it again before you go on'));
    // Their own words are on the card, and the gesture is off until something is done about them.
    if (agreement is NotWritten && unwritten.isEmpty) return AgreeOff(context.tr(notWrittenText), go: agreement.at == null ? null : () => card()?.goToUnwritten(agreement.at));
    if (agreement is LeftMarks && off == null && marks > 0) return AgreeOff(countWords(context, marks, 'Auto Check would still change one thing. Tap again to go on with it as it is', 'Auto Check would still change {count} things. Tap again to go on with it as it is'), go: () => card()?.goToMarks());
    return null;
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
    final record = standing.record, building = builtLiveIn(ref, to.pid, record.conversationId, besides: [record.id]);
    return AgreeGesture(to: toIntent(to), title: record.title, steps: [standing], view: view, kept: standing.kept, lapsed: standing.lapsed, offLive: building == null ? null : AgreeOff(missionBuildsText(context, building)), inTurn: placeInChain(context, ref, to).waits, onCard: onCard);
  }
}

const notWrittenText = 'Your last change was not saved. Look at it before you go on';

/// What became of what they agreed to.
String agreedText(BuildContext context, Agreed outcome) => switch (outcome) {
  Agreed(:final notStarted?) => context.trf('It is saved, but it could not start: {reason}', {'reason': notStartedText(context, notStarted)}),
  Agreed(then: 'live') => context.tr('Building it with you'),
  Agreed(then: 'alone') => context.tr('On a rail'),
  Agreed() => context.tr('Saved|spec'),
};

/// What came of a press when its card is not in front any more: a few words and the way back to it.
void tellFromAway(ScaffoldMessengerState host, ProviderContainer app, AgreeTo to, AgreeOutcome outcome, {required String title}) {
  if (!host.mounted) return;
  final context = host.context, name = title.isEmpty ? '#${to.id ?? to.chain}' : title;
  final what = switch (outcome) {
    final Agreed agreed => agreedText(context, agreed),
    NeedsThem(:final lapsed?) => lapsedInShort(context, lapsed, plan: to.id == null),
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
