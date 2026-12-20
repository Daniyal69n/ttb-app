import 'dart:convert';

import '../../../core/network/api_client.dart';
import 'employee_profile_service.dart';

class ApiEmployeeProfileService implements EmployeeProfileService {
  const ApiEmployeeProfileService();

  @override
  Future<String?> currentPhotoUrl() async {
    try {
      final response = await ApiClient.instance.get('/auth/me');
      return _photoUrl(response['data']);
    } on ApiException catch (error) {
      throw EmployeeProfileServiceException(error.message);
    }
  }

  @override
  Future<String?> saveProfile({
    required String fullName,
    required String email,
    required String employeeId,
    required String phoneNumber,
    required String department,
    required String jobTitle,
    required String supervisorName,
    required DateTime? dateOfBirth,
    required String address,
    required String emergencyContactName,
    required String emergencyContactPhone,
    List<int>? photoBytes,
    String? photoName,
    String? photoContentType,
  }) async {
    try {
      final response = await ApiClient.instance.patch('/auth/profile', {
        'fullName': fullName.trim(),
        'email': email.trim(),
        'employeeId': employeeId.trim(),
        'phone': phoneNumber.trim(),
        'profile': {
          'department': department.trim(),
          'jobTitle': jobTitle.trim(),
          'supervisorName': supervisorName.trim(),
          'dateOfBirth': dateOfBirth == null ? null : _dateKey(dateOfBirth),
          'address': address.trim(),
          'emergencyContactName': emergencyContactName.trim(),
          'emergencyContactPhone': emergencyContactPhone.trim(),
        },
        if (photoBytes != null && photoName != null && photoContentType != null)
          'photo': {
            'fileName': photoName,
            'contentType': photoContentType,
            'dataBase64': base64Encode(photoBytes),
          },
      }, authenticated: true);
      return _photoUrl(response['data']);
    } on ApiException catch (error) {
      throw EmployeeProfileServiceException(error.message);
    }
  }
}

String? _photoUrl(Object? data) {
  if (data is! Map) return null;
  final profile = data['profile'];
  if (profile is! Map) return null;
  final photo = profile['photo'];
  if (photo is! Map) return null;
  final url = photo['secureUrl'];
  return url is String && url.isNotEmpty ? url : null;
}

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
