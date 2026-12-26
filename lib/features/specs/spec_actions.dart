import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/intent_card.dart' show refusalOf;
import '../../data/mcp_client.dart';
import '../../data/spec_models.dart' show HeldStart, NotStarted;
import '../../data/spec_providers.dart';
import '../../data/spec_repository.dart';
import '../../widgets/common.dart';
import '../../widgets/decision_flow.dart' show mcpFailureText, mcpPersonText;
import 'intent_state.dart' show awayReason;
import 'spec_ui.dart' show OnePress;
import 'spec_words.dart' show countWords, reasonWords;

/// Runs something the person does to a Spec of [pid] and tells how it went:
/// a refusal with Desktop's own reason, a failure in plain words, and on
/// success [done] when there is something to say. Whatever shows the Spec
/// reads it again afterwards. Null when it did not go through.
///
/// [onFailure]: the failure is told where the action was made (a sheet that
/// would cover a message at the foot of the screen) instead of there. Closed
/// meanwhile, it is told at the foot of the screen.
Future<McpEnvelope?> runSpecAction(BuildContext context, WidgetRef ref, String pid, Future<McpEnvelope> Function(SpecRepository repo) action, {String? done, ValueChanged<String>? onFailure}) async {
  if (demoGuard(context, ref)) return null;
  final repo = ref.read(specRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context), app = ProviderScope.containerOf(context, listen: false);
  if (repo == null) {
    const unreachable = 'Desktop is unreachable. Retry when connected.';
    if (onFailure != null) {
      onFailure(context.tr(unreachable));
    } else {
      messenger.showSnackBar(const SnackBar(content: AppText(unreachable)));
    }
    return null;
  }
  McpEnvelope env;
  try {
    env = await action(repo);
  } catch (error) {
    env = McpEnvelope.failure('offline', '$error');
  }
  void tell(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), persist: false, duration: const Duration(seconds: 8)));
  String why(BuildContext context) => specRefusalText(context, env) ?? mcpFailureText(context, env);
  if (!context.mounted) {
    if (messenger.mounted) refreshSpecsWith(app.invalidate, pid);
    if (env.ok) return env;
    if (onFailure != null && messenger.mounted) tell(why(messenger.context));
    return null;
  }
  refreshSpecs(ref, pid);
  if (env.ok) {
    if (done != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    return env;
  }
  HapticFeedback.heavyImpact();
  onFailure == null ? tell(why(context)) : onFailure(why(context));
  return null;
}

/// The same for a sheet that stays until it is done: null then, and what came in the way when it is not.
Future<String?> sendSpecAction(BuildContext context, WidgetRef ref, String pid, Future<McpEnvelope> Function(SpecRepository repo) action) async {
  if (demoGuard(context, ref)) return null;
  var failure = context.tr('Update failed');
  final done = await runSpecAction(context, ref, pid, action, onFailure: (text) => failure = text);
  return done == null ? failure : null;
}

/// A refusal of Desktop the phone words itself, or that what it needed was not there (`away`: the engine, and why). Of a
/// Spec that does not say which repositories it is built in, Desktop's text names them (`no-repository: Spec #16 does not
/// say…`). Null for any other.
String? specRefusalText(BuildContext context, McpEnvelope env) {
  if (env.error['away'] case {'of': final Object of, 'why': final String why} when of != 'git') {
    if (awayReason(context, why) case final reason?) return context.trf('Nothing you did caused it. {reason}', {'reason': reason});
  }
  final text = mcpPersonText(env.errorMessage ?? env.summary), code = text.startsWith('no-repository:') ? 'no-repository' : refusalOf(env);
  // Which Specs it is about can be told from what Desktop says; which computer, only Desktop says it.
  final specs = _computers.contains(code) ? const <String>[] : [for (final m in RegExp(r'#(\d+)').allMatches(text.split(' built in')[0])) m.group(1)!];
  return _refusalWords(context, code, specs, text);
}

