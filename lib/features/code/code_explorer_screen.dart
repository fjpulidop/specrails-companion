import 'dart:async';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/mcp_client.dart';
import '../../data/providers.dart';
import '../../widgets/swipe_back_route.dart';
import '../../widgets/adaptive.dart';

/// A `/v1` read the explorer still makes (capabilities, the repositories).
Future<Map<String, dynamic>> codeRequest(WidgetRef ref, String path) async {
  final session = ref.read(connectionManagerProvider);
  if (session == null || !session.isOnline) throw const CodeFailure('Desktop is offline');
  final response = await session.rpc.request(
    'GET',
    path,
    timeout: const Duration(seconds: 30),
  );
  if (!response.ok) throw CodeFailure(codeFailureText(response.status));
  return response.map;
}

/// A Code explorer read through Desktop's MCP (`specrails_integrations`
/// code_tree / code_find / code_read). Never from the offline cache: the
/// explorer reads the files as they are now.
Future<McpEnvelope> codeCall(WidgetRef ref, Map<String, dynamic> args, {String tool = 'specrails_integrations'}) async {
  final session = ref.read(connectionManagerProvider);
  if (session == null || !session.isOnline) throw const CodeFailure('Desktop is offline');
  final env = await McpClient(session.rpc, language: () => ref.read(languageProvider)).call(tool, args);
  if (!env.ok) {
    // Desktop's own route answered (a denied, changed or binary file): its status says which.
    final status = env.httpStatus ??
        switch (env.errorCode) {
          'unauthorized' => 403,
          'not_found' || 'action_not_allowed_for_companion' => 404,
          'conflict' || 'stale' => 409,
          _ => 0,
        };
    throw CodeFailure(codeFailureText(status), status);
  }
  return env;
}

String codeFailureText(int status) => switch (status) {
      403 => 'This file is not accessible',
      404 => 'Code explorer is unavailable on this Desktop',
      409 => 'The file changed. Reload to continue.',
      413 || 415 => 'This file cannot be displayed as text',
      _ => 'Could not load code',
    };

/// A tree or search row in the shape the explorer lists (repository-relative path, file or dir).
Map<String, dynamic>? codeEntry(Object? raw) {
  if (raw is! Map) return null;
  final path = raw['path'];
  if (path is! String || path.isEmpty || path.startsWith('/') || path.split('/').any((p) => p.isEmpty || p == '..' || p == '.')) return null;
  return {'relativePath': path, 'kind': raw['kind'] == 'dir' ? 'dir' : 'file'};
}

class CodeFailure implements Exception {
  final String message;

  /// Desktop's answer (409: what was being read changed, or its listing expired).
  final int status;
  const CodeFailure(this.message, [this.status = 0]);
}

/// What one folder holds, as far as it has been read.
class _Folder {
  final entries = <Map<String, dynamic>>[];
  String? cursor, error;

  /// Read from its start at least once.
  bool read = false;
  bool busy = false;
  bool get more => cursor != null;
}

class CodeExplorerScreen extends ConsumerStatefulWidget {
  final String projectId;
  const CodeExplorerScreen({super.key, required this.projectId});
  @override
  ConsumerState<CodeExplorerScreen> createState() => _CodeExplorerScreenState();
}

