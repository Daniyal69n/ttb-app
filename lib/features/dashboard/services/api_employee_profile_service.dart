import '../../../core/network/api_client.dart';
import 'employee_profile_service.dart';

class ApiEmployeeProfileService implements EmployeeProfileService {
  const ApiEmployeeProfileService();

  @override
  Future<void> saveProfile({
    required String fullName,
    required String phoneNumber,
    required DateTime? dateOfBirth,
    required String address,
    required String emergencyContactName,
    required String emergencyContactPhone,
  }) async {
    try {
      await ApiClient.instance.patch('/auth/profile', {
        'fullName': fullName.trim(),
        'phone': phoneNumber.trim(),
        'profile': {
          'dateOfBirth': dateOfBirth == null ? null : _dateKey(dateOfBirth),
          'address': address.trim(),
          'emergencyContactName': emergencyContactName.trim(),
          'emergencyContactPhone': emergencyContactPhone.trim(),
        },
      }, authenticated: true);
    } on ApiException catch (error) {
      throw EmployeeProfileServiceException(error.message);
    }
  }
}

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
