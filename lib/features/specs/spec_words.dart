// The person's words for what a Spec holds. Desktop answers in codes; what
// the phone shows is worded here, in the app's language, the way the Desktop
// window words it.
import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/spec_models.dart';
import '../../widgets/common.dart' show formatUsd;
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
  'watching-ci' => 'Watching the checks',
  'delivered' => 'Delivered|spec',
  'stopped' => 'Stopped|spec',
  _ => standing,
});

String ruleLabel(BuildContext context, String rule) => context.tr(ruleName(rule));

String stopHeadline(BuildContext context, SpecStop stop) => context.trf('Stopped by: {rule}', {'rule': ruleLabel(context, stop.rule)});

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
      ? context.trf('Taken over from {computer}. What it had not uploaded stays on that computer.', {'computer': taken[1]!})
      : context.trf('Taken over from {computer}. Its work so far is in {place}.', {'computer': taken[1]!, 'place': place});
}

/// Why it stopped: what was written about it when somebody wrote it, else the
/// app's own words for the rule.
String stopDetail(BuildContext context, SpecStop stop) => stop.written && stop.reason.trim().isNotEmpty
    ? reasonWords(context, stop.reason)
    : context.tr(switch (stop.rule) {
        'budget' => 'The time or the spend set for this Spec is used up. Its work is where it was.',
        'noProgress' => 'The same failure kept coming back and nothing moved.',
        'specrailsFailure' => 'Specrails itself kept failing. The agent does not work around that.',
        'prClosed' => 'Its pull request was closed without being merged, so the work did not go in. Launch it again to open a new one, or discard it.',
        'missionElsewhere' => 'Another computer goes on with its mission, so nobody was building it. Its work is where it was: go on with the mission on the computer that has that work, or launch it again and a new mission builds it.',
        'missionArchived' => 'Its mission was archived or deleted, so nobody was building it. Its work is where it was: restore the mission and launch it again, or just launch it again and a new mission builds it.',
        _ => 'unknown',
      });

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
    'proof' => countWords(context, gap.refs.length, '{refs} has no proof yet.', '{refs} have no proof yet.', refs),
    'amendment' => countWords(context, gap.refs.length, '{refs} waits for your answer.', '{refs} wait for your answer.', refs),
    'findings' => countWords(context, gap.refs.length, '{refs} is a review finding that blocks.', '{refs} are review findings that block.', refs),
    'review' => context.tr(standing.record.reviews.isEmpty ? 'It has not been reviewed yet.' : 'The content changed after the last review.'),
    _ => context.tr(standing.verificationCurrent ? 'The last verification of this content did not pass.' : 'The current content has not been verified.'),
  };
}

/// What the supervisor of a rail did. A limit that is used up adds which one it is, a finished Spec that waits says
/// what was said to it, and the time that was lost, from when to when.
String logLineText(BuildContext context, RailLogLine line) {
  final detail = line.detail ?? '', lost = [if (line.code == 'slept' || line.code == 'closed') ...detail.split('/').map(DateTime.tryParse).nonNulls];
  final text = context.trf(_logWords(line), {if (lost.length == 2) ...{'from': cardTime(context, lost.first.toLocal()), 'to': cardTime(context, lost.last.toLocal())}, 'said': detail});
  return line.code == 'waiting-limit' && detail.isNotEmpty ? '$text $detail' : text;
}

String _logWords(RailLogLine line) => switch (line.code) {
  'started' => 'It gave the agent its first turn.',
  'continued' => 'A turn ended without a delivery: it told the agent to go on.',
  'warned-budget' => 'Most of the limit is used: it told the agent to get to a delivery.',
  'warned-no-progress' => 'The same failure keeps coming back: it told the agent to change approach.',
  'woken-ci' => 'The checks of the pull request failed: it woke the agent to fix them.',
  'woken-conflict' => 'The pull request no longer merges cleanly: it woke the agent to resolve it.',
  'stopped' => 'It stopped the work.',
  'finished' => 'Delivered and its checks pass: the rail is over.',
  'ended-budget' => 'Its limit ran out after the delivery: the rail is over and the delivery stands.',
  'ended-failure' => 'Specrails itself kept failing after the delivery: the rail is over and the delivery stands.',
  'ended-mission' => 'The checks of the pull request fail, and its mission is archived or no longer on the computer that built it, so nobody can put them right: the rail is over and the delivery stands.',
  'waiting-quota' => "Waiting for the provider's usage limit to reset.",
  'waiting-network' => 'Waiting for the connection to come back.',
  'waiting-provider' => "Waiting for the provider's service to work again.",
  'waiting-signin' => 'Waiting for you to sign in.',
  'waiting-engine' => 'The agent does not start or keeps failing.',
  'waiting-limit' => 'Waiting for a spending limit to reset or be raised.',
  'waiting-delivery' => 'Its work is finished, but it could not be delivered: {said}',
  'waiting-ci' => 'Waiting for the checks of the pull request.',
  'waiting-queue' => 'Waiting for a place: other rails are working.',
  'resumed' => 'The wait is over: the agent is working again.',
  'rejoined' => 'Nobody wrote for half an hour: it put the Spec back on its rail.',
  'slept' => 'The computer slept from {from} to {to}.',
  'closed' => 'Specrails was closed from {from} to {to}.',
  _ => line.code,
};

