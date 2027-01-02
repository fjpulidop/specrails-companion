import 'common.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/localization.dart';
import '../core/theme.dart';
import '../data/demo_mcp_client.dart';
import '../data/mcp_client.dart';
import '../data/mission_providers.dart';
import '../core/friendly_errors.dart';
import '../data/rpc_channel.dart';

/// What to tell the person when an MCP call did not go through (interface key
/// or Desktop's own localized text).
String mcpFailureText(BuildContext context, McpEnvelope env) {
  if (env.tierDisabled) return context.tr(tierDisabledMessage);
  if (env.stale) return context.tr('This changed on Desktop. Review it again.');
  if (env.errorCode == 'offline') return friendlyError(context, 'offline').message;
  if (env.errorCode == 'demo') return context.tr(DemoMcpClient.demoNotice);
  if (env.errorCode == 'action_not_allowed_for_companion') return context.tr('Decide this on Desktop.');
  // A spend limit is used up: Desktop's sentence, and what the person can do about it.
  if (env.errorCode == 'budget_exceeded') {
    final budget = env.error['budget'] is Map ? env.error['budget'] as Map : const {};
    return [mcpPersonText(env.errorMessage ?? env.summary), if (budget['action'] is String) budget['action'] as String].where((t) => t.trim().isNotEmpty).join(' ');
  }
  // The summary of what fails is its message, cut to one line.
  final text = mcpPersonText(env.errorMessage?.trim().isNotEmpty ?? false ? env.errorMessage! : env.summary);
  return friendlyError(context, text.isEmpty ? (env.errorCode ?? '') : text).message;
}

/// Desktop's text for a person: without the `specrails_tool(action): ` prefix
/// MCP clients get (the phone is the app, not a tool caller).
String mcpPersonText(String text) => text.replaceFirst(RegExp(r'^specrails_\w+\(\w+\):\s*'), '').trim();

/// Runs an offer Desktop made (a Spec's move, a card, an inbox item…): shows
/// Desktop's own preview when it holds the call for a yes, then resends with
/// the confirmation. Returns the final envelope (null when the person backed out).
/// [quiet]: the result shows where it happens (a chat card): no success toast.
/// [onFailure]: the failure shows where the move was made (its own line with
/// Retry) instead of a toast.
/// [sure]: what it does was in front of them when they pressed it, so they are asked only if it changed since.
Future<McpEnvelope?> runMcpOffer(BuildContext context, WidgetRef ref, McpOffer offer, {bool quiet = false, bool sure = false, void Function(String message, VoidCallback? retry)? onFailure}) async {
  final client = ref.read(mcpClientProvider);
  final messenger = ScaffoldMessenger.of(context);
  if (client == null) {
    messenger.showSnackBar(SnackBar(content: AppText('Desktop is unreachable. Retry when connected.')));
    return null;
  }
  var env = await client.run(offer);
  if (sure && env.needsConfirmation) env = await client.confirm(env.confirmation!);
  // Asked again when what was confirmed changed on Desktop meanwhile: the
  // sheet then shows what it would do now.
  for (var asked = 0; env.needsConfirmation && asked < 3; asked++) {
    if (!context.mounted) return null;
    final yes = await showMcpConfirmSheet(context, offer.label, env.confirmation!, changed: env.stale);
    if (yes != true || !context.mounted) return null;
    HapticFeedback.mediumImpact();
    env = await client.confirm(env.confirmation!);
  }
  if (!context.mounted) return env;
  if (env.ok) {
    if (!quiet) messenger.showSnackBar(SnackBar(content: Text(env.summary.isEmpty ? context.tr('Done') : env.summary)));
  } else {
    HapticFeedback.heavyImpact();
    final canRetry = !(env.tierDisabled || env.errorCode == 'demo');
    if (onFailure != null) {
      onFailure(mcpFailureText(context, env), canRetry ? () => runMcpOffer(context, ref, offer, quiet: quiet, sure: sure, onFailure: onFailure) : null);
      return env;
    }
    // Plain words and a way forward, not a red wall: "Try again" reruns the move.
    messenger.showSnackBar(SnackBar(
      content: Text(mcpFailureText(context, env)),
      action: env.tierDisabled || env.errorCode == 'demo'
          ? null
          : SnackBarAction(label: context.tr('Try again'), onPressed: () => runMcpOffer(context, ref, offer, quiet: quiet, sure: sure)),
      // It goes on its own after a while, Try again or not.
      persist: false,
      duration: const Duration(seconds: 8),
    ));
  }
  return env;
}

/// Desktop's preview of a held call: what it will do, what it costs, whether
/// it can be undone. Returns true on the person's yes.
/// [changed]: it changed since the person last said yes.
///
/// [says] and [yes]: what it does and the button that does it, where this app has its own words for them.
/// [also]: what else they should know before it. What does not fit goes by above the buttons, and above that it cannot be undone.
Future<bool?> showMcpConfirmSheet(BuildContext context, String title, McpConfirmation confirmation, {bool changed = false, String? says, String? yes, Widget? also}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.colors.surface,
    builder: (ctx) {
      final c = ctx.colors;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            key: const ValueKey('mcp-confirm-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: GoesBy(
                  color: c.surface,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      if (changed) ...[
                        AppText('This changed on Desktop. Review it again.', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.warning)),
                        const SizedBox(height: 8),
                      ],
                      Text(says ?? confirmation.effect, style: const TextStyle(fontSize: 15, height: 1.4)),
                      if (also != null) ...[const SizedBox(height: 10), also],
                      if (confirmation.forecastUsd != null) ...[
                        const SizedBox(height: 10),
                        Text(ctx.trf('Estimated cost: {cost}', {'cost': formatUsd(ctx, confirmation.forecastUsd!)}), style: TextStyle(color: c.textMuted)),
                      ],
                    ],
                  ),
                ),
              ),
              if (confirmation.irreversible) ...[
                const SizedBox(height: 12),
                Row(children: [
                  Icon(Icons.warning_amber_rounded, size: 18, color: c.warning),
                  const SizedBox(width: 8),
                  Expanded(child: AppText('This cannot be undone.', style: TextStyle(color: c.warning, fontWeight: FontWeight.w600))),
                ]),
              ],
              const SizedBox(height: 18),
              FilledButton(
                key: const ValueKey('mcp-confirm-yes'),
                style: confirmation.irreversible ? FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: c.onDanger) : null,
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(yes ?? ctx.tr('Yes, go ahead')),
              ),
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: AppText('Cancel')),
            ],
          ),
        ),
      );
    },
  );
}
