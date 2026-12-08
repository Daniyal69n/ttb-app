import 'dart:convert';

import '../../../core/network/api_client.dart';
import '../models/auth_session.dart';
import '../models/employee_registration_profile.dart';
import 'registration_service.dart';

class ApiRegistrationService implements RegistrationService {
  const ApiRegistrationService();

  @override
  Future<RegistrationResult> registerEmployee({
    required EmployeeRegistrationProfile profile,
    required String password,
    List<int>? photoBytes,
    String? photoName,
    String? photoContentType,
  }) async {
    if (profile.role != UserRole.employee) {
      throw const RegistrationException(
        code: RegistrationErrorCode.unknown,
        message: 'Only employee self-registration is allowed.',
      );
    }
    if (photoBytes == null || photoName == null || photoContentType == null) {
      throw const RegistrationException(
        code: RegistrationErrorCode.unknown,
        message: 'A profile photo is required.',
      );
    }
    try {
      final response = await ApiClient.instance.post('/auth/register', {
        'fullName': profile.fullName,
        'email': profile.email,
        'phone': profile.phoneNumber,
        'cnic': profile.cnicDigits,
        'password': password,
        'confirmPassword': password,
        'photo': {
          'fileName': photoName,
          'contentType': photoContentType,
          'dataBase64': base64Encode(photoBytes),
        },
      });
      final data = response['data'] as Map<String, dynamic>;
      return RegistrationResult(
        emailVerificationRequired: false,
        approvalRequestId: data['approvalRequestId'] as String?,
      );
    } on ApiException catch (error) {
      final lower = error.message.toLowerCase();
      final code = lower.contains('email')
          ? RegistrationErrorCode.emailAlreadyRegistered
          : lower.contains('phone')
          ? RegistrationErrorCode.phoneAlreadyRegistered
          : lower.contains('cnic')
          ? RegistrationErrorCode.cnicAlreadyRegistered
          : RegistrationErrorCode.unknown;
      throw RegistrationException(code: code, message: error.message);
    }
  }
}
