import '../../data/models.dart';

/// What a log line is, so each kind reads differently: the agent's prose, a
/// tool or shell call, the runtime's own events, and plain notes.
enum RunLineKind { prose, result, tool, event, note }

/// How loud a line is: a blocked or failed step stands out.
enum RunLineTone { normal, success, warning, danger }

class RunLine {
  final RunLineKind kind;

  /// The agent role that wrote it (`fixer`, `deriver`…), when the line says.
  final String? role;

  /// Tool lines: `tool`, `shell`, `exec`…
  final String? verb;

  /// What the line says, without its `[role]` prefix.
  final String text;
  final RunLineTone tone;
  const RunLine(this.kind, this.text, {this.role, this.verb, this.tone = RunLineTone.normal});

  /// The whole line as it was written (copy).
  String get raw => role == null ? (verb == null ? text : '$verb $text') : '[$role] ${verb == null ? text : '$verb $text'}';
}

final _runtimeLine = RegExp(r'^\[runtime\]\s+([a-z_\-]+)(?::\s*(.*))?$', dotAll: true);
final _roleTool = RegExp(r'^\[([\w\-]+)\]\s+(tool|shell|exec|read|write|edit)\b\s*(.*)$', dotAll: true);
final _bracketTool = RegExp(r'^\[(tool|exec)[:\]]?\s*(.*?)\]?\s*(.*)$', dotAll: true);
final _roleProse = RegExp(r'^\[([\w\-]+)\]\s+(.*)$', dotAll: true);

/// Reads one display line of the log (`log` events and the live tail) as the
/// app shows it. [fromAgent]: an `assistant`/`result` event (always prose).
RunLine classifyRunLine(String line, {String type = 'log'}) {
  final text = line.trim();
  if (type == 'assistant') return RunLine(RunLineKind.prose, text);
  if (type == 'result') return RunLine(RunLineKind.result, text, tone: RunLineTone.success);
  final runtime = _runtimeLine.firstMatch(text);
  if (runtime != null) {
    final name = runtime.group(1)!;
    final detail = (runtime.group(2) ?? '').trim();
    final tone = name.contains('fail') || name.contains('error')
        ? RunLineTone.danger
        : name.contains('block') || name.contains('stall') || name.contains('pause')
        ? RunLineTone.warning
        : RunLineTone.normal;
    return RunLine(RunLineKind.event, detail.isEmpty ? name : '$name: $detail', role: 'runtime', tone: tone);
  }
  final tool = _roleTool.firstMatch(text);
  if (tool != null) return RunLine(RunLineKind.tool, tool.group(3)!.trim(), role: tool.group(1), verb: tool.group(2));
  if (text.startsWith('[tool') || text.startsWith('[exec')) {
    final m = _bracketTool.firstMatch(text);
    return RunLine(RunLineKind.tool, m == null ? text : '${m.group(2)} ${m.group(3)}'.trim(), verb: m?.group(1) ?? 'tool');
  }
  final prose = _roleProse.firstMatch(text);
  if (prose != null) return RunLine(RunLineKind.prose, prose.group(2)!.trim(), role: prose.group(1));
  // Agent words come as assistant events; the rest is the runtime's narration.
  return RunLine(type == 'user' ? RunLineKind.tool : RunLineKind.note, text, verb: type == 'user' ? 'output' : null);
}

/// One step of the run (`loop_step` … `loop_step_end`) with its lines.
class RunStep {
  final int index;
  final String title;
  final String kind;

  /// `running` until it ends; then `ok`, `failed`, `blocked`, `stalled`,
  /// `paused` or `interrupted`.
  String status;
  int? durationMs;
  final List<RunLine> lines = [];
  RunStep({required this.index, required this.title, required this.kind, this.status = 'running'});

  bool get troubled => status == 'failed' || status == 'blocked' || status == 'stalled' || status == 'interrupted';

  /// What the agent last said in this step (the summary line).
  String? get said {
    for (final line in lines.reversed) {
      if (line.kind == RunLineKind.prose || line.kind == RunLineKind.result) {
        final first = line.text.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
        if (first.isNotEmpty) return first.replaceAll(RegExp(r'[*_`#>]'), '').trim();
      }
    }
    return null;
  }

  /// The blocked/failed runtime line that ended it, if any.
  RunLine? get problem {
    for (final line in lines.reversed) {
      if (line.kind == RunLineKind.event && line.tone != RunLineTone.normal) return line;
    }
    return null;
  }
}

/// The run's log as the app shows it: the lines before the first step
/// (setup), the steps, and what the run reported when it closed.
class RunLog {
  final List<RunLine> setup = [];
  final List<RunStep> steps = [];

