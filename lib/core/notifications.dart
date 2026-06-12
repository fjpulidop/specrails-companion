import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Thin wrapper over flutter_local_notifications. iOS/macOS get a permission
/// request on init; Android uses a default channel. Everything is best-effort —
/// a platform that denies or lacks support degrades to a silent no-op (the live
/// in-app updates still work). This is the honest 100%-local notification story:
/// reliable on Android via a foreground link, foreground-only on iOS.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  int _id = 0;

  Future<void> init() async {
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwin = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: false,
        requestSoundPermission: true,
      );
      await _plugin.initialize(settings: const InitializationSettings(android: android, iOS: darwin, macOS: darwin));
      _ready = true;
    } catch (e) {
      if (kDebugMode) debugPrint('[notifications] init failed (non-fatal): $e');
      _ready = false;
    }
  }

  Future<void> jobOutcome({required String title, required String body}) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: _id++,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'job-outcomes',
            'Job outcomes',
            channelDescription: 'When a rail/job finishes or fails',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
          macOS: DarwinNotificationDetails(),
        ),
      );
    } catch (_) {/* best-effort */}
  }
}
