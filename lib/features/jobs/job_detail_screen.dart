import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/connection_manager.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/swipe_back_route.dart';
import '../../widgets/common.dart';
import '../board/spec_detail_screen.dart';
import '../deliveries/decision_flow.dart';
import 'run_diagnosis_sheet.dart';
import 'run_log_model.dart';

/// A run, read from the phone: first how it ended and what to do about it,
/// then its steps — a summary of each, or the log grouped by step with the
/// steps folded — and the raw lines inside. Live runs follow the newest line
/// until the person scrolls away; a pill brings them back.
///
/// Historical events come from GET /jobs/:id (with the step boundaries and the
/// run's close); the live tail streams in through the gateway's `log_batch`
/// frames, and a `job_event` for a step boundary or the close reloads the run.
class JobDetailScreen extends ConsumerStatefulWidget {
  final String projectId;
  final String jobId;
  const JobDetailScreen({super.key, required this.projectId, required this.jobId});

  @override
  ConsumerState<JobDetailScreen> createState() => _JobDetailScreenState();
}

/// Summary or Log: the last choice holds for the next run opened.
int _lastMode = 0;

class _JobDetailScreenState extends ConsumerState<JobDetailScreen> {
  Job? _job;
  RunLog _log = RunLog();

  /// What the run lets the person do now (Desktop's offers): recover a failed
  /// run, resume after a limit, pause or resume.
  RunMoves _moves = const RunMoves();
  bool _moving = false;
  bool _loaded = false;
  late int _mode = _lastMode;

  /// Steps opened in the Log view (by position); null: not decided yet.
  Set<int>? _open;
  final _stepKeys = <int, GlobalKey>{};
  final _expanded = <RunLine>{};
  final _scroll = ScrollController();
  StreamSubscription? _sub;
  Timer? _reload;

  /// The link this screen watches the job on (kept: `ref` is gone in dispose).
  ConnectionManager? _watching;

  /// Live runs: stick to the newest line until the person scrolls up.
  bool _follow = true;
  int _unseen = 0;
  bool _copied = false;
  Timer? _copiedTimer;

