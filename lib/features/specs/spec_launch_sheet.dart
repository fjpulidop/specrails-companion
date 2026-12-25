import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/intent_providers.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../../data/providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_repository.dart';
import 'spec_actions.dart';
import 'spec_limit_field.dart';
import 'spec_ui.dart';
import 'spec_words.dart';

/// What the sheet is opened for: launching a saved Spec on a rail, sending a
/// stopped one off again with more margin, or only changing its rules.
enum SpecLaunchPurpose { launch, relaunch, rules }

/// The conversation a Spec is built in: the one that defined it, the one it
/// is shown in, or, for a Spec that never had one, a new mission of its
/// project that holds only the Spec. Null when none could be made.
Future<String?> missionForSpec(WidgetRef ref, String pid, SpecRecord record, String? shownIn) async {
  if (record.conversationId != null) return record.conversationId;
  if (shownIn != null) return shownIn;
  final missions = ref.read(missionRepositoryProvider);
  if (missions == null) return null;
  final providers = await ref.read(projectProvidersProvider(pid).future);
  return missions.create(pid, provider: providers.isEmpty ? 'claude' : providers.first);
}

/// Launching a Spec on a rail: the agent builds it with nobody present, until
/// it is delivered or a rule stops it. The rules are set here, by the person,
/// before it goes. True when it went through; [onStarted] gets its mission.
///
/// [agree]: it is still an Intent, and sending it off is the person's yes to
/// it. [reason]: why they are asked now, when it is not because they wanted to.
Future<bool> showSpecLaunchSheet(
  BuildContext context, {
  required String projectId,
  required SpecStanding standing,
  String? missionId,
  SpecLaunchPurpose purpose = SpecLaunchPurpose.launch,
  ValueChanged<String>? onStarted,
  Future<AgreeOutcome?> Function()? agree,
  String? reason,
}) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.colors.background,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: _LaunchSheet(projectId: projectId, standing: standing, missionId: missionId, purpose: purpose, onStarted: onStarted, agree: agree, reason: reason),
    ),
  );
  return done == true;
}

class _LaunchSheet extends ConsumerStatefulWidget {
  final String projectId;
  final SpecStanding standing;
  final String? missionId;
  final SpecLaunchPurpose purpose;
  final ValueChanged<String>? onStarted;
  final Future<AgreeOutcome?> Function()? agree;
  final String? reason;
  const _LaunchSheet({required this.projectId, required this.standing, this.missionId, required this.purpose, this.onStarted, this.agree, this.reason});

  @override
  ConsumerState<_LaunchSheet> createState() => _LaunchSheetState();
}

class _LaunchSheetState extends ConsumerState<_LaunchSheet> {
  late SpecRules _rules = widget.standing.rules;
  late final _minutes = TextEditingController(text: _figure(widget.standing.rules.minutes));
  late final _spend = TextEditingController(text: _figure(widget.standing.rules.spendUsd));
  bool _forProject = false, _busy = false;

  /// Why the last try did not go through, told here: the sheet covers the foot of the screen.
  String? _failure;

  static String _figure(double? value) => figureText(value);

  @override
  void dispose() {
    _minutes.dispose();
    _spend.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final pid = widget.projectId, id = widget.standing.record.id;
    setState(() {
      _busy = true;
      _failure = null;
    });
    String? mission;
    final env = await runSpecAction(
      context,
      ref,
      pid,
      (repo) async {
        final written = await _writeRules(repo, pid, id);
        if (written != null && !written.ok) return written;
        if (widget.purpose == SpecLaunchPurpose.rules || widget.agree != null) return written ?? McpEnvelope.fromJson({'v': 2, 'ok': true});
        mission = await missionForSpec(ref, pid, widget.standing.record, widget.missionId);
        return repo.start(pid, id, 'alone', conversation: mission);
      },
      onFailure: (message) {
        if (mounted) setState(() => _failure = message);
      },
    );
    if (!mounted) return;
    // With its rules written. Whatever came of the yes is told over its card.
    if (env != null && widget.agree != null) await widget.agree!();
    if (!mounted) return;
    setState(() => _busy = false);
    if (env == null) return;
    Navigator.pop(context, true);
    if (mission != null) widget.onStarted?.call(mission!);
  }

