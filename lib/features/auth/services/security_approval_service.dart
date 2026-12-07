import '../models/auth_session.dart';
import '../models/employee_registration_profile.dart';
import '../models/security_approval.dart';

abstract interface class SecurityApprovalService {
  Future<AccountApprovalRequest> submitAccountRegistration(
    EmployeeRegistrationProfile profile,
  );

  Future<SecurityGateResult> verifyAccess({
    required AuthUser user,
    required String deviceRegistrationId,
  });

  Future<DeviceBindingRequest> submitDeviceBinding({
    required AuthUser user,
    required DeviceIdentity device,
  });

  Future<List<AccountApprovalRequest>> accountRequestsFor(AuthUser actor);

  Future<List<DeviceBindingRequest>> deviceRequestsFor(AuthUser actor);

  Future<List<RegisteredDevice>> activeDevicesFor(AuthUser actor);

  Future<void> revokeDevice({
    required String deviceId,
    required AuthUser actor,
  });

  Future<List<SecurityAuditEntry>> auditLogFor(AuthUser actor);

  Future<bool> decideAccountRequest({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  });

  Future<bool> decideDeviceRequest({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  });

  Future<void> recordFailedLogin({
    required String identifier,
    required String reason,
  });
}

class SecurityApprovalException implements Exception {
  const SecurityApprovalException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class DeviceIdentityProvider {
  Future<DeviceIdentity> currentDeviceIdentity();
}

abstract interface class DeviceKeyProvider {
  Future<String> createOrGetPublicKey();
}

class DeviceMetadata {
  const DeviceMetadata({
    required this.registrationId,
    required this.model,
    required this.androidVersion,
  });

  final String registrationId;
  final String model;
  final String androidVersion;
}

abstract interface class DeviceMetadataProvider {
  Future<DeviceMetadata> currentMetadata();
}

class KeyBoundDeviceIdentityProvider implements DeviceIdentityProvider {
  const KeyBoundDeviceIdentityProvider({
    required this.keyProvider,
    required this.metadataProvider,
  });

  final DeviceKeyProvider keyProvider;
  final DeviceMetadataProvider metadataProvider;

  @override
  Future<DeviceIdentity> currentDeviceIdentity() async {
    final metadata = await metadataProvider.currentMetadata();
    final publicKey = await keyProvider.createOrGetPublicKey();
    return DeviceIdentity(
      registrationId: metadata.registrationId,
      model: metadata.model,
      androidVersion: metadata.androidVersion,
      publicKey: publicKey,
      isPreview: false,
    );
  }
}

class UnconfiguredDeviceKeyProvider implements DeviceKeyProvider {
  const UnconfiguredDeviceKeyProvider();

  @override
  Future<String> createOrGetPublicKey() => Future<String>.error(
    const SecurityApprovalException(
      'Secure Android Keystore enrollment is not configured.',
    ),
  );
}

class UnconfiguredDeviceIdentityProvider implements DeviceIdentityProvider {
  const UnconfiguredDeviceIdentityProvider();

  @override
  Future<DeviceIdentity> currentDeviceIdentity() =>
      Future<DeviceIdentity>.error(
        const SecurityApprovalException(
          'Device identity registration is not configured.',
        ),
      );
}

class UnconfiguredSecurityApprovalService implements SecurityApprovalService {
  const UnconfiguredSecurityApprovalService();

  @override
  Future<List<AccountApprovalRequest>> accountRequestsFor(AuthUser actor) =>
      _notConfigured();

  @override
  Future<List<SecurityAuditEntry>> auditLogFor(AuthUser actor) =>
      _notConfigured();

  @override
  Future<bool> decideAccountRequest({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  }) => _notConfigured();

  @override
  Future<bool> decideDeviceRequest({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  }) => _notConfigured();

  @override
  Future<List<DeviceBindingRequest>> deviceRequestsFor(AuthUser actor) =>
      _notConfigured();

  @override
  Future<List<RegisteredDevice>> activeDevicesFor(AuthUser actor) =>
      _notConfigured();

  @override
  Future<void> revokeDevice({
    required String deviceId,
    required AuthUser actor,
  }) => _notConfigured();

  @override
  Future<void> recordFailedLogin({
    required String identifier,
    required String reason,
  }) => _notConfigured();

  @override
  Future<AccountApprovalRequest> submitAccountRegistration(
    EmployeeRegistrationProfile profile,
  ) => _notConfigured();

  @override
  Future<DeviceBindingRequest> submitDeviceBinding({
    required AuthUser user,
    required DeviceIdentity device,
  }) => _notConfigured();

  @override
  Future<SecurityGateResult> verifyAccess({
    required AuthUser user,
    required String deviceRegistrationId,
  }) => _notConfigured();

  Future<T> _notConfigured<T>() => Future<T>.error(
    const SecurityApprovalException(
      'Account and device approvals require a configured backend.',
    ),
  );
}