  bool get _running => _job?.status == 'running' || _job?.status == 'queued';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    await _load(initial: true);
    final mgr = ref.read(connectionManagerProvider);
    if (mgr == null || !mounted) return;
    _watching = mgr;
    mgr.watchJob(widget.projectId, widget.jobId);
    _sub = mgr.messages.listen((m) {
      final type = (m['type'] ?? '').toString();
      if (type == 'log_batch' && m['jobId'] == widget.jobId) {
        final lines = ((m['lines'] ?? const []) as List).map((e) => e.toString()).where((l) => l.trim().isNotEmpty).toList();
        if (lines.isEmpty) return;
        setState(() {
          for (final l in lines) {
            _log.addLine(classifyRunLine(l));
          }
          if (!_follow) _unseen += lines.length;
        });
        if (_follow) _toEnd();
      } else if (type == 'job_event' && m['jobId'] == widget.jobId) {
        // A step began or ended, or the run closed: read it again (the frame
        // carries no payload). Several at once make one read.
        if (structuralJobEvents.contains(m['eventType']) || m['eventType'] == 'result') {
          _reload?.cancel();
          _reload = Timer(const Duration(milliseconds: 400), () => _load());
        }
      } else if (type == 'queue') {
        _refreshJob();
      }
    });
  }

  Future<void> _load({bool initial = false}) async {
    final repo = ref.read(repoProvider);
    final detail = await repo?.jobDetail(widget.projectId, widget.jobId);
    if (!mounted) return;
    final log = RunLog.fromEvents(detail?.events ?? const [])..earlier = detail?.earlier ?? 0;
    setState(() {
      _job = detail?.job ?? _job;
      if (detail != null) _moves = detail.moves;
      _log = log;
      _loaded = true;
      // Open the step that stopped the run, else the one running now.
      final focus = log.troubled ?? (_running ? log.current : null);
      _open ??= {if (focus != null) log.steps.indexOf(focus)};
    });
    if (initial) {
      if (_running && _mode == 1) _toEnd();
    } else if (_follow && _mode == 1) {
      _toEnd();
    }
  }

  Future<void> _refreshJob() async {
    final job = await ref.read(repoProvider)?.job(widget.projectId, widget.jobId);
    if (mounted && job != null) setState(() => _job = job);
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final reduce = MediaQuery.of(context).disableAnimations;
      final end = _scroll.position.maxScrollExtent;
      if (reduce) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(end, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
      }
    });
  }

  /// The Log view, with [step] open and in sight.
  void _showStep(RunStep step) {
    final i = _log.steps.indexOf(step);
    HapticFeedback.selectionClick();
    setState(() {
      _mode = _lastMode = 1;
      _open = {...?_open, i};
      _follow = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _stepKeys[i]?.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic, alignment: .05);
    });
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.lightImpact();
    if (!mounted) return;
    SemanticsService.sendAnnouncement(View.of(context), context.tr('Copied'), Directionality.of(context));
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(milliseconds: 1300), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _reload?.cancel();
    _copiedTimer?.cancel();
    _watching?.unwatchJob();
    _scroll.dispose();
    super.dispose();
  }

  // ─── Pieces ────────────────────────────────────────────────────────────────

  String _title(Job? job) {
    final command = job?.command ?? '';
    return command.startsWith('loop:') ? command.substring(5).trim() : (command.isEmpty ? context.tr('Run') : command);
  }

  String _statusWord(String status) => switch (status) {
    'running' => 'Running',
    'queued' => 'Queued',
    'completed' || 'succeeded' || 'success' => 'Completed',
    'failed' || 'error' => 'Failed',
    'canceled' || 'cancelled' || 'stopped' => 'Stopped',
    _ => statusLabel(status),
  };

  Future<void> _actions() async {
    final job = _job;
    if (job == null) return;
    final apple = isApple(context);
    final canDiagnose = !_running && job.status != 'completed' && (ref.read(mobileCapabilitiesProvider).value?.canMcp('specrails_runs', 'diagnose') ?? false);
    final rawLog = [
      ..._log.setup.map((l) => l.raw),
      for (final s in _log.steps) ...['## ${s.title}', ...s.lines.map((l) => l.raw)],
    ].join('\n');
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.colors.surface,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (canDiagnose)
            ListTile(key: const ValueKey('job-diagnose'), leading: Icon(apple ? CupertinoIcons.waveform_path_ecg : Icons.troubleshoot), title: AppText('Why it stopped'), onTap: () => Navigator.pop(ctx, 'diagnose')),
          if (_canSteer)
            ListTile(key: const ValueKey('job-steer'), leading: Icon(apple ? CupertinoIcons.text_bubble : Icons.chat_bubble_outline), title: AppText('Tell the agent'), onTap: () => Navigator.pop(ctx, 'steer')),
          ListTile(leading: Icon(apple ? CupertinoIcons.doc_on_doc : Icons.copy_outlined), title: AppText('Copy log'), onTap: () => Navigator.pop(ctx, 'copy')),
          if (_running)
            ListTile(
              key: const ValueKey('job-cancel'),
              leading: Icon(apple ? CupertinoIcons.stop_circle : Icons.stop_circle_outlined, color: context.colors.danger),
              title: AppText('Stop the run', style: TextStyle(color: context.colors.danger)),
              onTap: () => Navigator.pop(ctx, 'cancel'),
            ),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'diagnose':
        await showRunDiagnosis(context, ref, projectId: widget.projectId, jobId: widget.jobId);
      case 'steer':
        await _steer();
      case 'copy':
        await _copy(rawLog);
      case 'cancel':
        await _cancel();
    }
  }

  /// The moves shown on the run's card: its own controls (Stop, Why it
  /// stopped, the log) and moves that need a value the phone cannot give stay out.
  List<McpOffer> get _shownMoves => [
        for (final o in _moves.offers)
          if (o.id != 'stop' && !const {'stop', 'diagnose', 'get'}.contains(o.args['action']) && o.needs.isEmpty &&
              (ref.read(mobileCapabilitiesProvider).value?.canMcp(o.tool, '${o.args['action']}') ?? true)) o,
      ];

  /// A plain "continue" (no analysis option, no provider switch) also comes
  /// with an instruction for the agent.
  static bool _takesInstruction(McpOffer o) =>
      o.args['action'] == 'remedy' && o.args['choice'] == 'continue' && o.args['optionId'] == null && o.args['provider'] == null &&
      !(o.args['options'] is Map && (o.args['options'] as Map)['copyEnvFiles'] == true);

  Future<void> _move(McpOffer offer, {String? instruction}) async {
    if (_moving) return;
    if (offer.args['choice'] == 'edit_spec') return _editSpec(offer);
    setState(() => _moving = true);
    HapticFeedback.selectionClick();
    final env = await runMcpOffer(context, ref, instruction == null ? offer : offer.withOptions({'instruction': instruction}));
    if (!mounted) return;
    setState(() => _moving = false);
    if (env == null || !env.ok) return;
    // A settled run goes on as a new attempt (`run`), Start over launches a
    // new run (`runs`): follow it there.
    final launched = env.data['runs'] is List ? (env.data['runs'] as List).whereType<String>().firstOrNull : null;
    final next = env.data['run'] is String ? refId(env.data['run']) : (launched == null ? null : refId(launched));
    if (next != null && next.isNotEmpty && next != widget.jobId) {
      Navigator.of(context).pushReplacement(AppPageRoute<void>(builder: (_) => JobDetailScreen(projectId: widget.projectId, jobId: next)));
      return;
    }
    // The answer carries the run as it stands now (its new moves).
    setState(() => _moves = RunMoves.of(env));
    await _load();
  }

  /// Edit spec: the run's spec opens, to change it before launching again.
  Future<void> _editSpec(McpOffer offer) async {
    // Desktop answers with the spec to change (`next`: specs update on it).
    final env = await ref.read(mcpClientProvider)?.run(offer);
    final next = env?.data['next'] is Map ? env!.data['next'] as Map : const {};
    final specRef = next['args'] is Map ? (next['args'] as Map)['ref'] : null;
    final number = specRef == null ? null : int.tryParse(refId(specRef));
    final tickets = number == null ? null : await ref.read(repoProvider)?.tickets(widget.projectId);
    if (!mounted) return;
    final ticket = tickets?.where((t) => t.id == number).firstOrNull;
    if (ticket == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText('Open the spec on Desktop to edit it.')));
      return;
    }
    await pushScreen(context, (_) => SpecDetailScreen(projectId: widget.projectId, ticket: ticket));
  }

  Future<void> _continueWith(McpOffer offer) async {
    final instruction = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surface,
      builder: (_) => const _InstructionSheet(),
    );
    if (instruction == null || !mounted) return;
    await _move(offer, instruction: instruction);
  }

  /// A word for the running agent: it reads it at its next turn.
  Future<void> _steer() async {
    final message = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surface,
      builder: (_) => const _InstructionSheet(
        title: 'Tell the agent',
        explanation: 'The agent reads it at its next turn, without stopping the run.',
        hint: 'What should it know or change?',
        button: 'Send',
      ),
    );
    if (message == null || !mounted) return;
    await _move(McpOffer(id: 'steer', label: context.tr('Tell the agent'), tool: 'specrails_runs', args: {'action': 'steer', 'ref': widget.jobId, 'project': widget.projectId, 'message': message}));
  }

  bool get _canSteer => _running && (ref.read(mobileCapabilitiesProvider).value?.canMcp('specrails_runs', 'steer') ?? false);

  Future<void> _cancel() async {
    if (demoGuard(context, ref)) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog.adaptive(
        title: AppText('Stop the run?'),
        content: AppText('The current execution stops; what it already changed stays.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: AppText('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: AppText('Stop', style: TextStyle(color: context.colors.danger))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    HapticFeedback.mediumImpact();
    final ok = await ref.read(repoProvider)?.cancelJob(widget.projectId, widget.jobId) ?? false;
    if (mounted && !ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText('Could not stop the run. Try again.')));
    }
    _refreshJob();
  }

  @override
  Widget build(BuildContext context) {
    final job = _job;
    final c = context.colors;
    final subtitle = job == null
        ? null
        : [context.tr(_statusWord(job.status)), if (job.durationMs != null) shortDuration(job.durationMs), if (job.costUsd != null) shortCost(job.costUsd)].join(' · ');
    final body = !_loaded
        ? const Center(child: CircularProgressIndicator.adaptive())
        : NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollUpdateNotification && n.dragDetails != null) {
                final atEnd = n.metrics.extentAfter < 48;
                if (atEnd != _follow) setState(() => _follow = atEnd);
                if (atEnd && _unseen > 0) setState(() => _unseen = 0);
              }
              return false;
            },
            child: ListView(
              key: const ValueKey('job-log'),
              controller: _scroll,
              primary: false,
              padding: const EdgeInsets.fromLTRB(0, 12, 0, 96),
              children: [
                if (job != null)
                  _inset(_Outcome(
                    job: job,
                    log: _log,
                    onShowStep: _showStep,
                    onWhy: () => showRunDiagnosis(context, ref, projectId: widget.projectId, jobId: widget.jobId),
                    moves: _shownMoves,
                    recommended: _moves.recommended,
                    hold: _moves.hold,
                    busy: _moving,
                    onMove: _move,
                    onInstruct: _continueWith,
                    takesInstruction: _takesInstruction,
                    onSteer: _running && (ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_runs', 'steer') ?? false) ? _steer : null,
                  )),
                if (job != null) _inset(_Metrics(job: job, log: _log)),
                if (_log.steps.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _inset(AppSegmented<int>(
                    key: const ValueKey('job-mode'),
                    segments: {0: context.tr('Summary'), 1: context.tr('Log')},
                    value: _mode,
                    onChanged: (v) => setState(() => _mode = _lastMode = v),
                  )),
                  const SizedBox(height: 12),
                ],
                if (_log.steps.isEmpty && _log.setup.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
                    child: AppText(_running ? 'Waiting for output…' : 'This run left no output.', textAlign: TextAlign.center, style: TextStyle(color: c.textMuted)),
                  )
                else if (_log.steps.isEmpty)
                  ..._lines(_log.setup).map(_inset)
                else if (_mode == 0)
                  ..._summary()
                else
                  ..._logView().map(_inset),
              ],
            ),
          );
    return PrimaryScrollController(
      // The status bar tap scrolls the log back to the top, as on iOS.
      controller: _scroll,
      child: Scaffold(
        appBar: AppNavBar(floating: true, 
          title: Text(_title(job)),
          subtitle: subtitle,
          subtitleColor: job == null ? null : _statusColor(context, job.status),
          actions: [
            if (job != null)
              IconButton(key: const ValueKey('job-actions'), tooltip: context.tr('Run actions'), onPressed: _actions, icon: Icon(moreIcon(context))),
          ],
        ),
        body: Stack(children: [
          Positioned.fill(child: body),
          // Back to the newest line (live runs), or a moment's "Copied".
          Positioned(
            left: 0,
            right: 0,
            bottom: 18,
            child: SafeArea(
              top: false,
              child: Center(
                child: _copied
                    ? _Pill(icon: isApple(context) ? CupertinoIcons.checkmark_alt : Icons.check, text: context.tr('Copied'))
                    : AnimatedScale(
                        scale: _mode == 1 && !_follow && _running ? 1 : .6,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutBack,
                        child: AnimatedOpacity(
                          opacity: _mode == 1 && !_follow && _running ? 1 : 0,
                          duration: const Duration(milliseconds: 160),
                          child: IgnorePointer(
                            ignoring: !(_mode == 1 && !_follow && _running),
                            child: _Pill(
                              key: const ValueKey('job-follow'),
                              icon: isApple(context) ? CupertinoIcons.arrow_down : Icons.arrow_downward,
                              text: _unseen > 0 ? context.trf('{n} new · Live', {'n': _unseen}) : context.tr('Latest · Live'),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _follow = true;
                                  _unseen = 0;
                                  final current = _log.current;
                                  if (current != null) _open = {...?_open, _log.steps.indexOf(current)};
                                });
                                _toEnd();
                              },
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _inset(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: child);

  // ─── Summary: one row per step ─────────────────────────────────────────────

  List<Widget> _summary() {
    final c = context.colors;
    return [
      AppListSection(children: [
        for (final step in _log.steps)
          AppListTile(
            key: ValueKey('job-step-row-${step.index}-${_log.steps.indexOf(step)}'),
            leading: _StepIcon(status: step.status),
            title: Text(step.title.isEmpty ? context.tr('Step') : step.title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              step.problem != null ? _eventWords(context, step.problem!).$1 : (step.said ?? _lineCount(context, step.lines.length)),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: step.problem != null ? _toneColor(context, step.problem!.tone) : c.textMuted),
            ),
            trailing: Text(shortDuration(step.durationMs), style: TextStyle(fontSize: 13, color: c.textMuted, fontFeatures: const [FontFeature.tabularFigures()])),
            onTap: () => _showStep(step),
          ),
      ]),
    ];
  }

  // ─── Log: steps as folding sections ────────────────────────────────────────

  List<Widget> _logView() {
    final open = _open ?? {};
    final allOpen = open.length == _log.steps.length;
    return [
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          key: const ValueKey('job-fold-all'),
          onPressed: () => setState(() => _open = allOpen ? {} : {for (var i = 0; i < _log.steps.length; i++) i}),
          child: AppText(allOpen ? 'Collapse all' : 'Expand all'),
        ),
      ),
      if (_log.earlier > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            context.trf('{n} earlier lines stay on Desktop', {'n': _log.earlier}),
            key: const ValueKey('job-log-earlier'),
            style: TextStyle(fontSize: 13, color: context.colors.textMuted),
          ),
        ),
      if (_log.setup.isNotEmpty) _Section(
        key: const ValueKey('job-step-setup'),
        header: _StepHeader(title: context.tr('Preparation'), status: 'ok', count: _log.setup.length, open: open.contains(-1)),
        open: open.contains(-1),
        onToggle: () => setState(() => _open = open.contains(-1) ? (open..remove(-1)) : {...open, -1}),
        children: _lines(_log.setup),
      ),
      for (final (i, step) in _log.steps.indexed)
        _Section(
          key: _stepKeys.putIfAbsent(i, GlobalKey.new),
          header: _StepHeader(title: step.title.isEmpty ? context.tr('Step') : step.title, status: step.status, count: step.lines.length, duration: step.durationMs, open: open.contains(i)),
          open: open.contains(i),
          onToggle: () {
            HapticFeedback.selectionClick();
            setState(() {
              _open = open.contains(i) ? (open..remove(i)) : {...open, i};
              _follow = false;
            });
          },
          children: _lines(step.lines),
        ),
    ];
  }

  List<Widget> _lines(List<RunLine> lines) => [
    for (final line in lines)
      _LineView(
        line: line,
        expanded: _expanded.contains(line),
        onExpand: () => setState(() => _expanded.add(line)),
        onCopy: () => _copy(line.raw),
      ),
  ];
}

// ─── Widgets ─────────────────────────────────────────────────────────────────

String _lineCount(BuildContext context, int n) => n == 1 ? context.tr('One line') : context.trf('{n} lines', {'n': n});

Color? _statusColor(BuildContext context, String status) => switch (status) {
  'running' || 'queued' => context.colors.info,
  'failed' || 'error' => context.colors.danger,
  'completed' || 'succeeded' || 'success' => context.colors.success,
  _ => null,
};

Color _toneColor(BuildContext context, RunLineTone tone) => switch (tone) {
  RunLineTone.danger => context.colors.danger,
  RunLineTone.warning => context.colors.warning,
  RunLineTone.success => context.colors.success,
  RunLineTone.normal => context.colors.textMuted,
};

/// A runtime event in words: "Blocked at check" + its detail.
(String, String?) _eventWords(BuildContext context, RunLine line) {
  final m = RegExp(r'^([a-z_\-]+)(?::\s*(.*))?$', dotAll: true).firstMatch(line.text);
  if (m == null) return (line.text, null);
  final name = m.group(1)!;
  final rest = (m.group(2) ?? '').trim();
  // "check — no verification command…": the step, then why.
  final parts = rest.split(RegExp(r'\s+—\s+'));
  final what = parts.first;
  final why = parts.length > 1 ? parts.sublist(1).join(' — ') : null;
  final key = switch (name) {
    'step_started' => 'Started {step}',
    'step_succeeded' => 'Finished {step}',
    'step_blocked' => 'Blocked at {step}',
    'step_failed' => 'Failed at {step}',
    'step_stalled' => 'Stalled at {step}',
    'step_skipped' => 'Skipped {step}',
    _ => null,
  };
  if (key == null) return (rest.isEmpty ? name.replaceAll('_', ' ') : '${name.replaceAll('_', ' ')}: $rest', null);
  return (context.trf(key, {'step': what}), why);
}

/// The words for the agent a run continues with (the sheet owns its field:
/// it outlives the call that opened it while it slides away).
class _InstructionSheet extends StatefulWidget {
  final String title, explanation, hint, button;
  const _InstructionSheet({
    this.title = 'Continue with an instruction',
    this.explanation = 'The run goes on from where it stopped, with your words for the agent.',
    this.hint = 'What should it do differently?',
    this.button = 'Continue',
  });
  @override
  State<_InstructionSheet> createState() => _InstructionSheetState();
}

class _InstructionSheetState extends State<_InstructionSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppText(widget.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        AppText(widget.explanation, style: TextStyle(color: context.colors.textMuted)),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey('run-instruction'),
          controller: _text,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          maxLength: 4000,
          decoration: InputDecoration(hintText: context.tr(widget.hint)),
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder(
          valueListenable: _text,
          builder: (_, value, _) => FilledButton(
            key: const ValueKey('run-instruction-send'),
            onPressed: value.text.trim().isEmpty ? null : () => Navigator.pop(context, value.text.trim()),
            child: AppText(widget.button),
          ),
        ),
      ],
    ),
  );
}

