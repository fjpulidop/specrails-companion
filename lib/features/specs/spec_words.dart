// The person's words for what a Spec holds. Desktop answers in codes; what
// the phone shows is worded here, in the app's language, the way the Desktop
// window words it.
import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/spec_models.dart';
import '../../widgets/common.dart' show formatUsd, nearestSecond;
import '../inbox/inbox_format.dart' show inboxAge;
import '../missions/mission_event_cards.dart' show cardTime;

/// The singular or the plural wording of a count.
String countWords(BuildContext context, int count, String one, String other, [Map<String, Object?> values = const {}]) =>
    context.trf(count == 1 ? one : other, {'count': count, ...values});

String specStateLabel(BuildContext context, SpecState state) => context.tr(switch (state) {
  'intent' => 'Intent',
  'saved' => 'Saved|spec',
  'building' => 'Being built',
  'stopped' => 'Stopped|spec',
  'delivered' => 'Delivered|spec',
  'closed' => 'Closed|spec',
  'discarded' => 'Discarded|spec',
  _ => state,
});

/// Which computer has it, as Desktop's tools say it, with the moment they write
/// for programs (`2026-03-02T09:59Z`) in the time of the phone.
String whereWords(BuildContext context, String said) =>
    said.replaceAllMapped(RegExp(r'\b\d{4}-\d\d-\d\dT\d\d:\d\d(:\d\d(\.\d+)?)?Z'), (written) => cardTime(context, DateTime.parse(written[0]!).toLocal()));

/// How a rail stands, in words.
String railStandingLabel(BuildContext context, String standing) => context.tr(switch (standing) {
  'queued' => 'Waiting for a place',
  'working' => 'Working alone',
  'delivering' => 'Delivering',
  'paused-quota' => 'Paused: usage limit',
  'paused-network' => 'Paused: no connection',
  'paused-provider' => 'Paused: service down',
  'paused-signin' => 'Paused: sign-in needed',
  'paused-engine' => 'Paused: the agent is failing',
  'paused-limit' => 'Paused: spending limit',
  'paused-hour' => 'Waiting for you|spec',
  'watching-ci' => 'Watching the checks',
  'delivered' => 'Delivered|spec',
  'stopped' => 'Stopped|spec',
  // One that this app does not know yet: it is on a rail all the same.
  _ => 'On a rail',
});

/// What a rule is called. Null: this app has no name for it.
String? ruleLabel(BuildContext context, String rule) => switch (ruleNames[rule]) {
  final name? => context.tr(name),
  null => null,
};

/// That it stopped, and by which rule.
String stopHeadline(BuildContext context, SpecStop stop) => switch (ruleLabel(context, stop.rule)) {
  final rule? => context.trf('Stopped by: {rule}', {'rule': rule}),
  null => context.tr('Stopped|spec'),
};

final _taken = RegExp(r'^Taken over from (.+)\. (?:Its work so far is in (?:the branch )?(.+)\.|What it had not delivered stays on that computer\.)$');
final _left = RegExp(r'^(?:(.+) was building it|It was not being built here) when this project went on only on this computer\. (?:Start|Launch) it to build it here\.$');

/// Why a Spec or a chain waits, in the app's language when it is one of the
/// reasons that Desktop writes by itself. Anything else is as somebody wrote it.
String reasonWords(BuildContext context, String reason) {
  if (reason == 'The person stopped the build.') return context.tr('You stopped it.');
  final left = _left.firstMatch(reason);
  if (left != null) {
    final computer = left[1];
    return computer == null ? context.tr('It was not being built when its project left the cloud. Start it to go on.') : context.trf('{computer} was building it when its project left the cloud. Start it to go on.', {'computer': computer});
  }
  final taken = _taken.firstMatch(reason);
  if (taken == null) return reason;
  final place = taken[2];
  return place == null
      ? context.trf('Taken over from {computer}. What it had not delivered stays on that computer.', {'computer': taken[1]!})
      : context.trf('Taken over from {computer}. Its work so far is in {place}.', {'computer': taken[1]!, 'place': place});
}

