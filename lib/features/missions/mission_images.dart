import 'dart:typed_data';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_models.dart';
import '../../data/mission_repository.dart' show MissionRequestException;

/// Loads one image's bytes from Desktop.
typedef MissionImageLoader = Future<Uint8List> Function(String attachmentId);

/// The files of a message, for its text and for what goes under it.
class MessageFiles extends InheritedWidget {
  /// Whose they are, to know them again: the project and the mission.
  final String scope;

  /// Null while they are not known: its text is still being written.
  final List<MissionAttachment>? files;

  /// Null where they cannot be asked for.
  final MissionImageLoader? load;

  /// The large one, where [load] only brings a small one. Null: it is the same.
  final MissionImageLoader? loadWhole;
  const MessageFiles({super.key, required this.scope, required this.files, required this.load, this.loadWhole, required super.child});

  /// The one that is looked at closely.
  Future<Uint8List> Function() whole(MissionAttachment file) => loadWhole == null
      ? () => _SeenPictures.get('$scope/${file.id}', () => load!(file.id))
      : () => _SeenPictures.get('$scope/${file.id}/whole', () => loadWhole!(file.id));

  static MessageFiles? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MessageFiles>();

  /// The one that the text says by this [path].
  MissionAttachment? writtenAs(String path) => files?.where((one) => one.writtenAs == path).firstOrNull;

  @override
  bool updateShouldNotify(MessageFiles old) => old.scope != scope || old.files != files || (old.load == null) != (load == null);
}

/// The files a mission message carries, under its bubble: images inline (tap
/// for full screen), anything else as a name to open on Desktop. What its text
/// shows is not drawn again.
class MissionImages extends StatelessWidget {
  final bool alignEnd;
  const MissionImages({super.key, this.alignEnd = false});

  @override
  Widget build(BuildContext context) {
    final all = MessageFiles.of(context)!;
    final MessageFiles(:scope, :files, :load) = all;
    final under = [for (final one in files ?? const <MissionAttachment>[]) if (one.writtenAs == null) one];
    if (under.isEmpty || load == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        alignment: alignEnd ? WrapAlignment.end : WrapAlignment.start,
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final one in under)
            one.isImage
                ? _MissionImage(key: ValueKey('$scope/${one.id}'), cacheKey: '$scope/${one.id}', attachment: one, load: load, whole: all.whole(one), alignEnd: alignEnd)
                : Tooltip(
                    message: context.tr('Open it on Desktop'),
                    child: FileName(name: one.name.isEmpty ? context.tr('File') : one.name, size: one.size),
                  ),
        ],
      ),
    );
  }
}

/// Whether an address says a file by its id, one that the conversation has.
bool isAttached(String address) => _attached.hasMatch(address);
final _attached = RegExp(r'^attachment:[\w-]{1,100}$');

/// A picture that the text of a message shows, small: it opens whole. One that
/// cannot be opened here says its name and why. [words]: what the text says of it.
class WrittenPicture extends StatelessWidget {
  final String path, words;
  const WrittenPicture({super.key, required this.path, required this.words});

  /// `Sign in · sign-in.png`, once if they are the same.
  static String nameOf(String path, String words) {
    if (isAttached(path)) return words;
    final file = path.split(RegExp(r'[/\\]')).lastWhere((part) => part.isNotEmpty, orElse: () => path);
    return words.isEmpty || words == file ? file : '$words · $file';
  }

  @override
  Widget build(BuildContext context) {
    final all = MessageFiles.of(context), file = all?.writtenAs(path), load = all?.load, said = nameOf(path, words), name = said.isEmpty ? context.tr('File') : said;
    if (file != null && file.isImage && load != null) {
      final key = '${all!.scope}/${file.id}';
      return _MissionImage(key: ValueKey(key), cacheKey: key, attachment: file, name: name, load: load, whole: all.whole(file), alignEnd: false);
    }
    final isMissing = file == null && (all == null || all.files != null);
    final picture = FileName(
      name: name,
      size: file?.size ?? 0,
      icon: isMissing ? Icons.hide_image_outlined : (isApple(context) ? CupertinoIcons.photo : Icons.image_outlined),
    );
    if (file == null && !isMissing) return picture;
    final why = isMissing ? context.trf('{name}: this picture is not here', {'name': name}) : context.tr('Open it on Desktop');
    return Semantics(
      label: isMissing ? why : '$name. $why',
      excludeSemantics: true,
      child: Tooltip(message: why, triggerMode: TooltipTriggerMode.tap, child: picture),
    );
  }
}

/// `240 KB`, `1.5 MB`: as Desktop counts them.
String fileSize(BuildContext context, int bytes) {
  final language = Localizations.localeOf(context).languageCode, kilos = bytes / 1024, isBig = kilos >= 1024;
  final value = isBig ? kilos / 1024 : kilos, number = NumberFormat.decimalPattern(language)..maximumFractionDigits = value >= 100 ? 0 : 1;
  return '${number.format(value)}\u00a0${isBig ? 'M' : 'K'}${language == 'fr' ? 'o' : 'B'}';
}

/// A file by its name. [size]: 0 while it is not known.
class FileName extends StatelessWidget {
  final String name;
  final int size;
  final IconData icon;
  const FileName({super.key, required this.name, this.size = 0, this.icon = Icons.insert_drive_file_outlined});

  @override
  Widget build(BuildContext context) {
    final c = context.colors, line = Theme.of(context).textTheme.bodyMedium!.copyWith(fontSize: 14, height: 1.3);
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.textMuted.withValues(alpha: .25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: c.textMuted),
          const SizedBox(width: 8),
          Flexible(child: Text(name, maxLines: 3, overflow: TextOverflow.ellipsis, style: line)),
          if (size > 0) ...[
            const SizedBox(width: 8),
            Text(fileSize(context, size), style: line.copyWith(color: c.textMuted, fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ],
      ),
    );
  }
}

