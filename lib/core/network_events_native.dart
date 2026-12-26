/// The device got a network back. Only the web says so; a phone's app finds
/// out from the link itself.
Stream<void> networkBack() => const Stream.empty();

/// It has none any more.
Stream<void> networkGone() => const Stream.empty();
