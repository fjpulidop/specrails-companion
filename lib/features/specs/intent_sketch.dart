import 'dart:math' show min;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/intent_card.dart' show Fresh;
import '../../data/intent_providers.dart' show SpecKey;
import '../../data/mission_providers.dart';
import '../../data/spec_models.dart';
import '../../data/spec_providers.dart';
import '../../widgets/adaptive.dart';
import 'intent_card_parts.dart';
import 'sketch_frame_stub.dart' if (dart.library.js_interop) 'sketch_frame_web.dart';
import 'spec_ui.dart';

/// The page of a sketch, asked for once for each one there is. Null: it
/// cannot be shown here. One that came with something taken out of it would be
/// another picture, so it is not shown either.
final sketchPageProvider = FutureProvider.autoDispose.family<String?, ({String pid, int id, String hash})>((ref, sketch) async {
  if (!showsSketches || !ref.watch(canSpecProvider('sketch'))) return null;
  final page = await ref.watch(specRepositoryProvider)?.sketch(sketch.pid, sketch.id);
  return page == null || holdsRedaction(page) ? null : page;
});

/// How it will look, drawn by the agent to agree on it: as wide as the card, or
/// [small] where several are listed, and larger when it is pressed. Where the
/// page cannot be shown, what it is and where it can be seen.
class IntentSketch extends ConsumerWidget {
  final SpecKey to;
  final SpecSketch sketch;
  final Fresh fresh;
  final bool small;
  const IntentSketch({super.key, required this.to, required this.sketch, this.fresh = Fresh.no, this.small = false});

  static const _drawn = Size(768, 480);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final page = ref.watch(sketchPageProvider((pid: to.pid, id: to.id, hash: sketch.hash)));
    final note = sketch.note ?? context.tr('A sketch'), mark = freshSpan(context, fresh), html = page.value;
    if (html == null) {
      return SpecLine(key: const ValueKey('intent-sketch'), icon: Icons.draw_outlined, text: note, mark: mark, under: [if (!page.isLoading) context.tr('There is a sketch. Open it on the computer')]);
    }
    return Semantics(
      container: true,
      button: true,
      label: [note, ?mark?.text?.trim(), context.tr('See it larger')].join('. '),
      excludeSemantics: true,
      child: Column(key: const ValueKey('intent-sketch'), crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          key: const ValueKey('intent-sketch-open'),
          onTap: () => pushScreen(context, (_) => _Large(html: html, note: note)),
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            // As large as it can be read, and never so high that what is asked under it is out of sight.
            constraints: BoxConstraints(maxWidth: small ? 192 : min(576, MediaQuery.sizeOf(context).height * .64)),
            child: AspectRatio(
              aspectRatio: _drawn.aspectRatio,
              child: Container(
                foregroundDecoration: BoxDecoration(border: Border.all(color: c.border), borderRadius: BorderRadius.circular(12)),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12)),
                child: IgnorePointer(child: FittedBox(child: SizedBox.fromSize(size: _drawn, child: sketchFrame(html, title: note, still: true)))),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text.rich(TextSpan(text: note, children: [?mark]), style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted)),
      ]),
    );
  }
}

class _Large extends StatelessWidget {
  final String html, note;
  const _Large({required this.html, required this.note});

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('intent-sketch-large'),
    appBar: AppNavBar(title: Text(note)),
    body: SafeArea(top: false, child: SizedBox.expand(child: sketchFrame(html, title: note))),
  );
}
