/// What a notice opens.
enum NoticePlace { mission, spec, chain, inbox, notices }

/// What an address of the page says to open, after `#open=`.
class NoticeAddress {
  final NoticePlace place;

  /// A mission, a Spec or a chain: its project in the cloud, and which one it is there.
  final String project, id;
  const NoticeAddress(this.place, {this.project = '', this.id = ''});

  @override
  bool operator ==(Object other) => other is NoticeAddress && other.place == place && other.project == project && other.id == id;

  @override
  int get hashCode => Object.hash(place, project, id);
}

/// The same forms as the worker's (`web/cloud/notices-worker.js`), and nothing is decoded.
final _forms = RegExp(r'^(?:mission/[0-9a-f-]{36}/[0-9a-f-]{36}|spec/[0-9a-f-]{36}/[1-9]\d{0,8}|chain/[0-9a-f-]{36}/K[1-9]\d{0,5}|inbox|notices)$');

/// Anybody can write an address: one that is not exactly of these forms opens nothing.
NoticeAddress? noticeAddressOf(String brought) {
  if (!_forms.hasMatch(brought)) return null;
  final [place, ...rest] = brought.split('/');
  return NoticeAddress(NoticePlace.values.byName(place), project: rest.firstOrNull ?? '', id: rest.lastOrNull ?? '');
}
