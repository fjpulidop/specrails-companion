import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme.dart';
import '../../core/localization.dart';
import 'mission_protocol.dart';
import 'mission_cards.dart';

({String body, List<String> options}) parseMissionOptions(String content) {
  const fence = '```options';
  var index = content.indexOf(fence);
  while (index >= 0) {
    if (index == 0 || content[index - 1] != '`') {
      var tail = content.substring(index + fence.length).trim();
      if (tail.endsWith('```')) {
        tail = tail.substring(0, tail.length - 3).trimRight();
      }
      try {
        final value = jsonDecode(tail);
        if (value is List &&
            value.length >= 2 &&
            value.length <= 8 &&
            value.every(
              (v) =>
                  v is String && v.trim().isNotEmpty && v.trim().length <= 80,
            )) {
          return (
            body: content.substring(0, index).trimRight(),
            options: value.cast<String>().map((s) => s.trim()).toList(),
          );
        }
      } catch (_) {}
    }
    index = content.indexOf(fence, index + 1);
  }
  return (body: content, options: <String>[]);
}

class MissionContent extends StatelessWidget {
  final String text;
  final bool user, live;

  /// Reply options show only on the newest reply (as Desktop's chips): older
  /// ones were answered or superseded.
  final bool showOptions;
  final ValueChanged<String>? onChoose;
  final Widget Function(MissionPart)? cardBuilder;
  const MissionContent({
    super.key,
    required this.text,
    this.user = false,
    this.live = false,
    this.showOptions = true,
    this.onChoose,
    this.cardBuilder,
  });
  @override
  Widget build(BuildContext context) {
    final parsed = user
        ? (body: text, options: <String>[])
        : parseMissionOptions(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final part
            in user
                ? [MissionPart('markdown', text: parsed.body)]
                : parseMissionProtocol(parsed.body, live: live))
          if (part.kind == 'markdown')
            MissionMarkdown(text: part.text)
          else
            (cardBuilder?.call(part) ??
                MissionCard(part: part, onChoose: live ? null : onChoose)),
        if (showOptions && parsed.options.isNotEmpty) ...[
          const SizedBox(height: 14),
          for (final option in parsed.options)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                onPressed: !live && onChoose != null
                    ? () => onChoose!(option)
                    : null,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  alignment: Alignment.centerLeft,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(option)),
                    const SizedBox(width: 10),
                    const Icon(Icons.arrow_forward, size: 18),
                  ],
                ),
              ),
            ),
        ],
        if (!live && text.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: context.tr('Copy message'),
              icon: const Icon(Icons.copy_outlined, size: 18),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: parsed.body));
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: AppText('Copied')));
                }
              },
            ),
          ),
      ],
    );
  }
}

class MissionMarkdown extends StatelessWidget {
  final String text;
  const MissionMarkdown({super.key, required this.text});
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MarkdownBody(
      data: text,
      selectable: true,
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: TextStyle(
          fontSize: 15,
          height: 1.5,
          color: Theme.of(context).colorScheme.onSurface,
        ),
        a: TextStyle(
          color: colors.primary,
          decoration: TextDecoration.underline,
        ),
        code: TextStyle(
          fontFamily: 'monospace',
          fontSize: 13,
          color: colors.primary,
        ),
        codeblockPadding: const EdgeInsets.all(14),
        codeblockDecoration: BoxDecoration(
          color: colors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.textMuted.withValues(alpha: .2)),
        ),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: colors.secondary, width: 3)),
        ),
        blockquotePadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 8,
        ),
        tableCellsPadding: const EdgeInsets.all(8),
      ),
      onTapLink: (_, href, _) async {
        final uri = Uri.tryParse(href ?? '');
        if (uri == null || !['https', 'http', 'mailto'].contains(uri.scheme)) {
          return;
        }
        final opened = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (!opened && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: AppText('Could not open link')),
          );
        }
      },
    );
  }
}
