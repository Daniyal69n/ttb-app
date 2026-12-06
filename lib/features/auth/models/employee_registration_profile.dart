import 'auth_session.dart';

enum EmployeeApprovalStatus { pendingApproval }

class EmployeeRegistrationProfile {
  const EmployeeRegistrationProfile({
    required this.fullName,
    required this.email,
    required this.phoneNumber,
    required this.cnicDigits,
    this.role = UserRole.employee,
    this.approvalStatus = EmployeeApprovalStatus.pendingApproval,
  });

  final String fullName;
  final String email;
  final String phoneNumber;
  final String cnicDigits;
  final UserRole role;
  final EmployeeApprovalStatus approvalStatus;

  String get maskedCnic {
    if (cnicDigits.length != 13) {
      return 'XXXXX-XXXXXXX-X';
    }
    return 'XXXXX-XXXXXXX-${cnicDigits.substring(12)}';
  }
}

class RegistrationResult {
  const RegistrationResult({
    required this.emailVerificationRequired,
    this.approvalRequestId,
  });

  final bool emailVerificationRequired;
  final String? approvalRequestId;
}
