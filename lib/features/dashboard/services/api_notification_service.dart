import '../../../core/network/api_client.dart';
import '../models/app_notification.dart';

class ApiNotificationService {
  const ApiNotificationService();

  Future<List<AppNotification>> fetchNotifications() async {
    final response = await ApiClient.instance.get('/notifications');
    final data = response['data'];
    if (data is! List) {
      throw const ApiException('The notification response was invalid.');
    }
    return data.map((item) {
      if (item is! Map) {
        throw const ApiException('The notification response was invalid.');
      }
      try {
        return AppNotification.fromJson(Map<String, dynamic>.from(item));
      } on FormatException {
        throw const ApiException('The notification response was invalid.');
      }
    }).toList(growable: false);
  }

  Future<void> markRead(String notificationId) async {
    await ApiClient.instance.post(
      '/notifications/$notificationId/read',
      const {},
      authenticated: true,
    );
  }
}