/// The pictures seen last, decoded no more than once: they survive a new read
/// and reopening the mission; a few of them only, so a long visual mission does
/// not hold them all.
abstract final class _SeenPictures {
  static final _bytes = <String, Uint8List>{};
  static const _most = 12;

  static Uint8List? of(String key) => _bytes[key];

  static Future<Uint8List> get(String key, Future<Uint8List> Function() load) async {
    final bytes = _bytes[key] ?? await load();
    _bytes
      ..remove(key)
      ..[key] = bytes;
    while (_bytes.length > _most) {
      _bytes.remove(_bytes.keys.first);
    }
    return bytes;
  }
}

class _MissionImage extends StatefulWidget {
  final String cacheKey;
  final MissionAttachment attachment;

  /// What the text says of it. Null: the name of its file.
  final String? name;
  final MissionImageLoader load;
  final Future<Uint8List> Function() whole;
  final bool alignEnd;
  const _MissionImage({super.key, required this.cacheKey, required this.attachment, this.name, required this.load, required this.whole, required this.alignEnd});
  @override
  State<_MissionImage> createState() => _MissionImageState();
}

class _MissionImageState extends State<_MissionImage> {
  /// As tall from the first frame as with its picture: nothing under it moves when it comes.
  static const _height = 240.0;

  late Uint8List? _bytes = _SeenPictures.of(widget.cacheKey);
  Object? _error;

  @override
  void initState() {
    super.initState();
    if (_bytes == null) _fetch();
  }

  Future<Uint8List> _get() => _SeenPictures.get(widget.cacheKey, () => widget.load(widget.attachment.id));

  Future<void> _fetch() async {
    setState(() => _error = null);
    try {
      final bytes = await _get();
      if (mounted) setState(() => _bytes = bytes);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) {
      return Container(
        width: _height,
        height: _height,
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.colors.border),
        ),
        alignment: Alignment.center,
        child: _error == null ? const _Loading() : _Retry(why: _whyNot(_error), onPressed: _fetch),
      );
    }
    return SizedBox(
      height: _height,
      child: Align(
        alignment: widget.alignEnd ? Alignment.topRight : Alignment.topLeft,
        widthFactor: 1,
        child: Semantics(
          button: true,
          label: context.tr('Open image'),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openWhole(context, name: widget.name ?? widget.attachment.name, small: bytes, bytes: widget.whole),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              // A tiny image still leaves a comfortable tap target.
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 64, minHeight: 64, maxWidth: 520, maxHeight: _height),
                child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true, semanticLabel: widget.name ?? widget.attachment.name),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) => Semantics(label: context.tr('Loading image'), child: const CircularProgressIndicator(strokeWidth: 2));
}

class _Retry extends StatelessWidget {
  /// What its computer said, when that is known.
  final String? why;
  final VoidCallback onPressed;
  const _Retry({this.why, required this.onPressed});
  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onPressed,
    icon: Icon(why == null ? Icons.refresh : Icons.image_outlined, size: 18),
    label: AppText(why ?? 'Image did not load. Retry'),
  );
}

/// Why a picture does not come from the computer that has it. Null: it is not
/// known, and trying again is all there is.
String? _whyNot(Object? error) => switch (error) {
  MissionRequestException(message: 'computer_off') => 'It can be seen when its computer is on',
  MissionRequestException(message: 'not_there') => 'It is not on its computer any more',
  MissionRequestException(message: 'too_large') => 'It is too large to see it here',
  MissionRequestException(message: 'older') => 'Update Specrails on its computer to see it',
  _ => null,
};

/// A picture over the whole screen, to look at it closely. [small]: what is seen of it until it comes.
Future<void> _openWhole(BuildContext context, {required String name, Uint8List? small, required Future<Uint8List> Function() bytes}) => showDialog<void>(
  context: context,
  barrierColor: Colors.black87,
  builder: (context) => Dialog.fullscreen(
    backgroundColor: Colors.black,
    child: Stack(
      children: [
        Positioned.fill(child: _WholePicture(name: name, small: small, bytes: bytes)),
        Positioned(
          top: 8,
          right: 8,
          child: SafeArea(
            child: IconButton.filledTonal(
              tooltip: context.tr('Close'),
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ],
    ),
  ),
);

class _WholePicture extends StatefulWidget {
  final String name;
  final Uint8List? small;
  final Future<Uint8List> Function() bytes;
  const _WholePicture({required this.name, this.small, required this.bytes});
  @override
  State<_WholePicture> createState() => _WholePictureState();
}

class _WholePictureState extends State<_WholePicture> {
  late var _bytes = widget.bytes();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _bytes,
    builder: (context, read) => switch (read) {
      AsyncSnapshot(connectionState: != ConnectionState.done) => _over(const _Loading()),
      AsyncSnapshot(:final data?) => InteractiveViewer(
        maxScale: 5,
        child: Center(child: Image.memory(data, semanticLabel: widget.name)),
      ),
      _ => _over(_Retry(why: _whyNot(read.error), onPressed: () => setState(() { _bytes = widget.bytes(); }))),
    },
  );

  /// Over the small one, when there is one.
  Widget _over(Widget what) => switch (widget.small) {
    null => Center(child: what),
    final small => Column(children: [
      Expanded(child: Center(child: Image.memory(small, semanticLabel: widget.name))),
      SafeArea(top: false, child: SizedBox(height: 72, child: Center(child: what))),
    ]),
  };
}
