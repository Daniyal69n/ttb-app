import '../../../core/network/api_client.dart';
import '../models/auth_session.dart';
import '../models/employee_registration_profile.dart';
import '../models/security_approval.dart';
import 'security_approval_service.dart';

class ApiSecurityApprovalService implements SecurityApprovalService {
  const ApiSecurityApprovalService();

  static UserRole _role(String role) => switch (role) {
    'GM Admin' => UserRole.gmAdministrator,
    'Tentative Sheet Admin' => UserRole.administrator,
    'Store Keeper' => UserRole.storeKeeper,
    'CEO Super Admin' => UserRole.ceoSuperAdmin,
    _ => UserRole.employee,
  };

  static ApprovalDecisionStatus _decision(String status) => switch (status) {
    'Approved' => ApprovalDecisionStatus.approved,
    'Rejected' => ApprovalDecisionStatus.rejected,
    _ => ApprovalDecisionStatus.pending,
  };

  @override
  Future<AccountApprovalRequest> submitAccountRegistration(
    EmployeeRegistrationProfile profile,
  ) => Future<AccountApprovalRequest>.error(
    const SecurityApprovalException(
      'Use account registration to submit an employee request.',
    ),
  );

  @override
  Future<SecurityGateResult> verifyAccess({
    required AuthUser user,
    required String deviceRegistrationId,
  }) async {
    await ApiClient.instance.get('/auth/me');
    return const SecurityGateResult(status: SecurityGateStatus.approved);
  }

  @override
  Future<DeviceBindingRequest> submitDeviceBinding({
    required AuthUser user,
    required DeviceIdentity device,
  }) => Future<DeviceBindingRequest>.error(
    const SecurityApprovalException(
      'Device enrollment is submitted automatically at sign-in.',
    ),
  );

  @override
  Future<List<AccountApprovalRequest>> accountRequestsFor(
    AuthUser actor,
  ) async {
    final response = await ApiClient.instance.get('/auth/approvals/accounts');
    final rows = response['data'] as List<dynamic>;
    return rows.map((row) {
      final item = row as Map<String, dynamic>;
      final user = item['user'] as Map<String, dynamic>;
      final userId = user['_id'] as String;
      return AccountApprovalRequest(
        id: item['_id'] as String,
        userId: userId,
        employeeId: user['employeeId'] as String? ?? userId,
        fullName: user['fullName'] as String? ?? 'Employee',
        role: _role(user['role'] as String? ?? 'Employee'),
        requestedAt: DateTime.parse(item['createdAt'] as String),
        status: _decision(item['status'] as String? ?? 'Pending'),
        decidedBy: item['approver']?.toString(),
        decisionAt: item['decidedAt'] == null
            ? null
            : DateTime.parse(item['decidedAt'] as String),
        decisionReason: item['reason'] as String?,
        isPreview: false,
      );
    }).toList();
  }

