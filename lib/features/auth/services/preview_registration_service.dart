import '../models/employee_registration_profile.dart';
import '../models/security_approval.dart';
import 'registration_service.dart';
import 'security_approval_service.dart';

class PreviewRegistrationService implements RegistrationService {
  const PreviewRegistrationService(this.securityApprovalService);

  final SecurityApprovalService securityApprovalService;

  @override
  Future<RegistrationResult> registerEmployee({
    required EmployeeRegistrationProfile profile,
    required String password,
    List<int>? photoBytes,
    String? photoName,
    String? photoContentType,
  }) async {
    late final AccountApprovalRequest request;
    try {
      request = await securityApprovalService.submitAccountRegistration(
        profile,
      );
    } on SecurityApprovalException catch (error) {
      throw RegistrationException(
        code: RegistrationErrorCode.unknown,
        message: error.message,
      );
    }
    return RegistrationResult(
      emailVerificationRequired: false,
      approvalRequestId: request.id,
    );
  }
}