/// Why it stopped: first why its agent could not work, when that was it. What Specrails stops by itself is in the app's
/// words; the agent and the person write theirs.
String stopDetail(BuildContext context, SpecStop stop) => switch ((stop.code, stop.rule)) {
  ('signin', _) => context.tr('Its agent could not work: your AI provider asks you to sign in. Do it on the computer and launch the Spec again; its work is where it was.'),
  ('notStarted', _) => context.tr('Its agent did not even start: your AI provider’s program does not run on the computer. Check that it is installed and opens, then launch the Spec again.'),
  ('silent', _) => context.tr('Its agent ended time after time without saying or doing anything. Its work is where it was: launch the Spec again, or take it up live.'),
  ('failed', _) => context.trf('Its agent failed time after time before doing anything. This is what it said: “{reason}”', {'reason': stop.reason.trim()}),
  (_, 'budget') => context.tr('The time or the spend set for this Spec is used up. Its work is where it was.'),
  (_, 'noProgress') => context.tr('The same failure kept coming back and nothing moved.'),
  (_, 'specrailsFailure') => context.tr('Specrails itself kept failing. The agent does not work around that.'),
  (_, 'prClosed') => context.tr('Its pull request was closed without being merged, so the work did not go in. Launch it again to open a new one, or discard it.'),
  (_, 'missionElsewhere') => context.tr('Another computer goes on with its mission, so nobody was building it. Its work is where it was: launch the Spec again and a new mission builds it.'),
  (_, 'missionArchived') => context.tr('Its mission was archived or deleted, so nobody was building it. Its work is where it was: restore the mission and launch the Spec again, or just launch the Spec again and a new mission builds it.'),
  (_, 'cardDeleted') => context.tr('It was deleted while it was being built. Its work is where it was: launch it again to go on with it, or discard it.'),
  _ => reasonWords(context, stop.reason).trim(),
};

/// What its engine said when its last turns failed, if that is why it stopped.
String? stopSaid(BuildContext context, SpecStop? stop) => stop?.said == null ? null : context.trf('Its last turn failed: {said}', {'said': stop!.said!});

/// When a paused rail is tried again. Once its hour comes a try may last minutes, and there is no other hour until it ends.
String? nextTry(BuildContext context, RailWait? wait) =>
    wait?.next?.isAfter(DateTime.now()) == true ? context.trf('Next try at {time}', {'time': cardTime(context, wait!.next!.toLocal())}) : null;

String intentGapText(BuildContext context, IntentGap gap) => switch (gap.kind) {
  'title' => context.tr('It has no title.'),
  'problem' => context.tr('It does not say what problem it solves.'),
  'outcome' => context.tr('It does not say what will be true when it is done.'),
  'criteria' => context.tr('It needs at least one criterion.'),
  'acceptance' => countWords(context, gap.count, '{ids} is worded by the agent and waits for you to accept it.', '{ids} are worded by the agent and wait for you to accept them.', {'ids': gap.ids.join(', ')}),
  'questions' => countWords(context, gap.count, '{count} open question is neither answered nor left to the agent.', '{count} open questions are neither answered nor left to the agent.'),
  'repositories' => context.tr('It does not say which repositories its work changes.'),
  _ => countWords(context, gap.count, '{count} mark of the reader is neither settled nor dismissed.', '{count} marks of the reader are neither settled nor dismissed.'),
};