class _Outcome extends ConsumerWidget {
  final Job job;
  final RunLog log;
  final ValueChanged<RunStep> onShowStep;
  final VoidCallback onWhy;

  /// What the run lets the person do now, Desktop's [recommended] first.
  final List<McpOffer> moves;
  final String? recommended;

  /// Why a live run waits (a usage limit…).
  final String? hold;
  final bool busy;
  final ValueChanged<McpOffer> onMove, onInstruct;
  final bool Function(McpOffer) takesInstruction;

  /// A live run: a word for its agent (steer).
  final VoidCallback? onSteer;
  const _Outcome({
    required this.job,
    required this.log,
    required this.onShowStep,
    required this.onWhy,
    this.moves = const [],
    this.recommended,
    this.hold,
    this.busy = false,
    required this.onMove,
    required this.onInstruct,
    required this.takesInstruction,
    this.onSteer,
  });

  /// The run's moves as a column of buttons: the recommended one filled.
  Widget? _movesOf(BuildContext context) {
    if (moves.isEmpty) return null;
    final ordered = [...moves.where((m) => m.id == recommended), ...moves.where((m) => m.id != recommended)];
    final instruct = ordered.where(takesInstruction).firstOrNull;
    Widget button(McpOffer m, {bool primary = false, String? label, VoidCallback? onTap}) {
      final text = Text(label ?? m.label, textAlign: TextAlign.center);
      final press = busy ? null : (onTap ?? () => onMove(m));
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: primary
            ? FilledButton(key: ValueKey('run-move-${m.id}'), onPressed: press, child: text)
            : OutlinedButton(key: ValueKey('run-move-${label == null ? m.id : '${m.id}-instruct'}'), onPressed: press, child: text),
      );
    }
    final first = ordered.first;
    return Column(
      key: const ValueKey('run-moves'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        button(first, primary: first.id == recommended),
        if (first.id == recommended && first.effect != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(first.effect!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: context.colors.textMuted)),
          ),
        if (instruct != null) button(instruct, label: context.tr('Continue with an instruction'), onTap: () => onInstruct(instruct)),
        for (final m in ordered.skip(1)) button(m),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final apple = isApple(context);
    final troubled = log.troubled;
    final running = job.status == 'running' || job.status == 'queued';
    final failed = const {'failed', 'error', 'canceled', 'cancelled', 'stopped'}.contains(job.status) || (!running && troubled != null);
    if (running) {
      final current = log.current;
      return _card(
        context,
        tone: troubled != null ? c.warning : c.info,
        icon: troubled != null ? (apple ? CupertinoIcons.exclamationmark_triangle : Icons.warning_amber_rounded) : (apple ? CupertinoIcons.play_circle : Icons.play_circle_outline),
        title: troubled != null
            ? context.trf('Blocked at {step}', {'step': troubled.title})
            : current == null
            ? context.tr('Running')
            : context.trf('Running {step} · step {n}', {'step': current.title, 'n': log.steps.length}),
        detail: troubled?.problem == null ? hold : _eventWords(context, troubled!.problem!).$2,
        actions: [
          if (troubled != null) _action(context, 'Show in log', () => onShowStep(troubled), primary: moves.isEmpty),
          if (onSteer != null) _action(context, 'Tell the agent', onSteer!),
        ],
        below: _movesOf(context),
      );
    }
    if (!failed) {
      return _card(
        context,
        tone: c.success,
        icon: apple ? CupertinoIcons.checkmark_circle : Icons.check_circle_outline,
        title: context.tr('Completed'),
        detail: log.steps.isEmpty ? null : context.trf('{n} steps', {'n': log.steps.length}),
      );
    }
    final diagnosis = job.failureDiagnosis;
    final where = troubled?.title ?? (diagnosis?['phase'] is String ? diagnosis!['phase'] as String : null);
    final cause = log.requiredAction ??
        (troubled?.problem == null ? null : _eventWords(context, troubled!.problem!).$2) ??
        (diagnosis?['detail'] is String ? diagnosis!['detail'] as String : null) ??
        log.reasons.firstOrNull;
    final canDiagnose = ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_runs', 'diagnose') ?? false;
    final stopped = const {'canceled', 'cancelled', 'stopped'}.contains(job.status);
    return _card(
      context,
      key: const ValueKey('job-outcome'),
      tone: stopped ? c.warning : c.danger,
      icon: stopped ? (apple ? CupertinoIcons.stop_circle : Icons.stop_circle_outlined) : (apple ? CupertinoIcons.xmark_circle : Icons.error_outline),
      title: where == null ? context.tr(stopped ? 'Stopped' : 'Failed') : context.trf(stopped ? 'Stopped at {step}' : 'Stopped at {step}', {'step': where}),
      detail: cause,
      actions: [
        if (troubled != null) _action(context, 'Show in log', () => onShowStep(troubled), primary: moves.isEmpty),
        if (canDiagnose) _action(context, 'Why it stopped', onWhy, primary: troubled == null && moves.isEmpty),
      ],
      below: _movesOf(context),
    );
  }

