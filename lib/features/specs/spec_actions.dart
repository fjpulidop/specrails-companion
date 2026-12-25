import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/intent_card.dart' show refusalOf;
import '../../data/mcp_client.dart';
import '../../data/spec_models.dart' show NotStarted;
import '../../data/spec_providers.dart';
import '../../data/spec_repository.dart';
import '../../widgets/common.dart';
import '../../widgets/decision_flow.dart' show mcpFailureText, mcpPersonText;
import 'spec_ui.dart' show OnePress;
import 'spec_words.dart' show countWords;

/// Runs something the person does to a Spec of [pid] and tells how it went:
/// a refusal with Desktop's own reason, a failure in plain words, and on
/// success [done] when there is something to say. Whatever shows the Spec
/// reads it again afterwards. Null when it did not go through.
///
/// [onFailure]: the failure is told where the action was made (a sheet that
/// would cover a message at the foot of the screen) instead of there.
Future<McpEnvelope?> runSpecAction(BuildContext context, WidgetRef ref, String pid, Future<McpEnvelope> Function(SpecRepository repo) action, {String? done, ValueChanged<String>? onFailure}) async {
  if (demoGuard(context, ref)) return null;
  final repo = ref.read(specRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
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
  if (!context.mounted) return env.ok ? env : null;
  refreshSpecs(ref, pid);
  if (env.ok) {
    if (done != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    return env;
  }
  HapticFeedback.heavyImpact();
  final text = specRefusalText(context, env) ?? mcpFailureText(context, env);
  if (onFailure != null) {
    onFailure(text);
    return null;
  }
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(content: Text(text), persist: false, duration: const Duration(seconds: 8)));
  return null;
}

/// The same for a sheet that stays until it is done: null then, and what came in the way when it is not.
Future<String?> sendSpecAction(BuildContext context, WidgetRef ref, String pid, Future<McpEnvelope> Function(SpecRepository repo) action) async {
  if (demoGuard(context, ref)) return null;
  var failure = context.tr('Update failed');
  final done = await runSpecAction(context, ref, pid, action, onFailure: (text) => failure = text);
  return done == null ? failure : null;
}

/// A refusal of Desktop the phone words itself. Of a Spec that does not say which repositories it is
/// built in, Desktop's text names them (`no-repository: Spec #16 does not say…`). Null for any other.
String? specRefusalText(BuildContext context, McpEnvelope env) {
  final text = mcpPersonText(env.errorMessage ?? env.summary);
  final specs = [for (final m in RegExp(r'#(\d+)').allMatches(text.split(' built in')[0])) m.group(1)!];
  return _refusalWords(context, text.startsWith('no-repository:') ? 'no-repository' : refusalOf(env), specs, text);
}

/// Why the build of something saved could not start: as it came, when the app has no words of its own for it.
String notStartedText(BuildContext context, NotStarted why) => _refusalWords(context, why.code, why.specs, why.reason) ?? why.reason;

String? _refusalWords(BuildContext context, String code, List<String> specs, String said) => switch (code) {
  'repository_has_no_commits' => context.tr('This project’s repository has no commits yet. Make the first one, and build it again.'),
  'closed-before-start' => context.tr('Specrails closed before it started.'),
  // How much fits comes only in what the computer says.
  'too-long' => switch (RegExp(r'(\d+) characters').firstMatch(said)?.group(1)) {
    final most? => context.trf('It is too long: {most} characters at most', {'most': most}),
    null => null,
  },
  'no-repository' when specs.isEmpty => context.tr('This project has no Git repository to build in.'),
  'no-repository' => countWords(context, specs.length, '{specs} does not say which repositories it is built in. Choose them on the Spec.', '{specs} do not say which repositories they are built in. Choose them on each Spec.', {'specs': specs.map((id) => '#$id').join(', ')}),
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
