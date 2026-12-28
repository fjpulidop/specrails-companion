import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../widgets/edge_navigation.dart' show SwipeToNavigation;
import 'package:flutter/rendering.dart' show RenderParagraph, Selectable, SelectedContent, SelectionStatus;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme.dart';
import '../../core/localization.dart';
import '../../core/markdown_syntax.dart';
import '../../widgets/action_dock.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import 'live_markdown.dart';
import 'mission_images.dart';
import 'mission_protocol.dart';
import 'mission_cards.dart';

const _optionsFence = '```options';

/// Where the last block of options of [content] begins; -1 when it has none.
int optionsFenceAt(String content) {
  final at = content.lastIndexOf(_optionsFence);
  return at > 0 && content[at - 1] == '`' ? -1 : at;
}

({String body, List<String> options}) parseMissionOptions(String content) {
  const fence = _optionsFence;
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

class MissionContent extends StatefulWidget {
  final String text;

  /// The person's, or being written now: it is as much of it as is out.
  final bool user, live;

  /// Reply options show only on the newest reply (as Desktop's chips): older
  /// ones were answered or superseded.
  final bool showOptions;

  /// Null: none can be chosen from here, and they are read with the question.
  final ValueChanged<String>? onChoose;
  final Widget Function(MissionPart)? cardBuilder;

  /// "Ask aside" in the selection menu: a question about the selected text
  /// that is not added to the mission. Null: not offered.
  final AskAside? onAskAside;
  const MissionContent({
    super.key,
    required this.text,
    this.user = false,
    this.live = false,
    this.showOptions = true,
    this.onChoose,
    this.cardBuilder,
    this.onAskAside,
  });
  @override
  State<MissionContent> createState() => _MissionContentState();
}

class _MissionContentState extends State<MissionContent> {
  final _reader = SaidReader();

  /// The blocks already drawn, by what they are of: a finished one is not made
  /// again while the text goes on growing under it.
  var _blocks = <MissionPart, Widget>{};
  List<MissionPart> _parts = const [];

  /// What is selected stays as it is until it is let go, and then the text catches up.
  bool _selected = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(MissionContent old) {
    super.didUpdateWidget(old);
    if (widget.text != old.text || widget.live != old.live || widget.user != old.user) _read();
  }

  void _read() {
    if (_selected) return;
    _parts = widget.user ? [MissionPart('markdown', text: widget.text)] : _reader.read(widget.text, whole: !widget.live);
    final before = _blocks;
    _blocks = {
      for (final part in _parts)
        if (part.kind == 'markdown') part: before[part] ?? _block(part, before.values.lastOrNull),
    };
  }

  Widget _block(MissionPart part, Widget? last) {
    final text = part.text.trim().isEmpty ? part.text : part.text.trimRight(), open = _reader.codeIsOpen && identical(part, _parts.last);
    // Nothing of it is made again if it is the same words that were being written.
    if (last is MissionMarkdown && last.text == text && last.codeIsOpen == open) return last;
    return MissionMarkdown(text: text, codeIsOpen: open);
  }

  void _select(bool selected) {
    if (selected == _selected) return;
    _selected = selected;
    if (selected) return;
    void catchUp() {
      if (mounted && !_selected) setState(_read);
    }

    // It may be told while the conversation is being laid out.
    SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle ? catchUp() : SchedulerBinding.instance.addPostFrameCallback((_) => catchUp());
  }

  /// A chat bubble: the person's on the right in the primary colour, the
  /// agent's on the left in a grey bubble, each with its speaker-side corner
  /// tucked in (as in any messaging app).
  Widget _bubble(BuildContext context, Widget child, {Key? key}) {
    final c = context.colors, user = widget.user;
    const round = Radius.circular(20);
    const tucked = Radius.circular(6);
    final width = MediaQuery.sizeOf(context).width;
    final radius = BorderRadius.only(topLeft: round, topRight: round, bottomLeft: user ? round : tucked, bottomRight: user ? tucked : round);
    return Align(
      key: key,
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width < 700 ? width * .84 : 620),
        // Text selects as anywhere on the platform: a long press picks a
        // word with handles, the magnifier and the system's Copy / Select All.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: SelectableBubble(
            onAskAside: widget.onAskAside,
            onSelected: _select,
            radius: radius,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
              decoration: BoxDecoration(color: user ? userBubbleColor(context) : c.surfaceAlt, borderRadius: radius),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  /// The blocks of one bubble, as far apart as the paragraphs of a block.
  Widget _written(List<MissionPart> parts) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (index, part) in parts.indexed)
        Padding(
          key: ValueKey(index),
          padding: EdgeInsets.only(top: index == 0 ? 0 : MissionMarkdown.blockSpacing),
          child: parts.length == 1 ? _blocks[part]! : _Block(child: _blocks[part]!),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final MissionContent(:text, :user, :live, :showOptions, :onChoose, :cardBuilder) = widget;
    final parsed = user || !showOptions
        ? (body: text, options: <String>[])
        : parseMissionOptions(text);
    final c = context.colors;
    // Words that follow one another are one bubble, between the cards.
    final runs = <List<MissionPart>>[];
    for (final part in _parts) {
      if (part.kind == 'markdown' && runs.lastOrNull?.last.kind == 'markdown') {
        runs.last.add(part);
      } else {
        runs.add([part]);
      }
    }
    return Column(
      crossAxisAlignment: user ? CrossAxisAlignment.end : CrossAxisAlignment.stretch,
      children: [
        for (final (index, run) in runs.indexed)
          if (run.first.kind == 'markdown')
            _bubble(context, _written(run), key: ValueKey('words-$index'))
          else
            // Cards are the conversation's documents: full width, outside the bubble.
            Padding(
              key: ValueKey('card-$index'),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: cardBuilder?.call(run.single) ?? MissionCard(part: run.single),
            ),
        if (showOptions && parsed.options.isNotEmpty && onChoose == null)
          _bubble(
            context,
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final option in parsed.options)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 18, child: ExcludeSemantics(child: Text('•', style: MissionMarkdown.words(context)))),
                      Flexible(child: Text(option, style: MissionMarkdown.words(context))),
                    ],
                  ),
              ],
            ),
          )
        else if (showOptions && parsed.options.isNotEmpty) ...[
          const SizedBox(height: 8),
          // Quick replies: one tap answers, as the chat's own keyboard buttons.
          for (final option in parsed.options)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: OutlinedButton(
                onPressed: live ? null : () => onChoose!(option),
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

/// A block of a long message, apart from the others: the one that is being
/// written is made again at each step, and neither puts the texts of the rest
/// in order again, for selecting them, nor paints them.
class _Block extends StatefulWidget {
  final Widget child;
  const _Block({required this.child});
  @override
  State<_Block> createState() => _BlockState();
}

class _BlockState extends State<_Block> {
  final _texts = StaticSelectionContainerDelegate();

  @override
  void dispose() {
    _texts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionContainer(delegate: _texts, child: RepaintBoundary(child: widget.child));
}

/// What the address of a picture says as a path of the computer; null when it
/// is on the internet, or is the picture itself. A file that is attached
/// already is said by its id, which stays as it is. (The same as Desktop's, held
/// by the same cases.)
String? writtenPath(String address) {
  if (isAttached(address)) return address;
  final isFile = address.toLowerCase().startsWith('file:');
  if (!isFile && _elsewhere.hasMatch(address)) return null;
  // `file:///C:/a.png` and `file:///a.png`: the path comes after the name of the computer, which is this one.
  final said = isFile ? address.replaceFirst(_beforeThePath, '') : address;
  try {
    // A `%` that nothing follows is only that.
    return Uri.decodeComponent(said.replaceAll(_plainPercent, '%25'));
  } catch (_) {
    return said;
  }
}

final _elsewhere = RegExp(r'^(?:[a-z][a-z0-9+.-]+:|//)', caseSensitive: false);
final _beforeThePath = RegExp(r'^file:(?://(?:localhost)?(?=/))?(?:/(?=[a-z]:))?', caseSensitive: false);
final _plainPercent = RegExp(r'%(?![0-9a-f]{2})', caseSensitive: false);

/// A picture that a text shows: one of the computer is seen in its place, and
/// one of the internet is a link with its words, since nothing is asked of any
/// other place because of what a text says.
class _Picture extends md.ImageSyntax {
  static const tag = 'picture';

  /// What is read of it where it cannot be drawn: in a link.
  static String nameOf(md.Element picture) => switch (picture.attributes) {
    {'path': final path, 'alt': final words} => WrittenPicture.nameOf(path, words),
    _ => picture.textContent,
  };

  @override
  md.Element createNode(String destination, String? title, {required List<md.Node> Function() getChildren}) {
    final picture = super.createNode(destination, title, getChildren: getChildren).attributes;
    final address = picture['src']!, words = picture['alt']!.trim();
    if (writtenPath(address) case final path? when path.isNotEmpty) return md.Element.empty(tag)..attributes.addAll({'path': path, 'alt': words});
    final site = Uri.tryParse(address.startsWith('//') ? 'https:$address' : address);
    if (site == null || !const {'http', 'https'}.contains(site.scheme)) return md.Element(_Link.words, [md.Text(words)]);
    final file = site.pathSegments.lastWhere((part) => part.isNotEmpty, orElse: () => site.host);
    return md.Element('a', [md.Text(words.isEmpty ? file : words)])..attributes.addAll({'href': '$site', tag: ''});
  }
}

/// A link. While its address is still coming it is only words: without the look
/// of one, and with nothing to press.
class _Link extends md.LinkSyntax {
  static const words = 'words';

  @override
  md.Node createNode(String destination, String? title, {required List<md.Node> Function() getChildren}) {
    // The file itself is under the message.
    if (destination.isEmpty || isAttached(destination)) return md.Element(words, getChildren());
    // A picture in it goes where it goes.
    List<md.Node> plain() => [
      for (final node in getChildren())
        node is md.Element && (node.tag == _Picture.tag || node.attributes.containsKey(_Picture.tag)) ? md.Text(_Picture.nameOf(node)) : node,
    ];
    return super.createNode(destination, title, getChildren: plain);
  }
}

class _PictureBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfterWithContext(BuildContext context, md.Element element, TextStyle? preferredStyle, TextStyle? parentStyle) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: WrittenPicture(path: element.attributes['path']!, words: element.attributes['alt']!),
  );
}

class MissionMarkdown extends StatelessWidget {
  final String text;

  /// Text colour inside a coloured bubble (the person's).
  final Color? color;

  /// What Desktop told the agent, not what anybody says.
  final bool muted;

  /// Its last block of code is still being written: there is nothing to copy yet.
  final bool codeIsOpen;
  const MissionMarkdown({super.key, required this.text, this.color, this.muted = false, this.codeIsOpen = false});

  /// Between paragraphs and list items: a long turn reads in steps.
  static const double blockSpacing = 12;

  /// How the words of a message are written.
  static TextStyle words(BuildContext context) => TextStyle(
    fontSize: isApple(context) ? 17 : 16,
    height: 1.35,
    letterSpacing: isApple(context) ? -0.4 : 0,
    color: Theme.of(context).colorScheme.onSurface,
  );
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MarkdownBody(
      // The end of a block of code is drawn again even if the text ends there.
      data: codeIsOpen ? text : '$text\n',
      extensionSet: markdownSyntax,
      // Inside a bubble, a long press opens the copy menu instead.
      selectable: false,
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: words(context).copyWith(color: muted ? colors.textMuted : color, fontStyle: muted ? FontStyle.italic : null),
        listBullet: TextStyle(color: color ?? Theme.of(context).colorScheme.onSurface),
        blockSpacing: blockSpacing,
        listIndent: 22,
        strong: TextStyle(fontWeight: FontWeight.w700, color: color),
        a: TextStyle(
          color: color ?? colors.primary,
          decoration: TextDecoration.underline,
        ),
        // Inline `code`: the text's own colour on a faint tint, a touch
        // smaller than the prose so a file name doesn't shout.
        code: TextStyle(
          fontFamily: monoFont, fontFamilyFallback: monoFallback,
          fontSize: isApple(context) ? 14 : 13.5,
          color: color ?? Theme.of(context).colorScheme.onSurface,
          backgroundColor: (color ?? colors.textMuted).withValues(alpha: .16),
        ),
        codeblockPadding: EdgeInsets.zero,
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
        tableCellsPadding: const EdgeInsets.all(_ColumnWidth.around),
        tableBorder: TableBorder.all(color: colors.textMuted.withValues(alpha: .2)),
        tableColumnWidth: _ColumnWidth(MediaQuery.textScalerOf(context).scale(200)),
      ),
      builders: {'pre': _CodeBlockBuilder(isOpen: codeIsOpen), _Picture.tag: _PictureBuilder()},
      inlineSyntaxes: [_Link(), _Picture()],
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

/// A column of a table as wide as its words, up to [most]: beyond that they go
/// on in another line, and a longer word is never cut. A table that is wider
/// than its bubble scrolls sideways.
class _ColumnWidth extends IntrinsicColumnWidth {
  final double most;
  const _ColumnWidth(this.most);

  /// What there is around the words of a cell.
  static const around = 8.0;

  /// A path, or a name with hyphens: a line would be broken inside it.
  static final _name = RegExp(r'[!-ɏ]*[/-][!-ɏ]+');

  /// Room for the longest of them.
  static double _widthOfNames(RenderObject cell) {
    var width = 0.0;
    if (cell is! RenderParagraph) {
      cell.visitChildren((child) => width = math.max(width, _widthOfNames(child)));
      return width;
    }
    final names = _name.allMatches(cell.text.toPlainText()).toList();
    if (names.isEmpty) return 0;
    final line = TextPainter(text: cell.text, textDirection: cell.textDirection, textScaler: cell.textScaler, locale: cell.locale, strutStyle: cell.strutStyle)..layout();
    for (final name in names) {
      final boxes = line.getBoxesForSelection(TextSelection(baseOffset: name.start, extentOffset: name.end));
      if (boxes.isNotEmpty) width = math.max(width, boxes.last.right - boxes.first.left);
    }
    line.dispose();
    return width.ceilToDouble() + 2 * around;
  }

  @override
  double minIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) => maxIntrinsicWidth(cells, containerWidth);
  @override
  double maxIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      [super.minIntrinsicWidth(cells, containerWidth), math.min(super.maxIntrinsicWidth(cells, containerWidth), most), for (final cell in cells) _widthOfNames(cell)].reduce(math.max);

  // What is written is read again when its style is another.
  @override
  bool operator ==(Object other) => other is _ColumnWidth && other.most == most;
  @override
  int get hashCode => most.hashCode;
}

/// Copies a text (an agent turn, a code block): the icon turns into a check
/// for a moment (no toast), with a light tap of haptics, as the chat apps do.
class CopyTurnButton extends StatefulWidget {
  final String text;
  final Size size;
  const CopyTurnButton({super.key, required this.text, this.size = const Size(36, 32)});
  @override
  State<CopyTurnButton> createState() => _CopyTurnButtonState();
}

class _CopyTurnButtonState extends State<CopyTurnButton> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    HapticFeedback.lightImpact();
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    return Semantics(
      button: true,
      label: context.tr(_copied ? 'Copied' : 'Copy'),
      excludeSemantics: true,
      child: Pressable(
        onTap: _copy,
        child: SizedBox(
          width: widget.size.width,
          height: widget.size.height,
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: Icon(
                _copied ? (apple ? CupertinoIcons.checkmark_alt : Icons.check) : (apple ? CupertinoIcons.doc_on_doc : Icons.copy_outlined),
                key: ValueKey(_copied),
                size: 17,
                color: _copied ? c.success : c.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What can be done with a message, under it: copy it and, behind the dots, when
/// it was said. [children]: what else there is, after them.
class MessageBar extends StatelessWidget {
  static const double height = 34, touch = 40;

  final String id, text;
  final DateTime? at;

  /// It is the last of its turn: as tall as the line of the turn over the
  /// message box, whose place it takes when the turn is over.
  final bool ends;
  final List<Widget> children;
  const MessageBar({super.key, required this.id, required this.text, this.at, this.ends = false, this.children = const []});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: ends ? ActionDock.lineHeight + ActionDock.bottomGap : height,
    child: SelectionContainer.disabled(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (text.trim().isNotEmpty) CopyTurnButton(key: ValueKey('copy-$id'), text: text, size: const Size(touch, height)),
          if (at case final at?) _MessageMore(key: ValueKey('more-$id'), at: at),
          ...children,
        ],
      ),
    ),
  );
}

/// The dots of a message, and what they open: for now, its day and its time to the second.
class _MessageMore extends StatelessWidget {
  final DateTime at;
  const _MessageMore({super.key, required this.at});

  static const double _margin = 8;
  static const _day = TextStyle(fontSize: 13, height: 1.3), _time = TextStyle(fontSize: 20, height: 1.3, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]);

  @override
  Widget build(BuildContext context) {
    final c = context.colors, scaler = MediaQuery.textScalerOf(context);
    final tall = 26.0 + (scaler.scale(_day.fontSize!) * _day.height!).ceil() + (scaler.scale(_time.fontSize!) * _time.height!).ceil();
    return MenuAnchor(
      // Over the dots: what the finger covers is not what is read.
      alignmentOffset: Offset(-_margin, -tall - 4),
      clipBehavior: Clip.none,
      // The card is drawn inside, so that at the side of the screen there is room beside it.
      style: const MenuStyle(
        alignment: AlignmentDirectional.topStart,
        elevation: WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(Colors.transparent),
        shadowColor: WidgetStatePropertyAll(Colors.transparent),
        padding: WidgetStatePropertyAll(EdgeInsets.zero),
        minimumSize: WidgetStatePropertyAll(Size.zero),
      ),
      menuChildren: [
        SelectionContainer.disabled(
          child: Container(
            key: const ValueKey('message-when'),
            height: tall,
            margin: const EdgeInsets.symmetric(horizontal: _margin),
            decoration: BoxDecoration(
              color: Color.lerp(c.surfaceAlt, c.textPrimary, c.light ? 0 : .05),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.textMuted.withValues(alpha: .25)),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: c.light ? .14 : .4), blurRadius: 24, offset: const Offset(0, 8))],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(dayWords(context, at), style: _day.copyWith(color: c.textMuted)),
                    Text(clockWithSeconds(context, at), style: _time.copyWith(color: c.textPrimary)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
      builder: (context, menu, _) => Semantics(
        button: true,
        label: context.tr('More actions'),
        excludeSemantics: true,
        child: Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            menu.isOpen ? menu.close() : menu.open();
          },
          child: SizedBox(
            width: MessageBar.touch,
            height: MessageBar.height,
            child: Center(child: Icon(isApple(context) ? CupertinoIcons.ellipsis : Icons.more_horiz, size: 18, color: c.textMuted)),
          ),
        ),
      ),
    );
  }
}

