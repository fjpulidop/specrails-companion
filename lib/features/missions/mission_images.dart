import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_models.dart';

/// Loads one image's bytes from Desktop.
typedef MissionImageLoader = Future<Uint8List> Function(String attachmentId);

/// The files a mission message carries, under its bubble: images inline (tap
/// for full screen), anything else as a named chip to open on Desktop.
class MissionImages extends StatelessWidget {
  final String cacheScope;
  final List<MissionAttachment> attachments;
  final MissionImageLoader load;
  final bool alignEnd;
  const MissionImages({
    super.key,
    required this.cacheScope,
    required this.attachments,
    required this.load,
    this.alignEnd = false,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Wrap(
      alignment: alignEnd ? WrapAlignment.end : WrapAlignment.start,
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final a in attachments)
          a.isImage
              ? _MissionImage(key: ValueKey('$cacheScope/${a.id}'), cacheKey: '$cacheScope/${a.id}', attachment: a, load: load)
              : Tooltip(
                  message: context.tr('Open it on Desktop'),
                  child: Chip(
                    avatar: const Icon(Icons.insert_drive_file_outlined, size: 16),
                    label: AppText(a.name.isEmpty ? 'File' : a.name),
                  ),
                ),
      ],
    ),
  );
}

class _MissionImage extends StatefulWidget {
  final String cacheKey;
  final MissionAttachment attachment;
  final MissionImageLoader load;
  const _MissionImage({super.key, required this.cacheKey, required this.attachment, required this.load});
  @override
  State<_MissionImage> createState() => _MissionImageState();
}

class _MissionImageState extends State<_MissionImage> {
  /// Decoded bytes survive snapshot refreshes and reopening the mission; a few
  /// recent images only, so a long visual mission does not hold them all.
  static final Map<String, Uint8List> _cache = {};
  static const _cacheSize = 12;

  Uint8List? _bytes;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _bytes = _cache[widget.cacheKey];
    if (_bytes == null) _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _error = null);
    try {
      final bytes = await widget.load(widget.attachment.id);
      _cache.remove(widget.cacheKey);
      _cache[widget.cacheKey] = bytes;
      while (_cache.length > _cacheSize) {
        _cache.remove(_cache.keys.first);
      }
      if (mounted) setState(() => _bytes = bytes);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _openFull(Uint8List bytes) => showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (ctx) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 5,
              child: Center(child: Image.memory(bytes, semanticLabel: widget.attachment.name)),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: SafeArea(
              child: IconButton.filledTonal(
                tooltip: ctx.tr('Close'),
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    final frame = BoxDecoration(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: context.colors.border),
    );
    if (bytes == null) {
      return Container(
        width: 240,
        height: 160,
        decoration: frame,
        alignment: Alignment.center,
        child: _error == null
            ? Semantics(label: context.tr('Loading image'), child: const CircularProgressIndicator(strokeWidth: 2))
            : TextButton.icon(
                onPressed: _fetch,
                icon: const Icon(Icons.refresh, size: 18),
                label: const AppText('Image did not load. Retry'),
              ),
      );
    }
    return Semantics(
      button: true,
      label: context.tr('Open image'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openFull(bytes),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          // A tiny image still leaves a comfortable tap target.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64, minHeight: 64, maxWidth: 520, maxHeight: 360),
            child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true, semanticLabel: widget.attachment.name),
          ),
        ),
      ),
    );
  }
}
