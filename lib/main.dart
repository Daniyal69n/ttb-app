import 'package:flutter/material.dart';

import 'app.dart';
import 'features/dashboard/services/push_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PushNotificationService.initialize();
  runApp(const TtbOpsDeskApp());
}
