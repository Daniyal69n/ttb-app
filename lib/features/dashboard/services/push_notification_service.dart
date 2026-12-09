import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';

import '../../../core/network/api_client.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

class PushNotificationService {
  const PushNotificationService();

  static bool _ready = false;

  static Future<void> initialize() async {
    if (_ready) return;
    try {
      WidgetsFlutterBinding.ensureInitialized();
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  Future<void> registerDevice() async {
    if (!_ready) await PushNotificationService.initialize();
    if (!_ready) return;
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      // The admin SDK still sends to this registration token.
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) await _send(token);
      // ignore: deprecated_member_use
      messaging.onTokenRefresh.listen(_send);
    } catch (_) {
      // The phone can keep using the in-app list when push setup is unavailable.
    }
  }

  Future<void> _send(String token) async {
    await ApiClient.instance.post(
      '/notifications/device',
      {'token': token},
      authenticated: true,
    );
  }
}
