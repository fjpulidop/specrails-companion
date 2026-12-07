import 'dart:async';
import 'package:flutter/material.dart';

import '../../data/models.dart' show companionProviders;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/providers.dart';
import '../../data/mission_models.dart';
import '../jobs/job_detail_screen.dart';
import 'mission_cards.dart';
import 'mission_protocol.dart';

class RailRequestFailure implements Exception {
  final int status;
  final String message;
  const RailRequestFailure(this.status, this.message);
  @override
  String toString() => message;
}

Future<Map<String, dynamic>> railRequest(
  WidgetRef ref,
  String method,
  String path, [
  Object? body,
]) async {
  if (ref.read(demoModeProvider)) throw Exception('Demo');
  final session = ref.read(desktopSessionProvider);
  if (!session.isOnline) throw Exception('Desktop is offline');
  final result = await session.rpc.request(
    method,
    path,
    body: body,
    timeout: const Duration(seconds: 30),
  );
  if (!result.ok) {
    throw RailRequestFailure(
      result.status,
      '${result.map['error'] ?? 'HTTP ${result.status}'}',
    );
  }
  return result.map;
}

class MissionRailCard extends ConsumerStatefulWidget {
  final MissionPart part;
  final String projectId, conversationId;
  final bool enabled, canLaunch;
  final String? messageId;
  final Map<String, dynamic>? intent;

  /// Opens the delivery's review (changes, checks, decisions) on the phone.
  final VoidCallback? onReview;
  const MissionRailCard({
    super.key,
    required this.part,
    required this.projectId,
    required this.conversationId,
    required this.enabled,
    this.canLaunch = false,
    this.messageId,
    this.intent,
    this.onReview,
  });
  @override
  ConsumerState<MissionRailCard> createState() => _MissionRailCardState();
}

class _MissionRailCardState extends ConsumerState<MissionRailCard> {
  Timer? _timer;
  Map<String, dynamic>? _active;
  Map<String, dynamic>? _launch;
  String? _error;
  bool _busy = false, _loading = false;
  String get _base => '/v1/projects/${Uri.encodeComponent(widget.projectId)}';
  int? get _index => int.tryParse(
    '${_launch?['railIndex'] ?? widget.intent?['railIndex'] ?? widget.part.data['railIndex']}',
  );
  List<String> get _runs => {
    ...cardStrings(widget.part.data['runIds']),
    ...cardStrings(_launch?['runIds']),
    ...cardStrings(widget.intent?['runIds']),
  }.toList();
  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading || !widget.enabled || _index == null) return;
    _loading = true;
    try {
      final data = await railRequest(ref, 'GET', '$_base/rails');
      final jobs = data['activeJobs'] is Map ? data['activeJobs'] as Map : {};
      final loops = data['activeLoopRuns'] is Map
          ? data['activeLoopRuns'] as Map
          : {};
      final raw = loops['$_index'] ?? jobs['$_index'];
      if (mounted) {
        setState(
          () => _active = raw is Map ? Map<String, dynamic>.from(raw) : null,
        );
      }
    } catch (_) {
      if (mounted) setState(() => _active = null);
    } finally {
      _loading = false;
    }
  }

  Future<void> _stop() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const AppText('Stop rail?'),
        content: const AppText('The current execution will be stopped.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const AppText('Stop'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Stop the referenced execution, never a newer run which reused the rail.
      for (final id in _visibleRuns.where(
        (id) => id == _active?['jobId'] || id == _active?['loopRunId'],
      )) {
        await railRequest(
          ref,
          'DELETE',
          '$_base/jobs/${Uri.encodeComponent(id)}',
        );
      }
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> get _visibleRuns {
    if (_runs.isNotEmpty) return _runs;
    // Legacy Desktop omitted runIds; only associate the active rail when its
    // ticket selection matches the card. Never attach an unrelated reused rail.
    final proposed = widget.part.data['ticketIds'];
    final activeTickets = _active?['ticketIds'];
    if (proposed is List &&
        activeTickets is List &&
        proposed.isNotEmpty &&
        proposed.length == activeTickets.length &&
        proposed.every(activeTickets.contains)) {
      return [
        if (_active?['loopRunId'] is String) _active!['loopRunId'],
        if (_active?['jobId'] is String) _active!['jobId'],
      ];
    }
    return [];
  }

  @override
  Widget build(BuildContext context) {
    final running = _visibleRuns.any(
      (id) => id == _active?['jobId'] || id == _active?['loopRunId'],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MissionCard(
          onReview: widget.onReview,
          // Desktop's live hold of the run (paused, a question…) tells its state.
          part: running && _active?['hold'] is Map && (_active!['hold'] as Map)['kind'] is String
              ? MissionPart(widget.part.kind, text: widget.part.text, proposalIndex: widget.part.proposalIndex, data: {...widget.part.data, 'hold': (_active!['hold'] as Map)['kind']})
              : widget.part,
          showDesktopHint: false,
          configuration:
              widget.part.kind == 'rail-launch' &&
                  _launch == null &&
                  widget.intent == null
              ? MissionRailEditor(
                  projectId: widget.projectId,
                  conversationId: widget.conversationId,
                  proposal: widget.part.data,
                  messageId: widget.messageId,
                  proposalIndex: widget.part.proposalIndex,
                  embedded: true,
                  enabled: widget.enabled && widget.canLaunch,
                  onLaunched: (result) {
                    setState(() => _launch = result);
                    _refresh();
                  },
                )
              : null,
        ),
        for (var i = 0; i < _visibleRuns.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              onPressed: widget.enabled
                  ? () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => JobDetailScreen(
                          projectId: widget.projectId,
                          jobId: _visibleRuns[i],
                        ),
                      ),
                    )
                  : null,
              icon: const Icon(Icons.terminal),
              label: Text(
                '${context.tr('View log')}${_visibleRuns.length > 1 ? ' · ${i + 1}' : ''}',
              ),
            ),
          ),
        if (running)
          OutlinedButton.icon(
            onPressed: widget.enabled && !_busy ? _stop : null,
            icon: const Icon(Icons.stop_circle_outlined),
            label: const AppText('Stop'),
          ),
        if (_error != null)
          Text(
            context.tr(_error!.replaceFirst('Exception: ', '')),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}

