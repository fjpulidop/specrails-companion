import 'mcp_client.dart';

Map<String, dynamic> _map(Object? raw) => raw is Map ? Map<String, dynamic>.from(raw) : const {};
List<Map<String, dynamic>> _rows(Object? raw) => [for (final one in (raw is List ? raw : const [])) if (one is Map) Map<String, dynamic>.from(one)];
String _text(Object? raw) => raw is String ? raw : '';
String? _word(Object? raw) => raw is String && raw.isNotEmpty ? raw : null;
double? _figure(Object? raw) => raw is num ? raw.toDouble() : null;
DateTime? _time(Object? raw) => DateTime.tryParse(_text(raw));

/// What can be done with something from here, but for reading it: that is opening it, and the app does it.
List<McpOffer> _offers(Object? state) => [for (final one in (_map(state)['offers'] is List ? _map(state)['offers'] as List : const [])) if (McpOffer.fromJson(one) case final offer? when offer.tier != 'read' && !offer.off) offer];

/// A Spec or a whole chain with an hour, in the words of Desktop (`specrails_specs(schedule)`).
class ScheduleRow {
  /// `spec:<project>/41` or `chain:<project>/K3`.
  final String ref, title, projectId, projectName;

  /// How it stands, as the pills of the app name it (`queued`, `working`, `needs-input`…).
  final String mark;

  /// «tienda-online · 3 en cadena»
  final String line;

  /// What holds it, and whether it waits for the person.
  final String? why;
  final bool forYou;
  final List<({int id, String title})> specs;
  final int? pullRequest;
  final String? note;
  final List<McpOffer> offers;
  const ScheduleRow({required this.ref, required this.title, required this.projectId, this.projectName = '', this.mark = 'queued', this.line = '', this.why, this.forYou = false, this.specs = const [], this.pullRequest, this.note, this.offers = const []});

  bool get isChain => ref.startsWith('chain:');

  /// `41` or `K3`.
  String get id => ref.split('/').last;

  /// A chain goes by its name alone.
  String get name => isChain ? title : '#$id $title';

  static ScheduleRow? fromJson(Map<String, dynamic> json) {
    final project = _map(json['project']);
    if (_word(json['ref']) == null || _word(project['id']) == null) return null;
    return ScheduleRow(
      ref: json['ref'] as String,
      title: _text(json['title']),
      projectId: project['id'] as String,
      projectName: _text(project['name']),
      mark: _word(json['mark']) ?? 'queued',
      line: _text(json['line']),
      why: _word(json['why']),
      forYou: json['forYou'] == true,
      specs: [for (final one in _rows(json['specs'])) if (one['id'] is num) (id: (one['id'] as num).toInt(), title: _text(one['title']))],
      pullRequest: (_map(json['pr'])['number'] as num?)?.toInt(),
      note: _word(json['note']),
      offers: _offers(json['state']),
    );
  }
}

List<ScheduleRow> _items(Object? raw) => [for (final one in _rows(raw)) ?ScheduleRow.fromJson(one)];

/// An hour, with the limits that go with it.
class ScheduleStart {
  /// As `options.at` takes it: an instant, `tonight` or `tomorrow`.
  final String at;

  /// «Esta noche, 23:30»
  final String label;

  /// The list that already has that hour, and how many it has.
  final String? ref, aside;

  /// `07:00`, by the clock of the computer, and as it is said.
  final String until, untilLabel;

  /// How much of the plan is left alone. Null: nothing.
  final int? keepFree;
  final double? spendUsd;
  const ScheduleStart({required this.at, required this.label, this.ref, this.aside, required this.until, this.untilLabel = '', this.keepFree, this.spendUsd});

  ScheduleStart copyWith({String? at, String? label, String? until, String? untilLabel, int? Function()? keepFree, double? Function()? spendUsd}) => ScheduleStart(
    at: at ?? this.at,
    label: label ?? this.label,
    ref: at == null ? ref : null,
    aside: at == null ? aside : null,
    until: until ?? this.until,
    untilLabel: until == null ? this.untilLabel : untilLabel ?? '',
    keepFree: keepFree == null ? this.keepFree : keepFree(),
    spendUsd: spendUsd == null ? this.spendUsd : spendUsd(),
  );

  static ScheduleStart? fromJson(Object? raw) {
    final json = _map(raw);
    if (_word(json['at']) == null) return null;
    return ScheduleStart(
      at: json['at'] as String,
      label: _text(json['label']),
      ref: _word(json['ref']),
      aside: _word(json['aside']),
      until: _word(json['until']) ?? '07:00',
      untilLabel: _text(json['untilLabel']),
      keepFree: (json['keepFree'] as num?)?.toInt(),
      spendUsd: _figure(json['spendUsd']),
    );
  }
}

/// What starts together at one hour.
class ScheduleList {
  final String ref, title;

  /// `ahead`, `now` or `over`.
  final String moment;

  /// «en 43 min», when it is near.
  final String aside;
  final String counts, where;
  final String? hold, others;
  final bool holdForYou;
  final DateTime? startsAt;
  final ScheduleStart? start;
  final List<ScheduleRow> rows;
  final List<McpOffer> offers;
  const ScheduleList({required this.ref, required this.title, this.moment = 'ahead', this.aside = '', this.counts = '', this.where = '', this.hold, this.holdForYou = false, this.others, this.startsAt, this.start, this.rows = const [], this.offers = const []});

  bool get isAhead => moment == 'ahead';

