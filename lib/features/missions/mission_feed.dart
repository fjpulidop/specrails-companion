import '../../core/clock.dart';
import '../../data/mission_models.dart';
import 'mission_protocol.dart' show liveTextAfterSnapshot;

/// Something of a conversation, in its place: a message, or what is being said
/// or done now, which already has the id its message will have.
class FeedRow {
  final MissionMessage message;

  /// Names what draws it. It is the message's id, but for one that was already
  /// on the screen as something else: a message of the person that waited, or
  /// an older Desktop's answer, that was a text that grew.
  final String element;

  /// It is still being said or done.
  final OpenPiece? open;
  const FeedRow(this.message, {required this.element, this.open});

  String get text => open?.text ?? message.content;
  TurnWork? get work => open?.work ?? message.work;
  bool get isSaid => message.role == 'assistant';
}

/// What Specrails told the agent again and again while nobody answered is drawn once, the last time: the elements of the others.
/// That the Spec waits for something is nothing said in between.
Set<String> toldAgain(List<FeedRow> rows) {
  final again = <String>{};
  var isTold = false;
  for (final FeedRow(:message, :element) in rows.reversed) {
    final isAutomatic = message.automatic != null;
    if (isTold && isAutomatic) again.add(element);
    if (message.card?['kind'] != 'rail-wait') isTold = isAutomatic;
  }
  return again;
}

/// What a turn has open. Its text grows in place: the row it is of stays.
class OpenPiece {
  final String id;
  final DateTime? startedAt;
  String text;
  TurnWork? work;

  /// The call that runs, the newest.
  MissionCall? now;

  /// It is longer than what is sent while it is written: the rest comes when it ends.
  bool cut;
  OpenPiece({required this.id, this.startedAt, this.text = '', this.work, this.now, this.cut = false});
  OpenPiece _copy() => OpenPiece(id: id, startedAt: startedAt, text: text, work: work, now: now, cut: cut);
}

/// A turn under way. [id] is not known until something of it is heard.
class FeedTurn {
  String? id;
  final bool mine;

  /// When it began, by the computer's clock and, if this phone saw it begin, by its own.
  DateTime? startedAt, seenAt;
  OpenPiece? piece;

  /// A call is still being written, a long file for example.
  bool writingCall = false;

  /// The call that runs, on a Desktop that has no line of work for it, and
  /// whether it was heard to begin or to end: a read only tells the last one,
  /// which may be over.
  MissionCall? call;
  bool heardCall;
  FeedTurn({this.id, this.mine = true, this.startedAt, this.seenAt, this.piece, this.call, this.heardCall = false});
  FeedTurn _copy() => FeedTurn(id: id, mine: mine, startedAt: startedAt, seenAt: seenAt, piece: piece?._copy(), call: call, heardCall: heardCall)..writingCall = writingCall;

  DateTime? get since => seenAt ?? startedAt;

  /// A call runs, or is being written.
  bool get works => writingCall || call != null || (piece?.work?.running ?? 0) > 0;
}

/// What news of a conversation asks for: [nothing], it is all taken in; [read],
/// something is missing; [asBefore], it is of something else that a read tells.
enum AfterNews { nothing, read, asBefore }

/// What is known of a conversation: what the last read said and, on top of it,
/// what has been heard since. Texts are not joined by comparing them: each
/// piece says where it goes. Only a Desktop that does not say it yet is
/// followed the old way.
class MissionFeed {
  MissionFeed([MissionSnapshot? snapshot]) {
    if (snapshot != null) read(snapshot);
  }

  /// The same conversation on another screen: it goes on by itself from where [other] is.
  MissionFeed.like(MissionFeed other)
    : _snapshot = other._snapshot,
      _closed = [...other._closed],
      _live = [for (final turn in other._live) turn._copy()],
      _over = other._over,
      _elements = {...other._elements},
      _sent = {...other._sent},
      _spoken = other._spoken,
      _texts = other._texts,
      _joining = other._joining,
      _inPieces = other._inPieces,
      retrying = other.retrying,
      lastNews = other.lastNews;

  MissionSnapshot? _snapshot;
  var _closed = <MissionMessage>[];
  var _live = <FeedTurn>[];
  var _over = <String>{};
  List<FeedRow>? _rows;

  /// Heard since the read under way was asked for, with the turn that ended if
  /// that is what it said: its answer may have it or not.
  List<({Map<String, dynamic> event, FeedTurn? ended})>? _since;

