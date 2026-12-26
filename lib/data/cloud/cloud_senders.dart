import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_door.dart';
import 'cloud_providers.dart';

/// Whether a computer that sent notices to this phone was removed and can send no more, and the person has not
/// been told yet. A notice asks them to open the page to finish that: this is how it says that it is done.
///
/// The page was closed meanwhile, so the ones that could are kept: only their ids, and only while the
/// notices are on.
class RemovedSender extends Notifier<bool> {
  static const prefsKey = 'specrails.companion.notice-senders';

  @override
  bool build() {
    ref.listen(cloudProvider.select((view) => view.state), (_, now) => _heard(now).ignore());
    return false;
  }

  /// One that was compared is there for as long as it is in the account.
  static Set<String> _thereIn(CloudNotices notices) => {for (final one in notices.computers) one.id};

  Future<void> _heard(CloudState now) async {
    final prefs = await SharedPreferences.getInstance(), notices = now.notices;
    if (!ref.mounted) return;
    if (!now.inside || notices?.on == false) {
      state = false;
      if (prefs.containsKey(prefsKey)) await prefs.remove(prefsKey);
      return;
    }
    // Until the cloud has the last change, a removed one may still be able to.
    if (notices == null || notices.problem != null || notices.computers.isEmpty) return;
    final could = {...?prefs.getStringList(prefsKey)}, there = _thereIn(notices);
    state = !there.containsAll(could);
    final can = {...could.difference(there), for (final one in notices.computers) if (one.wanted) one.id};
    if (can.length != could.length || !can.containsAll(could)) await prefs.setStringList(prefsKey, [...can]);
  }

  Future<void> told() async {
    final prefs = await SharedPreferences.getInstance(), could = prefs.getStringList(prefsKey);
    if (!ref.mounted) return;
    state = false;
    final notices = ref.read(cloudProvider).state.notices;
    if (could != null && notices != null) await prefs.setStringList(prefsKey, [...could.where(_thereIn(notices).contains)]);
  }
}

final removedSenderProvider = NotifierProvider<RemovedSender, bool>(RemovedSender.new);
