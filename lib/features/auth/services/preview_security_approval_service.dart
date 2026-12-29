import '../models/auth_session.dart';
import '../models/employee_registration_profile.dart';
import '../models/security_approval.dart';
import 'security_approval_service.dart';

class PreviewDeviceIdentityProvider implements DeviceIdentityProvider {
  const PreviewDeviceIdentityProvider({
    this.registrationId = 'preview-current-device',
    this.model = 'Preview Android device',
    this.androidVersion = 'Android 17',
  });

  final String registrationId;
  final String model;
  final String androidVersion;

  @override
  Future<DeviceIdentity> currentDeviceIdentity() async => DeviceIdentity(
    registrationId: registrationId,
    model: model,
    androidVersion: androidVersion,
  );
}

class PreviewSecurityApprovalService implements SecurityApprovalService {
  PreviewSecurityApprovalService() {
    final now = DateTime.now();
    _seedDemoDevices(now);
    _seedApprovalRequests(now);
  }

  final List<AccountApprovalRequest> _accountRequests = [];
  final List<DeviceBindingRequest> _deviceRequests = [];
  final List<RegisteredDevice> _registeredDevices = [];
  final List<SecurityAuditEntry> _auditEntries = [];
  final Set<String> _inactiveAccountIds = {};
  final Set<String> _approvedPreviewAccountIds = {};
  int _nextId = 0;

  static const _eligibleStaffRoles = {
    UserRole.employee,
    UserRole.manager,
    UserRole.administrator,
    UserRole.storeKeeper,
  };
  static const _demoUsers = {
    'debug-demo-employee',
    'debug-demo-admin',
    'debug-demo-gm-admin',
    'debug-demo-ceo',
    'debug-demo-store-keeper',
  };
  static const _previewDeviceId = 'preview-current-device';
  static const _previewDeviceModel = 'Preview Android device';
  static const _previewAndroidVersion = 'Android 17';

  @override
  Future<AccountApprovalRequest> submitAccountRegistration(
    EmployeeRegistrationProfile profile,
  ) async {
    if (profile.role == UserRole.ceoSuperAdmin) {
      throw const SecurityApprovalException(
        'Director accounts can only be created through secure initial setup.',
      );
    }
    if (!_eligibleStaffRoles.contains(profile.role) &&
        profile.role != UserRole.gmAdministrator) {
      throw const SecurityApprovalException(
        'This account role cannot be requested through public registration.',
      );
    }
    final userId = _newId('preview-account');
    final request = AccountApprovalRequest(
      id: _newId('account-request'),
      userId: userId,
      employeeId: userId,
      fullName: profile.fullName,
      role: profile.role,
      requestedAt: DateTime.now(),
    );
    _accountRequests.insert(0, request);
    _audit(
      userId: request.userId,
      employeeId: request.employeeId,
      fullName: request.fullName,
      role: request.role,
      action: 'account_registration_requested',
      actor: request.fullName,
      details: 'Preview account request submitted for approval.',
      timestamp: request.requestedAt,
    );
    return request;
  }

