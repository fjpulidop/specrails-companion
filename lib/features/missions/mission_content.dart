import 'dart:convert';
import 'package:flutter/cupertino.dart';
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
  /// Copy, from a long press on the bubble (the platform's own menu style).
  Future<void> _copyMenu(BuildContext context, String body) async {
    HapticFeedback.mediumImpact();
    final copy = context.tr('Copy');
    final copied = context.tr('Copied');
    final messenger = ScaffoldMessenger.of(context);
    Future<void> doCopy() async {
      await Clipboard.setData(ClipboardData(text: body));
      messenger.showSnackBar(SnackBar(content: Text(copied), duration: const Duration(seconds: 1)));
    }

    if (isApple(context)) {
      await showCupertinoModalPopup<void>(
        context: context,
        builder: (ctx) => CupertinoActionSheet(
          actions: [
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(ctx);
                doCopy();
              },
              child: Text(copy),
            ),
          ],
          cancelButton: CupertinoActionSheetAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: ListTile(
            leading: const Icon(Icons.copy_outlined),
            title: Text(copy),
            onTap: () {
              Navigator.pop(ctx);
              doCopy();
            },
          ),
        ),
      );
    }
  }

  /// A chat bubble: the person's on the right in the primary colour, the
  /// agent's on the left in a grey bubble, each with its speaker-side corner
  /// tucked in (as in any messaging app).
  Widget _bubble(BuildContext context, Widget child, String body) {
    final c = context.colors;
    const round = Radius.circular(20);
    const tucked = Radius.circular(6);
    final width = MediaQuery.sizeOf(context).width;
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width < 700 ? width * .84 : 620),
        child: GestureDetector(
          onLongPress: live || body.trim().isEmpty ? null : () => _copyMenu(context, body),
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
            decoration: BoxDecoration(
              color: user ? c.primary : c.surfaceAlt,
              borderRadius: BorderRadius.only(
                topLeft: round,
                topRight: round,
                bottomLeft: user ? round : tucked,
                bottomRight: user ? tucked : round,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final parsed = user
        ? (body: text, options: <String>[])
        : parseMissionOptions(text);
    final c = context.colors;
    final parts = user
        ? [MissionPart('markdown', text: parsed.body)]
        : parseMissionProtocol(parsed.body, live: live);
    return Column(
      crossAxisAlignment: user ? CrossAxisAlignment.end : CrossAxisAlignment.stretch,
      children: [
        for (final part in parts)
          if (part.kind == 'markdown')
            _bubble(
              context,
              MissionMarkdown(
                text: part.text,
                color: user ? c.onPrimary : null,
                muted: live && part.text.trim().isNotEmpty && parts.length == 1 && text.endsWith('…'),
              ),
              part.text,
            )
          else
            // Cards are the conversation's documents: full width, outside the bubble.
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: cardBuilder?.call(part) ?? MissionCard(part: part, onChoose: live ? null : onChoose),
            ),
        if (showOptions && parsed.options.isNotEmpty) ...[
          const SizedBox(height: 8),
          // Quick replies: one tap answers, as the chat's own keyboard buttons.
          for (final option in parsed.options)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: OutlinedButton(
                onPressed: !live && onChoose != null ? () => onChoose!(option) : null,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  shape: const StadiumBorder(),
                  side: BorderSide(color: c.primary.withValues(alpha: .35)),
                  foregroundColor: c.primary,
                ),
                child: Text(option, textAlign: TextAlign.center),
              ),
            ),
        ],
      ],
    );
  }
}

class MissionMarkdown extends StatelessWidget {
  final String text;

  /// Text colour inside a coloured bubble (the person's).
  final Color? color;

  /// A status line ("Working…"), not content.
  final bool muted;
  const MissionMarkdown({super.key, required this.text, this.color, this.muted = false});
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MarkdownBody(
      data: text,
      // Inside a bubble, a long press opens the copy menu instead.
      selectable: false,
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: TextStyle(
          fontSize: isApple(context) ? 17 : 16,
          height: 1.35,
          letterSpacing: isApple(context) ? -0.4 : 0,
          color: muted ? colors.textMuted : (color ?? Theme.of(context).colorScheme.onSurface),
          fontStyle: muted ? FontStyle.italic : null,
        ),
        listBullet: TextStyle(color: color ?? Theme.of(context).colorScheme.onSurface),
        // Room between paragraphs and list items: a long turn reads in steps.
        blockSpacing: 12,
        listIndent: 22,
        strong: TextStyle(fontWeight: FontWeight.w700, color: color),
        a: TextStyle(
          color: color ?? colors.primary,
          decoration: TextDecoration.underline,
        ),
        code: TextStyle(
          fontFamily: monoFont, fontFamilyFallback: monoFallback,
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
