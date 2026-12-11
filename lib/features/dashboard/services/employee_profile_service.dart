abstract interface class EmployeeProfileService {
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
  });
}

class EmployeeProfileServiceException implements Exception {
  const EmployeeProfileServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}