class MissionRailEditor extends ConsumerStatefulWidget {
  final String projectId, conversationId;
  final Map<String, dynamic> proposal;
  final String? messageId;
  final int proposalIndex;
  final bool embedded, enabled;
  final ValueChanged<Map<String, dynamic>>? onLaunched;
  const MissionRailEditor({
    super.key,
    required this.projectId,
    required this.conversationId,
    required this.proposal,
    this.messageId,
    this.proposalIndex = 0,
    this.embedded = false,
    this.enabled = true,
    this.onLaunched,
  });
  @override
  ConsumerState<MissionRailEditor> createState() => _MissionRailEditorState();
}

class _MissionRailEditorState extends ConsumerState<MissionRailEditor> {
  final _name = TextEditingController(),
      _branch = TextEditingController(),
      _pr = TextEditingController();
  List<Map<String, dynamic>> _rails = [],
      _tickets = [],
      _loops = [],
      _profiles = [];
  List<String> _providers = [], _models = [], _efforts = [];
  String _rail = 'new',
      _mode = 'implement',
      _provider = '',
      _model = '',
      _effort = '',
      _profile = '',
      _loop = '';
  Set<int> _selected = {};
  bool _loading = true,
      _busy = false,
      _catalogBusy = false,
      _launchUncertain = false;
  String? _error;
  int _catalogEpoch = 0;
  String get _base => '/v1/projects/${Uri.encodeComponent(widget.projectId)}';
  @override
  void initState() {
    super.initState();
    final d = widget.proposal;
    _rail = d['newRail'] != null
        ? 'new'
        : d['railIndex'] is int
        ? '${d['railIndex']}'
        : 'new';
    _name.text = cardString(d['railName']);
    _branch.text = cardString(d['baseBranch']);
    _pr.text = d['targetPrNumber'] == null ? '' : '${d['targetPrNumber']}';
    // Legacy Batch cards (batch / batch-implement) open as Implement.
    _mode = normalizeRailLaunchMode(cardString(d['mode']));
    _provider = cardString(d['aiEngine']);
    _model = cardString(d['model']);
    _effort = cardString(d['reasoningEffort']);
    _profile = cardString(d['profileName']);
    _loop = cardString(d['loopId']);
    final ids = d['ticketIds'] ?? d['specs'] ?? d['tickets'];
    if (ids is List) {
      _selected = ids
          .map((v) => int.tryParse('$v'.replaceFirst('#', '')))
          .whereType<int>()
          .toSet();
    }
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _branch.dispose();
    _pr.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final caps = await railRequest(ref, 'GET', '/v1/capabilities');
      if ((caps['features'] as Map?)?['missionRailCards'] != true) {
        throw Exception('Update Desktop to configure mission rails');
      }
      final responses = await Future.wait([
        railRequest(ref, 'GET', '$_base/rails'),
        railRequest(ref, 'GET', '$_base/tickets'),
        railRequest(ref, 'GET', '$_base/default-spec-model'),
        railRequest(ref, 'GET', '/v1/loops'),
        railRequest(ref, 'GET', '/v1/loops/factory'),
      ]);
      if (!mounted) return;
      _rails = missionRows(responses[0]['rails']);
      _tickets = missionRows(responses[1]['tickets']);
      _providers = companionProviders(responses[2]['providers']);
      _loops = [
        ...missionRows(responses[3]['loops']),
        ...missionRows(responses[4]['factoryLoops']),
      ];
      if (!_providers.contains(_provider)) {
        _provider = _providers.firstOrNull ?? '';
      }
      if (_rail != 'new' && !_rails.any((r) => '${r['railIndex']}' == _rail)) {
        _rail = 'new';
      }
      // Existing assignments remain authoritative; unavailable specs cannot be launched.
      _selected.removeWhere((id) => !_tickets.any((t) => t['id'] == id));
      await _catalog();
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _catalog() async {
    final epoch = ++_catalogEpoch;
    if (_provider.isEmpty) return;
    setState(() => _catalogBusy = true);
    final values = await Future.wait([
      railRequest(
        ref,
        'GET',
        '/v1/mission-models?provider=${Uri.encodeComponent(_provider)}&model=${Uri.encodeComponent(_model)}',
      ),
      railRequest(
        ref,
        'GET',
        '$_base/profiles?provider=${Uri.encodeComponent(_provider)}',
      ),
    ]);
    if (!mounted || epoch != _catalogEpoch) return;
    setState(() {
      _catalogBusy = false;
      _models = missionRows(
        values[0]['allowed'],
      ).map((m) => '${m['value']}').toList();
      _profiles = missionRows(values[1]['profiles']);
      _efforts = cardStrings(values[0]['efforts']);
      if (!_efforts.contains(_effort)) _effort = '';
      if (!_models.contains(_model)) _model = '';
      if (!_profiles.any((p) => p['name'] == _profile)) _profile = '';
    });
  }

  Widget _select(
    String label,
    String value,
    Map<String, String> options,
    ValueChanged<String> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label:$value:${options.keys.join(',')}'),
      initialValue: options.containsKey(value)
          ? value
          : options.keys.firstOrNull,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: context.tr(label),
        border: const OutlineInputBorder(),
      ),
      items: options.entries
          .map(
            (e) => DropdownMenuItem(
              value: e.key,
              child: Text(
                e.value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: _busy || !widget.enabled
          ? null
          : (v) {
              if (v != null) setState(() => change(v));
            },
    ),
  );
  Future<void> _launch() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_pr.text.trim().isNotEmpty &&
          (int.tryParse(_pr.text.trim()) ?? 0) < 1) {
        throw Exception('Invalid PR number');
      }
      if (_selected.isEmpty) throw Exception('Select specs');
      if (_rail == 'new') {
        final created = await railRequest(ref, 'POST', '$_base/rails', {
          'name': _name.text.trim().isEmpty ? null : _name.text.trim(),
        });
        _rail = '${(created['rail'] as Map)['railIndex']}';
      }
      // Fetch immediately before modifying: do not overwrite an active rail.
      final latest = await railRequest(ref, 'GET', '$_base/rails');
      if ((latest['activeJobs'] as Map?)?[_rail] != null ||
          (latest['activeLoopRuns'] as Map?)?[_rail] != null) {
        throw Exception('Rail is already running');
      }
      if (_name.text.trim().isNotEmpty) {
        await railRequest(ref, 'PUT', '$_base/rails/$_rail/name', {
          'name': _name.text.trim(),
        });
      }
      await railRequest(ref, 'PUT', '$_base/rails/$_rail/tickets', {
        'ticketIds': _selected.toList(),
      });
      Map<String, dynamic> result;
      try {
        result = await railRequest(ref, 'POST', '$_base/rails/$_rail/launch', {
          'mode': _mode,
          'originConversationId': widget.conversationId,
          if (_provider.isNotEmpty) 'aiEngine': _provider,
          if (_model.isNotEmpty) 'model': _model,
          if (_effort.isNotEmpty) 'reasoning_effort': _effort,
          if (_profile.isNotEmpty) 'profileName': _profile,
          if (_loop.isNotEmpty) 'loopId': _loop,
          if (_branch.text.trim().isNotEmpty) 'baseBranch': _branch.text.trim(),
          if (_pr.text.trim().isNotEmpty)
            'targetPrNumber': int.parse(_pr.text.trim()),
        });
      } on RailRequestFailure catch (e) {
        if (e.status == 0 || e.status == 408 || e.status >= 500) {
          _launchUncertain = true;
          if (!mounted) return;
          throw StateError(
            context.tr(
              'Launch confirmation was lost. Check the rail or mission log before launching again.',
            ),
          );
        }
        rethrow;
      }
      final ids = [
        ...cardStrings(result['loopRunIds']),
        ...cardStrings(result['jobIds']),
        if (result['jobId'] is String) result['jobId'],
      ];
      if (widget.messageId != null) {
        try {
          await railRequest(
            ref,
            'PATCH',
            '$_base/missions/${Uri.encodeComponent(widget.conversationId)}/messages/${Uri.encodeComponent(widget.messageId!)}/intent',
            {
              'kind': 'rail-launch',
              'proposalIndex': widget.proposalIndex,
              'status': 'launched',
              'railIndex': int.parse(_rail),
              'runIds': ids,
              'prDeliveryId': result['prDeliveryId'],
            },
          );
        } catch (_) {
          /* Execution succeeded: return its IDs, never retry the launch. */
        }
      }
      ref.invalidate(railsProvider(widget.projectId));
      if (mounted) {
        final launchResult = <String, dynamic>{
          'railIndex': int.parse(_rail),
          'runIds': [
            ...cardStrings(result['loopRunIds']),
            ...cardStrings(result['jobIds']),
            if (result['jobId'] is String) result['jobId'],
          ],
        };
        if (widget.embedded) {
          widget.onLaunched?.call(launchResult);
        } else {
          Navigator.pop(context, launchResult);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = _form(context);
    if (widget.embedded) {
      return Padding(padding: const EdgeInsets.only(top: 16), child: content);
    }
    return Scaffold(
      appBar: AppBar(title: const AppText('Configure rail')),
      body: content,
    );
  }

  Widget _form(BuildContext context) => _loading
      ? const Center(child: CircularProgressIndicator())
      : ListView(
          shrinkWrap: widget.embedded,
          physics: widget.embedded
              ? const NeverScrollableScrollPhysics()
              : null,
          padding: EdgeInsets.all(widget.embedded ? 0 : 20),
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  context.tr(_error!.replaceFirst('Exception: ', '')),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            _select('Rail', _rail, {
              'new': context.tr('New rail'),
              for (final r in _rails)
                '${r['railIndex']}':
                    '${r['name'] ?? 'Rail ${(r['railIndex'] as num).toInt() + 1}'}',
            }, (v) => _rail = v),
            _select(
              'Mode',
              _mode,
              {
                for (final m in [
                  'implement',
                  'loop',
                ])
                  m: m,
              },
              (v) {
                _mode = v;
                _loop = '';
              },
            ),
            _select(
              'Loop',
              _loop,
              {
                '': context.tr('Default'),
                for (final l in _loops) '${l['id']}': '${l['name'] ?? l['id']}',
              },
              (v) {
                _loop = v;
              },
            ),
            if (_providers.isNotEmpty)
              _select(
                'Provider',
                _provider,
                {for (final p in _providers) p: p},
                (v) {
                  _provider = v;
                  _model = '';
                  _effort = '';
                  _profile = '';
                  _catalog().catchError((Object e) {
                    if (mounted) setState(() => _error = '$e');
                  });
                },
              ),
            _select(
              'Model',
              _model,
              {'': context.tr('Default'), for (final m in _models) m: m},
              (v) {
                _model = v;
                _effort = '';
                _catalog().catchError((Object e) {
                  if (mounted) setState(() => _error = '$e');
                });
              },
            ),
            _select('Reasoning effort', _effort, {
              '': context.tr('Default'),
              for (final e in _efforts) e: e,
            }, (v) => _effort = v),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const AppText('Advanced options'),
              children: [
                TextField(
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 60,
                  decoration: InputDecoration(
                    labelText: context.tr('Rail name'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                const AppText(
                  'Assigned specs',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                ..._tickets.map(
                  (t) => CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('#${t['id']} · ${t['title']}'),
                    value: _selected.contains(t['id']),
                    onChanged: _busy || !widget.enabled
                        ? null
                        : (v) => setState(() {
                            if (v == true) {
                              _selected.add(t['id'] as int);
                            } else {
                              _selected.remove(t['id']);
                            }
                          }),
                  ),
                ),
                const SizedBox(height: 16),
                _select('Profile', _profile, {
                  '': context.tr('Default'),
                  for (final p in _profiles) '${p['name']}': '${p['name']}',
                }, (v) => _profile = v),
                TextField(
                  controller: _branch,
                  enabled: !_busy,
                  decoration: InputDecoration(
                    labelText: context.tr('Base branch'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _pr,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: context.tr('Target PR'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed:
                  !widget.enabled ||
                      _launchUncertain ||
                      _catalogBusy ||
                      _busy ||
                      _selected.isEmpty ||
                      _providers.isEmpty
                  ? null
                  : _launch,
              icon: Icon(_busy ? Icons.hourglass_top : Icons.play_arrow),
              label: const AppText('Launch rail'),
            ),
          ],
        );
}