  /// The messages that were on the screen before they were messages, and an
  /// older Desktop's text from the end of its turn until its message is read.
  Map<String, String> _elements = {};
  OpenPiece? _spoken;

  /// What the person sent from here and is not in the conversation yet.
  Map<String, String> _sent = {};
  int _texts = 0;

  /// Text of an older Desktop taken from a read: the first words heard after it may be in it.
  ({String said, String since})? _joining;

  /// The provider lost its connection and tries again.
  bool retrying = false;
  DateTime? lastNews;

  MissionSnapshot? get snapshot => _snapshot;

  /// Everything in its order. It is another list only when a row comes, ends or goes.
  List<FeedRow> get rows => _rows ??= _inOrder();
  List<FeedTurn> get live => _live;
  FeedTurn? get _mine => _live.where((turn) => turn.mine).firstOrNull;
  bool get working => _live.isNotEmpty;

  /// The turn that is told: the person's before one the agent runs on its own.
  FeedTurn? get turn => _mine ?? _live.firstOrNull;

  /// The person's message is being answered, and they can stop it.
  bool get answers => _mine != null;

  /// Whether this Desktop tells apart what is said and done along a turn.
  bool get inPieces => _inPieces || (_snapshot?.live.inPieces ?? false);
  bool _inPieces = false;

  bool isLive(String? turnId) => turnId != null && _live.any((turn) => turn.id == turnId);

  /// The person sent [text], and it is called [id] until it is in the
  /// conversation or it is known that it did not go.
  void sends(String id, String text) => _sent[id] = text;
  void forget(String id) => _sent.remove(id);

  /// The person sent a message: the agent has a turn from here on, if it had
  /// none. Whether it had none.
  bool begin() {
    if (answers) return false;
    hear(const {'event': 'agent_input_started'});
    return true;
  }

  /// It did not go: nothing began.
  void notBegun() => _live = [for (final turn in _live) if (turn.id != null || turn.piece != null) turn];

  /// [seen]: this is its beginning, and not only the first news of it.
  void _begin({bool mine = true, bool seen = false}) {
    if (!_live.any((turn) => turn.mine == mine)) _live = [..._live, FeedTurn(mine: mine, seenAt: seen ? timeNow() : null)];
  }

  /// News may have been missed, with the connection lost or the page hidden:
  /// what is only known by hearing it is not known any more.
  void missed() {
    for (final turn in _live) {
      turn
        ..call = null
        ..heardCall = false
        ..writingCall = false;
    }
  }

  /// A read was asked for: what is heard from here on is put on top of its answer.
  void asking() => _since = [];

  /// It did not come: what was heard is what there is.
  void unanswered() => _since = null;

  /// Takes in the answer to a read. Whether another one is needed.
  bool read(MissionSnapshot snapshot) {
    final since = _since ?? const [], before = _live, known = {for (final message in _closed) message.id};
    _since = null;
    _nameTheirs(snapshot, known);
    _snapshot = snapshot;
    if (snapshot.running || snapshot.live.background != null) lastNews ??= timeNow();
    retrying = snapshot.live.turns.any((turn) => turn.isRetrying);
    _closed = [...snapshot.messages];
    _rows = null;
    if (!snapshot.live.inPieces) {
      _readTheOldWay(snapshot, known, since);
      return false;
    }
    final seen = {for (final turn in before) turn.id ?? '': turn.seenAt};
    final open = {for (final piece in before.map((turn) => turn.piece).nonNulls) piece.id: piece};
    _live = [
      for (final turn in snapshot.live.turns)
        FeedTurn(id: turn.id, mine: turn.mine, startedAt: turn.startedAt, seenAt: seen[turn.id] ?? (turn.mine ? seen[''] : null), piece: _goesOn(turn.piece, open[turn.piece?.id], cut: snapshot.live.cut)),
    ];
    if (snapshot.running && _mine == null) _live = [FeedTurn(startedAt: snapshot.live.startedAt, seenAt: seen['']), ..._live];
    _over = {for (final message in _closed) if (!isLive(message.turnId)) ?message.turnId};
    var missing = false;
    for (final (:event, :ended) in since) {
      // The turn that ended then, not the one that may have begun after it.
      if (_take(event, ended: _live.where((turn) => ended != null && turn.id == ended.id).firstOrNull) == AfterNews.read) missing = true;
    }
    return missing;
  }

