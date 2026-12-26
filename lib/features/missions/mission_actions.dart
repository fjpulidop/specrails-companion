import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/inbox_models.dart' show openedSpecId;
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../../widgets/decision_flow.dart';
import 'mission_content.dart' show AskPhase, MissionMarkdown, SelectableBubble;

const _tool = 'specrails_missions';

/// Missions that just left the lists (archived or moved to the trash), by
/// id: screens holding them (the navigation history) let them go.
final missionsGone = StreamController<String>.broadcast();

/// What happened to a mission from its actions sheet (the caller refreshes or leaves it).
enum MissionActionResult { renamed, favorited, archived, unarchived, trashed, offerRan }

/// Rename, favorite, archive or move a mission to the trash, through Desktop's
/// MCP surface (the same marks every Desktop window and MCP client sees).
/// A trashed mission gets an Undo that restores it.
/// [menuOffers]: the mission's destructive moves, kept out of
/// the quick row above the composer and listed here, in red, as iOS does.
/// [onUndone]: an Undo (from archive or trash) brought the mission back; the
/// caller reloads its list.
/// [onOpenSpec]: an offer that reads a Spec of the mission ("Open its Spec") opens it there.
Future<MissionActionResult?> showMissionActions(BuildContext context, WidgetRef ref, {required String missionId, String? title, VoidCallback? onOpenBeside, VoidCallback? onBranch, List<McpOffer> menuOffers = const [], VoidCallback? onUndone, ValueChanged<int>? onOpenSpec}) async {
  final result = await _missionActions(context, ref, missionId: missionId, title: title, onOpenBeside: onOpenBeside, onBranch: onBranch, menuOffers: menuOffers, onUndone: onUndone, onOpenSpec: onOpenSpec);
  if (result == MissionActionResult.archived || result == MissionActionResult.trashed) missionsGone.add(missionId);
  return result;
}