  Widget _action(BuildContext context, String label, VoidCallback onTap, {bool primary = false}) => Padding(
    padding: const EdgeInsets.only(right: 8, top: 12),
    child: primary
        ? FilledButton(onPressed: onTap, style: FilledButton.styleFrom(visualDensity: VisualDensity.compact), child: AppText(label))
        : OutlinedButton(onPressed: onTap, style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact), child: AppText(label)),
  );

  Widget _card(BuildContext context, {Key? key, required Color tone, required IconData icon, required String title, String? detail, List<Widget> actions = const [], Widget? below}) {
    final c = context.colors;
    return Container(
      key: key,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tone.withValues(alpha: .3)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: tone, size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.textPrimary))),
        ]),
        if (detail != null && detail.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(detail, style: TextStyle(fontSize: 15, height: 1.35, color: c.textPrimary)),
        ],
        if (actions.isNotEmpty) Wrap(children: actions),
        ?below,
      ]),
    );
  }
}

/// Only what the run recorded: no "—" tiles. A Core run reports no turns;
/// its model can differ per role.
class _Metrics extends StatelessWidget {
  final Job job;
  final RunLog log;
  const _Metrics({required this.job, required this.log});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final model = job.model ?? log.model;
    final turns = job.numTurns ?? log.turns;
    final items = <(String, String)>[
      if (job.costUsd != null) ('Cost', shortCost(job.costUsd)),
      if (job.durationMs != null) ('Duration', shortDuration(job.durationMs)),
      if (model != null) ('Model', model) else if (log.modelByRole) ('Model', context.tr('By role')),
      if (turns != null) ('Turns', '$turns'),
      if (log.steps.isNotEmpty) ('Steps', '${log.steps.length}'),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Wrap(
        spacing: 22,
        runSpacing: 10,
        children: [
          for (final (label, value) in items)
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              AppText(label, style: TextStyle(fontSize: 12, color: c.textMuted)),
              const SizedBox(height: 2),
              Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.textPrimary, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
        ],
      ),
    );
  }
}