/// "Today", "Yesterday" or the date.
String dayWords(BuildContext context, DateTime day) {
  final now = DateTime.now();
  return DateUtils.isSameDay(day, now)
      ? context.tr('Today')
      : DateUtils.isSameDay(day, DateTime(now.year, now.month, now.day - 1))
      ? context.tr('Yesterday')
      : MaterialLocalizations.of(context).formatMediumDate(day);
}

/// "22:43:07", or "10:43:07 PM", as the phone tells the time.
String clockWithSeconds(BuildContext context, DateTime at) => MaterialLocalizations.of(context)
    .formatTimeOfDay(TimeOfDay.fromDateTime(at), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))
    .replaceFirstMapped(RegExp(r'(\d+)(\D*)$'), (last) => '${last[1]}:${'${at.second}'.padLeft(2, '0')}${last[2]}');

/// A fenced block: the whole width of the turn, its language and a copy
/// button on top, the code below in mono, scrolling sideways instead of
/// wrapping (a command stays one line you can read and copy as it is).
class _CodeBlockBuilder extends MarkdownElementBuilder {
  _CodeBlockBuilder({required this.isOpen});
  final bool isOpen;

  // The block's text is drawn by [MissionCodeBlock]. Answering nothing here would leave an
  // empty run of inline text pending, which flutter_markdown only flushes when it holds
  // something: a message ending with a code block then failed (`_inlines.isEmpty`).
  @override
  Widget? visitText(md.Text text, TextStyle? preferredStyle) => const SizedBox.shrink();

