import 'auth_session.dart';

enum ApprovalDecisionStatus { pending, approved, rejected }

enum RegisteredDeviceStatus { active, revoked }

enum SecurityGateStatus {
  accountPending,
  accountRejected,
  accountInactive,
  deviceUnregistered,
  devicePending,
  deviceRejected,
  deviceRevoked,
  approved,
}

class AccountApprovalRequest {
  AccountApprovalRequest({
    required this.id,
    required this.userId,
    required this.employeeId,
    required this.fullName,
    required this.role,
    required this.requestedAt,
    this.status = ApprovalDecisionStatus.pending,
    this.decidedBy,
    this.decisionAt,
    this.decisionReason,
    this.isPreview = true,
  });

  final String id;
  final String userId;
  final String employeeId;
  final String fullName;
  final UserRole role;
  final DateTime requestedAt;
  ApprovalDecisionStatus status;
  String? decidedBy;
  DateTime? decisionAt;
  String? decisionReason;
  final bool isPreview;
}

class DeviceIdentity {
  const DeviceIdentity({
    required this.registrationId,
    required this.model,
    required this.androidVersion,
    this.publicKey,
    this.isPreview = true,
  });

  final String registrationId;
  final String model;
  final String androidVersion;
  final String? publicKey;
  final bool isPreview;
}

class RegisteredDevice {
  RegisteredDevice({
    required this.registrationId,
    required this.userId,
    required this.model,
    required this.androidVersion,
    required this.approvedAt,
    this.status = RegisteredDeviceStatus.active,
    this.isCurrentDevice = false,
    this.isPreview = true,
  });

  final String registrationId;
  final String userId;
  final String model;
  final String androidVersion;
  final DateTime approvedAt;
  RegisteredDeviceStatus status;
  final bool isCurrentDevice;
  final bool isPreview;
}

class DeviceBindingRequest {
  DeviceBindingRequest({
    required this.id,
    required this.userId,
    required this.employeeId,
    required this.fullName,
    required this.role,
    required this.device,
    required this.requestedAt,
    this.previousDevice,
    String? requestType,
    this.status = ApprovalDecisionStatus.pending,
    this.decidedBy,
    this.decisionAt,
    this.decisionReason,
    this.isPreview = true,
  }) : requestType =
           requestType ??
           (previousDevice == null ? 'Initial' : 'Replacement');

  final String id;
  final String userId;
  final String employeeId;
  final String fullName;
  final UserRole role;
  final DeviceIdentity device;
  final DateTime requestedAt;
  final RegisteredDevice? previousDevice;
  final String requestType;
  ApprovalDecisionStatus status;
  String? decidedBy;
  DateTime? decisionAt;
  String? decisionReason;
  final bool isPreview;

  bool get isReplacement => requestType == 'Replacement';
  bool get isAdditional => requestType == 'Additional';
}

class SecurityAuditEntry {
  const SecurityAuditEntry({
    required this.id,
    required this.userId,
    required this.employeeId,
    required this.fullName,
    required this.role,
    required this.action,
    required this.actor,
    required this.timestamp,
    required this.details,
    this.isPreview = true,
  });

  final String id;
  final String userId;
  final String employeeId;
  final String fullName;
  final UserRole role;
  final String action;
  final String actor;
  final DateTime timestamp;
  final String details;
  final bool isPreview;
}

class SecurityGateResult {
  const SecurityGateResult({
    required this.status,
    this.accountRequest,
    this.deviceRequest,
  });

  final SecurityGateStatus status;
  final AccountApprovalRequest? accountRequest;
  final DeviceBindingRequest? deviceRequest;
}
