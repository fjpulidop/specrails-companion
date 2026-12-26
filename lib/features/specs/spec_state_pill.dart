import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/spec_models.dart';
import 'spec_words.dart';

/// How something stands, in a few words over their own tone. Wider than its row, they take another line: they are never cut.
class StateChip extends StatelessWidget {
  final String text;
  final Color tone;
  const StateChip(this.text, {super.key, required this.tone});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: tone.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(20)),
    child: Text(text, style: TextStyle(color: tone, fontSize: 11, fontWeight: FontWeight.w600)),
  );
}

/// A name and how what it names stands: side by side where both fit, else one under the other, so that neither is cut.
class NameAndState extends StatelessWidget {
  final Widget name, state;
  const NameAndState({super.key, required this.name, required this.state});

  @override
  Widget build(BuildContext context) => Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, runSpacing: 4, children: [name, state]);
}

/// Where a Spec stands: one on a rail says so, a stopped one names the rule
/// that stopped it.
class SpecStatePill extends StatelessWidget {
  final SpecState state;
  final String? mode;
  final SpecStop? stop;

  /// How its rail stands, when that is known (it says more than the state).
  final String? standing;
  const SpecStatePill({super.key, required this.state, this.mode, this.stop, this.standing});

  SpecStatePill.of(SpecSummary summary, {super.key, this.standing}) : state = summary.state, mode = summary.mode, stop = summary.stop;

  /// The words of the chip.
  static String label(BuildContext context, SpecState state, {String? mode, SpecStop? stop, String? standing}) {
    if (state == 'stopped' && stop != null) return context.trf('Stopped: {rule}', {'rule': ruleLabel(context, stop.rule)});
    if (standing != null && (state == 'building' || state == 'delivered')) return railStandingLabel(context, standing);
    if (state == 'building' && mode == 'alone') return context.tr('On a rail');
    return specStateLabel(context, state);
  }

  @override
  Widget build(BuildContext context) =>
      StateChip(label(context, state, mode: mode, stop: stop, standing: standing), key: ValueKey('spec-state-$state'), tone: specTone(context, state, standing: standing) ?? context.colors.textMuted);
}
