import 'dart:convert';

/// What the app gives the cloud's script when it opens it.
class CloudDoorOptions {
  /// The cloud, and the address its sign-in comes back to.
  final String server, redirectUri;

  /// How this phone is called on the person's computers.
  final ({String name, String platform}) phone;
  final String language;

  /// The state each time it changes, and each frame a Desktop would have sent.
  final void Function(CloudState state) onState;
  final void Function(String frame) onFrame;
  const CloudDoorOptions({required this.server, required this.redirectUri, required this.phone, required this.language, required this.onState, required this.onFrame});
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
  Future<void> refresh();
  void send(String frame);

  /// Says that it is out as soon as nothing is left on the phone, and ends once
  /// the cloud was told: `done`, or `not_told` when it could not be. Null: a
  /// script from before that was said, and it went well.
  Future<String?> signOut();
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
