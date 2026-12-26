import 'dart:math' show max;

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

  static const _nameStyle = TextStyle(fontSize: 15), _noneStyle = TextStyle(fontSize: 14, height: 1.2);
  static const _box = 138.0, _gap = 8.0, _switch = 60.0;

  /// What the names take beside their boxes: as much as the longer one, for the time and the spend are read one under
  /// the other. Null when the box goes under the name: with large letters, or where a word would not be whole.
  double? _beside(BuildContext context, double width) {
    if (hasLargeLetters(context)) return null;
    final own = DefaultTextStyle.of(context).style, scaler = MediaQuery.textScalerOf(context), direction = Directionality.of(context);
    TextPainter laidOut(String text, TextStyle style) => TextPainter(text: TextSpan(text: context.tr(text), style: own.merge(style)), textScaler: scaler, textDirection: direction, maxLines: 2)..layout();
    final time = laidOut('Time', _nameStyle), spend = laidOut('Spend', _nameStyle), none = laidOut('No limit', _noneStyle);
    final names = max(time.width, spend.width) + _gap, room = width - names - _box - _gap - _switch;
    // Laid out in less than its longest word, it would no longer say how long that is.
    final fits = none.minIntrinsicWidth <= room && !(none..layout(maxWidth: room)).didExceedMaxLines;
    for (final words in [time, spend, none]) {
      words.dispose();
    }
    return fits ? names : null;
  }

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
    final none = Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: Text(context.tr('No limit'), maxLines: 2, textAlign: TextAlign.end, style: _noneStyle.copyWith(color: c.textMuted))),
      Switch.adaptive(
        key: ValueKey('spec-rule-$keyName-none'),
        value: value == null,
        onChanged: (none) {
          if (!none) controller.text = figureText(fallback);
          onChanged(none ? null : fallback);
        },
      ),
    ]);
    final name = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _nameStyle.copyWith(color: c.textPrimary));
    return LayoutBuilder(builder: (context, line) {
      final beside = _beside(context, line.maxWidth);
      return Padding(
        padding: EdgeInsets.symmetric(vertical: beside == null ? 8 : 4),
        child: beside == null
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: _gap, children: [name, none]),
                const SizedBox(height: 4),
                box,
              ])
            : Row(children: [
                SizedBox(width: beside, child: name),
                SizedBox(width: _box, child: box),
                const SizedBox(width: _gap),
                Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: none)),
              ]),
      );
    });
  }
}
