import '../../../core/network/api_client.dart';
import '../models/employee_location.dart';

abstract interface class StaffAttendanceService {
  Future<List<Map<String, dynamic>>> fetchToday();

  Future<Map<String, dynamic>> checkIn({
    required EmployeeLocation location,
    required String sessionType,
    String? address,
  });

  Future<Map<String, dynamic>> checkOut({
    required EmployeeLocation location,
    String? address,
  });
}

class ApiAttendanceService implements StaffAttendanceService {
  const ApiAttendanceService();

  @override
  Future<List<Map<String, dynamic>>> fetchToday() async {
    final response = await ApiClient.instance.get('/attendance/today');
    final data = response['data'];
    if (data is! List) {
      throw const ApiException('The attendance response was invalid.');
    }
    final records = <Map<String, dynamic>>[];
    for (final item in data) {
      if (item is! Map) {
        throw const ApiException('The attendance response was invalid.');
      }
      records.add(Map<String, dynamic>.from(item));
    }
    return records;
  }

  @override
  Future<Map<String, dynamic>> checkIn({
    required EmployeeLocation location,
    required String sessionType,
    String? address,
  }) async {
    final response = await ApiClient.instance.post('/attendance/check-in', {
      'latitude': location.latitude,
      'longitude': location.longitude,
      'accuracy': location.accuracyMeters,
      'address': address,
      'sessionType': sessionType,
    }, authenticated: true);
    return _sessionData(response);
  }

  @override
  Future<Map<String, dynamic>> checkOut({
    required EmployeeLocation location,
    String? address,
  }) async {
    final response = await ApiClient.instance.post('/attendance/check-out', {
      'latitude': location.latitude,
      'longitude': location.longitude,
      'accuracy': location.accuracyMeters,
      'address': address,
    }, authenticated: true);
    return _sessionData(response);
  }

  Map<String, dynamic> _sessionData(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! Map) {
      throw const ApiException('The attendance response was invalid.');
    }
    return Map<String, dynamic>.from(data);
  }
}