  @override
  Future<SecurityGateResult> verifyAccess({
    required AuthUser user,
    required String deviceRegistrationId,
  }) async {
    final accountRequest = _firstOrNull(
      _accountRequests.where((request) => request.userId == user.id),
    );
    if (_inactiveAccountIds.contains(user.id)) {
      return SecurityGateResult(
        status: SecurityGateStatus.accountInactive,
        accountRequest: accountRequest,
      );
    }
    if (accountRequest != null &&
        accountRequest.status == ApprovalDecisionStatus.pending) {
      _recordBlockedDeviceAttempt(
        user,
        deviceRegistrationId,
        'Account pending',
      );
      return SecurityGateResult(
        status: SecurityGateStatus.accountPending,
        accountRequest: accountRequest,
      );
    }
    if (accountRequest != null &&
        accountRequest.status == ApprovalDecisionStatus.rejected) {
      _recordBlockedDeviceAttempt(
        user,
        deviceRegistrationId,
        'Account rejected',
      );
      return SecurityGateResult(
        status: SecurityGateStatus.accountRejected,
        accountRequest: accountRequest,
      );
    }
    if (accountRequest == null &&
        !_demoUsers.contains(user.id) &&
        !_approvedPreviewAccountIds.contains(user.id)) {
      _recordBlockedDeviceAttempt(
        user,
        deviceRegistrationId,
        'Account unknown',
      );
      return const SecurityGateResult(
        status: SecurityGateStatus.accountPending,
      );
    }

    final pendingDevice = _firstOrNull(
      _deviceRequests.where(
        (request) =>
            request.userId == user.id &&
            request.device.registrationId == deviceRegistrationId &&
            request.status == ApprovalDecisionStatus.pending,
      ),
    );
    if (pendingDevice != null) {
      return SecurityGateResult(
        status: SecurityGateStatus.devicePending,
        accountRequest: accountRequest,
        deviceRequest: pendingDevice,
      );
    }
    final rejectedDevice = _firstOrNull(
      _deviceRequests.where(
        (request) =>
            request.userId == user.id &&
            request.device.registrationId == deviceRegistrationId &&
            request.status == ApprovalDecisionStatus.rejected,
      ),
    );
    if (rejectedDevice != null) {
      _recordBlockedDeviceAttempt(
        user,
        deviceRegistrationId,
        'Device rejected',
      );
      return SecurityGateResult(
        status: SecurityGateStatus.deviceRejected,
        accountRequest: accountRequest,
        deviceRequest: rejectedDevice,
      );
    }
    final device = _firstOrNull(
      _registeredDevices.where(
        (registered) =>
            registered.userId == user.id &&
            registered.registrationId == deviceRegistrationId,
      ),
    );
    if (device?.status == RegisteredDeviceStatus.active) {
      return SecurityGateResult(
        status: SecurityGateStatus.approved,
        accountRequest: accountRequest,
      );
    }
    if (device?.status == RegisteredDeviceStatus.revoked) {
      _recordBlockedDeviceAttempt(user, deviceRegistrationId, 'Device revoked');
      return SecurityGateResult(
        status: SecurityGateStatus.deviceRevoked,
        accountRequest: accountRequest,
      );
    }
    _recordBlockedDeviceAttempt(
      user,
      deviceRegistrationId,
      'Device unregistered',
    );
    return SecurityGateResult(
      status: SecurityGateStatus.deviceUnregistered,
      accountRequest: accountRequest,
    );
  }

  @override
  Future<DeviceBindingRequest> submitDeviceBinding({
    required AuthUser user,
    required DeviceIdentity device,
  }) async {
    final access = await verifyAccess(
      user: user,
      deviceRegistrationId: device.registrationId,
    );
    if (access.status != SecurityGateStatus.deviceUnregistered) {
      throw const SecurityApprovalException(
        'This account is not eligible to submit another device request.',
      );
    }
    final existingRequest = _firstOrNull(
      _deviceRequests.where(
        (request) =>
            request.userId == user.id &&
            request.device.registrationId == device.registrationId &&
            request.status == ApprovalDecisionStatus.pending,
      ),
    );
    if (existingRequest != null) return existingRequest;

    final activeDevices = _registeredDevices.where(
      (registered) =>
          registered.userId == user.id &&
          registered.status == RegisteredDeviceStatus.active,
    );
    final previousDevice = user.role == UserRole.ceoSuperAdmin
        ? null
        : _firstOrNull(activeDevices);
    final request = DeviceBindingRequest(
      id: _newId('device-request'),
      userId: user.id,
      employeeId: user.id,
      fullName: user.displayName ?? user.email,
      role: user.role,
      device: device,
      requestedAt: DateTime.now(),
      previousDevice: previousDevice,
      requestType: user.role == UserRole.ceoSuperAdmin &&
              activeDevices.isNotEmpty
          ? 'Additional'
          : previousDevice == null
          ? 'Initial'
          : 'Replacement',
    );
    _deviceRequests.insert(0, request);
    _audit(
      userId: request.userId,
      employeeId: request.employeeId,
      fullName: request.fullName,
      role: request.role,
      action: 'device_binding_requested',
      actor: request.fullName,
      details: request.isReplacement
          ? 'Preview replacement request submitted; prior device remains active.'
          : 'Preview device binding request submitted.',
      timestamp: request.requestedAt,
    );
    return request;
  }

  @override
  Future<List<AccountApprovalRequest>> accountRequestsFor(
    AuthUser actor,
  ) async {
    if (!_isApprover(actor.role)) return const [];
    return List.unmodifiable(
      _accountRequests.where((request) => _canApproveRole(actor, request.role)),
    );
  }