  /// The engine's model (`loop_graph`), or each role's (`Role route: p/m`).
  String? graphModel;
  final Set<String> roleModels = {};

  /// `loop_completion`: turns, steps, the close's reasons and blocker.
  int? turns;
  int? stepCount;
  List<String> reasons = const [];
  String? requiredAction;

  /// Events at the start of the run that stayed on Desktop (a very long log
  /// is read up to a cap).
  int earlier = 0;

  RunStep? get current => steps.isEmpty ? null : steps.last;

  /// The step that stopped the run: the last troubled one.
  RunStep? get troubled {
    for (final step in steps.reversed) {
      if (step.troubled) return step;
    }
    return null;
  }

  /// The model to show: the run's, or the roles' when they agree.
  String? get model => graphModel ?? (roleModels.length == 1 ? roleModels.first : null);
  bool get modelByRole => graphModel == null && roleModels.length > 1;

  /// Adds a live line (the gateway's `log_batch`) to the current step.
  void addLine(RunLine line) {
    _noteModel(line);
    if (line.kind == RunLineKind.event && line.role == 'runtime') _applyRuntime(line);
    (current?.lines ?? setup).add(line);
  }

  void _noteModel(RunLine line) {
    final route = RegExp(r'Role route:\s*([\w\-]+)/([\w.\-]+)').firstMatch(line.text) ??
        RegExp(r'^[\w\-]+:\s*([\w\-]+)/([\w.\-]+)\s*·').firstMatch(line.text);
    if (route != null) roleModels.add('${route.group(1)}/${route.group(2)}');
  }

  /// `step_blocked: check — …` marks the step blocked even before it ends.
  void _applyRuntime(RunLine line) {
    final step = current;
    if (step == null) return;
    if (line.text.startsWith('step_blocked')) step.status = 'blocked';
    if (line.text.startsWith('step_failed') && step.status == 'running') step.status = 'failed';
  }

  /// Groups a run's events by step, as Desktop's loop log does
  /// (`groupByLoopStep`), dropping the consecutive duplicate a log row makes
  /// of the assistant event before it.
  static RunLog fromEvents(List<JobEvent> events) {
    final log = RunLog();
    String? previous;
    for (final e in events) {
      final p = e.payload;
      switch (e.type) {
        case 'loop_graph':
          if (p?['model'] is String && (p!['model'] as String).isNotEmpty) log.graphModel = p['model'] as String;
          continue;
        case 'loop_step':
          if (p?['index'] is! num) continue;
          log.steps.add(RunStep(index: (p!['index'] as num).toInt(), title: cleanStepTitle('${p['title'] ?? ''}'), kind: '${p['kind'] ?? 'ai-step'}'));
          continue;
        case 'loop_step_end':
          if (p?['index'] is! num) continue;
          final index = (p!['index'] as num).toInt();
          for (final step in log.steps.reversed) {
            if (step.index != index) continue;
            final status = '${p['status'] ?? 'ok'}';
            // A step the runtime already reported blocked stays blocked.
            if (!(step.status == 'blocked' && status == 'ok')) step.status = status;
            step.durationMs = p['durationMs'] is num ? (p['durationMs'] as num).toInt() : null;
            break;
          }
          continue;
        case 'loop_completion':
          if (p == null) continue;
          log.turns = p['turns'] is num ? (p['turns'] as num).toInt() : null;
          log.stepCount = p['steps'] is num ? (p['steps'] as num).toInt() : null;
          final completion = p['completion'] is Map ? p['completion'] as Map : null;
          log.reasons = [for (final r in (completion?['reasons'] is List ? completion!['reasons'] as List : const [])) if (r is String && r.isNotEmpty) r];
          final blocker = completion?['blocker'] is Map ? completion!['blocker'] as Map : null;
          if (blocker?['requiredAction'] is String) log.requiredAction = blocker!['requiredAction'] as String;
          continue;
      }
      final text = e.text.trim();
      if (text.isEmpty || text == previous) continue;
      previous = text;
      log.addLine(classifyRunLine(text, type: e.type));
    }
    return log;
  }
}

/// A step title as people read it: no `(iteration 2)` suffix, no ids.
String cleanStepTitle(String title) =>
    title.replaceAll(RegExp(r'\s*[\(\[]?(iteration|iter\.?)\s*\d+[\)\]]?\s*$', caseSensitive: false), '').trim();

/// "2m 4s", "48s", "1h 3m".
String shortDuration(int? ms) {
  if (ms == null) return '';
  final s = (ms / 1000).round();
  if (s >= 3600) return '${s ~/ 3600}h ${(s % 3600) ~/ 60}m';
  if (s >= 60) return '${s ~/ 60}m ${s % 60}s';
  return '${s}s';
}
