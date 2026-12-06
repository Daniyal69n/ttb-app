enum LeaveType { casual, sick, extraordinary, shortTime }

extension LeaveTypeLabel on LeaveType {
  String get label => switch (this) {
    LeaveType.casual => 'Casual Leave',
    LeaveType.sick => 'Sick Leave',
    LeaveType.extraordinary => 'Extraordinary Leave',
    LeaveType.shortTime => 'Short Time Leave',
  };

  String get code => switch (this) {
    LeaveType.casual => 'CL',
    LeaveType.sick => 'SL',
    LeaveType.extraordinary => 'EOL',
    LeaveType.shortTime => 'STL',
  };
}

enum LeaveStatus { pending, approved, rejected, cancelled }

extension LeaveStatusLabel on LeaveStatus {
  String get label => switch (this) {
    LeaveStatus.pending => 'Pending',
    LeaveStatus.approved => 'Approved',
    LeaveStatus.rejected => 'Rejected',
    LeaveStatus.cancelled => 'Cancelled',
  };
}

enum LeaveDayPart { fullDay, firstHalf, secondHalf }

extension LeaveDayPartLabel on LeaveDayPart {
  String get label => switch (this) {
    LeaveDayPart.fullDay => 'Full Day',
    LeaveDayPart.firstHalf => 'First Half',
    LeaveDayPart.secondHalf => 'Second Half',
  };

  double get days => this == LeaveDayPart.fullDay ? 1 : 0.5;
}

enum LeaveDecision { approved, rejected }

class LeaveBalance {
  const LeaveBalance({
    required this.type,
    required this.availableDays,
    required this.entitlementDays,
    required this.usedDays,
  });

  final LeaveType type;
  final double availableDays;
  final double entitlementDays;
  final double usedDays;
}

class LeavePolicy {
  LeavePolicy({
    required this.allowPastDates,
    required this.weekendsCountAsLeave,
    required this.holidaysCountAsLeave,
    required this.allowPendingCancellation,
    Iterable<DateTime> holidays = const [],
  }) : holidays = holidays.map(_dateOnly).toSet();

  final bool allowPastDates;
  final bool weekendsCountAsLeave;
  final bool holidaysCountAsLeave;
  final bool allowPendingCancellation;
  final Set<DateTime> holidays;

  bool isChargeableDay(DateTime date) {
    if (holidays.contains(_dateOnly(date))) return holidaysCountAsLeave;
    final isWeekend =
        date.weekday == DateTime.saturday || date.weekday == DateTime.sunday;
    return !isWeekend || weekendsCountAsLeave;
  }
}

class LeaveDayBreakdown {
  const LeaveDayBreakdown({required this.date, required this.part});

  final DateTime date;

  /// Null marks a non-working day excluded by the configured leave policy.
  final LeaveDayPart? part;

  double get requestedDays => part?.days ?? 0;
}

class LeaveApprovalRecord {
  const LeaveApprovalRecord({
    required this.approverId,
    required this.approverName,
    required this.decision,
    required this.decidedAt,
    this.comment,
  });

  final String approverId;
  final String approverName;
  final LeaveDecision decision;
  final DateTime decidedAt;
  final String? comment;
}

class LeaveApplication {
  const LeaveApplication({
    required this.id,
    required this.employeeId,
    required this.type,
    required this.fromDate,
    required this.toDate,
    required this.days,
    required this.reason,
    required this.submittedAt,
    required this.status,
    this.employeeName,
    this.dayBreakdown = const [],
    this.approvalComment,
    this.approvalRecords = const [],
    this.startMinuteOfDay,
    this.endMinuteOfDay,
  });

  final String id;
  final String employeeId;
  final LeaveType type;
  final DateTime fromDate;
  final DateTime toDate;
  final double days;
  final String reason;
  final DateTime submittedAt;
  final LeaveStatus status;
  final String? employeeName;
  final List<LeaveDayBreakdown> dayBreakdown;
  final String? approvalComment;
  final List<LeaveApprovalRecord> approvalRecords;
  final int? startMinuteOfDay;
  final int? endMinuteOfDay;
}

class LeaveApplicationDraft {
  const LeaveApplicationDraft({
    required this.employeeId,
    required this.type,
    required this.dayBreakdown,
    required this.reason,
    this.startMinuteOfDay,
    this.endMinuteOfDay,
  });

  final String employeeId;
  final LeaveType type;
  final List<LeaveDayBreakdown> dayBreakdown;
  final String reason;
  final int? startMinuteOfDay;
  final int? endMinuteOfDay;

  DateTime get fromDate => dayBreakdown.first.date;
  DateTime get toDate => dayBreakdown.last.date;
  double get days =>
      dayBreakdown.fold(0, (total, day) => total + day.requestedDays);
}

class TeamLeaveRecord {
  const TeamLeaveRecord({
    required this.employeeId,
    required this.employeeName,
    required this.department,
    required this.type,
    required this.fromDate,
    required this.toDate,
    required this.status,
  });

  final String employeeId;
  final String employeeName;
  final String department;
  final LeaveType type;
  final DateTime fromDate;
  final DateTime toDate;
  final LeaveStatus status;
}

class LeaveManagementOverview {
  const LeaveManagementOverview({
    required this.balances,
    required this.applications,
    this.policy,
    this.teamLeaves = const [],
    this.approvalRequests = const [],
    this.canViewTeamLeaves = false,
    this.canApproveLeaves = false,
  });

  final List<LeaveBalance> balances;
  final List<LeaveApplication> applications;
  final LeavePolicy? policy;
  final List<TeamLeaveRecord> teamLeaves;
  final List<LeaveApplication> approvalRequests;
  final bool canViewTeamLeaves;
  final bool canApproveLeaves;

  LeaveBalance? balanceFor(LeaveType type) {
    for (final balance in balances) {
      if (balance.type == type) return balance;
    }
    return null;
  }
}

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);
