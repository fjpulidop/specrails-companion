import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier, VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cloud/cloud_providers.dart';
import 'providers.dart';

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

/// What the person has written to their agents and has not sent, while the
/// page is open. It outlives the screens and the link it was written through:
/// going to another mission, to another computer or, from a notice, to the
/// cloud's copy loses none of it. It is in memory only, never stored, and goes
/// when its computer is unpaired or the cloud is signed out of.
class Drafts extends ChangeNotifier {
  final _owners = <String, MissionDrafts>{};

  /// One for each mission, whatever it is read through, with whose it is.
  final _boxes = <String, ({String text, MissionDrafts by})>{};
  VoidCallback? _end;

  /// What the message box of [mission] has.
  String of(String mission) => _boxes[mission]?.text ?? '';

  /// A link to the missions of [owner] takes the place of the one there was,
  /// which hears of it. [onEnd]: the same, for this one.
  MissionDrafts begin(String owner, VoidCallback onEnd) {
    end();
    _end = onEnd;
    return _owners[owner] ??= MissionDrafts._(this);
  }

  /// The link there was leads to those missions no more.
  void end() {
    final onEnd = _end;
    _end = null;
    onEnd?.call();
  }

  /// Unpaired, or signed out.
  void forget(String owner) => _owners.remove(owner)?.clear();

  /// Said once what goes on now is done: it may be a screen being built.
  void _changed() => scheduleMicrotask(notifyListeners);
}

/// What is written in the missions of a computer, or of the cloud.
class MissionDrafts {
  MissionDrafts._(this._all);
  final Drafts _all;

  /// What goes with the next message of each mission. Only their computer has the files.
  final attachments = <String, List<PendingAttachment>>{};

  String of(String mission) => _all.of(mission);

  /// Once forgotten, what ends later brings nothing back.
  void keep(String mission, String text) {
    if (text == of(mission) || !_all._owners.containsValue(this)) return;
    text.isEmpty ? _all._boxes.remove(mission) : _all._boxes[mission] = (text: text, by: this);
    _all._changed();
  }

  /// [file] goes with the next message of [mission], also if its screen was
  /// closed while it went up.
  void attach(String mission, PendingAttachment file) {
    if (!_all._owners.containsValue(this)) return;
    (attachments[mission] ??= []).add(file);
    _all._changed();
  }

  /// [text] did not leave: it is in its box again, before what was written after it.
  void giveBack(String mission, String text) => keep(mission, [text, if (of(mission).trim().isNotEmpty) of(mission)].join('\n'));

  void clear() {
    attachments.clear();
    _all._boxes.removeWhere((_, box) => identical(box.by, this));
    _all._changed();
  }
}

final draftsProvider = Provider<Drafts>((ref) => Drafts());

const cloudMissions = 'cloud';

/// Whose missions the screens show: the cloud's, or those of the computer
/// paired with, by its id.
final missionsOwnerProvider = Provider<String>((ref) => ref.watch(sourceProvider) == DataSource.cloud ? cloudMissions : ref.watch(desktopProvider)?.hubInstanceId ?? '');
