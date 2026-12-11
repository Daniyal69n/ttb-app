import '../../../core/network/api_client.dart';
import 'employee_profile_service.dart';

class ApiEmployeeProfileService implements EmployeeProfileService {
  const ApiEmployeeProfileService();

  @override
  Future<void> saveProfile({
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
  }) async {
    try {
      await ApiClient.instance.patch('/auth/profile', {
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
