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
  final session = ref.read(desktopSessionProvider);
  if (!session.isOnline) throw const CodeFailure('Desktop is offline');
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
  final session = ref.read(desktopSessionProvider);
  if (!session.isOnline) throw const CodeFailure('Desktop is offline');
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
    throw CodeFailure(codeFailureText(status));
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
  const CodeFailure(this.message);
}

class CodeExplorerScreen extends ConsumerStatefulWidget {
  final String projectId;
  const CodeExplorerScreen({super.key, required this.projectId});
  @override
  ConsumerState<CodeExplorerScreen> createState() => _CodeExplorerScreenState();
}

class _CodeExplorerScreenState extends ConsumerState<CodeExplorerScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _repositories = [], _entries = [];
  String? _repository, _cursor, _error;
  String _folder = '', _query = '';
  bool _busy = true, _truncated = false;
  int _generation = 0;
  bool get _demo => ref.read(demoModeProvider);

  /// Rows per load: two pages of Desktop's tree (it pages by 100).
  static const _treePages = 2;
  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void dispose() {
    _generation++;
    _search.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    setState(() {
      _busy = true;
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
      if (_repositories.isEmpty) {
        setState(() => _busy = false);
        return;
      }
      _repository = _repositories.first['id'].toString();
      await _load();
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

  Future<void> _load({bool more = false}) async {
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Map<String, dynamic> data;
      if (_demo) {
        data = {
          'entries':
              [
                    {'relativePath': 'lib/main.dart', 'kind': 'file'},
                    {
                      'relativePath': 'lib/widgets/product.dart',
                      'kind': 'file',
                    },
                    {'relativePath': 'README.md', 'kind': 'file'},
                  ]
                  .where(
                    (e) =>
                        _query.isEmpty ||
                        e['relativePath']!.toLowerCase().contains(
                          _query.toLowerCase(),
                        ),
                  )
                  .toList(),
        };
      } else if (_query.isNotEmpty) {
        final env = await codeCall(ref, {
          'action': 'code_find',
          'project': widget.projectId,
          'repository': _repository,
          'query': _query,
          'limit': 50,
        });
        data = {
          'entries': [for (final e in (env.data['items'] is List ? env.data['items'] as List : const [])) ?codeEntry(e)],
          'truncated': env.data['truncated'] == true,
        };
      } else {
        final entries = <Map<String, dynamic>>[];
        String? cursor = more ? _cursor : null;
        for (var page = 0; page < _treePages; page++) {
          final env = await codeCall(ref, {
            'action': 'code_tree',
            'project': widget.projectId,
            'repository': _repository,
            'options': {'filter': 'all'},
            'limit': 100,
            'cursor': ?cursor,
          });
          entries.addAll([for (final e in (env.data['items'] is List ? env.data['items'] as List : const [])) ?codeEntry(e)]);
          cursor = env.cursor;
          if (cursor == null) break;
        }
        data = {'entries': entries, 'nextCursor': cursor};
      }
      if (!mounted || generation != _generation) return;
      final entries = (data['entries'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      setState(() {
        _entries = more ? [..._entries, ...entries] : entries;
        _cursor = data['nextCursor'] as String?;
        _truncated = data['truncated'] == true;
        _busy = false;
      });
    } on CodeFailure catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = 'Could not load code';
          _busy = false;
        });
      }
    }
  }

  void _searchFiles() {
    _query = _search.text.trim();
    _folder = '';
    _entries = [];
    _cursor = null;
    _load();
  }

  List<Map<String, dynamic>> get _visible {
    if (_query.isNotEmpty) return _entries;
    final children = <String, Map<String, dynamic>>{};
    final prefix = _folder.isEmpty ? '' : '$_folder/';
    for (final entry in _entries) {
      final path = entry['relativePath'] as String;
      if (!path.startsWith(prefix)) continue;
      final rest = path.substring(prefix.length);
      if (rest.isEmpty) continue;
      final name = rest.split('/').first;
      final child = '$prefix$name';
      children[child] = {
        'relativePath': child,
        'kind': rest.contains('/') ? 'dir' : entry['kind'],
      };
    }
    return children.values.toList()..sort((a, b) {
      final kinds = (a['kind'] == 'dir' ? 0 : 1).compareTo(
        b['kind'] == 'dir' ? 0 : 1,
      );
      return kinds != 0
          ? kinds
          : (a['relativePath'] as String).compareTo(
              b['relativePath'] as String,
            );
    });
  }

  void _up() => setState(() {
    final parts = _folder.split('/')..removeLast();
    _folder = parts.join('/');
  });
  @override
  Widget build(BuildContext context) {
    final entries = _visible;
    return PopScope(
      canPop: _folder.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _folder.isNotEmpty) _up();
      },
      child: Scaffold(
        appBar: AppNavBar(floating: true, 
          title: const AppText('Code'),
          leading: BackButton(
            onPressed: () {
              if (_folder.isNotEmpty) {
                _up();
              } else {
                Navigator.pop(context);
              }
            },
          ),
          actions: [
            IconButton(
              tooltip: context.tr('Refresh'),
              onPressed: _busy
                  ? null
                  : () {
                      _repository == null ? _initialize() : _load();
                    },
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Column(
          children: [
            if (_repositories.isNotEmpty)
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
                  onChanged: _busy
                      ? null
                      : (value) {
                          if (value == null) return;
                          _repository = value;
                          _folder = '';
                          _query = '';
                          _entries = [];
                          _search.clear();
                          _load();
                        },
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _search,
                enabled: _repository != null,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _searchFiles(),
                decoration: InputDecoration(
                  hintText: context.tr('Find a file'),
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: context.tr('Search'),
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: _repository == null ? null : _searchFiles,
                  ),
                ),
              ),
            ),
            if (_folder.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.drive_folder_upload_outlined),
                title: Text(
                  _folder,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: _up,
              ),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    AppText(_error!),
                    TextButton(
                      onPressed: () {
                        _repository == null ? _initialize() : _load();
                      },
                      child: const AppText('Retry'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                children: [
                  if (!_busy && _error == null && entries.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: AppText('No files found')),
                    ),
                  ...entries.map((entry) {
                    final path = entry['relativePath'] as String;
                    final directory = entry['kind'] == 'dir';
                    return ListTile(
                      leading: Icon(
                        directory
                            ? Icons.folder_outlined
                            : Icons.description_outlined,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      title: Text(
                        _query.isEmpty ? path.split('/').last : path,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        if (directory) {
                          setState(() => _folder = path);
                        } else {
                          Navigator.push(
                            context,
                            AppPageRoute(
                              builder: (_) => CodeFileScreen(
                                projectId: widget.projectId,
                                repository: _repository!,
                                path: path,
                              ),
                            ),
                          );
                        }
                      },
                    );
                  }),
                  if (_cursor != null)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => _load(more: true),
                        child: const AppText('Load more'),
                      ),
                    ),
                  if (_truncated && _cursor == null)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: AppText('More files exist. Refine your search.'),
                    ),
                ],
              ),
            ),
          ],
        ),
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

