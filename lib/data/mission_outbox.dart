import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connection_manager.dart';
import 'mission_drafts.dart';
import 'mission_providers.dart';
import 'mission_repository.dart';
import 'providers.dart';
import 'rpc_channel.dart';

/// A message the person sent that Desktop has not answered for yet. Its id
/// makes sending it again safe: Desktop takes each id once.
class OutgoingMessage {
  OutgoingMessage({required this.id, required this.project, required this.mission, required this.text, this.mode = 'queue', this.attachments = const [], this.choice = false, this.after, DateTime? at})
    : at = at ?? DateTime.now();

  OutgoingMessage.fromJson(Map<String, dynamic> json)
    : this(
        id: json['id'] as String,
        project: json['project'] as String,
        mission: json['mission'] as String,
        text: json['text'] as String,
        mode: json['mode'] as String,
        attachments: [
          for (final one in json['attachments'] as List) PendingAttachment(id: one['id'] as String, name: one['name'] as String, type: one['type'] as String, size: one['size'] as int),
        ],
        at: DateTime.parse(json['at'] as String),
      );

  final String id, project, mission, text, mode;
  final List<PendingAttachment> attachments;

  /// A quick reply (an option tapped), not the composer's words: it answers
  /// what is on the screen, now or not at all.
  final bool choice;

  /// The last thing in the conversation when it was sent, if nobody was at
  /// work: its answer goes after it. Null: it waits for its turn at the end.
  final String? after;
  final DateTime at;

  /// Out of reach: it goes when the link is back.
  bool waiting = false;

  /// Its answer is waited for now.
  bool leaving = false;

  /// Desktop has it, and the conversation has not been read since.
  bool sent = false;

  Map<String, Object> toJson() => {
    'id': id, 'project': project, 'mission': mission, 'text': text, 'mode': mode, 'at': at.toIso8601String(), //
    'attachments': [for (final one in attachments) {'id': one.id, 'name': one.name, 'type': one.type, 'size': one.size}],
  };
}

/// Hears that a message leaves, waits or has arrived; with [error], that it did not go.
typedef OutboxListener = void Function(OutgoingMessage message, Object? error);

/// What the person said to their agents and is on its way, oldest first. It
/// goes whatever is on the screen. Out of reach it stays, also when the phone
/// closes the page, and is tried until it goes or is taken back.
class MissionOutbox {
  // ignore: prefer_initializing_formals — keep the public named param `store`.
  MissionOutbox(this._repository, {required Drafts all, required String owner, ConnectionManager? link, RpcReadCache? store}) : _link = link, _store = store, _key = 'outbox:$owner' {
    drafts = all.begin(owner, end);
    _messages.addAll(_stored());
    _hears = [
      ?link?.linkState.listen((state) {
        if (state == LinkState.online) _tryNow();
        // This phone was put out: what it had to say goes nowhere.
        if (state == LinkState.revoked) _messages.clear();
      }),
      // Desktop is heard again, or another link took over from one that never went down.
      ?link?.silences.listen((isSilent) {
        if (!isSilent) _tryNow();
      }),
    ];
    if (link?.isOnline ?? false) scheduleMicrotask(flush);
  }

  final MissionRepository? _repository;
  final ConnectionManager? _link;
  final RpcReadCache? _store;
  final String _key;
  late final List<StreamSubscription<Object?>> _hears;
  final _messages = <OutgoingMessage>[];
  final _listeners = <OutboxListener>{};

  /// What is written in each mission and was not sent, and what goes with it.
  late final MissionDrafts drafts;

  /// What was wrong with a message of each mission that did not go, until it is told.
  final refused = <String, Object>{};

  static const _waits = [Duration(seconds: 2), Duration(seconds: 4), Duration(seconds: 8), Duration(seconds: 15), Duration(seconds: 30)];
  Timer? _retry;
  int _failures = 0;
  bool _isSending = false, _isLinkNew = false, _isOver = false, _isClosed = false;

  Iterable<OutgoingMessage> get messages => _messages;

  void follow(OutboxListener listener) => _listeners.add(listener);
  void unfollow(OutboxListener listener) => _listeners.remove(listener);
  void _tell(OutgoingMessage message, [Object? error]) {
    for (final listener in [..._listeners]) {
      listener(message, error);
    }
  }

  /// Completes when it has gone, or is known not to go for now.
  Future<void> send(OutgoingMessage message) {
    _messages.add(message);
    _save();
    _tell(message);
    return flush();
  }

