import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/inbox_models.dart' show refIdOf;
import '../../data/intent_card.dart';
import '../../data/intent_change.dart';
import '../../data/intent_providers.dart';
import '../../data/mcp_client.dart';
import '../../data/spec_models.dart';
import '../../data/spec_repository.dart';
import '../../widgets/common.dart';
import '../../widgets/decision_flow.dart' show mcpFailureText;
import '../missions/mission_attachments.dart';
import 'spec_actions.dart';
import 'spec_ui.dart';

// What the person does on the card of an Intent. It goes out in the order they
// did it; when it cannot be done they are told, wherever they are by then.

/// Changes one thing of the card. True when it was written.
Future<bool> changeIntent(BuildContext context, WidgetRef ref, SpecKey key, IntentChange change) async {
  if (demoGuard(context, ref)) return false;
  HapticFeedback.selectionClick();
  final host = ScaffoldMessenger.of(context);
  return _told(host, await ref.read(intentActsProvider(key).notifier).change(change));
}

/// Changes one thing of the card with what [changeOf] makes of what they write where [ask] shows them. It goes even when its card is not there any more.
/// [left]: something of theirs that they go on with.
Future<bool> writeOnIntent<T>(BuildContext context, WidgetRef ref, SpecKey key, Future<T?> Function(OnWriting<T> onWriting) ask, IntentChange? Function(T typed) changeOf, {IntentChange? left}) async {
  final host = ScaffoldMessenger.of(context), acts = ref.read(intentActsProvider(key).notifier);
  return _told(host, await acts.write<T>((onWriting) async {
    final typed = await ask(onWriting);
    if (typed == null || changeOf(typed) == null || context.mounted && demoGuard(context, ref)) return null;
    HapticFeedback.selectionClick();
    return typed;
  }, changeOf, left: left));
}

/// Writes again something of theirs that could not be written.
Future<bool> writeAgain(BuildContext context, WidgetRef ref, SpecKey key, IntentChange unwritten) async {
  final host = ScaffoldMessenger.of(context);
  return _told(host, await ref.read(intentActsProvider(key).notifier).writeAgain(unwritten));
}

/// They go on writing something of theirs that is not written, from where they left it. [title]: what it is about.
Future<bool> goOnWriting(BuildContext context, WidgetRef ref, SpecKey key, IntentChange left, {required String title}) {
  final had = left.words!.text;
  Future<bool> asText(IntentChange Function(String typed) changeOf, {String? hint, Most most = mostText}) => writeOnIntent<String>(
    context,
    ref,
    key,
    (onWriting) => askSpecText(context, title: title, initial: had, hint: hint, action: context.tr('Save'), most: most, onWriting: onWriting),
    changeOf,
    left: left,
  );
  Future<bool> asCriterion(CriterionDraft had, IntentChange Function(CriterionDraft typed) changeOf, {required String action, bool withReason = false, bool textless = false}) => writeOnIntent<CriterionDraft>(
    context,
    ref,
    key,
    (onWriting) => askSpecCriterion(
      context,
      title: title,
      text: had.text,
      judgement: had.judgement,
      reason: had.reason,
      withReason: withReason,
      textless: textless,
      shown: had.shown,
      action: context.tr(action),
      onWriting: onWriting,
    ),
    changeOf,
    left: left,
  );
  return switch (left) {
    SettleQuestion(:final position, :final question) => asText((typed) => SettleQuestion(position, question, answer: typed), hint: context.tr('Your answer')),
    TurnDecision(:final decision) => asText((typed) => TurnDecision(decision, instead: typed), hint: context.tr('What you want instead')),
    WriteField(:final field, value: List _) => asText((typed) => WriteField(field, linesOf(typed)), hint: context.tr('One per line'), most: mostList),
    WriteField(:final field) => asText((typed) => WriteField(field, typed), most: field == 'title' ? mostTitle : mostText),
    AddCriterion(:final text, :final judgement) => asCriterion((text: text, judgement: judgement, reason: '', shown: null), (typed) => AddCriterion(typed.text, judgement: typed.judgement), action: 'Add it'),
    ChangeCriterion(:final criterion, :final text, :final judgement, :final shown) => asCriterion(
      (text: text ?? criterion.text, judgement: judgement ?? criterion.judgement, reason: '', shown: shown),
      (typed) => ChangeCriterion(
        criterion,
        text: typed.text == criterion.text ? null : typed.text,
        judgement: typed.judgement == criterion.judgement ? null : typed.judgement,
        shown: typed.shown,
      ),
      action: 'Save',
    ),
    Amend(:final change, :final criterion, :final text, :final judgement, :final reason, :final since) => asCriterion(
      (text: text ?? '', judgement: judgement, reason: reason, shown: null),
      (typed) => Amend(change, criterion: criterion, text: change == 'retired' ? null : typed.text, judgement: typed.judgement, reason: typed.reason, since: since),
      action: amendAction(change),
      withReason: true,
      textless: change == 'retired',
    ),
    ChooseRepositories() || GoLight() => Future.value(false),
  };
}

/// What ends the sheet that asks for a change to a criterion of what is saved.
String amendAction(String change) => switch (change) {
  'added' => 'Add it',
  'retired' => 'Retire it',
  _ => 'Change it',
};

/// A list as they write it, one thing in each line.
List<String> linesOf(String text) => {for (final line in text.split('\n')) if (line.trim().isNotEmpty) line.trim()}.toList();

/// Has it read again.
Future<bool> checkIntent(BuildContext context, WidgetRef ref, SpecKey key) async {
  if (demoGuard(context, ref)) return false;
  final host = ScaffoldMessenger.of(context);
  return _told(host, await ref.read(intentActsProvider(key).notifier).check());
}