  @override
  Widget? visitElementAfterWithContext(BuildContext context, md.Element element, TextStyle? preferredStyle, TextStyle? parentStyle) {
    final code = element.children?.whereType<md.Element>().where((e) => e.tag == 'code').firstOrNull;
    final language = (code?.attributes['class'] ?? '').replaceFirst('language-', '').trim();
    final text = element.textContent.replaceFirst(RegExp(r'\n+$'), '');
    return MissionCodeBlock(code: text, language: language, isOpen: isOpen);
  }
}

class MissionCodeBlock extends StatelessWidget {
  final String code;
  final String language;

  /// It is still being written: its button waits, and its place is kept.
  final bool isOpen;
  const MissionCodeBlock({super.key, required this.code, this.language = '', this.isOpen = false});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = switch (language.toLowerCase()) {
      'sh' || 'bash' || 'zsh' || 'shell' || 'console' => context.tr('Command'),
      '' => context.tr('Code'),
      _ => language,
    };
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 14, right: 4, top: 2),
            child: Row(
              children: [
                // It is not copied with the code.
                Expanded(
                  child: SelectionContainer.disabled(
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.textMuted),
                    ),
                  ),
                ),
                Visibility(visible: !isOpen, maintainSize: true, maintainAnimation: true, maintainState: true, child: CopyTurnButton(text: code)),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: c.textMuted.withValues(alpha: .14)),
          // The right edge fades: a long line reads as "slide for more".
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => LinearGradient(
              colors: const [Colors.white, Colors.white, Colors.transparent],
              stops: [0, rect.width <= 28 ? 0 : 1 - 28 / rect.width, 1],
            ).createShader(rect),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 12, 28, 14),
              child: Text(
                code,
                softWrap: false,
                style: TextStyle(
                  fontFamily: monoFont,
                  fontFamilyFallback: monoFallback,
                  fontSize: 13,
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The person's bubble: a lifted neutral grey with the normal text colour,
/// as chat apps do — not the accent (near-white in dark mode, which read as a
/// selected message).
Color userBubbleColor(BuildContext context) {
  final c = context.colors;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return Color.alphaBlend(Theme.of(context).colorScheme.onSurface.withValues(alpha: dark ? .10 : .07), c.surfaceAlt);
}

/// Text that selects as anywhere on the platform (Copy, Select All), plus
/// "Ask aside" with the selection when the mission offers it.
/// Where an Ask aside about a message stands: the question is out (the
/// message's halo breathes), its answer is open (the halo holds), or done.
enum AskPhase { idle, asking, answered }

/// Asks aside about [quote], moving [phase] along as the question goes out,
/// the answer opens, and it closes.
typedef AskAside = Future<void> Function(String quote, ValueNotifier<AskPhase> phase);

/// The selection menu (Copy, Select All…) with Ask aside right after Copy,
/// so a phone shows it on the menu's first page, not behind iOS's "›".
Widget _askMenu(BuildContext context, SelectableRegionState region, String text, void Function(String text)? ask) {
  final items = [...region.contextMenuButtonItems];
  if (ask != null && text.trim().isNotEmpty) {
    final copy = items.indexWhere((i) => i.type == ContextMenuButtonType.copy);
    items.insert(
      copy + 1,
      ContextMenuButtonItem(
        label: context.tr('Ask aside'),
        onPressed: () {
          region.hideToolbar();
          ask(text.trim());
        },
      ),
    );
  }
  // Nothing stays selected once the focus goes somewhere else, and a screen reader takes it to what it presses.
  return ExcludeFocus(child: AdaptiveTextSelectionToolbar.buttonItems(anchors: region.contextMenuAnchors, buttonItems: items));
}

/// One selection over a whole conversation, so a passage can run across
/// several messages. Ask aside lights every message the selection touches.
class AskAsideController {
  final AskAside? onAsk;

  /// Whether Ask aside is on offer now (the connection may not allow it).
  final bool Function() available;
  AskAsideController(this.onAsk, {bool Function()? available}) : available = available ?? _always;
  static bool _always() => true;

  final _bubbles = <Object, SelectionListenerNotifier>{};

  /// The messages a question is about, and where it stands.
  final state = ValueNotifier<({Set<Object> ids, AskPhase phase})>((ids: const {}, phase: AskPhase.idle));

  void register(Object id, SelectionListenerNotifier notifier) => _bubbles[id] = notifier;
  void unregister(Object id) => _bubbles.remove(id);

  Set<Object> get _selected => {
    for (final e in _bubbles.entries)
      if (e.value.registered && e.value.selection.status == SelectionStatus.uncollapsed) e.key,
  };

  void ask(String text) {
    final onAsk = this.onAsk;
    if (onAsk == null) return;
    final ids = _selected;
    final phase = ValueNotifier(AskPhase.idle);
    void sync() => state.value = (ids: ids, phase: phase.value);
    phase.addListener(sync);
    onAsk(text, phase).whenComplete(() {
      phase.removeListener(sync);
      phase.dispose();
      // Idle with the same messages: their halos fade out.
      state.value = (ids: ids, phase: AskPhase.idle);
    });
  }

  void dispose() => state.dispose();
}

class _AskAsideScope extends InheritedWidget {
  final AskAsideController controller;
  const _AskAsideScope({required this.controller, required super.child});
  @override
  bool updateShouldNotify(_AskAsideScope old) => old.controller != controller;
}

/// What is selected, as it is read: each point of a list and each row of a
/// table in its line, and an empty one between two paragraphs, or messages.
class _Passage extends StaticSelectionContainerDelegate {
  static final _bullet = RegExp(r'^(?:•|\d+\.)$');

  /// Each thing joins what it is in after a frame, one inside another: the
  /// last ones would wait for a frame that nobody asks for, and a long press
  /// would find nothing to select.
  @override
  void add(Selectable selectable) {
    super.add(selectable);
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Each text, in its order, also those of what scrolls by itself.
  static Iterable<Selectable> _textsOf(Iterable<Selectable> selectables) sync* {
    for (final one in selectables) {
      if (one case State<SelectionContainer>(widget: SelectionContainer(delegate: MultiSelectableSelectionContainerDelegate(selectables: final inside)))) {
        yield* _textsOf(inside);
      } else {
        yield one;
      }
    }
  }

  @override
  SelectedContent? getSelectedContent() {
    // The texts that are one beside the other: the cells of a row, or a point and what it says.
    final lines = <List<String>>[];
    var bottom = double.negativeInfinity;
    for (final one in _textsOf(selectables)) {
      final words = one.getSelectedContent()?.plainText ?? '';
      if (words.isEmpty) continue;
      final place = MatrixUtils.transformRect(one.getTransformTo(null), one.boundingBoxes.reduce((all, box) => all.expandToInclude(box)));
      place.top < bottom - 1 ? lines.last.add(words) : lines.add([words]);
      bottom = place.bottom;
    }
    if (lines.isEmpty) return null;
    final passage = StringBuffer();
    var before = const <String>[];
    for (final line in lines) {
      final isPoint = _bullet.hasMatch(line.first), isRow = line.length > 1 && !isPoint;
      if (before.isNotEmpty) passage.write(isPoint || (isRow && before.length > 1 && !_bullet.hasMatch(before.first)) ? '\n' : '\n\n');
      passage.write(line.join(isRow ? '\t' : ' '));
      before = line;
    }
    return SelectedContent(plainText: '$passage');
  }
}

/// A region where text is selected, with Ask aside.
class _SelectablePassage extends StatefulWidget {
  final ValueChanged<String> onSelected;
  final SelectableRegionContextMenuBuilder menu;
  final Widget child;
  const _SelectablePassage({required this.onSelected, required this.menu, required this.child});
  @override
  State<_SelectablePassage> createState() => _SelectablePassageState();
}

class _SelectablePassageState extends State<_SelectablePassage> {
  final _passage = _Passage();

  @override
  void dispose() {
    _passage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
    onSelectionChanged: (content) => widget.onSelected(content?.plainText ?? ''),
    contextMenuBuilder: widget.menu,
    child: SelectionContainer(delegate: _passage, child: widget.child),
  );
}

/// Makes [child] (a conversation) one selectable region with Ask aside.
class ConversationSelection extends StatefulWidget {
  final AskAsideController controller;
  final Widget child;
  const ConversationSelection({super.key, required this.controller, required this.child});
  @override
  State<ConversationSelection> createState() => _ConversationSelectionState();
}

class _ConversationSelectionState extends State<ConversationSelection> {
  String _selected = '';

  @override
  void dispose() {
    if (_selected.isNotEmpty) textSelectionActive.value = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _AskAsideScope(
    controller: widget.controller,
    child: _SelectablePassage(
      onSelected: (words) {
        _selected = words;
        textSelectionActive.value = _selected.isNotEmpty;
      },
      menu: (menuContext, region) =>
          _askMenu(context, region, _selected, widget.controller.onAsk == null || !widget.controller.available() ? null : widget.controller.ask),
      // Under the selection area: a swipe over the conversation still goes
      // Back (or opens the menu) while nothing is selected.
      child: SwipeToNavigation(child: widget.child),
    ),
  );
}

/// A message's text that selects as anywhere on the platform. Inside a
/// [ConversationSelection] it joins the conversation's selection and wears
/// the Ask aside halo when a question is about it; alone, it is its own
/// selectable region with its own Ask aside.
class SelectableBubble extends StatefulWidget {
  final Widget child;
  final AskAside? onAskAside;

  /// Told when something in it is selected, and when it no longer is.
  final ValueChanged<bool>? onSelected;

  /// The bubble's corners (its halo follows them).
  final BorderRadius radius;
  const SelectableBubble({super.key, required this.child, this.onAskAside, this.onSelected, this.radius = const BorderRadius.all(Radius.circular(20))});
  @override
  State<SelectableBubble> createState() => _SelectableBubbleState();
}

class _SelectableBubbleState extends State<SelectableBubble> {
  String _selected = '';
  late final _listener = SelectionListenerNotifier()..addListener(_tell);
  AskAsideController? _scope;

  void _tell() {
    if (_listener.registered) widget.onSelected?.call(_listener.selection.status == SelectionStatus.uncollapsed);
  }

  /// Standalone: a question asked aside about this message alone.
  final _ask = ValueNotifier(AskPhase.idle);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = context.dependOnInheritedWidgetOfExactType<_AskAsideScope>()?.controller;
    if (scope != _scope) {
      _scope?.unregister(this);
      _scope = scope;
      _scope?.register(this, _listener);
    }
  }

  @override
  void dispose() {
    _scope?.unregister(this);
    if (_scope == null && _selected.isNotEmpty) textSelectionActive.value = false;
    _listener.dispose();
    _ask.dispose();
    super.dispose();
  }

  Widget _halo(AskPhase phase, Widget child) => BreathingHalo(
    color: context.colors.aside,
    visible: phase != AskPhase.idle,
    breathing: phase == AskPhase.asking,
    radius: widget.radius,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final scope = _scope;
    if (scope != null) {
      return SelectionListener(
        selectionNotifier: _listener,
        child: ValueListenableBuilder(
          valueListenable: scope.state,
          child: widget.child,
          builder: (context, s, child) => _halo(s.ids.contains(this) ? s.phase : AskPhase.idle, child!),
        ),
      );
    }
    final ask = widget.onAskAside;
    return _SelectablePassage(
      onSelected: (words) {
        _selected = words;
        textSelectionActive.value = _selected.isNotEmpty;
        widget.onSelected?.call(_selected.isNotEmpty);
      },
      menu: (menuContext, region) => _askMenu(
        context,
        region,
        _selected,
        ask == null
            ? null
            : (text) => ask(text, _ask).whenComplete(() {
                if (mounted) _ask.value = AskPhase.idle;
              }),
      ),
      child: ValueListenableBuilder<AskPhase>(valueListenable: _ask, child: widget.child, builder: (context, phase, child) => _halo(phase, child!)),
    );
  }
}
