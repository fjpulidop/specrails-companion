import 'package:flutter/widgets.dart';

import '../../core/localization.dart';
import '../../data/cloud/cloud_door.dart';
import '../../data/mission_models.dart' show MissionElsewhere;
import '../inbox/inbox_format.dart' show inboxAge;
import 'order_words.dart' show orderComputer;

/// Why signing in did not work, or why the phone is out, in words; null for nothing to tell.
String? cloudErrorText(BuildContext context, {String? error, String? problem}) {
  if (error == null && problem == null) return null;
  return context.tr(switch (problem ?? error) {
    'access_denied' => 'You did not give permission on GitHub. Sign in again when you want to.',
    'not_invited' => 'This GitHub account is not invited yet. Sign in with another one or ask for an invitation.',
    'no_room' => 'Specrails Cloud is full for now. You can go on using Specrails on your computer, and try again later.',
    'blocked' => 'This GitHub account cannot use Specrails Cloud.',
    'slow_down' => 'Too many attempts in a short time. Try again in a moment.',
    'github_unavailable' => 'GitHub is not answering. Try again in a while.',
    'too_many_phones' => 'This account already has as many phones as it can have. On one of your computers, remove one you no longer use in Settings > Profiles, and sign in again.',
    // The cloud says the same of a phone that was removed and of one whose account was deleted.
    'signed_out' => 'This phone is no longer signed in: it may have been removed on one of your computers, or the account may have been deleted. Nothing from the cloud is left on it.',
    'not_opened' => 'The cloud could not be opened on this page. Reload it.',
    'not_signed_out' => 'Signing out did not finish. Try again, or remove this phone on one of your computers, in Settings > Profiles.',
    'not_told' => 'You are signed out on this phone. Specrails Cloud could not be told, so this phone may still appear in your account: remove it on one of your computers, in Settings > Profiles.',
    _ => 'Signing in did not work. Try again.',
  });
}

/// How a computer is called, also when it has no name.
String computerName(BuildContext context, CloudComputer computer) => computer.name.isEmpty ? context.tr('Your computer') : computer.name;

/// As [inboxAge] counts them.
int? minutesSince(DateTime? at) => at == null ? null : DateTime.now().difference(at).inMinutes;

/// What [cloudFreshness] says it of. Whoever shows only that hears of this: each look at the cloud brings a new moment, and the words are the same.
(bool, int?, String) cloudAge(CloudState state) => (state.offline, minutesSince(state.syncedAt), [for (final one in liveComputers(state)) one.name].join('\n'));

/// Those that the phone has a direct line with.
List<CloudComputer> liveComputers(CloudState state) => state.offline ? const [] : [for (final one in state.computers) if (state.live.contains(one.id)) one];

/// How recent what is on screen is.
String cloudFreshness(BuildContext context, CloudState state) {
  final at = state.syncedAt;
  if (state.offline) {
    return at == null ? context.tr('No connection') : context.trf('No connection · copy from {when}', {'when': inboxAge(context, at)});
  }
  final live = liveComputers(state);
  if (live.isNotEmpty) return context.trf('Live with {computer}', {'computer': [for (final one in live) computerName(context, one)].join(', ')});
  // What was kept here shows at once: until the cloud answers, nobody knows whether it is the latest.
  return at == null ? context.tr('Looking for anything new…') : context.trf('Up to date · {when}', {'when': inboxAge(context, at)});
}

/// Which computer has the mission, and whether its agent works there. [asks]: something can be asked of it from here.
String elsewhereWords(BuildContext context, MissionElsewhere there, {bool asks = false}) {
  if (there.coming) return context.trf('On its way to {computer}.', {'computer': orderComputer(context, there.computer)});
  final computer = {'computer': there.computer.isEmpty ? context.tr('another computer') : there.computer};
  final since = there.workingSince;
  return since == null
      ? context.trf(asks ? 'It is on {computer}.' : 'It is on {computer}. Here you only read it.', computer)
      : context.trf('Working on {computer} · {when}', {...computer, 'when': inboxAge(context, since)});
}
