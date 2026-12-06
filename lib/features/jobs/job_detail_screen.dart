import '../../data/mission_providers.dart';
import 'run_diagnosis_sheet.dart';
import '../../core/localization.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';

/// Live job view: metadata (status/cost/turns/duration) + the job's event log.
/// Historical events come from GET /jobs/:id; the live tail streams in via the
/// gateway's watch_job → log_batch frames (which carry the actual display text
/// of each new assistant turn). The bare job_event frames carry NO text — they
/// only trigger a metadata refresh, never a log line (rendering them as
/// "• user / • assistant" was pure noise).
class JobDetailScreen extends ConsumerStatefulWidget {
  final String projectId;
  final String jobId;
  const JobDetailScreen({super.key, required this.projectId, required this.jobId});

  @override
  ConsumerState<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _LogEntry {
  final String kind; // 'assistant' | 'user' | 'result' | 'log'
  final String text;
  const _LogEntry(this.kind, this.text);
}

class _JobDetailScreenState extends ConsumerState<JobDetailScreen> {
  Job? _job;
  final List<_LogEntry> _log = [];
  final _scroll = ScrollController();
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final repo = ref.read(repoProvider);
    final detail = await repo?.jobDetail(widget.projectId, widget.jobId);
    if (mounted) {
      setState(() {
        _job = detail?.job;
        _log
          ..clear()
          ..addAll(_fromEvents(detail?.events ?? const []));
      });
      _autoScroll();
    }

    final mgr = ref.read(connectionManagerProvider);
    if (mgr == null) return;
    mgr.watchJob(widget.projectId, widget.jobId);
    _sub = mgr.messages.listen((m) {
      final type = (m['type'] ?? '').toString();
      if (type == 'log_batch' && m['jobId'] == widget.jobId) {
        // Live tail: each line is the display text the desktop extracted from the
        // stream. Assistant turns render as markdown; tool/exec summaries
        // (`[tool: …]` / `[exec…]`) go to the dim log style.
        final lines = ((m['lines'] ?? const []) as List)
            .map((e) => e.toString())
            .where((l) => l.trim().isNotEmpty);
        setState(() => _log.addAll(lines.map((l) =>
            _LogEntry(l.startsWith('[tool:') || l.startsWith('[exec') ? 'log' : 'assistant', l))));
        _autoScroll();
      } else if (type == 'job_event' && m['jobId'] == widget.jobId) {
        // No text in these frames — just refresh metadata when the job reaches
        // its terminal result so status/cost flip without leaving the screen.
        if (m['eventType'] == 'result') _refreshJob();
      } else if (type == 'queue') {
        // Refresh metadata when the queue snapshot changes.
        _refreshJob();
      }
    });
  }

  /// Map historical events to entries, dropping the `log` rows that duplicate
  /// the preceding assistant event (the desktop persists the display text twice:
  /// once as the parsed assistant event, once as a log line).
  List<_LogEntry> _fromEvents(List<JobEvent> events) {
    final out = <_LogEntry>[];
    for (final e in events) {
      final text = e.text.trim();
      if (text.isEmpty) continue;
      if (out.isNotEmpty && out.last.text == text) continue; // consecutive dup
      out.add(_LogEntry(e.type, text));
    }
    return out;
  }

  Future<void> _refreshJob() async {
    final job = await ref.read(repoProvider)?.job(widget.projectId, widget.jobId);
    if (mounted && job != null) setState(() => _job = job);
  }

