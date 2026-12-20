abstract interface class EmployeeProfileService {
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
  });

  Future<String?> currentPhotoUrl();
}

class EmployeeProfileServiceException implements Exception {
  const EmployeeProfileServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}
