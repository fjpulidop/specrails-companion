import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/intent_card.dart';
import '../../data/intent_providers.dart';
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import 'intent_acts.dart';
import 'intent_card_parts.dart';
import 'intent_state.dart';
import 'spec_ui.dart';

/// What they asked for and is not in this Intent: it is done after it. One
/// press has its agent define it too, as the next steps of a plan. What they
/// do with this one meanwhile holds, their yes included.
class IntentLater extends ConsumerStatefulWidget {
  final SpecKey to;
  final SpecStanding standing;
  final bool readOnly;
  const IntentLater({super.key, required this.to, required this.standing, this.readOnly = false});

  @override
  ConsumerState<IntentLater> createState() => _IntentLaterState();
}

class _IntentLaterState extends ConsumerState<IntentLater> {
  bool _isAsking = false;

  Future<void> _ask() async {
    final to = widget.to;
    setState(() => _isAsking = true);
    await actOnIntent(context, ref, to, (repo) => repo.defineLater(to.pid, to.id));
    if (mounted) setState(() => _isAsking = false);
  }

  String? _how(BuildContext context, RestOfPlan rest) => switch ((rest.state, rest.why)) {
    ('writing', _) => context.tr('Being written, as the next steps of the plan. What is here can be agreed to meanwhile.'),
    ('failed', 'stopped') => context.tr('It was not written: its agent was stopped.'),
    ('failed', final why) => switch (awayReason(context, why)) {
      final away? => context.trf('It could not be written. {reason}', {'reason': away}),
      null => context.tr('Not all of it is written. What its agent says is in the conversation.'),
    },
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final record = widget.standing.record, rest = widget.standing.summary.rest;
    if (record.later.isEmpty) return const SizedBox.shrink();
    final part = (key: laterPart, text: record.later.join('\n')), seen = ref.watch(seenPartsProvider(widget.to)), how = rest == null ? null : _how(context, rest);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SpecHeading(context.tr('What comes after it'), mark: freshSpan(context, freshOf(seen, part))),
      for (final line in record.later) CardBullet(line),
      ?sinceRead(context, seen, part),
      if (how != null) Padding(padding: const EdgeInsets.only(top: 6), child: Semantics(liveRegion: true, child: CardSaid(how, key: const ValueKey('intent-rest')))),
      if (!widget.readOnly && rest != null && rest.state != 'writing' && ref.watch(canSpecProvider('define_later')))
        Align(
          alignment: Alignment.centerLeft,
          // Its words in line with those over it.
          child: Transform.translate(offset: const Offset(-8, 0), child: CardQuiet(context.tr('Define this too'), key: const ValueKey('intent-define-later'), icon: Icons.playlist_add, onPressed: _isAsking ? null : _ask)),
        ),
    ]);
  }
}

/// That the steps after what is saved, or being built, are on their way.
class RestWriting extends StatelessWidget {
  const RestWriting({super.key});

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Semantics(liveRegion: true, child: CardSaid(context.tr('The next steps are being written.'))));
}
