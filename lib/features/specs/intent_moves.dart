import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/intent_change.dart';
import '../../data/intent_providers.dart' show SpecKey;
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import 'intent_acts.dart';
import 'intent_card.dart';

/// What can be done with an Intent besides what its card shows, where it stands now.
Set<String> intentMoves(WidgetRef ref, SpecStanding standing) {
  final record = standing.record, view = standing.summary.intent, running = record.autoCheck?.running ?? false;
  bool can(String op) => ref.read(canSpecProvider(op));
  if (isBeingLookedAt(standing) || !can('item')) return const {};
  return {
    if (ref.read(mobileCapabilitiesProvider).value?.canMcp('specrails_specs', 'attach') == true) 'attach',
    if (can('edit') && record.outOfScope.isEmpty) 'out-of-scope',
    if (can('edit') && record.constraints.isEmpty) 'constraints',
    if (view != null && !view.small && !(record.small?.byPerson ?? false)) 'small',
    // One that says itself what to do about it needs no other way to it.
    if (can('auto_check') && !running && view != null && const {'ready', 'asks', 'failed'}.contains(view.stage) && (record.openMarks.isNotEmpty || record.openQuestions.any((question) => !question.settled) || view.stage == 'failed')) 'auto-check',
  };
}

List<Widget> intentMoveTiles(BuildContext context, Set<String> moves, {required ValueChanged<String> onPick}) {
  Widget tile(String move, IconData icon, String title, [String? about]) =>
      ListTile(key: ValueKey('intent-move-$move'), leading: Icon(icon), title: Text(context.tr(title)), subtitle: about == null ? null : Text(context.tr(about)), onTap: () => onPick(move));
  return [
    if (moves.contains('attach')) tile('attach', Icons.attach_file, 'Attach a photo or file'),
    if (moves.contains('out-of-scope')) tile('out-of-scope', Icons.block, 'Say what to leave out'),
    if (moves.contains('constraints')) tile('constraints', Icons.rule, 'Say what has to be respected'),
    if (moves.contains('small')) tile('small', Icons.bolt_outlined, 'Treat it as a small change'),
    if (moves.contains('auto-check'))
      tile('auto-check', Icons.auto_awesome_outlined, 'Run Auto Check and save it', autoCheckText),
  ];
}

Future<void> doIntentMove(BuildContext context, WidgetRef ref, SpecKey to, SpecRecord record, String move) => switch (move) {
  'attach' => attachToIntent(context, ref, to),
  'out-of-scope' => editIntentLines(context, ref, to, field: 'outOfScope', title: context.tr('What I leave out'), current: record.outOfScope),
  'constraints' => editIntentLines(context, ref, to, field: 'constraints', title: context.tr('What has to be respected'), current: record.constraints),
  'small' => changeIntent(context, ref, to, const GoLight(true)),
  'auto-check' => runAutoCheck(context, ref, to, explained: true),
  _ => Future<void>.value(),
};