Future<MissionActionResult?> _missionActions(BuildContext context, WidgetRef ref, {required String missionId, String? title, VoidCallback? onOpenBeside, VoidCallback? onBranch, List<McpOffer> menuOffers = const [], VoidCallback? onUndone, ValueChanged<int>? onOpenSpec}) async {
  final client = ref.read(mcpClientProvider);
  final caps = await ref.read(mobileCapabilitiesProvider.future).catchError((_) => null);
  if (client == null || caps == null) return null;
  final missionRef = 'mission:$missionId';
  final env = await client.call(_tool, {'action': 'get', 'ref': missionRef});
  if (!context.mounted) return null;
  final favorite = env.data['favorite'] == true;
  final archived = env.data['archived'] == true;
  // Nothing this device may do here (the demo, a read-only tier): no sheet
  // holding only a title.
  final branch = onBranch != null && caps.canMcp(_tool, 'branch');
  final any = onOpenBeside != null || branch || menuOffers.isNotEmpty || caps.canMcp(_tool, 'update') || caps.canMcp(_tool, archived ? 'unarchive' : 'archive') || caps.canMcp(_tool, 'delete');
  if (!any) return null;
  final picked = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: context.colors.surface,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        if (title != null)
          Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 8), child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
        if (onOpenBeside != null)
          ListTile(
            key: const ValueKey('mission-action-beside'),
            leading: const Icon(Icons.vertical_split_outlined),
            title: AppText('Open beside'),
            onTap: () => Navigator.pop(ctx, 'beside'),
          ),
        if (branch)
          ListTile(
            key: const ValueKey('mission-action-branch'),
            leading: const Icon(Icons.call_split),
            title: AppText('Branch into a new mission'),
            onTap: () => Navigator.pop(ctx, 'branch'),
          ),
        if (caps.canMcp(_tool, 'update')) ...[
          ListTile(key: const ValueKey('mission-action-rename'), leading: const Icon(Icons.drive_file_rename_outline), title: AppText('Rename'), onTap: () => Navigator.pop(ctx, 'rename')),
          ListTile(
            key: const ValueKey('mission-action-favorite'),
            leading: Icon(favorite ? Icons.star : Icons.star_border),
            title: AppText(favorite ? 'Remove from favorites' : 'Add to favorites'),
            onTap: () => Navigator.pop(ctx, 'favorite'),
          ),
        ],
        if (!archived && caps.canMcp(_tool, 'archive'))
          ListTile(key: const ValueKey('mission-action-archive'), leading: const Icon(Icons.archive_outlined), title: AppText('Archive'), onTap: () => Navigator.pop(ctx, 'archive')),
        if (archived && caps.canMcp(_tool, 'unarchive'))
          ListTile(key: const ValueKey('mission-action-unarchive'), leading: const Icon(Icons.unarchive_outlined), title: AppText('Unarchive'), onTap: () => Navigator.pop(ctx, 'unarchive')),
        for (final offer in menuOffers)
          ListTile(
            key: ValueKey('mission-action-offer-${offer.id}'),
            leading: Icon(Icons.delete_sweep_outlined, color: ctx.colors.danger),
            title: Text(offer.label, style: TextStyle(color: ctx.colors.danger)),
            onTap: () => Navigator.pop(ctx, 'offer:${offer.id}'),
          ),
        if (caps.canMcp(_tool, 'delete'))
          ListTile(
            key: const ValueKey('mission-action-trash'),
            leading: Icon(Icons.delete_outline, color: ctx.colors.danger),
            title: AppText('Move to trash', style: TextStyle(color: ctx.colors.danger)),
            onTap: () => Navigator.pop(ctx, 'trash'),
          ),
      ]),
    ),
  );
  if (picked == null || !context.mounted) return null;
  final messenger = ScaffoldMessenger.of(context);
  Future<bool> run(Map<String, dynamic> args, {String? done, SnackBarAction? action}) async {
    final result = await client.call(_tool, {'ref': missionRef, ...args});
    if (!context.mounted) return result.ok;
    // The newest outcome replaces the previous one (its Undo must be reachable now).
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(result.ok ? (done ?? result.summary) : mcpFailureText(context, result)),
      action: result.ok ? action : null,
      // An Undo stays a few seconds, then goes (as any toast).
      persist: false,
      duration: const Duration(seconds: 6),
    ));
    return result.ok;
  }

  if (picked.startsWith('offer:')) {
    final offer = menuOffers.where((o) => 'offer:${o.id}' == picked).firstOrNull;
    if (offer == null) return null;
    final spec = openedSpecId(offer);
    if (spec != null && onOpenSpec != null) {
      onOpenSpec(spec);
      return null;
    }
    // Desktop asks for its own confirmation; the history line tells the outcome.
    final env = await runMcpOffer(context, ref, offer, quiet: true);
    return env?.ok == true ? MissionActionResult.offerRan : null;
  }
  switch (picked) {
    case 'beside':
      onOpenBeside?.call();
      return null;
    case 'branch':
      onBranch?.call();
      return null;
    case 'rename':
      final name = await _askName(context, title ?? '');
      if (name == null || !context.mounted) return null;
      // An empty name goes back to the automatic title, as on Desktop.
      return await run({'action': 'update', 'title': name.isEmpty ? null : name}, done: context.tr('Mission renamed')) ? MissionActionResult.renamed : null;
    case 'favorite':
      return await run({'action': 'update', 'options': {'favorite': !favorite}}, done: context.tr(favorite ? 'Removed from favorites' : 'Added to favorites')) ? MissionActionResult.favorited : null;
    case 'archive':
      return await run({'action': 'archive'}, done: context.tr('Mission archived'), action: SnackBarAction(label: context.tr('Undo'), onPressed: () async {
        if ((await client.call(_tool, {'action': 'unarchive', 'ref': missionRef})).ok) onUndone?.call();
      })) ? MissionActionResult.archived : null;
    case 'unarchive':
      return await run({'action': 'unarchive'}, done: context.tr('Mission restored')) ? MissionActionResult.unarchived : null;
    case 'trash':
      // Desktop archives a mission before it goes to the trash, and a restore
      // leaves it archived: Undo puts it back where it was, in the list.
      return await run({'action': 'delete'}, done: context.tr('Mission moved to the trash'), action: SnackBarAction(label: context.tr('Undo'), onPressed: () async {
        if (!(await client.call(_tool, {'action': 'restore', 'ref': missionRef})).ok) return;
        if (!archived) await client.call(_tool, {'action': 'unarchive', 'ref': missionRef});
        onUndone?.call();
      })) ? MissionActionResult.trashed : null;
  }
  return null;
}

