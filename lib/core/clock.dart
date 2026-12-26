import 'package:flutter/foundation.dart' show visibleForTesting;

/// What time it is for a conversation: how long each thing takes, and how long
/// what is said of it lasts.
DateTime timeNow() => _now();
DateTime Function() _now = DateTime.now;

/// A test whose time goes by says which one it is.
@visibleForTesting
set timeSource(DateTime Function() now) => _now = now;
