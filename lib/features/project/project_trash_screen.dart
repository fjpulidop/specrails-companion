import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../../data/models.dart' show refId;
import '../../data/providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/decision_flow.dart' show mcpFailureText;

/// Something in a project's trash: a mission or a spec, when it goes for good.
class TrashItem {
  final String ref;
  final String title;
  final String? purgeAt;
  const TrashItem({required this.ref, required this.title, this.purgeAt});

  static TrashItem? fromMcp(Object? raw) {
    if (raw is! Map || raw['ref'] is! String) return null;
    final ref = raw['ref'] as String;
    return TrashItem(ref: ref, title: '${raw['title'] ?? refId(ref)}', purgeAt: '${raw['purgeAt'] ?? raw['purge'] ?? ''}'.isEmpty ? null : '${raw['purgeAt'] ?? raw['purge']}');
  }
}

/// A project's recently deleted missions and specs (`specrails_missions` /
/// `specrails_specs` trash), each with Restore. Purging stays on Desktop.
/// A restored mission comes back to the list (Desktop keeps it archived
/// after a restore: the phone unarchives it too, as its Undo does).
class ProjectTrashScreen extends ConsumerStatefulWidget {
  final String projectId;
  const ProjectTrashScreen({super.key, required this.projectId});
  @override
  ConsumerState<ProjectTrashScreen> createState() => _ProjectTrashScreenState();
}

class _ProjectTrashScreenState extends ConsumerState<ProjectTrashScreen> {
  List<TrashItem>? _missions, _specs;
  String? _error;
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  List<TrashItem> _items(McpEnvelope env) => [for (final i in (env.data['items'] is List ? env.data['items'] as List : const [])) ?TrashItem.fromMcp(i)];

  Future<void> _load() async {
    final client = ref.read(mcpClientProvider);
    if (client == null) return;
    final results = await Future.wait([
      client.call('specrails_missions', {'action': 'trash', 'filter': {'project': widget.projectId}, 'limit': 100}),
      client.call('specrails_specs', {'action': 'trash', 'project': widget.projectId, 'limit': 100}),
    ]);
    if (!mounted) return;
    setState(() {
      _missions = results[0].ok ? _items(results[0]) : const [];
      _specs = results[1].ok ? _items(results[1]) : const [];
      final failed = results.where((r) => !r.ok).firstOrNull;
      _error = failed == null ? null : mcpFailureText(context, failed);
    });
  }

  Future<void> _restore(TrashItem item, {required bool mission}) async {
    final client = ref.read(mcpClientProvider);
    if (client == null || _busy.contains(item.ref)) return;
    setState(() => _busy.add(item.ref));
    var env = await client.call(mission ? 'specrails_missions' : 'specrails_specs', {'action': 'restore', 'ref': item.ref, if (!mission) 'project': widget.projectId});
    if (env.ok && mission) env = await client.call('specrails_missions', {'action': 'unarchive', 'ref': item.ref});
    if (!mounted) return;
    setState(() => _busy.remove(item.ref));
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(env.ok ? context.trf('{name} restored', {'name': item.title}) : mcpFailureText(context, env))));
    if (!env.ok) return;
    if (!mission) ref.invalidate(ticketsProvider(widget.projectId));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final missions = _missions, specs = _specs;
    final loading = missions == null || specs == null;
    final empty = !loading && missions.isEmpty && specs.isEmpty;
    return Scaffold(
      appBar: AppNavBar(floating: true, title: AppText('Trash')),
      body: loading
          ? const Center(child: CircularProgressIndicator.adaptive())
          : RefreshIndicator.adaptive(
              onRefresh: _load,
              child: ListView(
                key: const ValueKey('project-trash'),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                children: [
                  if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: TextStyle(color: c.danger))),
                  if (empty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 60),
                      child: AppText('Nothing in the trash.', textAlign: TextAlign.center, style: TextStyle(color: c.textMuted)),
                    ),
                  if (missions.isNotEmpty) ..._section(context, 'Missions', missions, mission: true),
                  if (specs.isNotEmpty) ..._section(context, 'Specs', specs, mission: false),
                  if (!empty)
                    Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: AppText('Deleting for good is done on Desktop.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.textMuted)),
                    ),
                ],
              ),
            ),
    );
  }

  String _date(BuildContext context, String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? iso : MaterialLocalizations.of(context).formatMediumDate(d.toLocal());
  }

  List<Widget> _section(BuildContext context, String title, List<TrashItem> items, {required bool mission}) {
    final c = context.colors;
    final apple = isApple(context);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
        child: Text(context.tr(title).toUpperCase(), style: TextStyle(fontSize: 11, color: c.textMuted, letterSpacing: .6, fontWeight: FontWeight.w700)),
      ),
      for (final item in items)
        Container(
          key: ValueKey('trash-${item.ref}'),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(color: c.surfaceAlt, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Icon(mission ? (apple ? CupertinoIcons.chat_bubble_2 : Icons.forum_outlined) : (apple ? CupertinoIcons.doc_text : Icons.description_outlined), size: 20, color: c.textMuted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
                if (item.purgeAt != null)
                  Text(context.trf('Deleted for good on {date}', {'date': _date(context, item.purgeAt!)}), style: TextStyle(fontSize: 12, color: c.textMuted)),
              ]),
            ),
            TextButton(
              key: ValueKey('trash-restore-${item.ref}'),
              onPressed: _busy.contains(item.ref) ? null : () => _restore(item, mission: mission),
              child: AppText('Restore'),
            ),
          ]),
        ),
    ];
  }
}
