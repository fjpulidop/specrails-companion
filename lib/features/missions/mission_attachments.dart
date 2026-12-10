import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_providers.dart';
import '../deliveries/decision_flow.dart';

/// Desktop's inline attachment limit (MCP `attach` with `options.base64`).
const maxAttachmentBytes = 5 * 1024 * 1024;

/// A file already uploaded to the mission, waiting to go with the next message.
class PendingAttachment {
  final String id;
  final String name;
  final String type;
  final int size;

  /// Bytes of an image, for the chip's thumbnail.
  final Uint8List? preview;
  const PendingAttachment({required this.id, required this.name, required this.type, required this.size, this.preview});

  bool get isImage => type.startsWith('image/');
}

enum AttachmentSource { camera, photos, file }

const _mime = {
  '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.gif': 'image/gif', '.webp': 'image/webp', '.heic': 'image/heic',
  '.pdf': 'application/pdf', '.txt': 'text/plain', '.md': 'text/markdown', '.json': 'application/json', '.csv': 'text/csv',
};

String mimeFor(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? 'application/octet-stream' : _mime[name.substring(dot).toLowerCase()] ?? 'application/octet-stream';
}

/// Where the phone can take an attachment from: the camera only where there is one to open.
List<AttachmentSource> attachmentSources() => [
  if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android)) AttachmentSource.camera,
  AttachmentSource.photos,
  AttachmentSource.file,
];

/// Picks a photo or file and uploads it to [missionId] through Desktop's MCP
/// `attach` (inline bytes, ≤ 5 MB). Photos are scaled down first. Returns the
/// uploaded attachment, or null when the person backed out or it failed (the
/// reason is shown).
Future<PendingAttachment?> pickAndAttach(BuildContext context, WidgetRef ref, String missionId) =>
    pickAndAttachTo(context, ref, tool: 'specrails_missions', target: {'ref': 'mission:$missionId'});

/// A photo or file picked on the phone, not uploaded yet (New mission keeps
/// it until the mission exists).
class PickedFile {
  final String name;
  final String type;
  final Uint8List bytes;
  const PickedFile({required this.name, required this.type, required this.bytes});

  /// As a chip of [PendingAttachmentsBar] (its id is a local stand-in).
  PendingAttachment get chip => PendingAttachment(id: 'local:$name', name: name, type: type, size: bytes.length, preview: type.startsWith('image/') ? bytes : null);
}

/// Picks a photo or file (photos scaled down, ≤ 5 MB). Null when the person
/// backed out or it cannot be sent (the reason is shown).
Future<PickedFile?> pickAttachmentFile(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final source = await showModalBottomSheet<AttachmentSource>(
    context: context,
    backgroundColor: context.colors.surface,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final s in attachmentSources())
          ListTile(
            key: ValueKey('attach-${s.name}'),
            leading: Icon(switch (s) { AttachmentSource.camera => Icons.photo_camera_outlined, AttachmentSource.photos => Icons.photo_library_outlined, AttachmentSource.file => Icons.attach_file }),
            title: AppText(switch (s) { AttachmentSource.camera => 'Take a photo', AttachmentSource.photos => 'Choose a photo', AttachmentSource.file => 'Choose a file' }),
            onTap: () => Navigator.pop(ctx, s),
          ),
      ]),
    ),
  );
  if (source == null || !context.mounted) return null;
  Uint8List? bytes;
  String? name;
  try {
    if (source == AttachmentSource.file) {
      final file = (await FilePicker.pickFiles()).firstOrNull;
      bytes = await file?.readAsBytes();
      name = file?.name;
    } else {
      final image = await ImagePicker().pickImage(
        source: source == AttachmentSource.camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 2400,
        maxHeight: 2400,
        imageQuality: 85,
      );
      bytes = await image?.readAsBytes();
      name = image?.name;
    }
  } catch (_) {
    messenger.showSnackBar(SnackBar(content: AppText('Could not open the picker.')));
    return null;
  }
  if (bytes == null || name == null || !context.mounted) return null;
  if (bytes.length > maxAttachmentBytes) {
    messenger.showSnackBar(SnackBar(content: Text(context.trf('Files up to {size} MB can be attached from the phone.', {'size': 5}))));
    return null;
  }
  final cleanName = name.replaceAll(RegExp(r'[/\\]'), '_');
  return PickedFile(name: cleanName, type: mimeFor(cleanName), bytes: bytes);
}

/// Uploads [file] to whatever [target] names through [tool]'s MCP `attach`
/// (inline bytes). Null when it failed (the reason is shown).
Future<PendingAttachment?> uploadAttachment(BuildContext context, WidgetRef ref, PickedFile file, {required String tool, required Map<String, dynamic> target}) async {
  final messenger = ScaffoldMessenger.of(context);
  final client = ref.read(mcpClientProvider);
  if (client == null) return null;
  final env = await client.call(tool, {
    'action': 'attach',
    ...target,
    'options': {'file': file.name, 'base64': base64Encode(file.bytes), 'mimeType': file.type},
  });
  if (!context.mounted) return null;
  final id = env.data['attachmentId'] ?? env.data['id'] ?? (env.ok ? file.name : null);
  if (!env.ok || id is! String) {
    messenger.showSnackBar(SnackBar(content: Text(mcpFailureText(context, env)), backgroundColor: context.colors.danger));
    return null;
  }
  return PendingAttachment(id: id, name: file.name, type: file.type, size: file.bytes.length, preview: file.type.startsWith('image/') ? file.bytes : null);
}

/// Picks a photo or file and attaches it to whatever [target] names through
/// [tool]'s MCP `attach` (a mission, a spec…). Same limits and checks.
Future<PendingAttachment?> pickAndAttachTo(BuildContext context, WidgetRef ref, {required String tool, required Map<String, dynamic> target}) async {
  final file = await pickAttachmentFile(context);
  if (file == null || !context.mounted) return null;
  return uploadAttachment(context, ref, file, tool: tool, target: target);
}

/// The attachments that go with the next message, each removable before sending.
class PendingAttachmentsBar extends StatelessWidget {
  final List<PendingAttachment> items;
  final ValueChanged<PendingAttachment> onRemove;
  const PendingAttachmentsBar({super.key, required this.items, required this.onRemove});
  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    return SizedBox(
      height: 64,
      child: ListView(
        key: const ValueKey('pending-attachments'),
        scrollDirection: Axis.horizontal,
        children: [
          for (final a in items)
            Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 6),
              child: Stack(clipBehavior: Clip.none, children: [
                Container(
                  width: a.isImage ? 56 : 150,
                  height: 56,
                  decoration: BoxDecoration(color: c.surfaceAlt, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.border)),
                  clipBehavior: Clip.antiAlias,
                  child: a.preview != null
                      ? Image.memory(a.preview!, fit: BoxFit.cover, semanticLabel: a.name)
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(children: [
                            Icon(Icons.insert_drive_file_outlined, size: 18, color: c.textMuted),
                            const SizedBox(width: 6),
                            Expanded(child: Text(a.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11))),
                          ]),
                        ),
                ),
                Positioned(
                  right: -8,
                  top: -8,
                  child: IconButton(
                    key: ValueKey('remove-attachment-${a.id}'),
                    tooltip: context.tr('Remove'),
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    style: IconButton.styleFrom(backgroundColor: c.surface),
                    onPressed: () => onRemove(a),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ]),
            ),
        ],
      ),
    );
  }
}
