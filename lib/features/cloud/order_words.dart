import 'package:flutter/widgets.dart';

import '../../core/localization.dart';
import '../../data/cloud/cloud_orders.dart';
import '../inbox/inbox_format.dart' show inboxAge;
import '../missions/mission_event_cards.dart' show cardTime;

/// Why something was not done or could not be asked, and what to do about it,
/// by the word that says it. One that is not here is of another version: it is
/// told as such ([orderRefusalWords]).
const orderRefusals = {
  // Said by the computer it went to.
  'not_opened': 'It could not be opened on {computer}. Open Settings > Profiles there and compare its letters with the ones of this phone.',
  'bad_order': '{computer} did not understand it. Update Specrails there, reload this page and ask again.',
  'clock': 'The time of this phone and the time of {computer} differ. Set the right time on both and ask again.',
  'expired': 'It arrived too late, so nothing was done. Ask again if you still want it.',
  'out_of_order': 'Something you asked for later was done first. Look at how it is now, and ask again if you still want it.',
  'not_accepted': '{computer} does not accept orders from this phone. Turn it on there, in Settings > Profiles: “Accept orders from”.',
  'too_many': 'Too many things had been asked in a short time, so {computer} did not do it. Wait a while and ask again.',
  'project_closed': 'This project is not open on {computer}. Open it there and ask again.',
  'not_there': 'It has not reached {computer} yet. Leave Specrails open there for a moment and ask again.',
  'elsewhere': 'Another computer has it now. Look at it again to see which one, and ask that one.',
  'interrupted': 'Specrails was closed on {computer} before it began, so nothing was done. Open it there and ask again.',
  'changed': 'It is no longer as you saw it, so nothing was done. Look at it again, and ask again if you still want it.',
  'not_to_start': 'It cannot start as it is now: only what is saved, stopped or on hold can. Look at it again.',
  'more_comes': 'It goes with its whole chain. Launch the chain instead.',
  'commands': 'It would run commands that nobody has accepted on {computer}. Accept them on that computer and ask again.',
  'agent': 'That agent is not installed on {computer}, or it is signed out. Sign it in there, or choose another one when you launch.',
  'repository': 'One of its repositories is not on {computer}. Add it to the project there, or choose another computer.',
  'fetch': '{computer} could not bring its repository up to date. Check its connection and its access to the repository, and ask again.',
  'no_access': '{computer} has no access to its repository. Sign in to Git there, and ask again.',
  'base_branch': 'The branch it starts from is not in the remote repository. Push it from a computer and ask again.',
  'limit': 'A spending limit of {computer} is used up. Raise it there, or choose another computer.',
  'findings': 'The review found something else that blocks it. Look at the findings again before you decide.',
  'only_there': 'It reaches outside Specrails, so it can only be answered on {computer}.',
  'built_alone': 'It is building a Spec with nobody present. Stop that Spec instead.',
  // Said here, before it leaves.
  'not_compared': 'The letters of {computer} have not been compared on this phone yet. Compare them and ask again.',
  'not_available': 'Your projects are not ready on this phone yet, so nothing was asked. Ask again in a moment.',
  'offline': 'There is no connection, so nothing was asked. Try again when there is.',
  'too_many_orders': 'Too many things are waiting for your computers. Cancel one, or wait until they are done.',
  'slow_down': 'Too much has been asked of the cloud in a short time, so this was not sent. Ask again in a moment.',
  'not_yet': 'This cloud does not carry orders yet. Do it on a computer, or connect this phone directly to it.',
  'not_sent': 'It could not be sent, so nothing was asked. Ask again if you still want it.',
  'no_answer': 'It is not known whether it was sent. Look at how it is before asking again.',
};

/// How a computer is called, also when nobody knows its name.
String orderComputer(BuildContext context, String name) => name.isEmpty ? context.tr('Your computer') : name;

/// Why it was not done or not asked. What has no words of its own says so; the
/// ones of that computer go apart (`detail`).
String orderRefusalWords(BuildContext context, String? code, String computer) {
  final values = {'computer': orderComputer(context, computer)};
  final known = orderRefusals[code];
  return context.trf(known ?? 'It was not done, for a reason this app does not know. Look at it on {computer}.', values);
}

/// Why [place] cannot be asked, and how to change that on it; null when it can.
String? placeWhyWords(BuildContext context, OrderPlace place) => switch (place.why) {
  null => null,
  'not_compared' => context.tr('Its letters have not been compared on this phone yet.'),
  'older' => context.tr('It does not say whether it accepts orders. Update Specrails there.'),
  'not_accepted' => context.tr('It does not accept orders from this phone. Turn it on there, in Settings > Profiles: “Accept orders from”.'),
  _ => context.tr('This project is not open there. Open it on that computer.'),
};

/// Whether a computer is there now, or when it was.
String placeSeenWords(BuildContext context, OrderPlace place) => place.isThere(DateTime.now())
    ? context.tr('On now')
    : place.lastSeen == null
    ? context.tr('Not there now')
    : context.trf('Seen {when}', {'when': inboxAge(context, place.lastSeen!)});

/// What was asked, in a few words.
String orderWords(BuildContext context, String kind) => context.tr(switch (kind) {
  'spec.start' => 'Build it',
  'spec.stop' => 'Stop building it',
  'spec.answer' => 'Answer to a change',
  'spec.deliver' => 'Deliver it',
  'spec.discard' => 'Discard it',
  'chain.launch' => 'Launch the chain',
  'chain.hold' => 'Put the chain on hold',
  'mission.send' => 'Message for its agent',
  'mission.card' => 'Answer to its agent',
  'mission.stop' => 'Interrupt its agent',
  _ => 'Something you asked for',
});

/// What it was about: "Spec #3", "Chain K1", "Mission".
String orderItemWords(BuildContext context, String item) => switch (item.split('/')) {
  ['spec', final id] => 'Spec #$id',
  ['chain', final id] => '${context.tr('Chain')} $id',
  ['mission', _] => context.tr('Mission'),
  _ => '',
};

/// How it goes, or how it ended and why. [arriving]: done, and what it changed has not been seen here yet.
String orderStateWords(BuildContext context, CloudOrder order, {bool arriving = false}) {
  final computer = orderComputer(context, order.toName), name = {'computer': computer};
  if (order.neverLeft) return context.tr(orderRefusals['not_sent']!);
  return switch (order.state) {
    'sending' => context.tr('Not sent yet: it goes out as soon as there is a connection.'),
    'waiting' => order.at == null || order.expiresAt == null
        ? context.trf('Waiting for {computer}.', name)
        : context.trf('Waiting for {computer} since {since}, until {until}.', {'since': cardTime(context, order.at!.toLocal()), 'until': cardTime(context, order.expiresAt!.toLocal()), ...name}),
    'running' => context.trf('{computer} is on it.', name),
    'done' => context.tr(arriving ? 'Done. The change is on its way.' : 'Done.'),
    'refused' || 'failed' when orderRefusals.containsKey(order.code) => '${context.tr('Not done.')} ${orderRefusalWords(context, order.code, order.toName)}',
    'refused' => orderRefusalWords(context, order.code, order.toName),
    'failed' => context.trf('It failed on {computer}. Look at it there before asking again.', name),
    'expired' => context.trf('{computer} was not there, so nothing was done. Ask again if you still want it.', name),
    'cancelled' => context.tr('Cancelled. Nothing was done.'),
    _ => context.trf('It is not known how it ended on {computer}. Look at how it is before asking again.', name),
  };
}