  /// A message of the person that waited, here or in the computer, is still
  /// the same thing when it is in the conversation.
  void _nameTheirs(MissionSnapshot snapshot, Set<String> known) {
    final waited = {for (final one in _snapshot?.pending ?? const <PendingMissionMessage>[]) one.id: one.text, ..._sent};
    for (final one in snapshot.pending) {
      waited.remove(one.id);
    }
    for (final message in snapshot.messages) {
      if (message.role != 'user' || known.contains(message.id)) continue;
      // A Desktop that does not say which one it was: the first that says the same.
      final id = message.queueId ?? (_snapshot == null ? null : waited.entries.where((one) => one.value.trim() == message.content.trim()).firstOrNull?.key);
      if (id == null) continue;
      _elements[message.id] = id;
      waited.remove(id);
      _sent.remove(id);
    }
  }

  /// What is on the screen never gets shorter.
  static OpenPiece? _goesOn(MissionPiece? piece, OpenPiece? held, {required bool cut}) {
    if (piece == null) return null;
    final text = piece.text ?? '', work = piece.work;
    final longer = held != null && held.text.length > text.length && held.text.startsWith(text);
    final later = held?.work != null && work != null && held!.work!.isLaterThan(work);
    final now = later || (held?.now?.isTheSame(piece.now) ?? false) ? held!.now : piece.now;
    return OpenPiece(id: piece.id, startedAt: piece.startedAt, text: longer ? held.text : text, work: later ? held.work : work, now: now, cut: cut && work == null);
  }

  /// What says that a turn goes on.
  static const _ofTheTurn = {'agent_stream', 'agent_tool', 'agent_tool_result', 'agent_message', 'agent_subagent', 'agent_input_started', 'agent_dequeued', 'agent_turn_started', 'agent_done', 'agent_turn_done'};

  /// Takes in news of the conversation.
  AfterNews hear(Map<String, dynamic> event) {
    if (_ofTheTurn.contains(event['event'])) lastNews = timeNow();
    final ended = switch (event['event']) {
      'agent_done' => _mine ?? (inPieces ? null : turn),
      'agent_turn_done' => _live.where((turn) => !turn.mine).firstOrNull,
      _ => null,
    };
    _since?.add((event: event, ended: ended));
    return _take(event, ended: ended);
  }

  AfterNews _take(Map<String, dynamic> event, {FeedTurn? ended}) {
    if (_ofTheTurn.contains(event['event'])) retrying = false;
    switch (event['event']) {
      case 'agent_stream':
        return event['messageId'] is String && event['offset'] is num ? _grow(event) : _growTheOldWay('${event['delta'] ?? ''}');
      case 'agent_tool' || 'agent_tool_result' when event['work'] is Map && event['workId'] is String:
        return _work(event);
      case 'agent_tool' when inPieces:
        // It is still being written: nothing to put in the conversation yet.
        if (_turnOf(event) case final turn?) turn.writingCall = true;
        return AfterNews.nothing;
      case 'agent_message' when event['message'] is Map:
        return _close(MissionMessage.fromJson(Map<String, dynamic>.from(event['message'] as Map)), event);
      case 'agent_text_changed':
        return AfterNews.read;
      case 'agent_message_withdrawn':
        // What was being written was the error of its provider: its end says it.
        for (final turn in _live) {
          if (turn.piece?.id != event['messageId']) continue;
          turn.piece = null;
          _rows = null;
        }
      case 'agent_system_row' when event['plan'] is Map && (_snapshot?.whole ?? false):
        _snapshot = _snapshot!.withPlan(event['plan']);
        return AfterNews.nothing;
      case 'agent_input_receipt' when event['receipt'] is String:
        final at = _closed.indexWhere((message) => message.id == event['messageId']);
        // The answer on its way has it.
        if (at < 0) return _since == null ? AfterNews.asBefore : AfterNews.nothing;
        _closed[at] = _closed[at].reached(event['receipt'] as String);
        _rows = null;
        return AfterNews.nothing;
      case 'agent_session_notice' when event['code'] == 'provider.retrying':
        retrying = true;
        return AfterNews.nothing;
      case 'agent_input_started' || 'agent_dequeued':
        _begin(seen: true);
      case 'agent_tool':
        if (turn == null) _begin();
        turn!
          ..call = MissionCall.fromJson(event, heardAt: timeNow())
          ..heardCall = true;
      case 'agent_tool_result':
        turn
          ?..call = null
          ..heardCall = true;
      case 'agent_turn_started':
        _begin(mine: false, seen: true);
      case 'agent_done' || 'agent_turn_done':
        if (ended != null) _end(ended);
    }
    return AfterNews.asBefore;
  }

