import 'dart:convert';

import '../../core/notice_address.dart';
import 'cloud_orders.dart' show plainText;

/// What the app gives the cloud's script when it opens it.
class CloudDoorOptions {
  /// The cloud, and the address its sign-in comes back to.
  final String server, redirectUri;

  /// How this phone is called on the person's computers.
  final ({String name, String platform}) phone;
  final String language;

  /// The script that shows the notices (`web/cloud/notices-worker.js`), beside the page.
  final String worker;

  /// The state each time it changes, and each frame a Desktop would have sent.
  final void Function(CloudState state) onState;
  final void Function(String frame) onFrame;
  const CloudDoorOptions({required this.server, required this.redirectUri, required this.phone, required this.language, required this.worker, required this.onState, required this.onFrame});
}

/// The script that owns the keys and the data of the cloud (`web/cloud`), as
/// the app sees it: words and JSON go through, never a key or a sealed record.
abstract class CloudDoor {
  CloudState get state;

  /// The address the page has to go to.
  Future<String> beginSignIn();

  /// [answer]: what the page was opened with: `none`, `done` or `failed`.
  Future<String> finishSignIn(String answer);

  /// `done`, `letters_differ` or `not_found`.
  Future<String> confirm(String computerId, String letters);

  /// It can say again the letters that were compared here. A script from before it could does not.
  bool get spellsAgain;

  /// The letters of that computer and this phone: once compared here, on the computer they may still have to be.
  /// Null: it is not in the account.
  Future<String?> letters(String computerId);
  Future<void> refresh();
  void send(String frame);

  /// Says that it is out as soon as nothing is left on the phone, and ends once
  /// the cloud was told: `done`, or `not_told` when it could not be. Null: a
  /// script from before that was said, and it went well.
  Future<String?> signOut();

  /// [change]: JSON, `{on?, names?, computers?: {id: may}}`. To turn them on it
  /// has to be called inside the tap: that is when a browser asks the person.
  /// `done`, `not_told` (it is so here, and the cloud does not know it yet), `denied`,
  /// `dismissed`, `install`, `unsupported`, `server` or `failed`.
  Future<String> setNotices(String change);

  /// That computer sends one soon: `asked`, `off`, `server`, `not_told` or `failed`.
  Future<String> testNotices(String computerId);

  /// It says what is new ([CloudState.news]), once it has looked at everything. A script from before it could never does.
  bool get saysNews;

  /// The person has had these in front: JSON, the [CloudNews.key] of each. One that says nothing of them does nothing.
  void seen(String keys);

  /// The app is in another language now, and what the notices say and their examples go with it.
  /// A script from before it could goes on in the one it was opened with.
  void speak(String language);
  void close();
}

/// The page around the app: the script, what the address brought and going away.
/// Behind an interface because only a web page has one.
abstract class CloudHost {
  /// The address of the page, without what follows `?` or `#`.
  Uri get page;

  /// Whether the page carries the script, in a version this app understands.
  bool get ready;
  Future<CloudDoor> open(CloudDoorOptions options);
  void go(String address);
  void reload();

  /// What a notice opened the page with, once: what its address had after `#open=`, or ''.
  String takeOpening();

  /// The ones tapped while the page is open.
  void hearOpenings(void Function(String brought) hear);
}

String _text(Object? value) => value is String ? value.trim() : '';
String? _word(Object? value) => value is String && value.isNotEmpty ? value : null;
DateTime? _time(Object? value) => value is String ? DateTime.tryParse(value) : null;
List<Map<String, dynamic>> _rows(Object? value) => [
  if (value is List)
    for (final row in value)
      if (row is Map && _word(row['id']) != null) Map<String, dynamic>.from(row),
];

/// The letters two screens show: capitals and digits in groups. Anything else is not something to compare.
final _letters = RegExp(r'^[0-9A-Z]{2,8}(-[0-9A-Z]{2,8}){1,7}$');
String? _spelled(Object? value) => value is String && _letters.hasMatch(value) ? value : null;

/// A computer of the account.
class CloudComputer {
  final String id, name, platform;
  final DateTime? lastSeen;

  /// The person read the same letters here and on it.
  final bool compared;

  /// The letters to compare, when that is still to be done.
  final String? letters;
  const CloudComputer({required this.id, required this.name, this.platform = '', this.lastSeen, this.compared = false, this.letters});
}