  @override
  Future<List<DeviceBindingRequest>> deviceRequestsFor(AuthUser actor) async {
    if (!_isApprover(actor.role)) return const [];
    return List.unmodifiable(
      _deviceRequests.where(
        (request) =>
            _canApproveRole(actor, request.role) ||
            (actor.role == UserRole.ceoSuperAdmin &&
                request.role == UserRole.ceoSuperAdmin &&
                request.userId == actor.id),
      ),
    );
  }

  @override
  Future<List<RegisteredDevice>> activeDevicesFor(AuthUser actor) async {
    if (actor.role != UserRole.ceoSuperAdmin) return const [];
    return List.unmodifiable(
      _registeredDevices.where(
        (device) =>
            device.userId == actor.id &&
            device.status == RegisteredDeviceStatus.active,
      ),
    );
  }

  @override
  Future<void> revokeDevice({
    required String deviceId,
    required AuthUser actor,
  }) async {
    if (actor.role != UserRole.ceoSuperAdmin) {
      throw const SecurityApprovalException(
        'Only the Director can remove an active Director device.',
      );
    }
    final device = _firstOrNull(
      _registeredDevices.where(
        (item) =>
            item.registrationId == deviceId &&
            item.userId == actor.id &&
            item.status == RegisteredDeviceStatus.active,
      ),
    );
    if (device == null || device.isCurrentDevice) {
      throw const SecurityApprovalException(
        'This active device cannot be removed.',
      );
    }
    device.status = RegisteredDeviceStatus.revoked;
    _audit(
      userId: actor.id,
      employeeId: actor.id,
      fullName: actor.displayName ?? actor.email,
      role: actor.role,
      action: 'device_revoked',
      actor: actor.displayName ?? actor.email,
      details: 'Preview device ${device.registrationId} removed by the Director.',
      timestamp: DateTime.now(),
    );
  }

  @override
  Future<List<SecurityAuditEntry>> auditLogFor(AuthUser actor) async {
    if (actor.role == UserRole.ceoSuperAdmin) {
      return List.unmodifiable(_auditEntries);
    }
    if (actor.role != UserRole.gmAdministrator) return const [];
    return List.unmodifiable(
      _auditEntries.where((entry) => _canApproveRole(actor, entry.role)),
    );
  }

  @override
  Future<bool> decideAccountRequest({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  }) async {
    final request = _firstOrNull(
      _accountRequests.where((item) => item.id == requestId),
    );
    if (request == null) {
      throw const SecurityApprovalException('Account request was not found.');
    }
    if (!_canApproveRole(actor, request.role) || request.userId == actor.id) {
      return false;
    }
    if (request.status != ApprovalDecisionStatus.pending) return false;
    _validateDecisionReason(approve, reason);
    final now = DateTime.now();
    request
      ..status = approve
          ? ApprovalDecisionStatus.approved
          : ApprovalDecisionStatus.rejected
      ..decidedBy = actor.displayName ?? actor.email
      ..decisionAt = now
      ..decisionReason = reason?.trim();
    _audit(
      userId: request.userId,
      employeeId: request.employeeId,
      fullName: request.fullName,
      role: request.role,
      action: approve ? 'account_approved' : 'account_rejected',
      actor: actor.displayName ?? actor.email,
      details: reason?.trim() ?? 'No optional approval note.',
      timestamp: now,
    );
    return true;
  }