class _StepIcon extends StatelessWidget {
  final String status;
  const _StepIcon({required this.status});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    if (status == 'running') {
      return SizedBox(width: 20, height: 20, child: Center(child: apple ? const CupertinoActivityIndicator(radius: 8) : const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))));
    }
    final (icon, color) = switch (status) {
      'ok' => (apple ? CupertinoIcons.checkmark_circle_fill : Icons.check_circle, c.success),
      'failed' => (apple ? CupertinoIcons.xmark_circle_fill : Icons.cancel, c.danger),
      'blocked' || 'stalled' => (apple ? CupertinoIcons.exclamationmark_circle_fill : Icons.error, c.warning),
      'paused' => (apple ? CupertinoIcons.pause_circle_fill : Icons.pause_circle, c.warning),
      _ => (apple ? CupertinoIcons.minus_circle : Icons.remove_circle_outline, c.textMuted),
    };
    return Icon(icon, size: 20, color: color);
  }
}

class _StepHeader extends StatelessWidget {
  final String title;
  final String status;
  final int count;
  final int? duration;
  final bool open;
  const _StepHeader({required this.title, required this.status, required this.count, this.duration, required this.open});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final reduce = MediaQuery.of(context).disableAnimations;
    return Row(children: [
      _StepIcon(status: status),
      const SizedBox(width: 10),
      Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.textPrimary))),
      Text(
        [if (duration != null) shortDuration(duration), _lineCount(context, count)].join(' · '),
        style: TextStyle(fontSize: 13, color: c.textMuted, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
      const SizedBox(width: 6),
      AnimatedRotation(
        turns: open ? .25 : 0,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
        child: Icon(isApple(context) ? CupertinoIcons.chevron_forward : Icons.chevron_right, size: 16, color: c.textMuted),
      ),
    ]);
  }
}

