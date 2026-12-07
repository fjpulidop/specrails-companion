import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/features/jobs/run_log_model.dart';

JobEvent log(String t) => JobEvent(seq: 0, type: 'log', text: t);
JobEvent step(int i, String title) => JobEvent(seq: 0, type: 'loop_step', text: '', payload: {'index': i, 'title': title, 'kind': 'ai-step'});
JobEvent end(int i, String status) => JobEvent(seq: 0, type: 'loop_step_end', text: '', payload: {'index': i, 'status': status, 'durationMs': 3000});

void main() {
  test('lines read by kind: runtime events, tool calls, role prose, notes', () {
    expect(classifyRunLine('[runtime] step_blocked: check — no verification').tone, RunLineTone.warning);
    expect(classifyRunLine('[runtime] step_started: tag').kind, RunLineKind.event);
    final tool = classifyRunLine('[fixer] shell [path] -lc "git status"');
    expect((tool.kind, tool.role, tool.verb), (RunLineKind.tool, 'fixer', 'shell'));
    expect(classifyRunLine('[tool: Read] {"file_path":"a.ts"}').kind, RunLineKind.tool);
    expect(classifyRunLine('Role route: codex/gpt-6.2-sol — base').kind, RunLineKind.note);
    expect(classifyRunLine('Done.', type: 'assistant').kind, RunLineKind.prose);
  });

  test('the log groups by step; a blocked step stays blocked and the close gives the way out', () {
    final run = RunLog.fromEvents([
      log('Role route: codex/gpt-6.2-sol — base'),
      step(0, 'derive'),
      log('[deriver] tool status'),
      end(0, 'ok'),
      step(1, 'check (iteration 1)'),
      log('[runtime] step_blocked: check — no verification command is configured'),
      end(1, 'ok'),
      JobEvent(seq: 0, type: 'loop_completion', text: '', payload: {'turns': null, 'steps': 2, 'completion': {'reasons': ['no check'], 'blocker': {'requiredAction': 'Add a test script.'}}}),
    ]);
    expect(run.setup, hasLength(1));
    expect(run.steps.map((s) => s.title), ['derive', 'check']);
    expect(run.steps.first.status, 'ok');
    expect(run.steps.last.status, 'blocked');
    expect(run.troubled?.title, 'check');
    expect(run.requiredAction, 'Add a test script.');
    expect(run.turns, isNull);
    expect(run.model, 'codex/gpt-6.2-sol');
  });

  test('several role models read as "by role"; a duplicate log row of an agent turn is dropped', () {
    final run = RunLog.fromEvents([
      log('Role route: codex/a — x'),
      log('Role route: claude/b — y'),
      JobEvent(seq: 0, type: 'assistant', text: 'Hi'),
      log('Hi'),
    ]);
    expect(run.model, isNull);
    expect(run.modelByRole, isTrue);
    expect(run.setup.where((l) => l.text == 'Hi'), hasLength(1));
  });
}
