import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier, VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cloud/cloud_providers.dart';
import 'prefs_cache.dart';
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

  PendingAttachment.fromJson(Map<String, dynamic> json) : this(id: json['id'] as String, name: json['name'] as String, type: json['type'] as String, size: json['size'] as int);
  Map<String, Object> toJson() => {'id': id, 'name': name, 'type': type, 'size': size};

  bool get isImage => type.startsWith('image/');
}

/// A photo or file picked on the phone, not uploaded yet (New mission keeps
/// it until the mission exists).
class PickedFile {
  final String name;
  final String type;
  final Uint8List bytes;
  const PickedFile({required this.name, required this.type, required this.bytes});

  /// As a chip of the message box (its id is a local stand-in).
  PendingAttachment get chip => PendingAttachment(id: 'local:$name', name: name, type: type, size: bytes.length, preview: type.startsWith('image/') ? bytes : null);
}

/// The first message of a mission that has not begun, and where and on what it is to begin, as far as the person chose.
typedef NewMission = ({String text, String? project, String? provider, String? model, String? effort});

/// What the person has written to their agents and has not sent. It outlives
/// the screens and the link it was written through: going to another mission,
/// to another computer or, from a notice, to the cloud's copy loses none of
/// it. Nor does closing the page: it is on the phone as soon as it is written.
/// It goes when it is sent, when its computer is unpaired or puts this phone
/// out, and when the cloud is signed out of.
class Drafts extends ChangeNotifier {
  Drafts([this._store]) {
    for (final key in [...?_store?.keys]) {
      try {
        final [owner, kind, ...of] = key.split(' ');
        to(owner)._restore(kind, of.join(' '), _store!.read(key)!);
      } catch (_) {
        _store!.remove(key); // Of another version of the app.
      }
    }
  }

  /// Where it is on the phone, by whose it is. Null: only while the app is open.
  final PrefsCache? _store;
  final _owners = <String, MissionDrafts>{};

  /// One for each mission, whatever it is read through, with whose it is.
  final _boxes = <String, ({String text, MissionDrafts by})>{};
  VoidCallback? _end;

  /// What the message box of [mission] has.
  String of(String mission) => _boxes[mission]?.text ?? '';

  /// What is written to the missions of [owner].
  MissionDrafts to(String owner) => _owners[owner] ??= MissionDrafts._(this, owner);

  /// A link to the missions of [owner] takes the place of the one there was,
  /// which hears of it. [onEnd]: the same, for this one.
  MissionDrafts begin(String owner, VoidCallback onEnd) {
    end();
    _end = onEnd;
    return to(owner);
  }

  /// The link there was leads to those missions no more.
  void end() {
    final onEnd = _end;
    _end = null;
    onEnd?.call();
  }

  /// Unpaired, or signed out.
  void forget(String owner) {
    to(owner).clear();
    _owners.remove(owner);
  }

  /// Nobody but [owners] is left: what was written to others goes.
  void keepOnly(Set<String> owners) => _owners.keys.where((owner) => owner.isNotEmpty && !owners.contains(owner)).toList().forEach(forget);

  /// Said once what goes on now is done: it may be a screen being built.
  void _changed() => scheduleMicrotask(notifyListeners);
}

/// What is written in the missions of a computer, or of the cloud.
class MissionDrafts {
  MissionDrafts._(this._all, this._owner);
  final Drafts _all;
  final String _owner;
  final _files = <String, List<PendingAttachment>>{};
  final _asked = <String, ({String mission, String text})>{};
  NewMission? _fresh;

  /// What was picked for the mission that has not begun. Too much to leave on the phone: it goes with the page.
  final picked = <PickedFile>[];

  /// Once forgotten, what ends later brings nothing back.
  bool get _isForgotten => !_all._owners.containsValue(this);

  String of(String mission) => _all.of(mission);

  void keep(String mission, String text) {
    final before = _all._boxes[mission];
    if (text == (before?.text ?? '') || _isForgotten) return;
    if (before != null && !identical(before.by, this)) before.by._put('box $mission', null);
    text.isEmpty ? _all._boxes.remove(mission) : _all._boxes[mission] = (text: text, by: this);
    _put('box $mission', text.isEmpty ? null : text);
    _all._changed();
  }