  @override
  Future<bool> decideDeviceRequest({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  }) async {
    final request = _firstOrNull(
      _deviceRequests.where((item) => item.id == requestId),
    );
    if (request == null) {
      throw const SecurityApprovalException('Device request was not found.');
    }
    final selfCEORequest =
        actor.role == UserRole.ceoSuperAdmin &&
        request.role == UserRole.ceoSuperAdmin &&
        request.userId == actor.id;
    if ((!_canApproveRole(actor, request.role) && !selfCEORequest) ||
        (request.userId == actor.id && !selfCEORequest)) {
      return false;
    }
    if (request.status != ApprovalDecisionStatus.pending) return false;
    _validateDecisionReason(approve, reason);
    if (approve && request.role == UserRole.ceoSuperAdmin) {
      final activeCount = _registeredDevices
          .where(
            (device) =>
                device.userId == request.userId &&
                device.status == RegisteredDeviceStatus.active,
          )
          .length;
      if (activeCount >= 5) return false;
    }
    final now = DateTime.now();
    request
      ..status = approve
          ? ApprovalDecisionStatus.approved
          : ApprovalDecisionStatus.rejected
      ..decidedBy = actor.displayName ?? actor.email
      ..decisionAt = now
      ..decisionReason = reason?.trim();
    if (approve) {
      if (request.role != UserRole.ceoSuperAdmin) {
        for (final oldDevice in _registeredDevices.where(
          (device) =>
              device.userId == request.userId &&
              device.status == RegisteredDeviceStatus.active,
        )) {
          oldDevice.status = RegisteredDeviceStatus.revoked;
          _audit(
            userId: request.userId,
            employeeId: request.employeeId,
            fullName: request.fullName,
            role: request.role,
            action: 'device_revoked',
            actor: actor.displayName ?? actor.email,
            details:
                'Preview device ${oldDevice.registrationId} revoked after replacement approval.',
            timestamp: now,
          );
        }
      }
      _registeredDevices.add(
        RegisteredDevice(
          registrationId: request.device.registrationId,
          userId: request.userId,
          model: request.device.model,
          androidVersion: request.device.androidVersion,
          approvedAt: now,
        ),
      );
    }
    _audit(
      userId: request.userId,
      employeeId: request.employeeId,
      fullName: request.fullName,
      role: request.role,
      action: approve ? 'device_approved' : 'device_rejected',
      actor: actor.displayName ?? actor.email,
      details: [
        'New device: ${request.device.model} · ${request.device.androidVersion} · ${request.device.registrationId}',
        if (request.previousDevice != null)
          'Previous device: ${request.previousDevice!.model} · ${request.previousDevice!.androidVersion} · ${request.previousDevice!.registrationId}',
        reason?.trim() ?? 'No optional approval note.',
      ].join(' | '),
      timestamp: now,
    );
    return true;
  }

  @override
  Future<void> recordFailedLogin({
    required String identifier,
    required String reason,
  }) async {
    _audit(
      userId: 'unknown',
      employeeId: 'unknown',
      fullName: 'Unmatched sign-in',
      role: UserRole.ceoSuperAdmin,
      action: 'failed_login',
      actor: 'Authentication system',
      details: '${_maskIdentifier(identifier)} · $reason',
      timestamp: DateTime.now(),
    );
  }

  bool _canApproveRole(AuthUser actor, UserRole requestRole) {
    if (actor.role == UserRole.ceoSuperAdmin) {
      return requestRole != UserRole.ceoSuperAdmin;
    }
    if (actor.role == UserRole.gmAdministrator) {
      return _eligibleStaffRoles.contains(requestRole) &&
          actor.role != requestRole;
    }
    return false;
  }

  bool _isApprover(UserRole role) =>
      role == UserRole.gmAdministrator || role == UserRole.ceoSuperAdmin;

  void _validateDecisionReason(bool approve, String? reason) {
    if (!approve && (reason == null || reason.trim().isEmpty)) {
      throw ArgumentError.value(
        reason,
        'reason',
        'A rejection reason is required.',
      );
    }
  }

  String _newId(String prefix) => '$prefix-${++_nextId}';

  void _audit({
    required String userId,
    required String employeeId,
    required String fullName,
    required UserRole role,
    required String action,
    required String actor,
    required String details,
    required DateTime timestamp,
  }) {
    _auditEntries.insert(
      0,
      SecurityAuditEntry(
        id: _newId('security-log'),
        userId: userId,
        employeeId: employeeId,
        fullName: fullName,
        role: role,
        action: action,
        actor: actor,
        timestamp: timestamp,
        details: details,
      ),
    );
  }

  void _recordBlockedDeviceAttempt(
    AuthUser user,
    String deviceRegistrationId,
    String reason,
  ) {
    _audit(
      userId: user.id,
      employeeId: user.id,
      fullName: user.displayName ?? user.email,
      role: user.role,
      action: 'unauthorized_device_attempt',
      actor: 'Security gate',
      details: '$reason · Device ID: $deviceRegistrationId',
      timestamp: DateTime.now(),
    );
  }

  void _seedDemoDevices(DateTime now) {
    for (final userId in _demoUsers) {
      _registeredDevices.add(
        RegisteredDevice(
          registrationId: _previewDeviceId,
          userId: userId,
          model: _previewDeviceModel,
          androidVersion: _previewAndroidVersion,
          approvedAt: now.subtract(const Duration(days: 30)),
          isCurrentDevice: userId == 'debug-demo-ceo',
        ),
      );
    }
  }