  /// The turn an event is of; null when that turn is over: what comes late changes nothing.
  FeedTurn? _turnOf(Map<String, dynamic> event) {
    final id = event['turnId'], origin = event['origin'];
    if (id is! String) return _mine ?? _live.firstOrNull;
    if (_over.contains(id)) return null;
    final known = _live.where((turn) => turn.id == id).firstOrNull;
    if (known != null) return known;
    // Its beginning was heard, or this is the first news of it.
    final begun = _live.where((turn) => turn.id == null && (origin is! String || turn.mine == (origin == 'user'))).firstOrNull;
    if (begun != null) return begun..id = id;
    final turn = FeedTurn(id: id, mine: origin is! String || origin == 'user', startedAt: parseDesktopTime(event['startedAt']));
    _live = [..._live, turn];
    return turn;
  }

  bool _isClosed(String id) => _closed.any((message) => message.id == id);

  AfterNews _grow(Map<String, dynamic> event) {
    _inPieces = true;
    final id = event['messageId'] as String, offset = (event['offset'] as num).toInt(), delta = '${event['delta'] ?? ''}';
    final turn = _live.where((turn) => turn.piece?.id == id).firstOrNull;
    if (turn != null) {
      final piece = turn.piece!, held = piece.text.length;
      turn.writingCall = false;
      if (piece.cut) return AfterNews.nothing;
      if (offset > held) return AfterNews.read;
      if (offset + delta.length > held) piece.text += delta.substring(held - offset);
      return AfterNews.nothing;
    }
    if (_isClosed(id)) return AfterNews.nothing;
    if (offset > 0) return AfterNews.read;
    final of = _turnOf(event);
    if (of == null) return AfterNews.nothing;
    return _open(of, OpenPiece(id: id, startedAt: parseDesktopTime(event['startedAt']), text: delta));
  }

  AfterNews _work(Map<String, dynamic> event) {
    _inPieces = true;
    final id = event['workId'] as String, work = TurnWork.fromJson(event['work']);
    if (work == null || _isClosed(id)) return AfterNews.nothing;
    final turn = _turnOf(event);
    if (turn == null) return AfterNews.nothing;
    final call = event['event'] == 'agent_tool' ? MissionCall.fromJson(event, heardAt: timeNow()) : null;
    final piece = turn.piece;
    if (piece?.id != id) return _open(turn, OpenPiece(id: id, startedAt: work.startedAt ?? parseDesktopTime(event['startedAt']), work: work, now: work.running > 0 ? call : null));
    turn.writingCall = false;
    if (piece!.work case final known? when !work.isLaterThan(known)) return AfterNews.nothing;
    piece
      ..work = work
      ..now = work.running > 0 ? call ?? piece.now : null;
    _rows = null;
    return AfterNews.nothing;
  }

  /// Puts [piece] in its turn. The end of the one before was heard already; if
  /// it was not, it stays as it was heard until a read tells it.
  AfterNews _open(FeedTurn turn, OpenPiece piece) {
    final before = turn.piece;
    if (before != null) _put(_asItWasHeard(turn, before));
    turn
      ..piece = piece
      ..writingCall = false;
    _rows = null;
    return before == null ? AfterNews.nothing : AfterNews.read;
  }

  AfterNews _close(MissionMessage message, Map<String, dynamic> event) {
    _inPieces = true;
    final turn = _live.where((turn) => turn.piece?.id == message.id).firstOrNull, piece = turn?.piece;
    if (piece != null) turn!.piece = null;
    // The turn whose beginning was heard is this one.
    if (!_over.contains(message.turnId) && !isLive(message.turnId)) _live.where((turn) => turn.id == null).firstOrNull?.id = message.turnId;
    _rows = null;
    if (message.role == 'system') {
      _put(message);
      return event['complete'] == false ? AfterNews.read : AfterNews.nothing;
    }
    final held = piece?.text ?? _closed.where((known) => known.id == message.id).firstOrNull?.content;
    // Without a word of it, only a read can tell what it is: an image, or a text that was not heard.
    if (held == null) return AfterNews.read;
    _put(message.saying(held));
    return event['complete'] == true && (event['message'] as Map)['length'] == held.trimRight().length ? AfterNews.nothing : AfterNews.read;
  }

  void _end(FeedTurn turn) {
    if (turn.piece case final piece?) {
      _put(_asItWasHeard(turn, piece));
      if (!inPieces) _spoken = piece;
    }
    if (turn.id case final id?) _over = {..._over, id};
    _live = [for (final other in _live) if (!identical(other, turn)) other];
    _rows = null;
  }

