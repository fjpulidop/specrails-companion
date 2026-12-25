import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import 'spec_ui.dart';

/// A figure as the person reads it in its box: `20`, `2.5`, or nothing for no limit.
String figureText(double? value) => value == null ? '' : (value == value.roundToDouble() ? '${value.round()}' : '$value');

/// What was typed as a figure; NaN while it is not one (whoever asked waits).
double parseFigure(String text) => double.tryParse(text.trim().replaceAll(',', '.')) ?? double.nan;

/// One side of a limit (the time or the spend): its figure, with its unit
/// inside the box, and a switch for "no limit".
class SpecLimitField extends StatelessWidget {
  final String label, unit, keyName;
  final TextEditingController controller;

  /// Null: no limit.
  final double? value;

  /// What the box starts from when "no limit" is switched off.
  final double fallback;
  final ValueChanged<double?> onChanged;
  const SpecLimitField({super.key, required this.label, required this.unit, required this.controller, required this.value, required this.fallback, required this.onChanged, required this.keyName});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final box = TextField(
      key: ValueKey('spec-rule-$keyName'),
      controller: controller,
      enabled: value != null,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      // A figure longer than this would run under its unit; no limit worth setting needs more.
      inputFormatters: [LengthLimitingTextInputFormatter(5)],
      textAlign: TextAlign.end,
      decoration: InputDecoration(isDense: true, border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10), suffixText: unit),
      onChanged: (text) => onChanged(parseFigure(text)),
    );
    final none = [
      Expanded(child: Text(context.tr('No limit'), maxLines: 2, textAlign: TextAlign.end, style: TextStyle(fontSize: 14, height: 1.2, color: c.textMuted))),
      Switch.adaptive(
        key: ValueKey('spec-rule-$keyName-none'),
        value: value == null,
        onChanged: (none) {
          if (!none) controller.text = figureText(fallback);
          onChanged(none ? null : fallback);
        },
      ),
    ];
    // A phone is narrow: the unit sits inside the box, and the words give way before the controls.
    // With large letters the box has a line to itself.
    final large = hasLargeLetters(context);
    final said = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.textPrimary));
    return Padding(
      padding: EdgeInsets.symmetric(vertical: large ? 8 : 4),
      child: large
          ? Column(children: [Row(children: [said, const SizedBox(width: 8), ...none]), const SizedBox(height: 4), box])
          : Row(children: [SizedBox(width: 60, child: said), SizedBox(width: 138, child: box), const SizedBox(width: 8), ...none]),
    );
  }
}