  /// [written] has left the box of [mission]: what was written after it stays.
  void left(String mission, String written) {
    final now = of(mission);
    if (now.startsWith(written)) keep(mission, now.substring(written.length).trimLeft());
  }

  /// What goes with the next message of [mission]. Only its computer has the files.
  List<PendingAttachment> files(String mission) => _files[mission] ?? const [];
  void keepFiles(String mission, List<PendingAttachment> files) {
    if (_isForgotten) return;
    files.isEmpty ? _files.remove(mission) : _files[mission] = files;
    _put('files $mission', files.isEmpty ? null : jsonEncode(files));
    _all._changed();
  }

  /// [file] goes with the next message of [mission], also if its screen was
  /// closed while it went up.
  void attach(String mission, PendingAttachment file) => keepFiles(mission, [...files(mission), file]);

  /// [text] did not leave, and neither did [files]: they are in their box again, before what was put there after them.
  void giveBack(String mission, String text, [List<PendingAttachment> files = const []]) {
    if (files.isNotEmpty) keepFiles(mission, [...files, ...this.files(mission)]);
    keep(mission, [text, if (of(mission).trim().isNotEmpty) of(mission)].join('\n'));
  }

  /// What is written for a mission that has not begun. Null: nothing.
  NewMission? get fresh => _fresh;
  set fresh(NewMission? fresh) {
    if (fresh == _fresh || _isForgotten) return;
    _fresh = fresh;
    _put('new', fresh == null ? null : jsonEncode({'text': fresh.text, 'project': fresh.project, 'provider': fresh.provider, 'model': fresh.model, 'effort': fresh.effort}));
    _all._changed();
  }

  /// That mission is being made now, whatever is on the screen: nobody makes it twice.
  bool get isStarting => _isStarting;
  bool _isStarting = false;
  set isStarting(bool isStarting) {
    _isStarting = isStarting;
    _all._changed();
  }

  /// What was asked through the cloud and is not known to have arrived, by its order.
  Map<String, ({String mission, String text})> get asked => {..._asked};
  void ask(String order, String mission, String text) {
    if (_isForgotten) return;
    _asked[order] = (mission: mission, text: text);
    _put('asked $order', jsonEncode({'mission': mission, 'text': text}));
  }

  /// Nothing more is waited for of [order]. What it said, if it was here.
  ({String mission, String text})? answered(String order) {
    if (!_asked.containsKey(order)) return null;
    _put('asked $order', null);
    return _asked.remove(order);
  }

  void clear() {
    _files.clear();
    _asked.clear();
    picked.clear();
    _fresh = null;
    _all._boxes.removeWhere((_, box) => identical(box.by, this));
    if (_owner.isNotEmpty) _all._store?.removeAll('$_owner ').ignore();
    _all._changed();
  }

  /// The demo is of nobody: nothing of it stays on the phone.
  void _put(String what, String? value) {
    if (_owner.isEmpty) return;
    value == null ? _all._store?.remove('$_owner $what') : _all._store?.write('$_owner $what', value);
  }

  void _restore(String kind, String of, String value) {
    switch (kind) {
      case 'box':
        _all._boxes[of] = (text: value, by: this);
      case 'files':
        _files[of] = [for (final one in jsonDecode(value) as List) PendingAttachment.fromJson(one as Map<String, dynamic>)];
      case 'asked':
        final json = jsonDecode(value) as Map;
        _asked[of] = (mission: json['mission'] as String, text: json['text'] as String);
      case 'new':
        final json = jsonDecode(value) as Map;
        _fresh = (text: json['text'] as String, project: json['project'] as String?, provider: json['provider'] as String?, model: json['model'] as String?, effort: json['effort'] as String?);
      default:
        throw FormatException(kind);
    }
  }
}

/// Where what is written stays on the phone. Given in `main()`: without it, only while the app is open.
final draftStoreProvider = Provider<PrefsCache?>((ref) => null);

final draftsProvider = Provider<Drafts>((ref) => Drafts(ref.watch(draftStoreProvider)));

const cloudMissions = 'cloud';

/// Whose missions the screens show: the cloud's, or those of the computer
/// paired with, by its id. Nobody's in the demo.
final missionsOwnerProvider = Provider<String>((ref) => ref.watch(demoModeProvider)
    ? ''
    : ref.watch(sourceProvider) == DataSource.cloud
    ? cloudMissions
    : ref.watch(desktopProvider)?.hubInstanceId ?? '');
