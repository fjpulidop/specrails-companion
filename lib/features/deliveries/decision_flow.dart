import '../../widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/demo_mcp_client.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../../core/friendly_errors.dart';
import '../../data/rpc_channel.dart';

/// What to tell the person when an MCP call did not go through (interface key
/// or Desktop's own localized text).
String mcpFailureText(BuildContext context, McpEnvelope env) {
  if (env.tierDisabled) return context.tr(tierDisabledMessage);
  if (env.stale) return context.tr('This changed on Desktop. Review it again.');
  if (env.errorCode == 'offline') return friendlyError(context, 'offline').message;
  if (env.errorCode == 'demo') return context.tr(DemoMcpClient.demoNotice);
  // Its message tells the agent what to write; this tells the person what to do.
  if (env.backendCode == 'intent_incomplete') return context.tr('The Intent is incomplete. Answer the Intent before creating the spec.');
  if (env.errorCode == 'action_not_allowed_for_companion') return context.tr('Decide this on Desktop.');
  final text = mcpPersonText(env.summary.isNotEmpty ? env.summary : (env.errorMessage ?? ''));
  return friendlyError(context, text.isEmpty ? (env.errorCode ?? '') : text).message;
}

/// Desktop's text for a person: without the `specrails_tool(action): ` prefix
/// MCP clients get (the phone is the app, not a tool caller).
String mcpPersonText(String text) => text.replaceFirst(RegExp(r'^specrails_\w+\(\w+\):\s*'), '').trim();

/// Runs an offer Desktop made (decide a delivery, a card…): asks for a note
/// when the offer needs one, shows Desktop's own preview when it holds the
/// call for a yes, then resends with the confirmation. Returns the final
/// envelope (null when the person backed out).
/// [quiet]: the result shows where it happens (a chat card): no success toast.
/// [onFailure]: the failure shows where the move was made (its own line with
/// Retry) instead of a toast.
Future<McpEnvelope?> runMcpOffer(BuildContext context, WidgetRef ref, McpOffer offer, {bool quiet = false, void Function(String message, VoidCallback? retry)? onFailure}) async {
  final client = ref.read(mcpClientProvider);
  final messenger = ScaffoldMessenger.of(context);
  if (client == null) {
    messenger.showSnackBar(SnackBar(content: AppText('Desktop is unreachable. Retry when connected.')));
    return null;
  }
  var extra = <String, dynamic>{};
  if (offer.needsNote) {
    final note = await showMcpNoteSheet(context, offer);
    if (note == null || !context.mounted) return null;
    extra = {'note': note};
  }
  var env = await client.run(offer, extra: extra);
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
      onFailure(mcpFailureText(context, env), canRetry ? () => runMcpOffer(context, ref, offer, quiet: quiet, onFailure: onFailure) : null);
      return env;
    }
    // Plain words and a way forward, not a red wall: "Try again" reruns the move.
    messenger.showSnackBar(SnackBar(
      content: Text(mcpFailureText(context, env)),
      action: env.tierDisabled || env.errorCode == 'demo'
          ? null
          : SnackBarAction(label: context.tr('Try again'), onPressed: () => runMcpOffer(context, ref, offer, quiet: quiet)),
      // It goes on its own after a while, Try again or not.
      persist: false,
      duration: const Duration(seconds: 8),
    ));
  }
  return env;
}

/// The note a "request changes" decision needs.
Future<String?> showMcpNoteSheet(BuildContext context, McpOffer offer) {
  final controller = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.surface,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(offer.label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          AppText('Say what should change. The agent starts a new revision with your note.', style: TextStyle(color: ctx.colors.textMuted)),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('mcp-note'),
            controller: controller,
            autofocus: true,
            minLines: 3,
            maxLines: 8,
            maxLength: 4000,
            decoration: InputDecoration(hintText: ctx.tr('What should change?')),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder(
            valueListenable: controller,
            builder: (_, value, _) => FilledButton(
              key: const ValueKey('mcp-note-send'),
              onPressed: value.text.trim().isEmpty ? null : () => Navigator.pop(ctx, value.text.trim()),
              child: AppText('Continue'),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Desktop's preview of a held call: what it will do, what it costs, whether
/// it can be undone. Returns true on the person's yes.
/// [changed]: it changed since the person last said yes.
Future<bool?> showMcpConfirmSheet(BuildContext context, String title, McpConfirmation confirmation, {bool changed = false}) {
  return showModalBottomSheet<bool>(
    context: context,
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
              Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              if (changed) ...[
                AppText('This changed on Desktop. Review it again.', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.warning)),
                const SizedBox(height: 8),
              ],
              Text(confirmation.effect, style: const TextStyle(fontSize: 15, height: 1.4)),
              if (confirmation.forecastUsd != null) ...[
                const SizedBox(height: 10),
                Text(ctx.trf('Estimated cost: {cost}', {'cost': formatUsd(ctx, confirmation.forecastUsd!)}), style: TextStyle(color: c.textMuted)),
              ],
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
                child: AppText('Yes, go ahead'),
              ),
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: AppText('Cancel')),
            ],
          ),
        ),
      );
    },
  );
}
