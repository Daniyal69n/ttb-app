import '../models/employee_registration_profile.dart';

enum RegistrationErrorCode {
  notConfigured,
  emailAlreadyRegistered,
  phoneAlreadyRegistered,
  cnicAlreadyRegistered,
  unknown,
}

class RegistrationException implements Exception {
  const RegistrationException({required this.code, required this.message});

  final RegistrationErrorCode code;
  final String message;

  @override
  String toString() => message;
}

abstract interface class RegistrationService {
  Future<RegistrationResult> registerEmployee({
    required EmployeeRegistrationProfile profile,
    required String password,
    List<int>? photoBytes,
    String? photoName,
    String? photoContentType,
  });
}
