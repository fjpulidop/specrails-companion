import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'spec_providers.dart';

/// Whether the person has already built something from this phone, with the agent or left alone, whatever computer it
/// was on. Null while that is being read.
final hasBuiltProvider = NotifierProvider<HasBuilt, bool?>(HasBuilt.new);

class HasBuilt extends Notifier<bool?> {
  static const prefsKey = 'sr-has-built';

  @override
  bool? build() {
    unawaited(_read());
    return null;
  }

  Future<void> _read() async {
    bool has;
    try {
      has = (await SharedPreferences.getInstance()).getBool(prefsKey) ?? false;
    } catch (_) {
      // Where nothing can be kept, it would be told every time.
      has = true;
    }
    if (ref.mounted) state ??= has;
  }

  void done() {
    if (state == true) return;
    state = true;
    unawaited(SharedPreferences.getInstance().then((prefs) => prefs.setBool(prefsKey, true)).then<void>((_) {}, onError: (_) {}));
  }
}

/// Whether the person has never built anything, as far as this phone knows: the card of an Intent says then how building
/// it with the agent and leaving it alone differ. A Spec of the project that was built says otherwise, and until they are
/// read nobody knows.
final isFirstBuildProvider = Provider.autoDispose.family<bool, String>((ref, pid) {
  final specs = ref.watch(specSummariesProvider(pid)).value?.values ?? const [], hasBuilt = specs.any((spec) => spec.mode != null);
  if (hasBuilt) scheduleMicrotask(() => ref.mounted ? ref.read(hasBuiltProvider.notifier).done() : null);
  return ref.watch(hasBuiltProvider) == false && specs.isNotEmpty && !hasBuilt;
});
