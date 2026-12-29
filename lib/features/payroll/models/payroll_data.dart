class PayrollEmployee {
  const PayrollEmployee({
    required this.id,
    required this.name,
    required this.role,
    this.employeeId,
    this.monthlySalary,
    this.salaryEffectiveDate,
  });

  final String id;
  final String name;
  final String role;
  final String? employeeId;
  final double? monthlySalary;
  final DateTime? salaryEffectiveDate;

  factory PayrollEmployee.fromJson(Map<String, dynamic> json) =>
      PayrollEmployee(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Unknown employee',
        role: json['role'] as String? ?? '',
        employeeId: json['employeeId'] as String?,
        monthlySalary: (json['monthlySalary'] as num?)?.toDouble(),
        salaryEffectiveDate: _date(json['salaryEffectiveDate']),
      );
}

class SalaryHistoryEntry {
  const SalaryHistoryEntry({
    required this.id,
    required this.monthlySalary,
    required this.effectiveDate,
    required this.reason,
    required this.createdAt,
  });

  final String id;
  final double monthlySalary;
  final DateTime effectiveDate;
  final String reason;
  final DateTime createdAt;

  factory SalaryHistoryEntry.fromJson(Map<String, dynamic> json) =>
      SalaryHistoryEntry(
        id: json['id'] as String,
        monthlySalary: (json['monthlySalary'] as num).toDouble(),
        effectiveDate: DateTime.parse(json['effectiveDate'] as String),
        reason: json['reason'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
      );
}

class PayrollRecord {
  const PayrollRecord({
    required this.id,
    this.userId,
    required this.employeeId,
    required this.employeeName,
    this.department = '',
    this.jobTitle = '',
    required this.monthlySalary,
    required this.perDaySalary,
    required this.lwpDays,
    required this.halfDays,
    required this.lwpEquivalentDays,
    required this.deduction,
    required this.adjustmentTotal,
    this.salaryAdvanceRecovery = 0,
    required this.netPayable,
    required this.status,
    this.approvedAt,
    this.salarySlipUrl,
  });

  final String id;
  final String? userId;
  final String employeeId;
  final String employeeName;
  final String department;
  final String jobTitle;
  final double monthlySalary;
  final double perDaySalary;
  final double lwpDays;
  final int halfDays;
  final double lwpEquivalentDays;
  final double deduction;
  final double adjustmentTotal;
  final double salaryAdvanceRecovery;
  final double netPayable;
  final String status;
  final DateTime? approvedAt;
  final String? salarySlipUrl;

  factory PayrollRecord.fromJson(Map<String, dynamic> json) => PayrollRecord(
    id: json['id'] as String,
    userId: json['userId'] as String?,
    employeeId: json['employeeId'] as String,
    employeeName: json['employeeName'] as String? ?? 'Unknown employee',
    department: json['department'] as String? ?? '',
    jobTitle: json['jobTitle'] as String? ?? '',
    monthlySalary: (json['monthlySalary'] as num).toDouble(),
    perDaySalary: (json['perDaySalary'] as num).toDouble(),
    lwpDays: (json['lwpDays'] as num).toDouble(),
    halfDays: (json['halfDays'] as num).toInt(),
    lwpEquivalentDays: (json['lwpEquivalentDays'] as num).toDouble(),
    deduction: (json['deduction'] as num).toDouble(),
    adjustmentTotal: (json['adjustmentTotal'] as num?)?.toDouble() ?? 0,
    salaryAdvanceRecovery:
        (json['salaryAdvanceRecovery'] as num?)?.toDouble() ?? 0,
    netPayable: (json['netPayable'] as num).toDouble(),
    status: json['status'] as String,
    approvedAt: _date(json['approvedAt']),
    salarySlipUrl: json['salarySlipUrl'] as String?,
  );
}

class PayrollSummary {
  const PayrollSummary({
    required this.totalEmployees,
    required this.employeesWithSalary,
    required this.monthlySalary,
    required this.lwpDays,
    required this.halfDays,
    required this.lwpDeduction,
    this.salaryAdvanceRecovery = 0,
    required this.totalPayable,
    required this.pendingApprovals,
    required this.items,
  });

  final int totalEmployees;
  final int employeesWithSalary;
  final double monthlySalary;
  final double lwpDays;
  final int halfDays;
  final double lwpDeduction;
  final double salaryAdvanceRecovery;
  final double totalPayable;
  final int pendingApprovals;
  final List<PayrollRecord> items;