/// "Ask aside": a question about the mission — or about a passage of it,
/// [quote], selected in a message — answered by its agent without adding it
/// to the mission. The answer opens in a sheet.
///
/// [phase], when given, follows it: asking once the question goes out,
/// answered while the answer is open (the caller resets it when this ends).
Future<void> askAside(BuildContext context, WidgetRef ref, {required String missionId, String? quote, ValueNotifier<AskPhase>? phase}) async {
  final client = ref.read(mcpClientProvider);
  final messenger = ScaffoldMessenger.of(context);
  if (client == null) return;
  final question = await _askQuestion(context, quote: quote);
  if (question == null || question.isEmpty || !context.mounted) return;
  // The passage goes with the question, quoted, so the agent knows what "this" is.
  final message = quote == null ? question : '${quote.split('\n').map((l) => '> $l').join('\n')}\n\n$question';
  phase?.value = AskPhase.asking;
  final answer = await client.call(_tool, {'action': 'ask', 'ref': 'mission:$missionId', 'message': message});
  if (!context.mounted) return;
  if (!answer.ok) {
    messenger.showSnackBar(SnackBar(content: Text(mcpFailureText(context, answer))));
    return;
  }
  phase?.value = AskPhase.answered;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.colors.surface,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .75),
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), shrinkWrap: true, children: [
          if (quote != null) _Quote(text: quote),
          Text(question, style: TextStyle(color: ctx.colors.textMuted)),
          const SizedBox(height: 12),
          // Written as what the agent says in the mission: a picture it names is not asked for by itself here either.
          SelectableBubble(key: const ValueKey('mission-ask-answer'), child: MissionMarkdown(text: '${answer.data['answer'] ?? ''}')),
        ]),
      ),
    ),
  );
}

/// The selected passage a question is about: a quote bar, a few lines at most.
class _Quote extends StatelessWidget {
  final String text;
  const _Quote({required this.text});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.only(left: 10),
    decoration: BoxDecoration(border: Border(left: BorderSide(color: context.colors.textMuted.withValues(alpha: .5), width: 3))),
    child: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: context.colors.textMuted, height: 1.3)),
  );
}

Future<String?> _askQuestion(BuildContext context, {String? quote}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: AppText('Ask aside'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (quote != null) _Quote(text: quote),
          TextField(
            key: const ValueKey('mission-ask-field'),
            controller: controller,
            autofocus: true,
            minLines: 2,
            maxLines: 6,
            decoration: InputDecoration(hintText: ctx.tr(quote == null ? 'What do you want to know?' : 'What do you want to know about this?')),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: AppText('Cancel')),
        FilledButton(key: const ValueKey('mission-ask-send'), onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: AppText('Ask')),
      ],
    ),
  );
}

Future<String?> _askName(BuildContext context, String current) {
  final controller = TextEditingController(text: current)..selection = TextSelection(baseOffset: 0, extentOffset: current.length);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: AppText('Rename mission'),
      content: TextField(
        key: const ValueKey('mission-rename-field'),
        controller: controller,
        autofocus: true,
        maxLength: 120,
        decoration: InputDecoration(hintText: ctx.tr('Leave empty for the automatic title')),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: AppText('Cancel')),
        FilledButton(key: const ValueKey('mission-rename-save'), onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: AppText('Save')),
      ],
    ),
  );
}
