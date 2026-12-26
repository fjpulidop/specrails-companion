import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../widgets/adaptive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/decision_flow.dart';
import '../project/project_shell.dart';
import 'mission_actions.dart';
import '../../widgets/swipe_back_route.dart';

const _tool = 'specrails_missions';

/// One mission in the cross-project list (`specrails_missions` list/search).
class MissionRow {
  final String id;
  final String title;
  final String? projectSlug;
  final String status;
  final bool favorite, archived;
  final String? snippet;
  const MissionRow({required this.id, required this.title, this.projectSlug, this.status = 'idle', this.favorite = false, this.archived = false, this.snippet});

  static MissionRow? fromJson(Object? raw) {
    if (raw is! Map || raw['ref'] is! String) return null;
    final ref = raw['ref'] as String;
    return MissionRow(
      id: ref.startsWith('mission:') ? ref.substring(8) : ref,
      title: raw['title'] is String && (raw['title'] as String).isNotEmpty ? raw['title'] as String : ref,
      projectSlug: raw['project'] is String ? raw['project'] as String : null,
      status: '${raw['status'] ?? 'idle'}',
      favorite: raw['favorite'] == true,
      archived: raw['archived'] == true,
      snippet: raw['snippet'] is String ? raw['snippet'] as String : null,
    );
  }
}

enum MissionFilter { all, favorites, archived }

/// Every mission on Desktop, across projects: running first, favorites and
/// archived on their own filter, full-text search. Opens a mission in its
/// project; a mission with no project stays on Desktop.
class AllMissionsScreen extends ConsumerStatefulWidget {
  const AllMissionsScreen({super.key});
  @override
  ConsumerState<AllMissionsScreen> createState() => _AllMissionsScreenState();
}

class _AllMissionsScreenState extends ConsumerState<AllMissionsScreen> {
  MissionFilter _filter = MissionFilter.all;
  final _query = TextEditingController();
  Timer? _debounce;
  List<MissionRow>? _rows;
  String? _error;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final client = ref.read(mcpClientProvider);
    if (client == null) return;
    final epoch = ++_epoch;
    final query = _query.text.trim();
    final env = query.isNotEmpty
        ? await client.call(_tool, {'action': 'search', 'query': query, 'limit': 30})
        : await client.call(_tool, {
            'action': 'list',
            'limit': 100,
            if (_filter == MissionFilter.favorites) 'filter': {'favorite': true, 'archived': 'all'},
            if (_filter == MissionFilter.archived) 'filter': {'archived': true},
          });
    if (!mounted || epoch != _epoch) return;
    setState(() {
      if (env.ok) {
        final items = env.data['items'] is List ? env.data['items'] as List : const [];
        _rows = [for (final i in items) ?MissionRow.fromJson(i)];
        _error = null;
      } else {
        _error = mcpFailureText(context, env);
      }
    });
  }

  Future<void> _open(MissionRow row) async {
    final projects = await ref.read(projectsProvider.future).catchError((_) => <Project>[]);
    var slug = row.projectSlug;
    if (slug == null) {
      // A search hit names no project: read it from the mission.
      final env = await ref.read(mcpClientProvider)?.call(_tool, {'action': 'get', 'ref': 'mission:${row.id}'});
      slug = env?.data['project'] is String ? env!.data['project'] as String : null;
    }
    final project = projects.where((p) => p.slug == slug || p.id == slug).firstOrNull;
    if (!mounted) return;
    if (project == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText('This mission has no project: open it on Desktop.')));
      return;
    }
    ref.read(activeProjectProvider.notifier).set(project.id);
    await Navigator.of(context).push(AppPageRoute(
      builder: (_) => ProjectShell(projectId: project.id, projectName: project.name, initialMissionId: row.id),
    ));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(missionsMovedProvider, (_, _) => _load());
    final c = context.colors;
    final rows = _rows;
    final projectNames = {
      for (final p in ref.watch(projectsProvider).asData?.value ?? const <Project>[]) ...{p.id: p.name, if (p.slug != null) p.slug!: p.name},
    };
    Widget list;
    if (_error != null && rows == null) {
      list = Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)));
    } else if (rows == null) {
      list = const Center(child: CircularProgressIndicator());
    } else if (rows.isEmpty) {
      list = ListView(children: [
        const SizedBox(height: 80),
        Icon(Icons.forum_outlined, size: 44, color: c.textMuted),
        const SizedBox(height: 10),
        AppText(_query.text.trim().isNotEmpty ? 'No mission matches.' : 'No missions here.', textAlign: TextAlign.center, style: TextStyle(color: c.textMuted)),
      ]);
    } else {
      list = ListView.builder(
        padding: const EdgeInsets.only(top: 6, bottom: 24),
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final row = rows[i];
          final running = row.status == 'running';
          return ListTile(
            key: ValueKey('all-missions-${row.id}'),
            leading: Icon(running ? Icons.motion_photos_on : (row.favorite ? Icons.star : Icons.chat_bubble_outline), color: running ? c.info : (row.favorite ? c.warning : c.textMuted)),
            title: Text(row.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                // The project's name, as the menu shows it (not its slug).
                if (row.projectSlug != null) projectNames[row.projectSlug] ?? row.projectSlug!,
                if (running) context.tr('Working'),
                if (row.archived) context.tr('Archived'),
                if (row.snippet != null) row.snippet!,
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => _open(row),
            onLongPress: () async {
              final result = await showMissionActions(context, ref, missionId: row.id, title: row.title, onUndone: () { if (mounted) _load(); });
              if (result != null) _load();
            },
          );
        },
      );
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        // A pill, as the menu's Search.
        child: TextField(
          key: const ValueKey('all-missions-search'),
          controller: _query,
          textInputAction: TextInputAction.search,
          style: TextStyle(fontSize: 17, color: c.textPrimary),
          decoration: InputDecoration(
            prefixIcon: Icon(isApple(context) ? CupertinoIcons.search : Icons.search, size: 19, color: c.textMuted),
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    key: const ValueKey('all-missions-search-clear'),
                    tooltip: context.tr('Clear'),
                    icon: Icon(isApple(context) ? CupertinoIcons.xmark_circle_fill : Icons.cancel, size: 19, color: c.textMuted),
                    onPressed: () {
                      _query.clear();
                      setState(() {});
                      _load();
                    },
                  ),
            hintText: context.tr('Search missions'),
            hintStyle: TextStyle(color: c.textMuted, fontSize: 17),
            filled: true,
            fillColor: c.surfaceAlt,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide(color: c.border, width: .5)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide(color: c.border, width: .5)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide(color: c.border, width: .5)),
          ),
          onChanged: (_) {
            setState(() {});
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 350), _load);
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: AppSegmented<MissionFilter>(
          key: const ValueKey('missions-filter'),
          segments: {
            MissionFilter.all: context.tr('All|missions'),
            MissionFilter.favorites: context.tr('Favorites'),
            MissionFilter.archived: context.tr('Archived'),
          },
          value: _filter,
          onChanged: (v) {
            setState(() => _filter = v);
            _load();
          },
        ),
      ),
      // Rows scrolling under the filter fade out instead of being cut at its edge.
      Expanded(
        child: ShaderMask(
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0xFF000000)],
            stops: [0, 1],
          ).createShader(Rect.fromLTWH(0, 0, rect.width, 14)),
          blendMode: BlendMode.dstIn,
          child: RefreshIndicator.adaptive(onRefresh: _load, child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: list))),
        ),
      ),
    ]);
  }
}