  /// Writes each rule that moved: for this Spec, or as the project's own (and
  /// then this Spec simply follows it). Stops at the first refusal.
  Future<McpEnvelope?> _writeRules(SpecRepository repo, String pid, int id) async {
    final before = widget.standing.rules.editable, after = _rules.editable;
    McpEnvelope? last;
    for (final rule in after.keys) {
      if (jsonEncode(before[rule]) == jsonEncode(after[rule])) continue;
      if (_forProject) {
        last = await repo.projectRule(pid, rule, after[rule]);
        if (last.ok && widget.standing.changedRules.contains(rule)) last = await repo.rule(pid, id, rule, reset: true);
      } else {
        last = await repo.rule(pid, id, rule, value: after[rule]);
      }
      if (!last.ok) return last;
    }
    return last;
  }

  Widget _limit({required String label, required String unit, required TextEditingController controller, required double? value, required double fallback, required ValueChanged<double?> onChanged, required String keyName}) =>
      SpecLimitField(label: label, unit: unit, controller: controller, value: value, fallback: fallback, onChanged: onChanged, keyName: keyName);

  Widget _stepper(String label, int value, {required int min, required int max, required ValueChanged<int> onChanged, required String keyName}) {
    final c = context.colors;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: TextStyle(fontSize: 14, color: c.textMuted)),
      IconButton(key: ValueKey('spec-rule-$keyName-less'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove_circle_outline, size: 20), onPressed: value > min ? () => onChanged(value - 1) : null),
      Text('$value', key: ValueKey('spec-rule-$keyName'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.textPrimary)),
      IconButton(key: ValueKey('spec-rule-$keyName-more'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.add_circle_outline, size: 20), onPressed: value < max ? () => onChanged(value + 1) : null),
    ]);
  }

  Widget _rule(String rule, String hint, {Widget? control, Widget? below}) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(ruleLabel(context, rule), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.textPrimary))),
          ?control,
        ]),
        Text(hint, style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted)),
        ?below,
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final purpose = widget.purpose;
    final progress = _rules.noProgress;
    final lines = ruleSummary(context, _rules);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        key: const ValueKey('spec-launch-sheet'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.tr(switch (purpose) {
              SpecLaunchPurpose.launch => 'Leave it to build alone, on a rail',
              SpecLaunchPurpose.relaunch => 'Relaunch with more margin',
              SpecLaunchPurpose.rules => 'The rules of this Spec',
            }),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4),
          ),
          const SizedBox(height: 4),
          Text(
            context.tr(switch (purpose) {
              SpecLaunchPurpose.launch => 'The agent builds it with nobody present, until it is delivered or one of these rules stops it. Only you change them.',
              SpecLaunchPurpose.relaunch => 'It goes on where it stopped: the same work, decisions and findings. Give it what it lacked.',
              SpecLaunchPurpose.rules => 'They hold while the Spec is built alone. Only you change them.',
            }),
            style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted),
          ),
          if (widget.reason case final reason?) Padding(padding: const EdgeInsets.only(top: 6), child: SpecLine(key: const ValueKey('spec-launch-reason'), icon: Icons.schedule, color: c.warning, text: reason)),
          _rule(
            'budget',
            context.tr('The most time the agent may work and the most it may spend on this Spec. Time waiting for a usage limit or the network does not count.'),
            below: Column(children: [
              const SizedBox(height: 6),
              _limit(label: context.tr('Time'), unit: context.tr('minutes'), controller: _minutes, value: _rules.minutes, fallback: 240, keyName: 'minutes', onChanged: (v) => setState(() => _rules = _rules.copyWith(minutes: v))),
              _limit(label: context.tr('Spend'), unit: 'USD', controller: _spend, value: _rules.spendUsd, fallback: 10, keyName: 'spend', onChanged: (v) => setState(() => _rules = _rules.copyWith(spendUsd: v))),
            ]),
          ),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const ValueKey('spec-launch-more'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text(context.tr('More rules'), style: TextStyle(fontSize: 15, color: c.textMuted)),
              children: [
                _rule(
                  'keepTheBar',
                  context.tr('It never passes by deleting or disabling tests or lowering a threshold. A wrong test is corrected, and it says so.'),
                  control: Switch.adaptive(key: const ValueKey('spec-rule-keep-the-bar'), value: _rules.keepTheBar, onChanged: (on) => setState(() => _rules = _rules.copyWith(keepTheBar: on))),
                ),
                _rule(
                  'noProgress',
                  context.tr('The same failure again and again: first a warning to change approach, then it stops.'),
                  control: Switch.adaptive(key: const ValueKey('spec-rule-no-progress'), value: progress != null, onChanged: (on) => setState(() => _rules = _rules.copyWith(noProgress: on ? (warnAt: 3, stopAt: 6) : null))),
                  below: progress == null
                      ? null
                      : Wrap(spacing: 12, children: [
                          _stepper(context.tr('Warn at'), progress.warnAt, min: 1, max: progress.stopAt - 1, keyName: 'warn-at', onChanged: (v) => setState(() => _rules = _rules.copyWith(noProgress: (warnAt: v, stopAt: progress.stopAt)))),
                          _stepper(context.tr('Stop at'), progress.stopAt, min: progress.warnAt + 1, max: 20, keyName: 'stop-at', onChanged: (v) => setState(() => _rules = _rules.copyWith(noProgress: (warnAt: progress.warnAt, stopAt: v)))),
                        ]),
                ),
                _rule(
                  'specrailsFailure',
                  context.tr('When Specrails itself fails it retries, then stops. It never works around it.'),
                  control: _stepper(context.tr('Retries'), _rules.retries, min: 0, max: 10, keyName: 'retries', onChanged: (v) => setState(() => _rules = _rules.copyWith(retries: v))),
                ),
                // The two rules that hold free text: read here, changed on Desktop.
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(lines[1], style: TextStyle(fontSize: 14, height: 1.35, color: c.textPrimary)),
                    const SizedBox(height: 4),
                    Text(lines[3], style: TextStyle(fontSize: 14, height: 1.35, color: c.textPrimary)),
                    const SizedBox(height: 4),
                    Text(context.tr('These two are changed on Desktop.'), style: TextStyle(fontSize: 13, color: c.textMuted)),
                  ]),
                ),
              ],
            ),
          ),
          Row(children: [
            Expanded(child: Text(context.tr('Also use these rules for the next Specs of this project'), style: TextStyle(fontSize: 14, height: 1.3, color: c.textPrimary))),
            Switch.adaptive(key: const ValueKey('spec-launch-for-project'), value: _forProject, onChanged: (on) => setState(() => _forProject = on)),
          ]),
          if (_failure != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_failure!, key: const ValueKey('spec-launch-failure'), style: TextStyle(fontSize: 14, height: 1.35, color: c.danger)),
            ),
          const SizedBox(height: 14),
          SheetEnds(
            busy: _busy,
            SpecButton(
              context.tr(switch (purpose) {
                SpecLaunchPurpose.launch => 'Launch',
                SpecLaunchPurpose.relaunch => 'Relaunch',
                SpecLaunchPurpose.rules => 'Save the rules',
              }),
              key: const ValueKey('spec-launch-confirm'),
              filled: true,
              busy: _busy,
              onPressed: _rules.valid ? _confirm : null,
            ),
          ),
        ],
      ),
    );
  }
}