class _CodeFileScreenState extends ConsumerState<CodeFileScreen> {
  Map<String, dynamic>? _page;
  String? _error;
  bool _busy = true;
  final List<(int, int)> _history = [];
  (int, int) _position = (1, 1);
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool restart = false}) async {
    if (restart) {
      _history.clear();
      _position = (1, 1);
      _page = null;
    }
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
                'startLine': _position.$1,
                'startColumn': _position.$2,
                if (_page?['fileHash'] != null) 'expectedHash': _page!['fileHash'].toString(),
              },
            })).data;
      if (mounted) {
        setState(() {
          _page = data;
          _busy = false;
        });
      }
    } on CodeFailure catch (e) {
      if (mounted) {
        setState(() {
          _page = null;
          _error = e.message;
          _busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _page = null;
          _error = 'Could not load code';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = _page?['content'] as String? ?? '';
    final start = (_page?['startLine'] as num?)?.toInt() ?? 1;
    const style = TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback, fontSize: 13, height: 1.6);
    return Scaffold(
      appBar: AppNavBar(floating: true, 
        title: Text(widget.path.split('/').last),
        actions: [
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
            padding: const EdgeInsets.all(16),
            child: Text(
              widget.path,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Icon(Icons.lock_outline, size: 16),
                const SizedBox(width: 6),
                const Expanded(child: AppText('Read only')),
                IconButton(
                  tooltip: context.tr('Copy page'),
                  onPressed: _page == null
                      ? null
                      : () async {
                          await Clipboard.setData(ClipboardData(text: content));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: AppText('Copied')),
                            );
                          }
                        },
                  icon: const Icon(Icons.copy_outlined),
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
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
            child: SingleChildScrollView(
              key: ValueKey(_position),
              padding: const EdgeInsets.all(16),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      List.generate(
                        content.split('\n').length,
                        (index) => '${start + index}',
                      ).join('\n'),
                      style: style.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 16),
                    SelectableText(content, style: style),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: context.tr('Previous'),
                    onPressed: _busy || _history.isEmpty
                        ? null
                        : () {
                            _position = _history.removeLast();
                            _load();
                          },
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      _page == null
                          ? ''
                          : '$start–${_page?['endLine'] ?? content.split('\n').length} / ${_page?['totalLines'] ?? ''}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  IconButton(
                    tooltip: context.tr('Next'),
                    onPressed: _busy || _page?['nextLine'] == null
                        ? null
                        : () {
                            _history.add(_position);
                            _position = (
                              (_page!['nextLine'] as num).toInt(),
                              (_page!['nextColumn'] as num?)?.toInt() ?? 1,
                            );
                            _load();
                          },
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