String deliveryGapText(BuildContext context, DeliveryGap gap, SpecStanding standing) {
  final refs = {'refs': gap.refs.join(', ')};
  if (gap.notKnown) return context.tr('Only the computer where it is built knows whether this content is verified.');
  return switch (gap.kind) {
    'proof' when gap.notAccepted => countWords(context, gap.refs.length, 'The proof of {refs} runs a command written elsewhere that has not been accepted on the computer.', 'The proofs of {refs} run commands written elsewhere that have not been accepted on the computer.', refs),
    'proof' => countWords(context, gap.refs.length, '{refs} has no proof yet.', '{refs} have no proof yet.', refs),
    'amendment' => countWords(context, gap.refs.length, '{refs} waits for your answer.', '{refs} wait for your answer.', refs),
    'findings' => countWords(context, gap.refs.length, '{refs} is a review finding that blocks.', '{refs} are review findings that block.', refs),
    'review' => context.tr(standing.record.reviews.isEmpty ? 'It has not been reviewed yet.' : 'The content changed after the last review.'),
    _ => context.tr(standing.verificationCurrent ? 'The last verification of this content did not pass.' : 'The current content has not been verified.'),
  };
}

/// Why the gate did not let a delivery through, from the [answer] of Desktop: as it came, when the app has no words of its own for it.
String notDeliveredText(BuildContext context, Map<String, dynamic> answer) {
  List<String> named(String list) => [if (answer[list] case final List all) for (final one in all) '${one is Map ? one['id'] : one}'];
  String about(List<String> refs, String one, String other) => countWords(context, refs.length, one, other, {'refs': refs.join(', ')});
  return switch (answer['why']) {
    'amendments' => about(named('refs'), '{refs} waits for your answer.', '{refs} wait for your answer.'),
    'no-proof' => about(named('refs'), '{refs} has no proof yet.', '{refs} have no proof yet.'),
    'not-accepted' => about(named('refs'), 'The proof of {refs} runs a command written elsewhere that has not been accepted on the computer.', 'The proofs of {refs} run commands written elsewhere that have not been accepted on the computer.'),
    'findings' => about(named('findings'), '{refs} is a review finding that blocks.', '{refs} are review findings that block.'),
    'no-reviews-left' => countWords(context, named('findings').length, 'The reviews ran out and {ids} still blocks.', 'The reviews ran out and {ids} still block.', {'ids': named('findings').join(', ')}),
    'remarks' => about(named('remarks'), 'The review approves. {refs} takes a minute to put right: its agent does it before delivering.', 'The review approves. {refs} take a minute to put right: its agent does it before delivering.'),
    'asked-since' => about(named('refs'), '{refs} was added or changed while it was being checked: it still has to be built and shown.', '{refs} were added or changed while it was being checked: they still have to be built and shown.'),
    'not-shown' => about(named('refs'), 'What ran does not show that {refs} is met.', 'What ran does not show that {refs} are met.'),
    'checks-fail' => context.tr('Something fails because of this change. The last verification says what.'),
    'cannot-run' => context.tr('The checks could not run: something is missing on the computer. The last verification says what.'),
    'not-finished' => context.tr('The checks did not finish.'),
    'changed-meanwhile' => context.tr('The work changed while it was being checked. Deliver it again once nobody is writing in it.'),
    _ => '${answer['reason'] ?? ''}'.trim(),
  };
}

/// What a finding that is still open is: whom it harms when that is why it blocks, and what is to become of it.
List<String> findingWords(BuildContext context, ReviewFinding finding) {
  final harm = switch (finding.harm) {
    'money' => context.tr('somebody would pay or be paid the wrong amount'),
    'twice' => context.tr('something would happen twice'),
    'lost' => context.tr('something would be lost'),
    'shown' => context.tr('somebody would see what is not theirs'),
    'stuck' => context.tr('somebody would be left with no way out'),
    'invented' => context.tr('it says something made up about the real world'),
    _ => null,
  };
  return [
    [
      if (harm != null) context.trf('Blocks: {harm}', {'harm': harm}) else context.tr(finding.blocking || finding.harm != null ? 'Blocks' : 'Note'),
      if (finding.quick && finding.left == null) context.tr('takes a minute to put right'),
    ].join(' · '),
    if (finding.file case final file?) finding.line == null ? file : '$file:${finding.line}',
    if (finding.left case final left?) context.trf('Left as it is: {reason}', {'reason': left}),
  ];
}