  void _seedApprovalRequests(DateTime now) {
    _seedAccount(
      userId: 'preview-employee-101',
      name: 'Preview Employee 101',
      role: UserRole.employee,
      now: now.subtract(const Duration(hours: 2)),
    );
    _seedAccount(
      userId: 'preview-admin-102',
      name: 'Preview Tentative Admin 102',
      role: UserRole.administrator,
      now: now.subtract(const Duration(hours: 1)),
    );
    _seedAccount(
      userId: 'preview-store-103',
      name: 'Preview Store Keeper 103',
      role: UserRole.storeKeeper,
      now: now.subtract(const Duration(minutes: 50)),
    );
    _seedAccount(
      userId: 'preview-gm-104',
      name: 'Preview GM Admin 104',
      role: UserRole.gmAdministrator,
      now: now.subtract(const Duration(minutes: 30)),
    );
    _seedDevice(
      userId: 'preview-device-employee-201',
      name: 'Preview Employee 201',
      role: UserRole.employee,
      registrationId: 'preview-device-employee-new',
      model: 'Preview Pixel 9',
      androidVersion: 'Android 16',
      requestedAt: now.subtract(const Duration(minutes: 20)),
      previousModel: 'Preview Pixel 7',
    );
    _seedDevice(
      userId: 'preview-device-admin-202',
      name: 'Preview Tentative Admin 202',
      role: UserRole.administrator,
      registrationId: 'preview-device-admin-new',
      model: 'Preview Galaxy S25',
      androidVersion: 'Android 16',
      requestedAt: now.subtract(const Duration(minutes: 12)),
    );
    _seedDevice(
      userId: 'preview-device-store-203',
      name: 'Preview Store Keeper 203',
      role: UserRole.storeKeeper,
      registrationId: 'preview-device-store-new',
      model: 'Preview Android phone',
      androidVersion: 'Android 15',
      requestedAt: now.subtract(const Duration(minutes: 6)),
    );
    _seedDevice(
      userId: 'preview-device-gm-204',
      name: 'Preview GM Admin 204',
      role: UserRole.gmAdministrator,
      registrationId: 'preview-device-gm-new',
      model: 'Preview GM phone',
      androidVersion: 'Android 16',
      requestedAt: now.subtract(const Duration(minutes: 3)),
    );
  }

  void _seedAccount({
    required String userId,
    required String name,
    required UserRole role,
    required DateTime now,
  }) {
    final request = AccountApprovalRequest(
      id: _newId('preview-account-request'),
      userId: userId,
      employeeId: userId,
      fullName: name,
      role: role,
      requestedAt: now,
    );
    _accountRequests.add(request);
    _audit(
      userId: userId,
      employeeId: userId,
      fullName: name,
      role: role,
      action: 'account_registration_requested',
      actor: name,
      details: 'Preview account request awaiting approval.',
      timestamp: now,
    );
  }

  void _seedDevice({
    required String userId,
    required String name,
    required UserRole role,
    required String registrationId,
    required String model,
    required String androidVersion,
    required DateTime requestedAt,
    String? previousModel,
  }) {
    _approvedPreviewAccountIds.add(userId);
    RegisteredDevice? previous;
    if (previousModel != null) {
      previous = RegisteredDevice(
        registrationId: 'preview-old-device-$userId',
        userId: userId,
        model: previousModel,
        androidVersion: 'Android 14',
        approvedAt: requestedAt.subtract(const Duration(days: 90)),
      );
      _registeredDevices.add(previous);
    }
    final request = DeviceBindingRequest(
      id: _newId('preview-device-request'),
      userId: userId,
      employeeId: userId,
      fullName: name,
      role: role,
      device: DeviceIdentity(
        registrationId: registrationId,
        model: model,
        androidVersion: androidVersion,
      ),
      requestedAt: requestedAt,
      previousDevice: previous,
    );
    _deviceRequests.add(request);
    _audit(
      userId: userId,
      employeeId: userId,
      fullName: name,
      role: role,
      action: 'device_binding_requested',
      actor: name,
      details: request.isReplacement
          ? 'Preview device replacement pending; current device remains active.'
          : 'Preview new device request awaiting approval.',
      timestamp: requestedAt,
    );
  }

  String _maskIdentifier(String identifier) {
    final value = identifier.trim();
    final atIndex = value.indexOf('@');
    if (atIndex <= 1) return 'Identifier redacted';
    return '${value[0]}***${value.substring(atIndex)}';
  }

  T? _firstOrNull<T>(Iterable<T> values) {
    final iterator = values.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