/// A step: its header (a tap folds it) and, open, its lines.
class _Section extends StatelessWidget {
  final Widget header;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> children;
  const _Section({super.key, required this.header, required this.open, required this.onToggle, required this.children});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onToggle,
              child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 12, 12), child: header),
            ),
          ),
          AnimatedSize(
            duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ]),
      ),
    );
  }
}

/// One line, by kind: the agent's prose in body text (long turns folded),
/// tool and shell calls on one monospace line (a tap shows all of it), the
/// runtime's events in words with their tone, notes dimmed. A long press
/// copies any line.
class _LineView extends StatelessWidget {
  final RunLine line;
  final bool expanded;
  final VoidCallback onExpand;
  final VoidCallback onCopy;
  const _LineView({required this.line, required this.expanded, required this.onExpand, required this.onCopy});

  static const _fold = 420;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    Widget wrap(Widget child, {VoidCallback? onTap}) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onCopy,
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: child),
    );
    switch (line.kind) {
      case RunLineKind.prose:
      case RunLineKind.result:
        final long = line.text.length > _fold && !expanded;
        final text = long ? '${line.text.substring(0, _fold).trimRight()}…' : line.text;
        return wrap(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (line.role != null) Text(line.role!, style: TextStyle(fontSize: 12, color: c.textMuted, fontWeight: FontWeight.w600)),
          MarkdownBody(
            data: text,
            styleSheet: MarkdownStyleSheet(
              p: TextStyle(fontSize: apple ? 16 : 15, height: 1.4, color: line.kind == RunLineKind.result ? c.success : c.textPrimary),
              code: TextStyle(fontSize: 13, fontFamily: monoFont, fontFamilyFallback: monoFallback, color: c.info),
              listBullet: TextStyle(fontSize: 15, color: c.textPrimary),
              blockSpacing: 10,
            ),
          ),
          if (long)
            TextButton(onPressed: onExpand, style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact), child: AppText('Show more')),
        ]));
      case RunLineKind.tool:
        return wrap(
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(line.verb == 'shell' || line.verb == 'exec' ? (apple ? CupertinoIcons.chevron_left_slash_chevron_right : Icons.terminal) : (apple ? CupertinoIcons.wrench : Icons.build_outlined), size: 14, color: c.textMuted),
            ),
            const SizedBox(width: 8),
            if (line.role != null) ...[
              Text(line.role!, style: TextStyle(fontSize: 12, color: c.textMuted, fontWeight: FontWeight.w600)),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                line.text.isEmpty ? (line.verb ?? '') : line.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback, fontSize: 12.5, color: c.textPrimary.withValues(alpha: .85)),
              ),
            ),
          ]),
          onTap: () => _showFull(context),
        );
      case RunLineKind.event:
        final (words, why) = _eventWords(context, line);
        final color = _toneColor(context, line.tone);
        final strong = line.tone != RunLineTone.normal;
        return wrap(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              strong ? (apple ? CupertinoIcons.exclamationmark_triangle_fill : Icons.warning_rounded) : (apple ? CupertinoIcons.circle_fill : Icons.circle),
              size: strong ? 15 : 6,
              color: color,
            ),
          ),
          SizedBox(width: strong ? 8 : 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(words, style: TextStyle(fontSize: 14, fontWeight: strong ? FontWeight.w600 : FontWeight.w500, color: strong ? color : c.textMuted)),
            if (why != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(why, style: TextStyle(fontSize: 14, height: 1.35, color: c.textPrimary))),
          ])),
        ]));
      case RunLineKind.note:
        return wrap(Text(line.text, style: TextStyle(fontSize: 13.5, height: 1.35, color: c.textMuted)));
    }
  }

  void _showFull(BuildContext context) {
    final c = context.colors;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .7),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(20), children: [
            Text([if (line.role != null) line.role!, if (line.verb != null) line.verb!].join(' · '), style: TextStyle(fontSize: 13, color: c.textMuted, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            SelectableText(line.text, style: TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback, fontSize: 13, height: 1.45, color: c.textPrimary)),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: () {
                  Navigator.pop(ctx);
                  onCopy();
                },
                icon: Icon(isApple(ctx) ? CupertinoIcons.doc_on_doc : Icons.copy_outlined, size: 18),
                label: AppText('Copy'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  const _Pill({super.key, required this.icon, required this.text, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: c.surfaceAlt,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: c.border, width: 0.5),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 12, offset: Offset(0, 4))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: c.textPrimary),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.textPrimary)),
        ]),
      ),
    );
  }
}
