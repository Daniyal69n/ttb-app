import 'dart:async';

import '../models/leave_management_data.dart';

abstract interface class LeaveManagementService {
  Stream<LeaveManagementOverview> watchForEmployee({
    required String employeeId,
    required int year,
  });

  Future<LeaveApplication> submitApplication(LeaveApplicationDraft draft);

  Future<LeaveApplication> updateApplication({
    required String applicationId,
    required LeaveApplicationDraft draft,
  });

  Future<LeaveApplication> cancelApplication({
    required String employeeId,
    required String applicationId,
  });

  Future<void> requestApprovedLeaveChange({
    required String applicationId,
    required String reason,
  });

  Future<LeaveApplication> decideApproval({
    required String approverId,
    required String applicationId,
    required LeaveDecision decision,
    String? comment,
  });

  Future<void> savePolicy({
    required Map<LeaveType, double> annualEntitlements,
    required Iterable<DateTime> holidays,
    required bool active,
    Iterable<DateTime> gazettedHolidays = const [],
    Iterable<DateTime>? companyHolidays,
  });

  Future<void> saveEmployeePolicy({
    required String userId,
    required Map<LeaveType, double> annualEntitlements,
    bool useCompanyDefault = false,
  });
}

class LeaveManagementServiceException implements Exception {
  const LeaveManagementServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class LeaveManagementServiceUnavailableException
    extends LeaveManagementServiceException {
  const LeaveManagementServiceUnavailableException([
    super.message =
        'Leave management is not connected yet. Balances, policies, and '
        'applications are unavailable.',
  ]);
}

class UnconfiguredLeaveManagementService implements LeaveManagementService {
  const UnconfiguredLeaveManagementService();

  @override
  Stream<LeaveManagementOverview> watchForEmployee({
    required String employeeId,
    required int year,
  }) => Stream.error(const LeaveManagementServiceUnavailableException());

  @override
  Future<LeaveApplication> submitApplication(LeaveApplicationDraft draft) =>
      Future.error(const LeaveManagementServiceUnavailableException());

  @override
  Future<LeaveApplication> updateApplication({
    required String applicationId,
    required LeaveApplicationDraft draft,
  }) => Future.error(const LeaveManagementServiceUnavailableException());

  @override
  Future<LeaveApplication> cancelApplication({
    required String employeeId,
    required String applicationId,
  }) => Future.error(const LeaveManagementServiceUnavailableException());

  @override
  Future<void> requestApprovedLeaveChange({
    required String applicationId,
    required String reason,
  }) => Future.error(const LeaveManagementServiceUnavailableException());

  @override
  Future<LeaveApplication> decideApproval({
    required String approverId,
    required String applicationId,
    required LeaveDecision decision,
    String? comment,
  }) => Future.error(const LeaveManagementServiceUnavailableException());

  @override
  Future<void> savePolicy({
    required Map<LeaveType, double> annualEntitlements,
    required Iterable<DateTime> holidays,
    required bool active,
    Iterable<DateTime> gazettedHolidays = const [],
    Iterable<DateTime>? companyHolidays,
  }) => Future.error(const LeaveManagementServiceUnavailableException());

  @override
  Future<void> saveEmployeePolicy({
    required String userId,
    required Map<LeaveType, double> annualEntitlements,
    bool useCompanyDefault = false,
  }) => Future.error(const LeaveManagementServiceUnavailableException());
}
