import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_door.dart';
import '../../data/cloud/cloud_providers.dart';
import 'cloud_words.dart';

/// The letters a computer and this phone show, to be read one against the
/// other: big, one by one, four to a row.
class CloudLetters extends StatelessWidget {
  final String letters;
  const CloudLetters(this.letters, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final signs = letters.replaceAll('-', '').split('');
    final reduce = MediaQuery.textScalerOf(context).scale(1);
    return Semantics(
      label: context.trf('Letters: {letters}', {'letters': signs.join(', ')}),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Column(
          key: const ValueKey('cloud-letters'),
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var row = 0; row < signs.length; row += 4)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    for (final sign in signs.skip(row).take(4))
                      Expanded(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          // Grows with the person's text size, as the letter does.
                          height: 52 * reduce.clamp(1, 1.6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: c.surfaceAlt, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.border, width: 0.5)),
                          child: FittedBox(
                            child: Text(sign, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w500, height: 1.1, color: c.textPrimary, fontFamily: monoFont, fontFamilyFallback: monoFallback)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Compares the letters of one computer after another. The person says what
/// they see; nothing is taken for granted if they do not answer.
class CloudCompare extends ConsumerStatefulWidget {
  final List<CloudComputer> computers;

  /// The person said that they are the same, and so it was.
  final VoidCallback? onSame;
  const CloudCompare({super.key, required this.computers, this.onSame});

  @override
  ConsumerState<CloudCompare> createState() => _CloudCompareState();
}

class _CloudCompareState extends ConsumerState<CloudCompare> {
  String? _shown;
  bool _differ = false, _busy = false;
  String? _trouble;

  CloudComputer get _computer => widget.computers.where((computer) => computer.id == _shown).firstOrNull ?? widget.computers.first;

  @override
  void didUpdateWidget(CloudCompare old) {
    super.didUpdateWidget(old);
    // Other letters are another comparison: what was said of the ones before no longer holds.
    final before = old.computers.where((computer) => computer.id == _computer.id).firstOrNull;
    if (before == null || before.letters != _computer.letters) {
      _differ = false;
      _trouble = null;
    }
  }

  void _next() {
    final at = widget.computers.indexWhere((computer) => computer.id == _computer.id);
    setState(() {
      _shown = widget.computers[(at + 1) % widget.computers.length].id;
      _differ = false;
      _trouble = null;
    });
  }

  Future<void> _same() async {
    if (_busy) return;
    final computer = _computer;
    setState(() => _busy = true);
    final outcome = await ref.read(cloudProvider.notifier).confirm(computer);
    if (!mounted) return;
    if (outcome == 'done') widget.onSame?.call();
    setState(() {
      _busy = false;
      _trouble = switch (outcome) {
        'done' => null,
        'letters_differ' => 'The letters changed while you were looking. Compare them again.',
        _ => 'That computer is no longer there. Look for it again in a moment.',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final computer = _computer, name = computerName(context, computer);
    final muted = TextStyle(fontSize: 15, height: 1.4, color: c.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.trf('On {computer}, open Specrails in Settings > Profiles. It shows this phone with some letters. Are they these?', {'computer': name}),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, height: 1.4, color: c.textPrimary),
        ),
        const SizedBox(height: 16),
        Center(child: CloudLetters(computer.letters ?? '')),
        const SizedBox(height: 16),
        if (_trouble != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(context.tr(_trouble!), key: const ValueKey('cloud-compare-trouble'), textAlign: TextAlign.center, style: muted.copyWith(color: c.danger)),
          ),
        if (_differ) ...[
          Text(
            context.trf('Then do not go on. Update Specrails on {computer} first and look again. If they still differ, sign out here: somebody could be in the middle.', {'computer': name}),
            key: const ValueKey('cloud-differ'),
            textAlign: TextAlign.center,
            style: muted.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: 12),
          OutlinedButton(key: const ValueKey('cloud-look-again'), onPressed: () => setState(() => _differ = false), child: const AppText('Look at them again')),
        ] else ...[
          FilledButton(
            key: const ValueKey('cloud-same'),
            onPressed: _busy ? null : _same,
            child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const AppText('They are the same'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(key: const ValueKey('cloud-not-same'), onPressed: _busy ? null : () => setState(() => _differ = true), child: const AppText('They are not the same')),
        ],
        if (widget.computers.length > 1) TextButton(key: const ValueKey('cloud-other-computer'), onPressed: _busy ? null : _next, child: const AppText('I have another computer at hand')),
      ],
    );
  }
}