  static ScheduleList? fromJson(Map<String, dynamic> json) => _word(json['ref']) == null
      ? null
      : ScheduleList(
          ref: json['ref'] as String,
          title: _text(json['title']),
          moment: _word(json['moment']) ?? 'ahead',
          aside: _text(json['aside']),
          counts: _text(json['counts']),
          where: _text(json['where']),
          hold: _word(_map(json['hold'])['text']),
          holdForYou: _map(json['hold'])['forYou'] == true,
          others: _word(json['others']),
          startsAt: _time(json['startsAt']),
          start: ScheduleStart.fromJson(json['start']),
          rows: _items(json['rows']),
          offers: _offers(json['state']),
        );
}

/// What works now and had no hour, or how last night went.
class ScheduleSection {
  final String title, aside;
  final List<ScheduleRow> rows;
  final List<McpOffer> offers;
  const ScheduleSection({required this.title, this.aside = '', this.rows = const [], this.offers = const []});

  static ScheduleSection? fromJson(Object? raw) => raw is! Map ? null : ScheduleSection(title: _text(raw['title']), aside: _text(raw['aside']), rows: _items(raw['rows']), offers: _offers(raw['state']));
}

/// The whole screen of what is scheduled on a computer.
class SchedulePage {
  final List<ScheduleList> lists;
  final ScheduleSection? now, last;

  /// The list that a Spec waits in, by itself or with its chain.
  ScheduleList? listOf(String projectId, int specId) => lists.where((list) => list.isAhead && list.rows.any((row) => row.projectId == projectId && row.specs.any((spec) => spec.id == specId))).firstOrNull;

  /// Whether the computer will be awake by then, in words.
  final String? awake;
  final bool awakeIsWrong;
  final ({String title, String body})? empty;
  const SchedulePage({this.lists = const [], this.now, this.last, this.awake, this.awakeIsWrong = false, this.empty});

  factory SchedulePage.fromJson(Map<String, dynamic> json) {
    final empty = _map(json['empty']), awake = _map(json['awake']);
    return SchedulePage(
      lists: [for (final one in _rows(json['lists'])) ?ScheduleList.fromJson(one)],
      now: ScheduleSection.fromJson(json['now']),
      last: ScheduleSection.fromJson(json['last']),
      awake: _word(awake['text']),
      awakeIsWrong: awake['isWrong'] == true,
      empty: empty.isEmpty ? null : (title: _text(empty['title']), body: _text(empty['body'])),
    );
  }
}

/// A Spec or a chain that can be given an hour, or not yet (`line` says why).
class ScheduleChoice {
  final String ref, title, line;
  final String? why;

  /// Its project, and the Specs that would be built.
  final String projectId;
  final List<int> specs;
  const ScheduleChoice({required this.ref, required this.title, this.line = '', this.why, this.projectId = '', this.specs = const []});

  bool get isChain => ref.startsWith('chain:');
  String get name => isChain ? title : '#${ref.split('/').last} $title';

  static ScheduleChoice? fromJson(Map<String, dynamic> json) => _word(json['ref']) == null ? null : ScheduleChoice(ref: json['ref'] as String, title: _text(json['title']), line: _text(json['line']), why: _word(json['why']), projectId: _text(_map(json['project'])['id']), specs: [for (final one in (json['specs'] is List ? json['specs'] as List : const [])) if (one is num) one.toInt()]);
}

/// What the sheet offers.
class ScheduleChoices {
  final List<ScheduleChoice> ready, notYet;
  final List<ScheduleStart> starts;

  /// The days that can be chosen, `2026-12-25`, as they are said.
  final List<({String day, String label})> days;

  /// How much of the plan can be left alone. `text`: what that means with what is left now.
  final List<({int? value, String label, String text})> shares;
  final String awake;

  /// What to do when nothing can be given an hour.
  final String empty;
  const ScheduleChoices({this.ready = const [], this.notYet = const [], this.starts = const [], this.days = const [], this.shares = const [], this.awake = '', this.empty = ''});

  factory ScheduleChoices.fromJson(Map<String, dynamic> json) => ScheduleChoices(
    ready: [for (final one in _rows(json['ready'])) ?ScheduleChoice.fromJson(one)],
    notYet: [for (final one in _rows(json['notYet'])) ?ScheduleChoice.fromJson(one)],
    starts: [for (final one in _rows(json['starts'])) ?ScheduleStart.fromJson(one)],
    days: [for (final one in _rows(json['days'])) if (_word(one['day']) case final day?) (day: day, label: _text(one['label']))],
    shares: [for (final one in _rows(json['shares'])) (value: (one['value'] as num?)?.toInt(), label: _text(one['label']), text: _text(one['text']))],
    awake: _text(json['awake']),
    empty: _text(json['empty']),
  );
}

/// What the agent of a mission proposes to leave for an hour, before the person says yes.
class ScheduleProposal {
  final int count;
  final List<ScheduleChoice> rows, not;
  final String notTitle;

  /// «Esta noche, 23:30 · no empieza nada después de las 7:00 · …»
  final String where;
  final ScheduleStart? start;
  const ScheduleProposal({this.count = 0, this.rows = const [], this.not = const [], this.notTitle = '', this.where = '', this.start});

  static ScheduleProposal? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final not = _map(raw['not']);
    return ScheduleProposal(
      count: (raw['count'] as num?)?.toInt() ?? 0,
      rows: [for (final one in _rows(raw['rows'])) ?ScheduleChoice.fromJson(one)],
      not: [for (final one in _rows(not['rows'])) ?ScheduleChoice.fromJson(one)],
      notTitle: _text(not['title']),
      where: _text(raw['where']),
      start: ScheduleStart.fromJson(raw['start']),
    );
  }
}
