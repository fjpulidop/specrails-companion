import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/notifications.dart';

/// How what happened to a Spec is shown to the person (a local notification
/// whose tap opens its project). A provider so tests can observe it; the news
/// itself comes from `specNewsAnnouncerProvider`.
final outcomeSinkProvider = Provider<void Function({required String title, required String body, String? projectId})>(
  (ref) => NotificationService.instance.specOutcome,
);