/// A project's files, folder by folder: each is read when it is opened and
/// goes on reading as it is scrolled, so what shows is always whole from its
/// top. Folders already read show at once when gone back to.
class _CodeExplorerScreenState extends ConsumerState<CodeExplorerScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _repositories = [];
  String? _repository, _error;
  String _folder = '', _query = '';
  bool _starting = true;
  Timer? _typing;

  /// The folders read, by path ('' the root); cleared with the repository.
  Map<String, _Folder> _folders = {};

  /// What the search found, read as a folder of its own.
  _Folder _found = _Folder();
  bool _foundMore = false;
  bool get _demo => ref.read(demoModeProvider);

  /// Rows per read (Desktop's own page).
  static const _page = 100;

  /// How many pages of the whole tree an older Desktop is read for.
  static const _legacyPages = 60;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      if (_demo) {
        _repositories = [
          {'id': 'demo', 'name': 'acme-storefront'},
        ];
      } else {
        final capabilities = await codeRequest(ref, '/v1/capabilities');
        if ((capabilities['features'] as Map?)?['codeExplorer'] != true) {
          throw const CodeFailure(
            'Code explorer is unavailable on this Desktop',
          );
        }
        if (!mounted) return;
        final env = await codeCall(ref, {'action': 'repositories', 'project': widget.projectId}, tool: 'specrails_projects');
        _repositories = [
          for (final r in (env.data['items'] is List ? env.data['items'] as List : const []))
            if (r is Map && r['id'] != null) {'id': '${r['id']}', 'name': '${r['name'] ?? r['id']}', 'isPrimary': r['primary'] == true},
        ];
      }
      if (!mounted) return;
      setState(() => _starting = false);
      if (_repositories.isEmpty) return;
      _repository = _repositories.first['id'].toString();
      await _read('');
    } on CodeFailure catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _starting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not load code';
          _starting = false;
        });
      }
    }
  }

  /// Reads [path] from its start, or goes on where it was left.
  Future<void> _read(String path, {bool again = false}) async {
    final folders = _folders;
    var folder = folders[path] ??= _Folder();
    if (folder.busy || (!again && folder.read && !folder.more && folder.error == null)) return;
    if (again) folder = folders[path] = _Folder();
    setState(() {
      folder.busy = true;
      folder.error = null;
    });
    try {
      if (_demo) {
        _take(folders, _demoFiles);
      } else {
        final cursor = folder.cursor;
        final env = await codeCall(ref, _treeCall(path, cursor));
        if (!mounted || !identical(folders, _folders)) return;
        final items = [for (final e in (env.data['items'] is List ? env.data['items'] as List : const [])) ?codeEntry(e)];
        if (env.data['dir'] is String) {
          folder.entries.addAll(items);
          folder.cursor = env.cursor;
        } else {
          // An older Desktop lists the whole tree as one: read all of it, and
          // lay every folder out from that.
          await _readWhole(folders, items, env.cursor);
          if (!mounted || !identical(folders, _folders)) return;
          folder = folders[path] ??= _Folder();
        }
      }
      folder.read = true;
    } on CodeFailure catch (e) {
      // Desktop forgets a listing after a couple of minutes: start it over.
      if (e.status == 409 && folder.cursor != null) {
        folder.busy = false;
        if (mounted && identical(folders, _folders)) return _read(path, again: true);
      }
      folder.error = e.message;
    } catch (_) {
      folder.error = 'Could not load code';
    } finally {
      folder.busy = false;
      if (mounted) setState(() {});
    }
  }

  Map<String, dynamic> _treeCall(String path, String? cursor) => {
    'action': 'code_tree',
    'project': widget.projectId,
    'repository': _repository,
    'options': {'filter': 'all', 'dir': path.isEmpty ? '.' : path},
    'limit': _page,
    'cursor': ?cursor,
  };

  Future<void> _readWhole(Map<String, _Folder> folders, List<Map<String, dynamic>> first, String? next) async {
    final all = [...first];
    var cursor = next;
    for (var page = 1; cursor != null && page < _legacyPages; page++) {
      final env = await codeCall(ref, _treeCall('', cursor));
      if (!mounted || !identical(folders, _folders)) return;
      all.addAll([for (final e in (env.data['items'] is List ? env.data['items'] as List : const [])) ?codeEntry(e)]);
      cursor = env.cursor;
    }
    _take(folders, all);
  }

  /// Lays [all] (a whole tree, paths from the root) out as folders.
  void _take(Map<String, _Folder> folders, List<Map<String, dynamic>> all) {
    final children = <String, Map<String, Map<String, dynamic>>>{'': {}};
    for (final entry in all) {
      final parts = (entry['relativePath'] as String).split('/');
      for (var i = 0; i < parts.length; i++) {
        final parent = parts.take(i).join('/'), child = parts.take(i + 1).join('/');
        final leaf = i == parts.length - 1;
        final kind = leaf ? entry['kind'] : 'dir';
        final siblings = children[parent] ??= {};
        if (kind == 'dir' || !siblings.containsKey(child)) siblings[child] = {'relativePath': child, 'kind': kind};
        if (kind == 'dir') children[child] ??= {};
      }
    }
    for (final MapEntry(:key, :value) in children.entries) {
      final rows = value.values.toList()
        ..sort((a, b) {
          final kinds = (a['kind'] == 'dir' ? 0 : 1).compareTo(b['kind'] == 'dir' ? 0 : 1);
          return kinds != 0 ? kinds : (a['relativePath'] as String).toLowerCase().compareTo((b['relativePath'] as String).toLowerCase());
        });
      folders[key] = (_Folder()
        ..entries.addAll(rows)
        ..read = true);
    }
  }

  static final _demoFiles = [
    {'relativePath': 'lib/main.dart', 'kind': 'file'},
    {'relativePath': 'lib/widgets/product.dart', 'kind': 'file'},
    {'relativePath': 'README.md', 'kind': 'file'},
  ];

  // ── Search ────────────────────────────────────────────────────────────────

  /// Searches as the person types, a moment after they pause.
  void _typed(String text) {
    _typing?.cancel();
    if (text.trim().isEmpty) {
      if (_query.isNotEmpty) setState(() => _query = '');
      return;
    }
    _typing = Timer(const Duration(milliseconds: 350), _find);
    setState(() {});
  }

  Future<void> _find() async {
    _typing?.cancel();
    final query = _search.text.trim();
    if (query.isEmpty || _repository == null) return;
    final found = _Folder()..busy = true;
    setState(() {
      _query = query;
      _found = found;
      _foundMore = false;
    });
    try {
      if (_demo) {
        found.entries.addAll(_demoFiles.where((e) => e['relativePath']!.toLowerCase().contains(query.toLowerCase())));
      } else {
        final env = await codeCall(ref, {'action': 'code_find', 'project': widget.projectId, 'repository': _repository, 'query': query, 'limit': 50});
        if (!identical(found, _found)) return;
        found.entries.addAll([for (final e in (env.data['items'] is List ? env.data['items'] as List : const [])) ?codeEntry(e)]);
        _foundMore = env.data['truncated'] == true;
      }
    } on CodeFailure catch (e) {
      found.error = e.message;
    } catch (_) {
      found.error = 'Could not load code';
    } finally {
      found.busy = false;
      found.read = true;
      if (mounted) setState(() {});
    }
  }

  void _clearSearch() {
    _typing?.cancel();
    _search.clear();
    setState(() => _query = '');
  }

  // ── Moving about ──────────────────────────────────────────────────────────

  void _open(String path) {
    setState(() => _folder = path);
    _read(path);
  }

  void _up() => _open(_folder.contains('/') ? _folder.substring(0, _folder.lastIndexOf('/')) : '');

  void _openFile(String path) => Navigator.push(
    context,
    AppPageRoute(
      builder: (_) => CodeFileScreen(projectId: widget.projectId, repository: _repository!, path: path),
    ),
  );

  Future<void> _refresh() async {
    if (_repository == null) return _initialize();
    if (_query.isNotEmpty) return _find();
    await _read(_folder, again: true);
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.isNotEmpty;
    final folder = searching ? _found : _folders[_folder] ?? _Folder();
    return PopScope(
      canPop: _folder.isEmpty && !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        searching ? _clearSearch() : _up();
      },
      child: Scaffold(
        appBar: AppNavBar(floating: true,
          title: const AppText('Code'),
          leading: BackButton(
            onPressed: () {
              if (searching) {
                _clearSearch();
              } else if (_folder.isNotEmpty) {
                _up();
              } else {
                Navigator.pop(context);
              }
            },
          ),
          actions: [
            IconButton(
              tooltip: context.tr('Refresh'),
              onPressed: _starting || folder.busy ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Column(
          children: [
            if (_repositories.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: DropdownButtonFormField<String>(
                  key: ValueKey(_repository),
                  initialValue: _repository,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Repository'),
                    border: const OutlineInputBorder(),
                  ),
                  items: _repositories
                      .map(
                        (r) => DropdownMenuItem(
                          value: r['id'].toString(),
                          child: Text(
                            r['name'].toString(),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value == null || value == _repository) return;
                    setState(() {
                      _repository = value;
                      _folder = '';
                      _query = '';
                      _folders = {};
                    });
                    _search.clear();
                    _read('');
                  },
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _search,
                enabled: _repository != null,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                onChanged: _typed,
                onSubmitted: (_) => _find(),
                decoration: InputDecoration(
                  hintText: context.tr('Find a file'),
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: context.tr('Clear'),
                          icon: const Icon(Icons.close),
                          onPressed: _clearSearch,
                        ),
                ),
              ),
            ),
            if (!searching && _folder.isNotEmpty) _Breadcrumb(folder: _folder, root: _repositories.where((r) => r['id'] == _repository).firstOrNull?['name'] as String? ?? '', onOpen: _open),
            if (_starting) const LinearProgressIndicator(),
            if (_error != null) _failure(_error!, _initialize),
            if (!_starting && _error == null) Expanded(child: _list(folder, searching)),
          ],
        ),
      ),
    );
  }

  Widget _failure(String message, VoidCallback retry) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      children: [
        AppText(message, textAlign: TextAlign.center),
        TextButton(onPressed: retry, child: const AppText('Retry')),
      ],
    ),
  );

  Widget _list(_Folder folder, bool searching) {
    final path = _folder;
    final entries = folder.entries;
    // The last row: more on its way, or why not.
    final Widget? foot = folder.error != null
        ? _failure(folder.error!, () => searching ? _find() : _read(path))
        : folder.busy || (folder.more && !searching)
        ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator.adaptive()))
        : entries.isEmpty
        ? const Padding(padding: EdgeInsets.all(24), child: Center(child: AppText('No files found')))
        : searching && _foundMore
        ? const Padding(padding: EdgeInsets.all(16), child: AppText('More files exist. Refine your search.'))
        : null;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (!searching && n.metrics.extentAfter < 600) _more(path, folder);
        return false;
      },
      child: RefreshIndicator.adaptive(
        onRefresh: _refresh,
        child: ListView.builder(
          // Each folder keeps its place: back in it, the list is where it was.
          key: PageStorageKey('code:$_repository:${searching ? '?$_query' : path}'),
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: entries.length + (foot == null ? 0 : 1),
          itemBuilder: (context, i) {
            if (i >= entries.length) {
              // A page that does not fill the screen asks for the next itself.
              if (!searching) WidgetsBinding.instance.addPostFrameCallback((_) => _more(path, folder));
              return foot!;
            }
            final entry = entries[i];
            final file = entry['relativePath'] as String;
            final directory = entry['kind'] == 'dir';
            final slash = file.lastIndexOf('/');
            return ListTile(
              key: ValueKey('code-$file'),
              leading: Icon(
                directory
                    ? (isApple(context) ? CupertinoIcons.folder : Icons.folder_outlined)
                    : (isApple(context) ? CupertinoIcons.doc_text : Icons.description_outlined),
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(file.substring(slash + 1), maxLines: 2, overflow: TextOverflow.ellipsis),
              // Found by name, anywhere: say where.
              subtitle: searching && slash > 0 ? Text(file.substring(0, slash), maxLines: 1, overflow: TextOverflow.ellipsis) : null,
              trailing: directory ? const Icon(Icons.chevron_right) : null,
              onTap: () {
                if (!directory) return _openFile(file);
                if (searching) _clearSearch();
                _open(file);
              },
            );
          },
        ),
      ),
    );
  }

  void _more(String path, _Folder folder) {
    if (!mounted || !folder.more || folder.busy || folder.error != null || !identical(_folders[path], folder)) return;
    _read(path);
  }
}

