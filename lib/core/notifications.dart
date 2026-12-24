import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Thin wrapper over flutter_local_notifications. iOS/macOS and Android 13+
/// get a permission request on init (Android 13+ silently drops every
/// notification without POST_NOTIFICATIONS); older Android needs none. Everything is best-effort —
/// a platform that denies or lacks support degrades to a silent no-op (the live
/// in-app updates still work). This is the honest 100%-local notification story:
/// reliable on Android via a foreground link, foreground-only on iOS.
/// Payload prefix of an inbox notification: `inbox:<item id>`.
const inboxPayloadPrefix = 'inbox:';

/// The inbox row a tapped notification asked to open. The app listens and
/// reveals the row (null once consumed).
final ValueNotifier<String?> tappedInboxItem = ValueNotifier<String?>(null);

/// Payload prefix of a Spec outcome notification: `project:<project id>`.
const projectPayloadPrefix = 'project:';

/// The project a tapped outcome notification asked to open (null once consumed).
final ValueNotifier<String?> tappedProject = ValueNotifier<String?>(null);

/// The project id inside an outcome notification payload, or null.
String? projectFromPayload(String? payload) =>
    payload != null && payload.startsWith(projectPayloadPrefix) && payload.length > projectPayloadPrefix.length
        ? payload.substring(projectPayloadPrefix.length)
        : null;

/// The row id inside an inbox notification payload, or null for any other payload.
String? inboxItemFromPayload(String? payload) =>
    payload != null && payload.startsWith(inboxPayloadPrefix) && payload.length > inboxPayloadPrefix.length
        ? payload.substring(inboxPayloadPrefix.length)
        : null;

class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  int _id = 0;

  /// Not on the [web], where it would take the worker of the page as its own, and
  /// what tells the person there comes with the page closed too. Without it nothing is ever shown.
  Future<void> init({bool web = kIsWeb}) async {
    if (web) return;
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwin = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: false,
        requestSoundPermission: true,
      );
      await _plugin.initialize(
        settings: const InitializationSettings(android: android, iOS: darwin, macOS: darwin),
        onDidReceiveNotificationResponse: (response) {
          final id = inboxItemFromPayload(response.payload);
          if (id != null) tappedInboxItem.value = id;
          final project = projectFromPayload(response.payload);
          if (project != null) tappedProject.value = project;
        },
      );
      _ready = true;
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[notifications] init failed (non-fatal): $e');
      _ready = false;
    }
  }

  /// A Spec was delivered, stopped or asks something; tapping it opens [projectId].
  Future<void> specOutcome({required String title, required String body, String? projectId}) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: _id++,
        title: title,
        body: body,
        payload: projectId == null ? null : '$projectPayloadPrefix$projectId',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'spec-outcomes',
            'Spec outcomes',
            channelDescription: 'When a Spec is delivered, stops or asks you something',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
          macOS: DarwinNotificationDetails(),
        ),
      );
    } catch (_) {/* best-effort */}
  }

  /// A new row in the Needs-you inbox. Tapping it opens the Inbox on that row.
  Future<void> inboxItem({required String itemId, required String title, required String body}) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: _id++,
        title: title,
        body: body,
        payload: '$inboxPayloadPrefix$itemId',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'needs-you',
            'Needs you',
            channelDescription: 'When a run or review waits for your decision',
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