  /// [message] does not leave: its words, and its files, are in its box again.
  void takeBack(OutgoingMessage message) {
    if (!drop(message) || message.choice) return;
    if (message.attachments.isNotEmpty) drafts.attachments[message.mission] ??= [...message.attachments];
    drafts.giveBack(message.mission, message.text);
  }

  /// It is in the conversation, or the person does not want it to go. Whether it was here.
  bool drop(OutgoingMessage message) {
    final was = _messages.remove(message);
    if (was) _save();
    return was;
  }

  void _tryNow() {
    _failures = 0;
    _isLinkNew = true;
    flush();
  }

  /// Sends what is here. One that is refused has its words in its box again,
  /// and the next one goes.
  Future<void> flush() async {
    if (_isSending) return;
    _isSending = true;
    _retry?.cancel();
    try {
      while (!_isClosed) {
        final message = _messages.where((one) => !one.sent).firstOrNull;
        if (message == null) return;
        _isLinkNew = false;
        message.leaving = true;
        _tell(message);
        final error = await _leave(message);
        message.leaving = false;
        final isOut = error is MissionRequestException && error.unreachable;
        if (error == null) {
          _failures = 0;
          message.sent = true;
          _save();
          _tell(message);
        } else if (!isOut || message.choice || _isOver) {
          _refuse(message, error);
        } else {
          _wait(error);
          // It left through a link that another has taken the place of.
          if (_isLinkNew) continue;
          return _later();
        }
      }
    } finally {
      _isSending = false;
    }
  }

  /// Why it did not arrive; null if it did.
  Future<Object?> _leave(OutgoingMessage message) async {
    try {
      await _repository!.send(message.project, message.mission, message.text, message.id, mode: message.mode, attachmentIds: [for (final one in message.attachments) one.id]);
      return null;
    } catch (error) {
      return error;
    }
  }

  void _refuse(OutgoingMessage message, Object error) {
    // The person took it back meanwhile.
    if (!_messages.contains(message)) return;
    takeBack(message);
    if (_isOver) return;
    if (error is MissionRequestException && error.revokesAccess) {
      _messages.clear();
      drafts.clear();
      _save();
    } else if (!message.choice) {
      refused[message.mission] = error;
    }
    _tell(message, error);
  }

  /// What was sent after the one that is out of reach waits too.
  void _wait(Object error) {
    for (final one in _messages.where((one) => !one.sent).toList()) {
      if (one.choice) {
        _refuse(one, error);
      } else {
        one.waiting = true;
        _tell(one);
      }
    }
  }

  /// A link that comes back is heard. Of one that is up, only that an answer
  /// did not come is known: it is tried again after a while.
  void _later() {
    if (!_isClosed && (_link?.isOnline ?? true)) _retry = Timer(_waits[_failures.clamp(0, _waits.length - 1)], flush);
    _failures++;
  }

  /// Another link took its place, to these missions or to others: what has
  /// not left does not leave from here.
  void end() {
    if (_isOver) return;
    _isOver = true;
    close();
    for (final message in _messages.reversed.where((one) => !one.leaving && !one.sent).toList()) {
      takeBack(message);
    }
    _store?.remove(_key);
  }

  void close() {
    _isClosed = true;
    _retry?.cancel();
    for (final one in _hears) {
      one.cancel();
    }
  }

  // Kept beside the copy of the conversations, and forgotten with it.
  void _save() {
    if (_isOver) return;
    final waits = [for (final one in _messages) if (!one.sent && !one.choice) one.toJson()];
    waits.isEmpty ? _store?.remove(_key) : _store?.write(_key, jsonEncode(waits));
  }

  List<OutgoingMessage> _stored() {
    try {
      return [for (final one in jsonDecode(_store?.read(_key) ?? '[]') as List) OutgoingMessage.fromJson(one as Map<String, dynamic>)..waiting = true];
    } catch (_) {
      return []; // Of another version of the app.
    }
  }
}

/// What is on its way to the agents of the source in use. The root of the app
/// holds it, so that it goes with any screen in front.
final missionOutboxProvider = Provider<MissionOutbox>((ref) {
  final owner = ref.watch(missionsOwnerProvider);
  final isPaired = owner.isNotEmpty && owner != cloudMissions && !ref.watch(demoModeProvider);
  final outbox = MissionOutbox(
    ref.watch(missionRepositoryProvider),
    all: ref.watch(draftsProvider),
    owner: owner,
    link: ref.watch(connectionManagerProvider),
    store: isPaired ? ref.watch(rpcCacheProvider) : null,
  );
  ref.onDispose(outbox.close);
  return outbox;
});