  factory PayrollSummary.fromJson(Map<String, dynamic> json) => PayrollSummary(
    totalEmployees: (json['totalEmployees'] as num?)?.toInt() ?? 0,
    employeesWithSalary: (json['employeesWithSalary'] as num?)?.toInt() ?? 0,
    monthlySalary: (json['monthlySalary'] as num?)?.toDouble() ?? 0,
    lwpDays: (json['lwpDays'] as num?)?.toDouble() ?? 0,
    halfDays: (json['halfDays'] as num?)?.toInt() ?? 0,
    lwpDeduction: (json['lwpDeduction'] as num?)?.toDouble() ?? 0,
    salaryAdvanceRecovery:
        (json['salaryAdvanceRecovery'] as num?)?.toDouble() ?? 0,
    totalPayable: (json['totalPayable'] as num?)?.toDouble() ?? 0,
    pendingApprovals: (json['pendingApprovals'] as num?)?.toInt() ?? 0,
    items: ((json['items'] as List<dynamic>?) ?? const [])
        .map((item) => PayrollRecord.fromJson(item as Map<String, dynamic>))
        .toList(growable: false),
  );
}

class PayrollHolidayCalendar {
  const PayrollHolidayCalendar({
    required this.companyHolidays,
    required this.gazettedHolidays,
  });

  final List<String> companyHolidays;
  final List<String> gazettedHolidays;

  factory PayrollHolidayCalendar.fromJson(
    Map<String, dynamic> json,
  ) => PayrollHolidayCalendar(
    companyHolidays: ((json['companyHolidays'] as List<dynamic>?) ?? const [])
        .cast<String>(),
    gazettedHolidays: ((json['gazettedHolidays'] as List<dynamic>?) ?? const [])
        .cast<String>(),
  );
}

class AnnualPayrollReport {
  const AnnualPayrollReport({
    required this.year,
    required this.totalCalendarDays,
    required this.scheduledWorkingDays,
    required this.presentDays,
    required this.lwpDays,
    required this.casualLeaveDays,
    required this.sickLeaveDays,
    required this.halfDays,
    required this.halfDayLwpEquivalents,
    required this.sundays,
    required this.gazettedHolidays,
    required this.companyHolidays,
    required this.attendancePercentage,
    required this.totalDeductions,
    required this.totalPayroll,
    required this.employeeRows,
  });

  final int year;
  final int totalCalendarDays;
  final int scheduledWorkingDays;
  final double presentDays;
  final double lwpDays;
  final double casualLeaveDays;
  final double sickLeaveDays;
  final int halfDays;
  final double halfDayLwpEquivalents;
  final int sundays;
  final int gazettedHolidays;
  final int companyHolidays;
  final double attendancePercentage;
  final double totalDeductions;
  final double totalPayroll;
  final List<Map<String, dynamic>> employeeRows;

  factory AnnualPayrollReport.fromJson(Map<String, dynamic> json) =>
      AnnualPayrollReport(
        year: (json['year'] as num).toInt(),
        totalCalendarDays: (json['totalCalendarDays'] as num).toInt(),
        scheduledWorkingDays: (json['scheduledWorkingDays'] as num).toInt(),
        presentDays: (json['presentDays'] as num).toDouble(),
        lwpDays: (json['lwpDays'] as num).toDouble(),
        casualLeaveDays: (json['casualLeaveDays'] as num).toDouble(),
        sickLeaveDays: (json['sickLeaveDays'] as num).toDouble(),
        halfDays: (json['halfDays'] as num).toInt(),
        halfDayLwpEquivalents: (json['halfDayLwpEquivalents'] as num)
            .toDouble(),
        sundays: (json['sundays'] as num).toInt(),
        gazettedHolidays: (json['gazettedHolidays'] as num).toInt(),
        companyHolidays: (json['companyHolidays'] as num).toInt(),
        attendancePercentage: (json['attendancePercentage'] as num).toDouble(),
        totalDeductions: (json['totalDeductions'] as num).toDouble(),
        totalPayroll: (json['totalPayroll'] as num).toDouble(),
        employeeRows: ((json['employeeRows'] as List<dynamic>?) ?? const [])
            .cast<Map<String, dynamic>>(),
      );
}

DateTime? _date(Object? value) =>
    value is String && value.isNotEmpty ? DateTime.tryParse(value) : null;