/// What the supervisor of a rail did, in the app's words. A limit that is used up adds which one it is, a finished Spec
/// that waits says what was said to it, and the time that was lost, from when to when. Null: a newer Desktop does it,
/// and this app has none for it.
String? logLineText(BuildContext context, RailLogLine line) {
  final says = line.code == 'finished' && line.unchecked ? 'Delivered, and there are no checks to wait for: the rail is over.' : _logLines[line.code];
  if (says == null) return null;
  final detail = line.detail ?? '', lost = [if (line.code == 'slept' || line.code == 'closed') ...detail.split('/').map(DateTime.tryParse).nonNulls];
  final text = context.trf(says, {if (lost.length == 2) ...{'from': cardTime(context, lost.first.toLocal()), 'to': cardTime(context, lost.last.toLocal())}, 'said': detail});
  return line.code == 'waiting-limit' && detail.isNotEmpty ? '$text $detail' : text;
}

const _logLines = {
  'started': 'It gave the agent its first turn.',
  'continued': 'A turn ended without a delivery: it told the agent to go on.',
  'warned-budget': 'Most of the limit is used: it told the agent to get to a delivery.',
  'warned-no-progress': 'The same failure keeps coming back: it told the agent to change approach.',
  'woken-ci': 'The checks of the pull request failed: it woke the agent to fix them.',
  'woken-conflict': 'The pull request no longer merges cleanly: it woke the agent to resolve it.',
  'stopped': 'It stopped the work.',
  'finished': 'Delivered and its checks pass: the rail is over.',
  'ended-budget': 'Its limit ran out after the delivery: the rail is over and the delivery stands.',
  'ended-failure': 'Specrails itself kept failing after the delivery: the rail is over and the delivery stands.',
  'ended-mission': 'The checks of the pull request fail, and its mission is archived or no longer on the computer that built it, so nobody can put them right: the rail is over and the delivery stands.',
  'waiting-quota': "Waiting for the provider's usage limit to reset.",
  'waiting-network': 'Waiting for the connection to come back.',
  'waiting-provider': "Waiting for the provider's service to work again.",
  'waiting-signin': 'Waiting for you to sign in.',
  'waiting-engine': 'The agent does not start or keeps failing.',
  'waiting-limit': 'Waiting for a spending limit to reset or be raised.',
  'waiting-delivery': 'Its work is finished, but it could not be delivered: {said}',
  'waiting-ci': 'Waiting for the checks of the pull request.',
  'waiting-queue': 'Waiting for a place: other rails are working.',
  'resumed': 'The wait is over: the agent is working again.',
  'rejoined': 'Nobody wrote for half an hour: it put the Spec back on its rail.',
  'slept': 'The computer slept from {from} to {to}.',
  'closed': 'Specrails was closed from {from} to {to}.',
};

/// What was said when it began to wait, where its line does not say it already.
String? saidUnder(RailLogLine line) => line.code.startsWith('waiting-') && line.code != 'waiting-limit' && line.code != 'waiting-delivery' ? line.detail : null;

/// Time worked or allowed: `45 s`, `18 min`, `4 h`, `1 h 20 min`.
String workedWords(int ms) {
  final d = nearestSecond(ms);
  if (d.inMinutes < 1) return '${d.inSeconds} s';
  if (d.inHours < 1) return '${d.inMinutes} min';
  final minutes = d.inMinutes % 60;
  return minutes == 0 ? '${d.inHours} h' : '${d.inHours} h $minutes min';
}

String minutesWords(double minutes) => workedWords((minutes * 60000).round());

/// What it has spent, or that the provider does not say.
String spentWords(BuildContext context, double? usd) => usd == null ? context.tr('Not reported') : formatUsd(context, usd);

