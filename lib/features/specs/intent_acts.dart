import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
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

/// Anything else done on it.
Future<bool> actOnIntent(BuildContext context, WidgetRef ref, SpecKey key, Future<McpEnvelope> Function(SpecRepository repo) action) async {
  if (demoGuard(context, ref)) return false;
  final host = ScaffoldMessenger.of(context);
  return _told(host, await ref.read(intentActsProvider(key).notifier).act(action));
}

/// Leaves to the agent something the reader marked, or words of theirs that lost their place.
Future<bool> askTheAgent(BuildContext context, WidgetRef ref, SpecKey key, {String? mark, TypedWords? words}) async {
  if (demoGuard(context, ref)) return false;
  final host = ScaffoldMessenger.of(context);
  return _told(host, await ref.read(intentActsProvider(key).notifier).askAgent(mark: mark, words: words));
}

bool _told(ScaffoldMessengerState host, McpEnvelope? env) {
  if (env == null || env.ok || !host.mounted) return env?.ok ?? false;
  HapticFeedback.heavyImpact();
  tellRefusal(host, env);
  return false;
}

/// Why it was not done, at the foot of whatever screen they are in.
void tellRefusal(ScaffoldMessengerState host, McpEnvelope env) => host
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(agreeRefusalText(host.context, env)), persist: false, duration: const Duration(seconds: 8)));

String agreeRefusalText(BuildContext context, McpEnvelope env) => switch (refusalOf(env)) {
  'no-repository' => specRefusalText(context, env) ?? context.tr(needsGitText),
  'auto-checking' => context.tr(autoCheckIsOnItText),
  'being-built' => switch (RegExp(r'This mission is building #(\d+)').firstMatch(env.errorMessage ?? '')?.group(1)) {
    final other? => missionBuildsText(context, other),
    null => context.tr('It is already being built. Stop the build, or ask for the change in the conversation.'),
  },
  _ => specRefusalText(context, env) ?? mcpFailureText(context, env),
};

String missionBuildsText(BuildContext context, Object id) => context.trf('This mission is building #{id}: deliver it first, or let this one build alone', {'id': id});

const needsGitText = 'To build it, this project needs a Git repository. Add one in the project’s settings, on the computer';
const autoCheckIsOnItText = 'Auto Check is on it: it saves it when it ends';

/// A text that reached the phone with the computer's paths taken out is not
/// the whole text: changing it here would write it back without them.
bool lockedText(BuildContext context, String text) {
  if (!holdsRedaction(text)) return false;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.tr('This text names places of your computer that the phone does not see. Change it on Desktop.'))));
  return true;
}

/// Writes one of its texts.
Future<void> editIntentText(BuildContext context, WidgetRef ref, SpecKey key, {required String field, required String title, required String current, String? hint, int minLines = 2}) async {
  if (lockedText(context, current)) return;
  final text = await askSpecText(context, title: title, initial: current, hint: hint, action: context.tr('Save'), minLines: minLines);
  if (text == null || text == current || !context.mounted) return;
  await changeIntent(context, ref, key, WriteField(field, text));
}

/// Writes one of its short lists, one line for each thing.
Future<void> editIntentLines(BuildContext context, WidgetRef ref, SpecKey key, {required String field, required String title, required List<String> current}) async {
  if (lockedText(context, current.join('\n'))) return;
  final text = await askSpecText(context, title: title, initial: current.join('\n'), hint: context.tr('One per line'), action: context.tr('Save'), minLines: 3, allowEmpty: true);
  if (text == null || !context.mounted) return;
  final lines = {for (final line in text.split('\n')) if (line.trim().isNotEmpty) line.trim()}.toList();
  if (lines.join('\n') != current.join('\n')) await changeIntent(context, ref, key, WriteField(field, lines));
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
