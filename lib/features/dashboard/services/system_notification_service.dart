import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/app_notification.dart';

/// Posts OpsDesk alerts into the phone's notification center.
class SystemNotificationService {
  const SystemNotificationService();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  Future<void> show(AppNotification notification) async {
    if (kIsWeb) return;
    try {
      if (!_ready) {
        await _plugin.initialize(
          settings: const InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          ),
        );
        await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission();
        _ready = true;
      }
      await _plugin.show(
        id: notification.id.hashCode & 0x7fffffff,
        title: notification.title,
        body: notification.message,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'ttb_opsdesk_alerts',
            'OpsDesk alerts',
            channelDescription:
                'Leave, attendance, expense, and approval alerts',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        payload: notification.id,
      );
    } catch (_) {
      // Widget tests and a denied permission should not block the dashboard.
    }
  }
}