/// The refusals that name the computer that has it.
const _computers = {'built-elsewhere', 'delivered-elsewhere', 'mission-elsewhere'};

/// Why the build of something saved could not start: as it came, when the app has no words of its own for it.
String notStartedText(BuildContext context, NotStarted why) => _refusalWords(context, why.code, why.about, why.reason) ?? why.reason;

/// Why Desktop holds a plan: one of its Specs could not start, or what it wrote itself ([reason]).
String heldText(BuildContext context, String reason, HeldStart? start) =>
    start == null ? reasonWords(context, reason) : context.trf('#{id} could not start. {reason}', {'id': start.spec, 'reason': notStartedText(context, start.why)});

/// [about]: what the refusal names, that is the Specs it is about or the computer that has it.
String? _refusalWords(BuildContext context, String code, List<String> about, String said) => switch (code) {
  'repository_has_no_commits' => context.tr('This project’s repository has no commits yet. Make the first one, and build it again.'),
  'git_identity_missing' => context.tr('Git does not know yet who you are on the computer. Set your name and email in it (user.name and user.email), and try again.'),
  'closed-before-start' => context.tr('Specrails closed before it started.'),
  // Something moved since they looked: the row they pressed is read again, and says what.
  'not-mergeable' => context.tr('It cannot be merged as it is now. The Spec says why.'),
  // How much fits comes only in what the computer says.
  'too-long' => switch (RegExp(r'(\d+) characters').firstMatch(said)?.group(1)) {
    final most? => context.trf('It is too long: {most} characters at most', {'most': most}),
    null => null,
  },
  'no-repository' when about.isEmpty => context.tr('This project has no Git repository to build in.'),
  'no-repository' => countWords(context, about.length, '{specs} does not say which repositories it is built in. Choose them on the Spec.', '{specs} do not say which repositories they are built in. Choose them on each Spec.', {'specs': about.map((id) => '#$id').join(', ')}),
  // Of a project that is shared with the other computers of the person.
  'cloud-offline' => context.tr('The computer has no connection with the cloud, and this project needs it to start. Try again when it is back.'),
  'cloud-not-ready' => context.tr('The cloud is not up to date on the computer yet. Try again in a moment.'),
  'cloud-slow-down' => context.tr('Too much has been asked of Specrails Cloud in a short time. Try again in a moment.'),
  'foreign-pull-request' => context.tr('Its pull request does not belong to any repository of this project, so nothing was done to it.'),
  'built-elsewhere' when about.isNotEmpty => context.trf('It is being built on {computer}. You can continue it on the computer.', {'computer': about.first}),
  'delivered-elsewhere' when about.isNotEmpty => context.trf('It was delivered from {computer}, and it is merged there.', {'computer': about.first}),
  'mission-elsewhere' when about.isNotEmpty => context.trf('The mission is on {computer} now. You can continue it on the computer.', {'computer': about.first}),
  'earlier-work-elsewhere' when about.isNotEmpty => context.trf('The work of Spec #{number} is not on the computer yet. Merge its pull request and try again.', {'number': about.first}),
  'renumbered' when about.isNotEmpty => context.trf('It is now Spec #{number}: another computer had already used that number.', {'number': about.first}),
  _ => null,
};

/// A yes or no before something that cannot be quietly undone.
///
/// [lines]: what exactly it is said yes to, one under the other, when there is something to name.
Future<bool> confirmSpecAction(BuildContext context, {required String title, required String body, required String action, bool danger = false, List<String> lines = const []}) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => OnePress(
      isOver: true,
      child: AlertDialog(
        title: Text(title),
        content: lines.isEmpty
            ? Text(body)
            : SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(body),
                  for (final line in lines) Padding(padding: const EdgeInsets.only(top: 10), child: Text(line, style: Theme.of(ctx).textTheme.bodyMedium)),
                ]),
              ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const AppText('Cancel')),
          FilledButton(
            key: const ValueKey('spec-confirm'),
            style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ),
  );
  return yes == true;
}
