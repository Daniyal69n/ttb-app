import 'employee_location.dart';

enum AttendanceDayStatus {
  notCheckedIn,
  checkedIn,
  checkedOut,
  present,
  leave,
  halfDay,
  lwp,
}

enum CompanyAttendanceCode {
  ws('WS', 'Work Shift'),
  lwp('LWP', 'Leave Without Pay'),
  cl('CL', 'Casual Leave'),
  sl('SL', 'Sick Leave'),
  h('H', 'Holiday'),
  sb('SB', 'Standby'),
  stl('STL', 'Short Time Leave'),
  eol('EOL', 'Extraordinary Leave');

  const CompanyAttendanceCode(this.code, this.label);

  final String code;
  final String label;
}

enum AttendanceHalfDayPeriod { firstHalf, secondHalf }

enum AttendanceRecordSource { automatic, administrator }

class AttendanceCalendarPolicy {
  const AttendanceCalendarPolicy({
    this.holidayWeekdays = const {DateTime.sunday},
    this.workingWeekdays = const {
      DateTime.monday,
      DateTime.tuesday,
      DateTime.wednesday,
      DateTime.thursday,
      DateTime.friday,
      DateTime.saturday,
    },
  });

  final Set<int> holidayWeekdays;
  final Set<int> workingWeekdays;

  bool isHoliday(DateTime date) => holidayWeekdays.contains(date.weekday);

  bool isWorkingDay(DateTime date) => workingWeekdays.contains(date.weekday);
}

extension AttendanceDayStatusLabel on AttendanceDayStatus {
  String get label => switch (this) {
    AttendanceDayStatus.notCheckedIn => 'Not Checked In',
    AttendanceDayStatus.checkedIn => 'Checked In',
    AttendanceDayStatus.checkedOut => 'Checked Out',
    AttendanceDayStatus.present => 'Present',
    AttendanceDayStatus.leave => 'On Leave',
    AttendanceDayStatus.halfDay => 'Half Day',
    AttendanceDayStatus.lwp => 'Leave Without Pay',
  };
}

class EmployeeDashboardData {
  const EmployeeDashboardData({
    this.todayAttendanceStatus,
    this.attendance,
    this.expenses,
    this.dailyReports,
  });

  final AttendanceDayStatus? todayAttendanceStatus;
  final AnnualAttendanceSummary? attendance;
  final ExpenseSummary? expenses;
  final DailyReportSummary? dailyReports;
}

class AnnualAttendanceSummary {
  const AnnualAttendanceSummary({
    required this.year,
    required this.workingDays,
    required this.presentDays,
    required this.leaveDays,
    required this.halfDays,
    required this.lwpDays,
    required this.months,
  });

  final int year;
  final int workingDays;
  final int presentDays;
  final int leaveDays;
  final int halfDays;
  final int lwpDays;
  final List<MonthlyAttendanceSummary> months;

  double? percentageFor(int days) =>
      workingDays > 0 ? days * 100 / workingDays : null;
}

class MonthlyAttendanceSummary {
  const MonthlyAttendanceSummary({
    required this.month,
    required this.workingDays,
    required this.presentDays,
    required this.leaveDays,
    required this.halfDays,
    required this.lwpDays,
    this.records = const [],
  });

  final int month;
  final int workingDays;
  final int presentDays;
  final int leaveDays;
  final int halfDays;
  final int lwpDays;
  final List<AttendanceHistoryRecord> records;

  double? get presentPercentage =>
      workingDays > 0 ? presentDays * 100 / workingDays : null;
}

class AttendanceHistoryRecord {
  const AttendanceHistoryRecord({
    required this.date,
    required this.status,
    this.employeeId,
    this.companyCode,
    this.companyCodes = const [],
    this.halfDayPeriod,
    this.approvedLeaveReference,
    this.leaveTypeLabel,
    this.remarks,
    this.recordSource,
    this.checkInAt,
    this.checkOutAt,
    this.checkInLocation,
    this.checkOutLocation,
    this.checkInLocationName,
    this.checkOutLocationName,
    this.shortTimeStartMinuteOfDay,
    this.shortTimeEndMinuteOfDay,
  });

