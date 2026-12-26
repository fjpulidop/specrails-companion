import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/intent_providers.dart' show AgreeTo, intentAgreementProvider, startingOf;
import '../../data/spec_models.dart';
import 'spec_words.dart';

/// How the building they said yes to is being started, as they asked for it here, or as Desktop says ([starting]).
/// Until it does, saved is not all there is to say of it.
String? startOnItsWay(WidgetRef ref, AgreeTo to, String? starting) => startingOf(ref.watch(intentAgreementProvider(to))) ?? starting;

/// Where a Spec stands, as a small chip with its words: one on a rail says
/// so, a stopped one names the rule that stopped it.
class SpecStatePill extends StatelessWidget {
  final SpecState state;
  final String? mode;
  final SpecStop? stop;

  /// How its rail stands, when that is known (it says more than the state).
  final String? standing;

  /// Saved, and its building is on its way (see [startOnItsWay]).
  final bool isStarting;

  /// Everything passes, and it waits for the word of the person to go out.
  final bool isReady;
  const SpecStatePill({super.key, required this.state, this.mode, this.stop, this.standing, this.isStarting = false, this.isReady = false});

  SpecStatePill.of(SpecSummary summary, {super.key, this.standing, this.isStarting = false, this.isReady = false}) : state = summary.state, mode = summary.mode, stop = summary.stop;

  /// The words of the chip.
  static String label(BuildContext context, SpecState state, {String? mode, SpecStop? stop, String? standing}) {
    if (state == 'stopped' && stop != null) {
      if (ruleLabel(context, stop.rule) case final rule?) return context.trf('Stopped: {rule}', {'rule': rule});
    }
    if (standing != null && (state == 'building' || state == 'delivered')) return railStandingLabel(context, standing);
    if (state == 'building' && mode == 'alone') return context.tr('On a rail');
    return specStateLabel(context, state);
  }

  @override
  Widget build(BuildContext context) {
    final isStarting = this.isStarting && state == 'saved';
    final tone = isStarting ? context.colors.info : isReady ? context.colors.success : specTone(context, state, standing: standing) ?? context.colors.textMuted;
    return Container(
      key: ValueKey('spec-state-$state'),
      // A long reason ("Stopped: What only a person has") gives way to what sits beside it.
      constraints: const BoxConstraints(maxWidth: 190),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: tone.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(20)),
      child: Text(
        isStarting ? context.tr('Starting') : isReady ? context.tr('Ready to deliver') : label(context, state, mode: mode, stop: stop, standing: standing),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: tone, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}
