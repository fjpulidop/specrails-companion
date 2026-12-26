import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cloud_door.dart';
import 'cloud_providers.dart';

/// What the person may not have seen, the newest first: the same that the script says, with what they have
/// had in front here before it says so too. Null: it is not read from the cloud, or its script says nothing of it.
class CloudNewsList extends Notifier<List<CloudNews>?> {
  /// Told to the script as seen. Its next state says it by itself.
  final _told = <String>{};

  /// The person was only told how many they are: the list that names them marks them once.
  final _counted = <String>{};

  @override
  List<CloudNews>? build() {
    final all = cloudProvider.select((view) => view.state.readable ? view.state.news : null);
    // Each look at the cloud brings them all again, and most of them bring nothing else.
    ref.listen(all, (before, now) {
      if (!listEquals(before, now)) ref.invalidateSelf();
    });
    final isRead = ref.watch(sourceProvider) == DataSource.cloud, news = ref.read(all);
    // Whoever comes in next starts with nothing of this one.
    _told.retainWhere((key) => news?.any((one) => one.key == key && !one.seen) ?? false);
    _counted.retainWhere((key) => news?.any((one) => one.key == key) ?? false);
    return isRead ? _shown(news) : null;
  }

  List<CloudNews>? _shown(List<CloudNews>? news) => news == null ? null : [for (final one in news) _told.contains(one.key) ? one.had : one];

  /// The person has had these in front. [byName] false: only how many there are.
  void seen(Iterable<String> keys, {bool byName = true}) {
    final fresh = {for (final one in state ?? const <CloudNews>[]) if (!one.seen && keys.contains(one.key)) one.key};
    if (fresh.isEmpty) return;
    if (!byName) _counted.addAll(fresh);
    _told.addAll(fresh);
    state = _shown(state);
    ref.read(cloudProvider.notifier).seen(fresh);
  }

  /// The ones that the person was only told how many are, for whoever names them now.
  Set<String> takeCounted() {
    final taken = {..._counted};
    _counted.clear();
    return taken;
  }
}

final cloudNewsProvider = NotifierProvider<CloudNewsList, List<CloudNews>?>(CloudNewsList.new);