  final DateTime date;
  final AttendanceDayStatus status;
  final String? employeeId;
  final CompanyAttendanceCode? companyCode;
  final List<CompanyAttendanceCode> companyCodes;
  final AttendanceHalfDayPeriod? halfDayPeriod;
  final String? approvedLeaveReference;
  final String? leaveTypeLabel;
  final String? remarks;
  final AttendanceRecordSource? recordSource;
  final DateTime? checkInAt;
  final DateTime? checkOutAt;
  final EmployeeLocation? checkInLocation;
  final EmployeeLocation? checkOutLocation;
  final String? checkInLocationName;
  final String? checkOutLocationName;
  final int? shortTimeStartMinuteOfDay;
  final int? shortTimeEndMinuteOfDay;
}

class ExpenseSummary {
  const ExpenseSummary({
    required this.monthToDateAmount,
    required this.yearToDateAmount,
    required this.claimsSubmitted,
    required this.approvedClaims,
    required this.pendingClaims,
    required this.rejectedClaims,
    required this.months,
    this.categories = const [],
    this.recentClaims = const [],
    this.advanceInHand = 0,
  });

  final double monthToDateAmount;
  final double yearToDateAmount;
  final int claimsSubmitted;
  final int approvedClaims;
  final int pendingClaims;
  final int rejectedClaims;
  final List<MonthlyExpenseSummary> months;
  final List<ExpenseCategorySummary> categories;
  final List<ExpenseClaimSummary> recentClaims;
  final double advanceInHand;
}

class ExpenseCategorySummary {
  const ExpenseCategorySummary({required this.category, required this.amount});

  final String category;
  final double amount;
}

enum ExpenseClaimStatus { approved, pending, rejected }

extension ExpenseClaimStatusLabel on ExpenseClaimStatus {
  String get label => switch (this) {
    ExpenseClaimStatus.approved => 'Approved',
    ExpenseClaimStatus.pending => 'Pending',
    ExpenseClaimStatus.rejected => 'Rejected',
  };
}

class ExpenseClaimSummary {
  const ExpenseClaimSummary({
    required this.title,
    required this.amount,
    required this.submittedAt,
    required this.status,
    this.category,
    this.advanceApplied = 0,
  });

  final String title;
  final double amount;
  final DateTime submittedAt;
  final ExpenseClaimStatus status;
  final String? category;
  final double advanceApplied;

  double get payableAmount =>
      (amount - advanceApplied).clamp(0, amount).toDouble();
}

class MonthlyExpenseSummary {
  const MonthlyExpenseSummary({required this.month, required this.amount});

  final int month;
  final double amount;
}

class DailyReportSummary {
  const DailyReportSummary({
    required this.reportsThisMonth,
    required this.reportsThisYear,
    required this.months,
    required this.recentReports,
    this.pendingReports,
    this.submittedReports,
    this.reviewedReports,
    this.weeklyActivity = const [],
  });

  final int reportsThisMonth;
  final int reportsThisYear;
  final int? pendingReports;
  final int? submittedReports;
  final int? reviewedReports;
  final List<MonthlyDailyReportSummary> months;
  final List<DailyReportItem> recentReports;
  final List<DailyReportDayActivity> weeklyActivity;
}

class MonthlyDailyReportSummary {
  const MonthlyDailyReportSummary({
    required this.month,
    required this.reportCount,
  });

  final int month;
  final int reportCount;
}

class DailyReportDayActivity {
  const DailyReportDayActivity({required this.date, required this.reportCount});

  final DateTime date;
  final int reportCount;
}

class DailyReportItem {
  const DailyReportItem({
    required this.title,
    required this.submittedAt,
    this.status,
  });

  final String title;
  final DateTime submittedAt;
  final String? status;
}
