import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/spec_models.dart';
import 'spec_repositories.dart';
import 'spec_ui.dart';

/// An Intent where it can only be read: what [SpecIntentEditor] holds, with
/// nothing to change.
class SpecIntentReading extends StatelessWidget {
  final String projectId;
  final SpecStanding standing;
  const SpecIntentReading({super.key, required this.projectId, required this.standing});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final record = standing.record;
    final body = TextStyle(fontSize: 15, height: 1.4, color: c.textPrimary);
    return Column(
      key: const ValueKey('spec-intent-reading'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(record.title.isEmpty ? context.tr('Untitled') : record.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
        if (record.problem.isNotEmpty) ...[SpecHeading(context.tr('Problem')), Text(record.problem, style: body)],
        if (record.outcome.isNotEmpty) ...[SpecHeading(context.tr('Outcome')), Text(record.outcome, style: body)],
        if (record.activeCriteria.isNotEmpty) ...[
          SpecHeading(context.tr('Criteria')),
          for (final criterion in record.activeCriteria)
            SpecLine(
              icon: criterion.accepted ? Icons.check_circle_outline : Icons.radio_button_unchecked,
              color: criterion.accepted ? c.success : null,
              text: '${criterion.id}  ${criterion.text}',
              under: [[context.tr(criterion.judgement ? 'For you to judge' : 'Can be checked'), if (!criterion.accepted) context.tr('Worded by the agent')].join(' · ')],
            ),
        ],
        if (record.openQuestions.isNotEmpty) ...[
          SpecHeading(context.tr('Open questions')),
          for (final question in record.openQuestions)
            SpecLine(
              icon: question.settled ? Icons.check_circle_outline : Icons.help_outline,
              color: question.settled ? c.success : c.warning,
              text: question.question,
              under: [if (question.answer != null) question.answer! else if (question.delegated) context.tr('Left to the agent: it will decide and record why.')],
            ),
        ],
        if (record.openMarks.isNotEmpty) ...[
          SpecHeading(context.tr('What a fresh reader marked')),
          for (final mark in record.openMarks) SpecLine(icon: Icons.sticky_note_2_outlined, color: c.warning, text: mark.text),
        ],
        SpecRepositoriesSection(pid: projectId, standing: standing),
        if (record.constraints.isNotEmpty) ...[SpecHeading(context.tr('Constraints')), Text(record.constraints.join('\n'), style: body)],
        if (record.outOfScope.isNotEmpty) ...[SpecHeading(context.tr('Out of scope')), Text(record.outOfScope.join('\n'), style: body)],
      ],
    );
  }
}