/// Where the folder is, each part a way back to it.
class _Breadcrumb extends StatelessWidget {
  final String folder, root;
  final ValueChanged<String> onOpen;
  const _Breadcrumb({required this.folder, required this.root, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final parts = folder.split('/');
    return Container(
      height: 40,
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        // The end of the path is what matters: a long one starts there.
        reverse: true,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          for (var i = 0; i <= parts.length; i++) ...[
            if (i > 0) Icon(Icons.chevron_right, size: 16, color: c.textMuted),
            TextButton(
              key: ValueKey('crumb-$i'),
              onPressed: i == parts.length ? null : () => onOpen(parts.take(i).join('/')),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 40), disabledForegroundColor: c.textPrimary, foregroundColor: c.textMuted),
              child: Text(i == 0 ? (root.isEmpty ? '/' : root) : parts[i - 1]),
            ),
          ],
        ]),
      ),
    );
  }
}

class CodeFileScreen extends ConsumerStatefulWidget {
  final String projectId, repository, path;
  const CodeFileScreen({super.key, required this.projectId, required this.repository, required this.path});
  @override
  ConsumerState<CodeFileScreen> createState() => _CodeFileScreenState();
}

/// A file from its first line, reading on as it is scrolled.
class _CodeFileScreenState extends ConsumerState<CodeFileScreen> {
  final _lines = <String>[];
  String? _hash, _error;
  bool _busy = false;
  int? _total;

