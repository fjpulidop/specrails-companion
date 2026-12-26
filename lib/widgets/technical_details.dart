import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/theme.dart';

/// The words of a program behind what is said of it: closed until somebody
/// wants them, and then they can be selected.
class TechnicalDetails extends StatefulWidget {
  final String text;

  /// Told when they are opened: what is under them moves down.
  final VoidCallback? onOpen;
  const TechnicalDetails({super.key, required this.text, this.onOpen});
  @override
  State<TechnicalDetails> createState() => _TechnicalDetailsState();
}

class _TechnicalDetailsState extends State<TechnicalDetails> {
  bool _isOpen = false;

  void _press() {
    if (!_isOpen) widget.onOpen?.call();
    setState(() => _isOpen = !_isOpen);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, isStill = MediaQuery.disableAnimationsOf(context);
    final style = TextStyle(fontSize: 12.5, height: 1.35, color: c.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          expanded: _isOpen,
          child: SelectionContainer.disabled(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: _press,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedRotation(
                      turns: _isOpen ? .25 : 0,
                      duration: isStill ? Duration.zero : const Duration(milliseconds: 160),
                      child: Icon(isApple(context) ? CupertinoIcons.chevron_forward : Icons.chevron_right, size: isApple(context) ? 12 : 16, color: c.textMuted),
                    ),
                    const SizedBox(width: 5),
                    Flexible(child: Text(context.tr('Technical details'), style: style.copyWith(fontWeight: FontWeight.w500))),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_isOpen)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(widget.text, style: style.copyWith(fontFamily: monoFont, fontFamilyFallback: monoFallback, fontSize: 12)),
          ),
      ],
    );
  }
}
