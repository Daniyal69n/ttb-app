import 'package:flutter/foundation.dart';

import '../../auth/models/auth_session.dart';

enum LeaveApprovalStatus { pending, approved, rejected }

class LeaveRequestPreview {
  LeaveRequestPreview({
    required this.id,
    required this.employeeId,
    required this.employeeName,
    required this.role,
    required this.category,
    required this.fromDate,
    required this.toDate,
    required this.isSample,
    this.fromTime,
    this.toTime,
    this.status = LeaveApprovalStatus.pending,
    this.decisionBy,
    this.decisionAt,
    this.decisionReason,
  });

  final String id;
  final String employeeId;
  final String employeeName;
  final UserRole role;
  final String category;
  final DateTime fromDate;
  final DateTime toDate;
  final String? fromTime;
  final String? toTime;
  final bool isSample;
  LeaveApprovalStatus status;
  String? decisionBy;
  DateTime? decisionAt;
  String? decisionReason;
}

class LeaveApprovalPreviewData extends ChangeNotifier {
  LeaveApprovalPreviewData._() {
    final today = DateTime.now();
    requests.addAll([
      LeaveRequestPreview(
        id: 'preview-leave-employee-cl',
        employeeId: 'demo-employee-001',
        employeeName: 'Ahmed Khan',
        role: UserRole.employee,
        category: 'CL',
        fromDate: DateTime(today.year, today.month, today.day + 3),
        toDate: DateTime(today.year, today.month, today.day + 4),
        isSample: true,
      ),
      LeaveRequestPreview(
        id: 'preview-leave-admin-stl',
        employeeId: 'debug-demo-admin',
        employeeName: 'Demo Tentative Sheet Admin',
        role: UserRole.administrator,
        category: 'STL',
        fromDate: DateTime(today.year, today.month, today.day + 1),
        toDate: DateTime(today.year, today.month, today.day + 1),
        fromTime: '10:30 AM',
        toTime: '12:00 PM',
        isSample: true,
      ),
      LeaveRequestPreview(
        id: 'preview-leave-store-sl',
        employeeId: 'debug-demo-store-keeper',
        employeeName: 'Demo Store Keeper',
        role: UserRole.storeKeeper,
        category: 'SL',
        fromDate: DateTime(today.year, today.month, today.day + 5),
        toDate: DateTime(today.year, today.month, today.day + 6),
        isSample: true,
      ),
      LeaveRequestPreview(
        id: 'preview-leave-gm-eol',
        employeeId: 'debug-demo-gm-admin',
        employeeName: 'Demo GM Admin',
        role: UserRole.gmAdministrator,
        category: 'EOL',
        fromDate: DateTime(today.year, today.month, today.day + 8),
        toDate: DateTime(today.year, today.month, today.day + 10),
        isSample: true,
      ),
      LeaveRequestPreview(
        id: 'preview-leave-employee-decided',
        employeeId: 'demo-employee-002',
        employeeName: 'Sara Ali',
        role: UserRole.employee,
        category: 'SL',
        fromDate: DateTime(today.year, today.month, today.day - 3),
        toDate: DateTime(today.year, today.month, today.day - 2),
        isSample: true,
        status: LeaveApprovalStatus.approved,
        decisionBy: 'Demo GM Admin',
        decisionAt: today.subtract(const Duration(days: 4)),
        decisionReason: 'Preview approval',
      ),
    ]);
  }

  static final LeaveApprovalPreviewData instance = LeaveApprovalPreviewData._();

  final List<LeaveRequestPreview> requests = [];

  bool decide({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  }) {
    final index = requests.indexWhere((request) => request.id == requestId);
    if (index < 0) {
      throw StateError('The leave request was not found.');
    }
    final request = requests[index];
    if (request.status != LeaveApprovalStatus.pending ||
        !_canDecide(actor, request)) {
      return false;
    }
    if (!approve && (reason == null || reason.trim().isEmpty)) {
      throw ArgumentError.value(reason, 'reason');
    }
    request
      ..status = approve
          ? LeaveApprovalStatus.approved
          : LeaveApprovalStatus.rejected
      ..decisionBy = actor.displayName ?? actor.email
      ..decisionAt = DateTime.now()
      ..decisionReason = reason?.trim();
    notifyListeners();
    return true;
  }

  static bool _canDecide(AuthUser actor, LeaveRequestPreview request) {
    if (actor.role == UserRole.ceoSuperAdmin) return true;
    if (!actor.hasAnyDuty(const [
      'leaveApproval',
      'employeeLeave',
      'staffLeave',
    ])) {
      return false;
    }
    return request.role != UserRole.gmAdministrator &&
        request.employeeId != actor.id;
  }
}