/// How one of the computers stands with the notices of this phone.
class NoticeComputer {
  final String id, name;

  /// The person wants its notices.
  final bool wanted;

  /// `old` (its Specrails knows of none), `not_compared` (this phone's letters are
  /// still to be compared there), `off` (turned off there), `waiting` (it has not
  /// taken the last change yet) or `ready`. Empty: another word.
  final String stands;

  /// It does what this phone asks for.
  final bool accepts;

  /// How the last one it sent went, and the day, which is one of UTC when that computer says no more. `test`: it was the last one asked for here.
  final ({DateTime day, String how, bool test})? last;
  const NoticeComputer({required this.id, required this.name, this.wanted = true, this.stands = '', this.accepts = false, this.last});
}

typedef NoticeText = ({String title, String body});

/// The notices that reach this phone while the page is closed.
class CloudNotices {
  /// Whether it can have them: `yes`, `install` (only from the Home Screen),
  /// `blocked` (the person said no to the browser), `unsupported` or `server`
  /// (the cloud has none yet).
  final String can;

  /// What the person wants: any, and with names in them.
  final bool on, names;

  /// `permission` (the browser took it back), `not_told` (the cloud does not know the last change yet) or `failed`.
  final String? problem;

  /// None comes after this unless the page is opened before.
  final DateTime? until;

  /// What one says, without names and with them.
  final NoticeText plain, named;
  final List<NoticeComputer> computers;
  const CloudNotices({
    required this.can,
    this.on = false,
    this.names = false,
    this.problem,
    this.until,
    this.plain = (title: '', body: ''),
    this.named = (title: '', body: ''),
    this.computers = const [],
  });

  static CloudNotices? parse(Object? raw) {
    if (raw is! Map || !const {'yes', 'install', 'blocked', 'unsupported', 'server'}.contains(raw['can'])) return null;
    final examples = raw['examples'];
    NoticeText example(String which) {
      final one = examples is Map ? examples[which] : null;
      return one is Map ? (title: _text(one['title']), body: _text(one['body'])) : (title: '', body: '');
    }

    return CloudNotices(
      can: raw['can'] as String,
      on: raw['on'] == true,
      names: raw['names'] == true,
      problem: const {'permission', 'not_told', 'failed'}.contains(raw['problem']) ? raw['problem'] as String : null,
      until: _time(raw['until']),
      plain: example('plain'),
      named: example('named'),
      computers: [
        for (final row in _rows(raw['computers']))
          NoticeComputer(
            id: row['id'] as String,
            name: _text(row['name']),
            wanted: row['wanted'] == true,
            stands: const {'old', 'not_compared', 'off', 'waiting', 'ready'}.contains(row['stands']) ? row['stands'] as String : '',
            accepts: row['accepts'] == true,
            last: switch (row['last']) {
              final Map last && {'day': final String day, 'how': final String how, 'test': final Object? test} when DateTime.tryParse('${day}T00:00Z') != null => (
                day: _time(last['at'])?.toLocal() ?? DateTime.parse('${day}T00:00Z'),
                how: how,
                test: test == true,
              ),
              _ => null,
            },
          ),
      ],
    );
  }
}

/// Something the person may not have seen: what waits for them, or what happened in the last day. By the same
/// rule as the notices, and also without them.
class CloudNews {
  static const _waits = {'stopped', 'waits_you', 'waits_change', 'waits_card', 'waits_delivery'}, _happened = {'ready', 'ready_chain', 'ended', 'ended_limit', 'answers'};

  /// The same thing has always the same one, and the next time that it happens has another.
  final String key;
  final String kind;

  /// Null: it goes on, and it is not known since when.
  final DateTime? at;

  /// Its mission, its Spec or its chain.
  final NoticeAddress where;
  final String projectName, title;
  final bool seen;
  const CloudNews({required this.key, required this.kind, required this.where, this.at, this.projectName = '', this.title = '', this.seen = false});

  /// It waits for the person. What only happened does not.
  bool get waits => _waits.contains(kind);

  /// The same, once the person has had it in front.
  CloudNews get had => CloudNews(key: key, kind: kind, at: at, where: where, projectName: projectName, title: title, seen: true);

  @override
  bool operator ==(Object other) =>
      other is CloudNews && other.key == key && other.kind == kind && other.at == at && other.where == where && other.projectName == projectName && other.title == title && other.seen == seen;

  @override
  int get hashCode => Object.hash(key, kind, at, where, projectName, title, seen);

