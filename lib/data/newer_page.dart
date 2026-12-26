import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/build_info.dart';
import '../core/served_page_native.dart' if (dart.library.js_interop) '../core/served_page_web.dart';

/// Whether there is another version of the page at its address. It is loaded
/// whole when it is opened, and a phone may keep it open for weeks: it looks
/// each time that the person comes back to it, and never loads it by itself.
class NewerPage extends Notifier<bool> {
  /// [commit]: that of the page that is open; without one there is nothing to compare.
  NewerPage({this.commit = BuildInfo.isPageDemo ? '' : BuildInfo.commit, this.served = servedCommit, this.load = loadPage});
  final String commit;
  final Future<String?> Function() served;
  final void Function() load;

  /// The one that is there, and the one that the person does not want now.
  String? _there, _passed;

  @override
  bool build() => false;

  Future<void> look() async {
    final there = commit.isEmpty ? null : await served();
    if (there == null || !ref.mounted) return;
    _there = there;
    state = !there.startsWith(commit) && there != _passed;
  }

  void close() {
    _passed = _there;
    state = false;
  }

  /// The person went to another screen, and it is not to be in the way there.
  void movedOn() => state = false;
}

final newerPageProvider = NotifierProvider<NewerPage, bool>(NewerPage.new);