  static MissionMessage _asItWasHeard(FeedTurn turn, OpenPiece piece) =>
      MissionMessage(id: piece.id, role: piece.work == null ? 'assistant' : 'system', content: piece.text, at: piece.startedAt, turnId: turn.id, work: piece.work);

  void _put(MissionMessage message) {
    final at = _closed.indexWhere((known) => known.id == message.id);
    if (at >= 0) {
      _closed[at] = message;
    } else {
      _closed.insert(_placeOf(message.at, _closed.length, (index) => _closed[index].at), message);
    }
  }

  /// After the last one that is not later.
  static int _placeOf(DateTime? at, int length, DateTime? Function(int) timeOf) {
    var index = length;
    while (at != null && index > 0 && (timeOf(index - 1)?.isAfter(at) ?? false)) {
      index--;
    }
    return index;
  }

  List<FeedRow> _inOrder() {
    final rows = [for (final message in _closed) FeedRow(message, element: _elements[message.id] ?? message.id)];
    for (final turn in _live) {
      final piece = turn.piece;
      // Calls that only move the plan have their own place on the screen.
      if (piece == null || piece.work?.calls == 0) continue;
      final row = FeedRow(_asItWasHeard(turn, piece), element: piece.id, open: piece);
      rows.insert(_placeOf(piece.startedAt, rows.length, (index) => rows[index].message.at), row);
    }
    return rows;
  }

  // ── A Desktop that keeps a whole turn in one message ───────────────────────

  /// Its pieces of text come in order, so what was heard from the beginning is
  /// the text; a read only says it to whoever came in the middle.
  AfterNews _growTheOldWay(String delta) {
    if (delta.isEmpty) return AfterNews.nothing;
    if (turn == null) _begin();
    final speaks = turn!..call = null, piece = speaks.piece;
    if (piece == null) {
      speaks.piece = OpenPiece(id: 'text-${++_texts}', text: delta);
      _rows = null;
    } else if (_joining case (:final said, :final since)?) {
      piece.text = said + liveTextAfterSnapshot(said, since + delta);
      _joining = null;
    } else {
      piece.text += delta;
    }
    return AfterNews.nothing;
  }

  void _readTheOldWay(MissionSnapshot snapshot, Set<String> known, List<({Map<String, dynamic> event, FeedTurn? ended})> since) {
    final before = turn, held = before?.piece ?? _spoken;
    final said = snapshot.running ? snapshot.streamingText : snapshot.live.background;
    // What was heard is a message now, or a part of it is because the person spoke in the middle.
    final stored = held == null ? null : _closed.where((message) => message.role == 'assistant' && !known.contains(message.id) && _isTheSame(message.content, held.text)).lastOrNull;
    if (stored != null) _elements[stored.id] = held!.id;
    _joining = null;
    _spoken = null;
    _live = const [];
    final ended = since.lastIndexWhere((one) => one.ended != null);
    if (said != null) {
      final heard = [for (final (:event, ended: _) in since.skip(ended + 1)) if (event['event'] == 'agent_stream') '${event['delta'] ?? ''}'].join();
      final heardCall = before?.heardCall ?? false, tool = snapshot.live.tool;
      final turn = FeedTurn(mine: snapshot.running, startedAt: snapshot.live.startedAt, seenAt: before?.seenAt, call: heardCall ? before!.call : tool == null ? null : MissionCall(tool), heardCall: heardCall);
      if (stored == null && held != null && held.text.startsWith(said)) {
        turn.piece = held;
      } else if (said.isNotEmpty || heard.isNotEmpty) {
        turn.piece = OpenPiece(id: stored == null && held != null ? held.id : 'text-${++_texts}', startedAt: held?.startedAt, text: said + liveTextAfterSnapshot(said, heard));
        _joining = (said: said, since: heard);
      }
      _live = [turn];
    }
    // It ended, or another began, while the answer was on its way.
    final after = since.skip(ended + 1).map((one) => one.event['event']);
    final began = after.any(const {'agent_input_started', 'agent_tool', 'agent_stream'}.contains);
    if (ended >= 0 && !began && turn != null) _end(turn!);
    if (began && turn == null) _begin();
  }

  static bool _isTheSame(String stored, String heard) {
    final a = stored.trimRight(), b = heard.trimRight();
    return a.isNotEmpty && b.isNotEmpty && (a.startsWith(b) || b.startsWith(a));
  }
}