  /// Null: a script from before it said them, or nothing has been read yet. One that this app has no words or no screen for is left out.
  static List<CloudNews>? parse(Object? raw) {
    if (raw is! List) return null;
    CloudNews? one(Map row) {
      final key = _word(row['key']), kind = row['kind'], project = _word(row['project']), id = _word(row['id']);
      final place = const {'mission': NoticePlace.mission, 'spec': NoticePlace.spec, 'chain': NoticePlace.chain}[row['place']];
      if (key == null || project == null || id == null || place == null || !(_waits.contains(kind) || _happened.contains(kind))) return null;
      if (place == NoticePlace.spec && int.tryParse(id) == null) return null;
      return CloudNews(
        key: key, kind: kind as String, at: _time(row['at'])?.toLocal(), where: NoticeAddress(place, project: project, id: id), //
        projectName: plainText(row['projectName'], max: 80), title: plainText(row['title']), seen: row['seen'] == true,
      );
    }

    return [
      for (final row in raw)
        if (row is Map) ?one(row),
    ];
  }
}

/// Where the phone stands with the cloud, as the script says it.
class CloudState {
  /// `out`, `waiting` (signed in, no computer has let it in yet) or `in`.
  final String session;

  /// Why the last sign-in did not work, or why it is out.
  final String? error;
  final String? account;

  /// The computers that can let it in while it waits.
  final List<CloudComputer> approvers;
  final List<CloudComputer> computers;

  /// `nothing`, `preparing`, `first` or `ready`.
  final String reading;
  final DateTime? syncedAt;
  final bool offline, needsUpdate;

  /// Null: signed out, or nothing is known of them (also a script from before there were any).
  final CloudNotices? notices;

  /// The newest first. Null: see [CloudNews.parse].
  final List<CloudNews>? news;

  /// The ids of the computers that the phone has a direct line with at this
  /// moment: what is asked of them is answered at once, and their agents are
  /// seen writing. Empty also with a script or a computer from before there were any.
  final Set<String> live;
  const CloudState({
    this.session = 'out',
    this.error,
    this.account,
    this.approvers = const [],
    this.computers = const [],
    this.reading = 'nothing',
    this.syncedAt,
    this.offline = false,
    this.needsUpdate = false,
    this.notices,
    this.news,
    this.live = const {},
  });

  static const out = CloudState();

  /// What cannot be read says "out": nothing is shown on a guess.
  factory CloudState.parse(String json) {
    Object? raw;
    try {
      raw = jsonDecode(json);
    } on FormatException {
      return out;
    }
    if (raw is! Map) return out;
    final session = const {'waiting', 'in'}.contains(raw['session']) ? raw['session'] as String : 'out';
    final account = raw['account'];
    return CloudState(
      session: session,
      error: _word(raw['error']),
      account: account is Map ? _word(_text(account['name'])) : null,
      approvers: [
        for (final row in _rows(raw['approvers']))
          CloudComputer(id: row['id'] as String, name: _text(row['name']), compared: row['confirmed'] == true, letters: _spelled(row['letters'])),
      ],
      computers: [
        for (final row in _rows(raw['computers']))
          CloudComputer(
            id: row['id'] as String,
            name: _text(row['name']),
            platform: _text(row['platform']),
            lastSeen: _time(row['lastSeenAt']),
            compared: row['compared'] == true,
            letters: row['compared'] == true ? null : _spelled(row['letters']),
          ),
      ],
      reading: const {'preparing', 'first', 'ready'}.contains(raw['reading']) ? raw['reading'] as String : 'nothing',
      syncedAt: _time(raw['syncedAt']),
      offline: raw['offline'] == true,
      needsUpdate: raw['needsUpdate'] == true,
      notices: session == 'in' ? CloudNotices.parse(raw['notices']) : null,
      news: session == 'in' ? CloudNews.parse(raw['news']) : null,
      live: session == 'in' && raw['live'] is List ? (raw['live'] as List).whereType<String>().toSet() : const {},
    );
  }

  bool get signedIn => session != 'out';
  bool get inside => session == 'in';

  /// The projects can be shown.
  bool get readable => inside && reading == 'ready';

  /// The computers whose letters the person can still compare here.
  List<CloudComputer> get toCompare {
    final rows = session == 'waiting' ? approvers : computers;
    return [for (final computer in rows) if (!computer.compared && computer.letters != null) computer];
  }
}