/// What was said when it began to wait, where its line does not say it already.
String? saidUnder(RailLogLine line) => line.code.startsWith('waiting-') && line.code != 'waiting-limit' && line.code != 'waiting-delivery' ? line.detail : null;

/// Time worked or allowed: `45 s`, `18 min`, `4 h`, `1 h 20 min`.
String workedWords(int ms) {
  final d = Duration(milliseconds: ms < 0 ? 0 : ms);
  if (d.inMinutes < 1) return '${d.inSeconds} s';
  if (d.inHours < 1) return '${d.inMinutes} min';
  final minutes = d.inMinutes % 60;
  return minutes == 0 ? '${d.inHours} h' : '${d.inHours} h $minutes min';
}

String minutesWords(double minutes) => workedWords((minutes * 60000).round());

/// What it has spent, or that the provider does not say.
String spentWords(BuildContext context, double? usd) => usd == null ? context.tr('Not reported') : formatUsd(context, usd);

/// What a rail has done, on one line: criteria shown, time worked and money
/// spent, each against its limit when it has one. The rails list and a
/// chain's rows say it the same way, each once per Spec. What several computers
/// did is told whole: its limits count only the one that has it.
String railFactsText(BuildContext context, RailRow rail) {
  final (:workedMs, :spentUsd) = rail.total ?? (workedMs: rail.workedMs, spentUsd: rail.spentUsd);
  final time = rail.total != null || rail.limitMinutes == null ? workedWords(workedMs) : context.trf('{used} of {limit}', {'used': workedWords(workedMs), 'limit': minutesWords(rail.limitMinutes!)});
  final spend = rail.total != null || rail.limitUsd == null ? spentWords(context, spentUsd) : context.trf('{used} of {limit}', {'used': spentWords(context, spentUsd), 'limit': formatUsd(context, rail.limitUsd!)});
  return [context.trf('{proven}/{total} shown', {'proven': rail.proven, 'total': rail.criteria}), time, spend].join(' · ');
}

/// The last thing a rail's supervisor did, or why it stopped.
String railLastText(BuildContext context, RailRow rail) =>
    rail.stop != null ? stopDetail(context, rail.stop!) : rail.last == null ? context.tr('Not started yet') : logLineText(context, rail.last!);

/// What else a row says of a rail that waits or that stopped.
String? railUnderText(BuildContext context, RailRow rail) => stopSaid(context, rail.stop) ?? nextTry(context, rail.wait);

/// One line per rule, as it stands.
List<String> ruleSummary(BuildContext context, SpecRules rules) {
  final time = rules.minutes, spend = rules.spendUsd;
  final values = {'time': time == null ? '' : minutesWords(time), 'spend': spend == null ? '' : formatUsd(context, spend)};
  return [
    context.trf(
      time != null && spend != null
          ? 'Limit: {time} of work and {spend}.'
          : time != null
          ? 'Limit: {time} of work. No limit on spend.'
          : spend != null
          ? 'Limit: {spend}. No limit on time.'
          : 'No limit on time or spend.',
      values,
    ),
    rules.machineAllow.isNotEmpty
        ? context.trf('The machine: strict, allowing {allowed}.', {'allowed': rules.machineAllow.join('; ')})
        : context.tr(rules.machineStrict ? 'The machine: strict.' : 'The machine: relaxed.'),
    context.tr(rules.keepTheBar ? 'Keep the bar: tests are never removed or relaxed to pass.' : 'Keep the bar: off, tests may be removed.'),
    rules.provided.isNotEmpty
        ? context.trf('What only a person has: handed over ({provided}).', {'provided': rules.provided.join('; ')})
        : context.tr('What only a person has: it stops and says so.'),
    rules.noProgress == null
        ? context.tr('No progress: off.')
        : context.trf('No progress: a warning at {warnAt} repeats, a stop at {stopAt}.', {'warnAt': rules.noProgress!.warnAt, 'stopAt': rules.noProgress!.stopAt}),
    countWords(context, rules.retries, 'Failure of Specrails: {count} retry, then it stops.', 'Failure of Specrails: {count} retries, then it stops.'),
  ];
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