  /// Where the next page starts; null: the file is all here.
  (int, int)? _next = (1, 1);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool restart = false}) async {
    if (_busy) return;
    if (restart) {
      _lines.clear();
      _hash = null;
      _next = (1, 1);
    }
    final next = _next;
    if (next == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = ref.read(demoModeProvider)
          ? <String, dynamic>{
              'content': widget.path.endsWith('.dart')
                  ? "void main() {\n  print('Hello from Companion');\n}\n"
                  : '# Acme Storefront\n\nYour project, within reach.\n',
              'startLine': 1,
              'startColumn': 1,
              'totalLines': 4,
            }
          : (await codeCall(ref, {
              'action': 'code_read',
              'project': widget.projectId,
              'repository': widget.repository,
              'path': widget.path,
              'options': {
                'startLine': next.$1,
                'startColumn': next.$2,
                // A page of another version of the file would not follow this one.
                'expectedHash': ?_hash,
              },
            })).data;
      if (!mounted) return;
      final page = '${data['content'] ?? ''}'.split('\n');
      setState(() {
        // A very long line may be cut between pages: it goes on where it was.
        if (next.$2 > 1 && _lines.isNotEmpty) _lines[_lines.length - 1] += page.removeAt(0);
        _lines.addAll(page);
        _hash = data['fileHash']?.toString();
        _total = (data['totalLines'] as num?)?.toInt();
        final line = (data['nextLine'] as num?)?.toInt();
        _next = line == null ? null : (line, (data['nextColumn'] as num?)?.toInt() ?? 1);
        _busy = false;
      });
    } on CodeFailure catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not load code';
          _busy = false;
        });
      }
    }
  }

  void _more() {
    if (mounted && _next != null && !_busy && _error == null) _load();
  }

  static const _style = TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback, fontSize: 13, height: 1.6);
  static const _lineHeight = 13 * 1.6;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final scaler = MediaQuery.textScalerOf(context);
    final glyph = (TextPainter(text: const TextSpan(text: 'M', style: _style), textDirection: TextDirection.ltr, textScaler: scaler)..layout()).width;
    final digits = '${max(_total ?? 0, _lines.length)}'.length;
    final gutter = glyph * digits + 16;
    // A tab draws as several spaces; count it so nothing is cut at the right.
    final longest = _lines.fold<int>(0, (n, l) => max(n, l.length + '\t'.allMatches(l).length * 7));
    return Scaffold(
      appBar: AppNavBar(floating: true,
        title: Text(widget.path.split('/').last),
        actions: [
          IconButton(
            tooltip: context.tr('Copy'),
            onPressed: _lines.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: _lines.join('\n')));
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText('Copied')));
                  },
            icon: const Icon(Icons.copy_outlined),
          ),
          IconButton(
            tooltip: context.tr('Refresh'),
            onPressed: _busy ? null : () => _load(restart: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                Icon(Icons.lock_outline, size: 14, color: c.textMuted),
                const SizedBox(width: 6),
                Expanded(child: Text(widget.path, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.textMuted))),
                if (_total != null) ...[
                  const SizedBox(width: 10),
                  Text('${min(_lines.length, _total!)} / $_total', style: TextStyle(fontSize: 12, color: c.textMuted, fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ],
            ),
          ),
          if (_busy && _lines.isEmpty) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  AppText(_error!),
                  TextButton(
                    onPressed: () => _load(restart: true),
                    child: const AppText('Retry'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 900) _more();
                  return false;
                },
                child: SelectionArea(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: max(box.maxWidth, gutter + glyph * longest + 48),
                      child: ListView.builder(
                        padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
                        itemExtent: scaler.scale(_lineHeight),
                        itemCount: _lines.length + (_next != null && _error == null ? 1 : 0),
                        itemBuilder: (context, i) {
                          if (i >= _lines.length) {
                            WidgetsBinding.instance.addPostFrameCallback((_) => _more());
                            return const SizedBox.shrink();
                          }
                          return Row(
                            children: [
                              SizedBox(
                                width: gutter,
                                child: SelectionContainer.disabled(child: Text('${i + 1}', style: _style.copyWith(color: c.textMuted))),
                              ),
                              Text(_lines[i], softWrap: false, style: _style),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
