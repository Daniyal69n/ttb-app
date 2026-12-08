import '../models/employee_registration_profile.dart';
import 'registration_service.dart';

class UnconfiguredRegistrationService implements RegistrationService {
  const UnconfiguredRegistrationService();

  @override
  Future<RegistrationResult> registerEmployee({
    required EmployeeRegistrationProfile profile,
    required String password,
    List<int>? photoBytes,
    String? photoName,
    String? photoContentType,
  }) {
    throw const RegistrationException(
      code: RegistrationErrorCode.notConfigured,
      message: 'Employee registration is not configured yet.',
    );
  }
}
