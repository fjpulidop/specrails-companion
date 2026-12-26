import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/intent_card.dart';
import '../../data/spec_models.dart';
import '../missions/mission_event_cards.dart' show cardTime;
import '../missions/status_pills.dart' show LiveDot;
import 'spec_words.dart';

/// The stages this app has words for.
const intentStages = {'incomplete', 'checking', 'failed', 'asks', 'unread', 'ready'};

/// Where an Intent stands, in words: how it is, and what there is to know of
/// it besides. The same wherever it is named (its card, the pill of its
/// mission, a plan, the inbox), which may have room for the first part only.
///
/// [looking]: the agent is at work and has not written anything yet.
/// [record]: what else is known, when it is known. [kept]: their yes, that
/// waits for it to be read. [waiting]: how many questions nobody recommends an
/// answer to, when it is of more than one Intent.
({String says, String? also}) intentStageWords(BuildContext context, IntentView view, {SpecRecord? record, List<IntentGap> gaps = const [], HeldYes? kept, bool looking = false, int? waiting}) {
  if (looking) return (says: context.tr('Looking at the project|intent'), also: null);
  if (record?.autoCheck case final run? when run.running) {
    return (says: context.trf('Auto Check · pass {pass} of {max}', {'pass': run.pass < 1 ? 1 : run.pass, 'max': run.maxPasses < 1 ? 1 : run.maxPasses}), also: null);
  }
  return switch (view.stage) {
    'checking' => (
      says: context.tr(switch (record?.reading) {
        // What they have chosen changes more than was written with it.
        IntentReading(state: 'settling', theirs: true) => 'The agent is writing in what your choice changes',
        IntentReading(state: 'settling') => 'Auto Check: the agent is settling what came up',
        _ => 'Auto Check is reading it with fresh eyes',
      }),
      also: null,
    ),
    'asks' => (says: countWords(context, waiting ?? (record == null ? view.asks : unansweredQuestions(record).length), 'One question waits for you', '{count} questions wait for you'), also: null),
    'ready' => (says: context.tr('Ready|intent'), also: context.tr('Auto Check has read it')),
    'unread' => record?.read ?? false
        ? (says: context.tr('It has changed since Auto Check read it'), also: context.tr('What changed is read first'))
        : (says: context.tr('Auto Check has not read it yet'), also: context.tr('That is done first')),
    'failed' => (says: context.tr('Auto Check could not read it'), also: _notReadWords(context, record?.reading?.why, kept?.again)),
    // A stage this app does not know says nothing: the card says the rest.
    'incomplete' => (says: gaps.isEmpty ? context.tr('It is not complete yet') : gaps.map((gap) => intentGapText(context, gap)).join(' '), also: null),
    _ => (says: '', also: null),
  };
}

/// Why an assistant could not do its part, by the name Desktop gives it, in words of the app. Null: it has none for it,
/// and what the provider said is never shown as it came.
String? awayReason(BuildContext context, String? why) => switch (why) {
  'quota' => context.tr('The provider’s usage limit is used up.'),
  'network' => context.tr('There is no connection to the provider.'),
  'provider' => context.tr('The provider’s service is not working.'),
  'signin' => context.tr('The provider asks you to sign in.'),
  _ => null,
};

/// Why it could not be read and, when their yes waits for it, when that is tried [again].
String _notReadWords(BuildContext context, String? why, DateTime? again) {
  final away = awayReason(context, why) ?? '';
  final reason = again == null ? away : context.trf('{reason} Your yes stays. Next try at {time}: once it is read, it goes on by itself.', {'reason': away, 'time': cardTime(context, again)}).trim();
  return reason.isEmpty ? context.tr('Nothing you did caused it') : context.trf('Nothing you did caused it. {reason}', {'reason': reason});
}

/// The one gesture, by what it asks for: `live`, `alone` or `save`. A [plan] is built one step after another.
String agreeLabel(BuildContext context, String then, {bool plan = false}) => context.tr(switch (then) {
  'live' => plan ? 'Build the plan' : 'Build it now',
  'alone' => 'Leave it to build alone',
  _ => 'Just save it',
});

/// What they pressed and waits until it has been read, or until they answer, for where an Intent, or a [plan], is only
/// named. Null while nothing does.
String? keptWords(BuildContext context, HeldYes? kept, {bool plan = false, bool asks = false}) => switch (kept?.then) {
  null => null,
  final then => '${agreeLabel(context, then, plan: plan)} · ${context.tr(asks && kept!.asks ? 'As soon as you answer' : 'As soon as it is read')}',
};

/// The mark of a stage: work that is going on beats, the rest is still.
class IntentStageMark extends StatelessWidget {
  final IntentView view;

  /// Somebody is at work on it: looking at the project, or reading it.
  final bool live;
  final double size;
  const IntentStageMark(this.view, {super.key, this.live = false, this.size = 18});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (live || view.stage == 'checking') {
      return SizedBox.square(dimension: size, child: Center(child: LiveDot(color: c.info)));
    }
    final (icon, color) = switch (view.stage) {
      // Read is not done: the colour of what is done is for what is proven, and amber for what to be careful with.
      'ready' => (Icons.visibility_outlined, c.primary),
      'asks' => (Icons.help_outline, c.primary),
      'failed' => (Icons.error_outline, c.danger),
      'incomplete' => (Icons.pending_outlined, c.textMuted),
      _ => (Icons.radio_button_unchecked, c.textMuted),
    };
    return Icon(icon, size: size, color: color);
  }
}

/// The first line of a card: where it stands, what else there is to know of
/// that, and what can be done about it when something can.
class IntentStateLine extends StatelessWidget {
  final IntentView view;
  final ({String says, String? also}) words;

  /// Somebody is at work on it.
  final bool live;

  /// What came of the last thing done about it, in smaller words.
  final String? detail;
  final List<Widget> acts;
  const IntentStateLine({super.key, required this.view, required this.words, this.live = false, this.detail, this.acts = const []});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        container: true,
        liveRegion: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (words.says.isNotEmpty)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(height: MediaQuery.textScalerOf(context).scale(20), child: Center(child: IntentStageMark(view, live: live))),
              const SizedBox(width: 6),
              Expanded(
                child: Text.rich(
                  TextSpan(text: words.says, children: [if (words.also != null) TextSpan(text: '${context.tr('. |between sentences')}${words.also}', style: TextStyle(fontWeight: FontWeight.w400, color: c.textMuted))]),
                  key: const ValueKey('intent-state-words'),
                  style: TextStyle(fontSize: 14, height: 1.45, fontWeight: FontWeight.w500, color: c.textPrimary),
                ),
              ),
            ]),
          if (detail != null) Padding(padding: const EdgeInsets.only(left: 24, top: 2), child: Text(detail!, style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted))),
          if (!view.looked && !live && view.stage != 'checking') Padding(padding: const EdgeInsets.only(left: 24, top: 2), child: Text(context.tr('Nobody looked at the project to write this'), style: TextStyle(fontSize: 14, height: 1.4, color: c.textMuted))),
        ]),
      ),
      if (acts.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 16), child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: acts)),
    ]);
  }
}

/// The colour an Intent speaks in where it is only named: live work, what waits for the person, or none.
Color? intentTone(BuildContext context, IntentView view) => switch (view.stage) {
  'checking' => context.colors.info,
  'asks' || 'ready' => context.colors.primary,
  'failed' => context.colors.danger,
  _ => null,
};