/// What a rail has done, on one line: criteria shown, time worked, of its limit
/// while it is built, and money spent when its provider says it. The rails list
/// and a chain's rows say it the same way, each once per Spec. What several
/// computers did is told whole: its limit counts only the one that has it.
/// [worked]: how much by now, while its agent goes on.
String railFactsText(BuildContext context, RailRow rail, {int? worked}) {
  final spentUsd = rail.total == null ? rail.spentUsd : rail.total!.spentUsd, used = workedWords(worked ?? rail.wholeWorkedMs);
  return [
    context.trf('{proven}/{total} shown', {'proven': rail.proven, 'total': rail.criteria}),
    rail.total != null || rail.limitMinutes == null || rail.standing == 'delivered' ? used : context.trf('{used} of {limit}', {'used': used, 'limit': minutesWords(rail.limitMinutes!)}),
    if (spentUsd != null) formatUsd(context, spentUsd),
  ].join(' · ');
}

/// The step of its plan that an agent is on.
String stepWords(BuildContext context, PlanStep step) => context.trf('Step {number} of {of}: {text}', {'number': step.number, 'of': step.of, 'text': step.text});

/// Why a rail stopped, else the step it is on, else the last thing its
/// supervisor did and how long ago. Paused, what it waits for says more than its
/// step; and what another computer is doing now nobody sees from here.
String railLastText(BuildContext context, RailRow rail) {
  if (rail.stop case final stop?) return stopDetail(context, stop);
  if (rail.step case final step? when rail.elsewhere == null && !rail.standing.startsWith('paused')) return stepWords(context, step);
  final last = rail.last;
  if (last == null) return context.tr('Not started yet');
  return [logLineText(context, last) ?? context.tr('Working alone'), if (last.at case final at?) inboxAge(context, at)].join(' · ');
}

/// What else a row says of a rail that waits or that stopped.
String? railUnderText(BuildContext context, RailRow rail) => stopSaid(context, rail.stop) ?? nextTry(context, rail.wait);

/// One line per rule, as it stands, by its name.
Map<String, String> ruleSummary(BuildContext context, SpecRules rules) {
  final time = rules.minutes, spend = rules.spendUsd;
  final values = {'time': time == null ? '' : minutesWords(time), 'spend': spend == null ? '' : formatUsd(context, spend)};
  return {
    'budget': context.trf(
      time != null && spend != null
          ? 'Limit: {time} of work and {spend}.'
          : time != null
          ? 'Limit: {time} of work. No limit on spend.'
          : spend != null
          ? 'Limit: {spend}. No limit on time.'
          : 'No limit on time or spend.',
      values,
    ),
    'machine': rules.machineAllow.isNotEmpty
        ? context.trf('The machine: strict, allowing {allowed}.', {'allowed': rules.machineAllow.join('; ')})
        : context.tr(rules.machineStrict ? 'The machine: strict.' : 'The machine: relaxed.'),
    'keepTheBar': context.tr(rules.keepTheBar ? 'Keep the bar: tests are never removed or relaxed to pass.' : 'Keep the bar: off, tests may be removed.'),
    'personOnly': rules.provided.isNotEmpty
        ? context.trf('What only a person has: handed over ({provided}).', {'provided': rules.provided.join('; ')})
        : context.tr('What only a person has: it stops and says so.'),
    'noProgress': rules.noProgress == null
        ? context.tr('No progress: off.')
        : context.trf('No progress: a warning at {warnAt} repeats, a stop at {stopAt}.', {'warnAt': rules.noProgress!.warnAt, 'stopAt': rules.noProgress!.stopAt}),
    'specrailsFailure': countWords(context, rules.retries, 'Failure of Specrails: {count} retry, then it stops.', 'Failure of Specrails: {count} retries, then it stops.'),
  };
}

/// The colour a Spec's state speaks in: live work, something that waits for
/// the person, work that is out; null for one at rest.
Color? specTone(BuildContext context, SpecState state, {String? standing, bool waits = false}) {
  final c = context.colors;
  if (waits || state == 'stopped' || isPaused(standing)) return c.warning;
  if (state == 'building') return c.info;
  if (state == 'delivered') return standing == 'watching-ci' ? c.info : c.success;
  return null;
}