  @override
  Future<List<DeviceBindingRequest>> deviceRequestsFor(AuthUser actor) async {
    final response = await ApiClient.instance.get('/devices/pending');
    final rows = response['data'] as List<dynamic>;
    return rows.map((row) {
      final item = row as Map<String, dynamic>;
      final user = item['user'] as Map<String, dynamic>;
      final device = item['device'] as Map<String, dynamic>;
      final userId = user['_id'] as String;
      final deviceId = device['_id'] as String;
      final previousDeviceJson = device['replacementOf'];
      final previousDevice = previousDeviceJson is Map
          ? Map<String, dynamic>.from(previousDeviceJson)
          : null;
      final previousDeviceId = previousDevice?['_id'];
      final previousDeviceCreatedAt = previousDevice?['createdAt'];
      return DeviceBindingRequest(
        id: item['_id'] as String,
        userId: userId,
        employeeId: user['employeeId'] as String? ?? userId,
        fullName: user['fullName'] as String? ?? 'Employee',
        role: _role(user['role'] as String? ?? 'Employee'),
        device: DeviceIdentity(
          registrationId: deviceId,
          model: device['deviceModel'] as String? ?? 'Unknown device',
          androidVersion: device['platform'] as String? ?? 'unknown',
          isPreview: false,
        ),
        requestedAt: DateTime.parse(item['createdAt'] as String),
        previousDevice: previousDevice == null || previousDeviceId is! String
            ? null
            : RegisteredDevice(
                registrationId: previousDeviceId,
                userId: userId,
                model:
                    previousDevice['deviceModel'] as String? ??
                    'Previously registered device',
                androidVersion:
                    previousDevice['platform'] as String? ?? 'android',
                approvedAt:
                    DateTime.tryParse(
                      previousDeviceCreatedAt as String? ?? '',
                    ) ??
                    DateTime.parse(item['createdAt'] as String),
                status: previousDevice['status'] == 'Revoked'
                    ? RegisteredDeviceStatus.revoked
                    : RegisteredDeviceStatus.active,
                isPreview: false,
              ),
        requestType: item['type'] as String? ?? 'Initial',
        status: _decision(item['status'] as String? ?? 'Pending'),
        decidedBy: item['approver']?.toString(),
        decisionAt: item['decidedAt'] == null
            ? null
            : DateTime.parse(item['decidedAt'] as String),
        decisionReason: item['reason'] as String?,
        isPreview: false,
      );
    }).toList();
  }

  @override
  Future<List<RegisteredDevice>> activeDevicesFor(AuthUser actor) async {
    if (actor.role != UserRole.ceoSuperAdmin) return const [];
    final response = await ApiClient.instance.get('/devices/active');
    final rows = response['data'] as List<dynamic>;
    return rows.map((row) {
      final item = row as Map<String, dynamic>;
      return RegisteredDevice(
        registrationId: item['_id'] as String,
        userId: actor.id,
        model: item['deviceModel'] as String? ?? 'Unknown device',
        androidVersion: item['platform'] as String? ?? 'unknown',
        approvedAt: DateTime.parse(item['createdAt'] as String),
        isCurrentDevice: item['isCurrent'] == true,
        isPreview: false,
      );
    }).toList();
  }

  @override
  Future<void> revokeDevice({
    required String deviceId,
    required AuthUser actor,
  }) async {
    await ApiClient.instance.post(
      '/devices/$deviceId/revoke',
      const {},
      authenticated: true,
    );
  }

  @override
  Future<List<SecurityAuditEntry>> auditLogFor(AuthUser actor) async {
    final response = await ApiClient.instance.get('/audit');
    final data = response['data'] as Map<String, dynamic>;
    final rows = data['items'] as List<dynamic>;
    return rows.map((row) {
      final item = row as Map<String, dynamic>;
      final id = item['_id'] as String;
      return SecurityAuditEntry(
        id: id,
        userId: item['user']?.toString() ?? '',
        employeeId: item['user']?.toString() ?? '',
        fullName: 'Account',
        role: _role(item['role'] as String? ?? 'Employee'),
        action: item['action'] as String? ?? 'Unknown action',
        actor: item['user']?.toString() ?? 'System',
        timestamp: DateTime.parse(item['createdAt'] as String),
        details:
            item['reason'] as String? ?? item['targetRecord']?.toString() ?? '',
        isPreview: false,
      );
    }).toList();
  }

  @override
  Future<bool> decideAccountRequest({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  }) async {
    await ApiClient.instance.post('/auth/approvals/accounts/$requestId', {
      'decision': approve ? 'Approved' : 'Rejected',
      'reason': reason,
    }, authenticated: true);
    return true;
  }

  @override
  Future<bool> decideDeviceRequest({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  }) async {
    await ApiClient.instance.post('/devices/$requestId/decision', {
      'decision': approve ? 'Approved' : 'Rejected',
      'reason': reason,
    }, authenticated: true);
    return true;
  }

  @override
  Future<void> recordFailedLogin({
    required String identifier,
    required String reason,
  }) => Future<void>.error(
    const SecurityApprovalException(
      'Failed login audit endpoint is not configured.',
    ),
  );
}