/// Anything else done on it.
Future<bool> actOnIntent(BuildContext context, WidgetRef ref, SpecKey key, Future<McpEnvelope> Function(SpecRepository repo) action) async {
  if (demoGuard(context, ref)) return false;
  final host = ScaffoldMessenger.of(context);
  return _told(host, await ref.read(intentActsProvider(key).notifier).act(action));
}

/// Takes back their yes to it. What had been written by then is kept, and they are told where. The mission that had begun
/// to build it is put away: whoever was in it ([missionId]) goes on in the one where the Intent is ([onOpenMission]).
Future<void> takeBackYes(BuildContext context, WidgetRef ref, SpecKey key, Future<McpEnvelope> Function(SpecRepository repo) undo, {String? missionId, ValueChanged<String>? onOpenMission}) async {
  if (demoGuard(context, ref)) return;
  final host = ScaffoldMessenger.of(context), env = await ref.read(intentActsProvider(key).notifier).act(undo);
  final places = [for (final place in env?.data['keptIn'] as List? ?? const []) '$place'].join(', '), mission = env?.refs['mission'];
  if (!_told(host, env)) return;
  if (places.isNotEmpty) _say(host, (context) => '${context.tr('Something had already been written while it was starting')}${context.tr('. |between sentences')}${context.trf('It is kept in {places}.', {'places': places})}', seconds: 30);
  if (context.mounted && missionId != null && mission != null && refIdOf(mission) != missionId) onOpenMission?.call(refIdOf(mission));
}

/// Leaves to the agent something the reader marked, or words of theirs that lost their place.
Future<bool> askTheAgent(BuildContext context, WidgetRef ref, SpecKey key, {String? mark, IntentChange? unwritten}) async {
  if (demoGuard(context, ref)) return false;
  final host = ScaffoldMessenger.of(context);
  return _told(host, await ref.read(intentActsProvider(key).notifier).askAgent(mark: mark, unwritten: unwritten));
}

bool _told(ScaffoldMessengerState host, McpEnvelope? env) {
  if (env == null || env.ok || !host.mounted) return env?.ok ?? false;
  HapticFeedback.heavyImpact();
  tellRefusal(host, env);
  return false;
}

/// Why it was not done, at the foot of whatever screen they are in.
void tellRefusal(ScaffoldMessengerState host, McpEnvelope env) => _say(host, (context) => agreeRefusalText(context, env));

void _say(ScaffoldMessengerState host, String Function(BuildContext context) words, {int seconds = 8}) => host
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(words(host.context)), persist: false, duration: Duration(seconds: seconds)));

String agreeRefusalText(BuildContext context, McpEnvelope env) => switch (refusalOf(env)) {
  'auto-checking' => context.tr(autoCheckIsOnItText),
  'being-built' => switch (RegExp(r'This mission is building #(\d+)').firstMatch(env.errorMessage ?? '')?.group(1)) {
    final other? => missionBuildsText(context, other),
    null => context.tr('It is already being built. Stop the build, or ask for the change in the conversation.'),
  },
  _ => specRefusalText(context, env) ?? mcpFailureText(context, env),
};

String missionBuildsText(BuildContext context, Object id) => context.trf('This mission is building #{id}: deliver it first, or let this one build alone', {'id': id});

const needsGitText = 'To build it, this project needs a Git repository. Add one in the project’s settings, on the computer';
const autoCheckIsOnItText = 'Auto Check is on it, and saves it when it ends';

/// A text that reached the phone with the computer's paths taken out is not
/// the whole text: changing it here would write it back without them.
bool lockedText(BuildContext context, String text) {
  if (!holdsRedaction(text)) return false;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.tr('This text names places of your computer that the phone does not see. Change it on Desktop.'))));
  return true;
}

/// Writes one of its texts, that opens as they read it: [current]. [written]: what the Intent says by itself, when
/// that is something else. Sent back as it was, what they read is theirs too.
Future<void> editIntentText(BuildContext context, WidgetRef ref, SpecKey key, {required String field, required String title, required String current, String? written, String? hint, int minLines = 2}) async {
  if (lockedText(context, current)) return;
  await writeOnIntent<String>(
    context,
    ref,
    key,
    (onWriting) => askSpecText(context, title: title, initial: current, hint: hint, action: context.tr('Save'), minLines: minLines, most: field == 'title' ? mostTitle : mostText, onWriting: onWriting),
    (text) => text == (written ?? current) ? null : WriteField(field, text),
  );
}

/// Writes one of its short lists, one line for each thing.
Future<void> editIntentLines(BuildContext context, WidgetRef ref, SpecKey key, {required String field, required String title, required List<String> current}) async {
  if (lockedText(context, current.join('\n'))) return;
  await writeOnIntent<String>(
    context,
    ref,
    key,
    (onWriting) => askSpecText(context, title: title, initial: current.join('\n'), hint: context.tr('One per line'), action: context.tr('Save'), minLines: 3, allowEmpty: true, most: mostList, onWriting: onWriting),
    (text) {
      final lines = linesOf(text);
      return lines.join('\n') == current.join('\n') ? null : WriteField(field, lines);
    },
  );
}

/// Attaches a photo or a file of the phone to it.
Future<void> attachToIntent(BuildContext context, WidgetRef ref, SpecKey key) async {
  if (demoGuard(context, ref)) return;
  final file = await pickAttachmentFile(context);
  if (file == null || !context.mounted) return;
  final host = ScaffoldMessenger.of(context);
  final result = await uploadAttachment(context, ref, file, tool: SpecRepository.tool, target: {'project': key.pid, 'ref': '${key.id}'});
  if (result != null) host.showSnackBar(SnackBar(content: Text(result.name)));
}
