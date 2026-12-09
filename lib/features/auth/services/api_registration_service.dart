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
      throw RegistrationException(
        code: errorCodeForApiError(code: error.code, message: error.message),
        message: error.message,
      );
    }
  }

  static RegistrationErrorCode errorCodeForApiError({
    String? code,
    required String message,
  }) {
    switch (code) {
      case 'EMAIL_CONFLICT':
        return RegistrationErrorCode.emailAlreadyRegistered;
      case 'PHONE_CONFLICT':
        return RegistrationErrorCode.phoneAlreadyRegistered;
      case 'CNIC_CONFLICT':
        return RegistrationErrorCode.cnicAlreadyRegistered;
    }
    final lower = message.toLowerCase();
    final hasEmail = lower.contains('email');
    final hasPhone = lower.contains('phone');
    final hasCnic = lower.contains('cnic');
    if (hasEmail && !hasPhone && !hasCnic) {
      return RegistrationErrorCode.emailAlreadyRegistered;
    }
    if (hasPhone && !hasEmail && !hasCnic) {
      return RegistrationErrorCode.phoneAlreadyRegistered;
    }
    if (hasCnic && !hasEmail && !hasPhone) {
      return RegistrationErrorCode.cnicAlreadyRegistered;
    }
    return RegistrationErrorCode.unknown;
  }
}