  void _autoScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    ref.read(connectionManagerProvider)?.unwatchJob();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final job = _job;
    final canCancel = job != null && (job.status == 'running' || job.status == 'queued');
    return Scaffold(
      appBar: AppBar(
        title: const AppText('Job'),
        actions: [
          if (job != null && const {'failed', 'error', 'canceled', 'cancelled', 'stopped'}.contains(job.status) &&
              (ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_runs', 'diagnose') ?? false))
            TextButton.icon(
              key: const ValueKey('job-diagnose'),
              onPressed: () => showRunDiagnosis(context, ref, projectId: widget.projectId, jobId: widget.jobId),
              icon: const Icon(Icons.troubleshoot, size: 18),
              label: const AppText('Why it stopped'),
            ),
          if (canCancel)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: context.colors.danger),
              onPressed: _cancel,
              child: const AppText('Cancel', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
        ],
      ),
      body: Column(
        children: [
          if (job != null) _MetaCard(job: job),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Align(alignment: Alignment.centerLeft, child: Text(context.tr('Log').toUpperCase(), style: TextStyle(color: context.colors.textMuted, fontSize: 12, letterSpacing: 1))),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              decoration: BoxDecoration(color: context.colors.backgroundDeep, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.colors.border)),
              child: _log.isEmpty
                  ? Center(child: AppText('Waiting for output…', style: TextStyle(color: context.colors.textMuted)))
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(12),
                      itemCount: _log.length,
                      itemBuilder: (_, i) => _LogBlock(entry: _log[i]),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _cancel() async {
    if (demoGuard(context, ref)) return;
    final ok = await ref.read(repoProvider)?.cancelJob(widget.projectId, widget.jobId) ?? false;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText(ok ? 'Cancel requested' : 'Cancel failed')));
    }
  }
}

/// One log entry. Assistant/result text renders as markdown (headings, lists,
/// inline code — the agents speak markdown); user/log lines stay dim monospace.
class _LogBlock extends StatelessWidget {
  final _LogEntry entry;
  const _LogBlock({required this.entry});

  static const _clip = 4000;

  @override
  Widget build(BuildContext context) {
    final text = entry.text.length > _clip ? '${entry.text.substring(0, _clip)}…' : entry.text;

    if (entry.kind == 'assistant' || entry.kind == 'result') {
      final accent = entry.kind == 'result' ? context.colors.success : context.colors.primary;
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.only(left: 10),
        decoration: BoxDecoration(border: Border(left: BorderSide(color: accent.withValues(alpha: 0.55), width: 2))),
        child: MarkdownBody(
          data: text,
          shrinkWrap: true,
          softLineBreak: true,
          selectable: true,
          styleSheet: MarkdownStyleSheet(
            p: TextStyle(fontSize: 13, height: 1.45, color: context.colors.textPrimary),
            code: TextStyle(fontSize: 12, fontFamily: 'monospace', color: context.colors.info, backgroundColor: context.colors.textPrimary.withValues(alpha: 0.07)),
            codeblockDecoration: BoxDecoration(color: context.colors.textPrimary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(8)),
            h1: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: context.colors.textPrimary),
            h2: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.colors.textPrimary),
            h3: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: context.colors.textPrimary),
            listBullet: TextStyle(fontSize: 13, color: context.colors.textPrimary),
            blockquote: TextStyle(fontSize: 13, color: context.colors.textMuted, fontStyle: FontStyle.italic),
            horizontalRuleDecoration: BoxDecoration(border: Border(top: BorderSide(color: context.colors.border))),
          ),
        ),
      );
    }

    // user (tool results with text) + raw log lines: dim, monospace, compact.
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(fontFamily: 'monospace', fontSize: 11, height: 1.4, color: context.colors.textMuted),
      ),
    );
  }
}

class _MetaCard extends StatelessWidget {
  final Job job;
  const _MetaCard({required this.job});
  @override
  Widget build(BuildContext context) {
    String dur() {
      final ms = job.durationMs;
      if (ms == null) return '—';
      final s = (ms / 1000).round();
      return s >= 60 ? '${s ~/ 60}m ${s % 60}s' : '${s}s';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(job.command, style: const TextStyle(fontWeight: FontWeight.w600))), StatusPill(job.status)]),
          const SizedBox(height: 12),
          Wrap(spacing: 18, runSpacing: 8, children: [
            _stat(context, 'Cost', shortCost(job.costUsd)),
            _stat(context, 'Turns', '${job.numTurns ?? '—'}'),
            _stat(context, 'Duration', dur()),
            _stat(context, 'Model', job.model ?? '—'),
          ]),
        ]),
      ),
    );
  }

  Widget _stat(BuildContext context, String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AppText(k, style: TextStyle(color: context.colors.textMuted, fontSize: 11)),
        Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
      ]);
}
