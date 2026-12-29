class SalaryAdvanceRecord {
  const SalaryAdvanceRecord({
    required this.id,
    required this.employeeId,
    required this.employeeCode,
    required this.employeeName,
    required this.monthlySalary,
    required this.totalAmount,
    required this.monthlyDeduction,
    required this.remainingBalance,
    required this.recoveredAmount,
    required this.advanceDate,
    required this.firstDeductionMonth,
    required this.reason,
    required this.status,
    this.cancelReason,
  });

  final String id;
  final String employeeId;
  final String employeeCode;
  final String employeeName;
  final double monthlySalary;
  final double totalAmount;
  final double monthlyDeduction;
  final double remainingBalance;
  final double recoveredAmount;
  final String advanceDate;
  final String firstDeductionMonth;
  final String reason;
  final String status;
  final String? cancelReason;

  factory SalaryAdvanceRecord.fromJson(Map<String, dynamic> json) =>
      SalaryAdvanceRecord(
        id: json['id'] as String,
        employeeId: json['employeeId'] as String? ?? '',
        employeeCode: json['employeeCode'] as String? ?? '',
        employeeName: json['employeeName'] as String? ?? 'Unknown employee',
        monthlySalary: (json['monthlySalary'] as num?)?.toDouble() ?? 0,
        totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0,
        monthlyDeduction: (json['monthlyDeduction'] as num?)?.toDouble() ?? 0,
        remainingBalance: (json['remainingBalance'] as num?)?.toDouble() ?? 0,
        recoveredAmount: (json['recoveredAmount'] as num?)?.toDouble() ?? 0,
        advanceDate: json['advanceDate'] as String? ?? '',
        firstDeductionMonth: json['firstDeductionMonth'] as String? ?? '',
        reason: json['reason'] as String? ?? '',
        status: json['status'] as String? ?? 'Active',
        cancelReason: json['cancelReason'] as String?,
      );
}

class SalaryAdvanceRepayment {
  const SalaryAdvanceRepayment({
    required this.id,
    required this.advanceId,
    required this.employeeCode,
    required this.payrollMonth,
    required this.deductedAmount,
    required this.previousBalance,
    required this.remainingBalance,
    required this.payrollReference,
    required this.kind,
    required this.transactionDate,
    this.reason = '',
  });

  final String id;
  final String advanceId;
  final String employeeCode;
  final String payrollMonth;
  final double deductedAmount;
  final double previousBalance;
  final double remainingBalance;
  final String payrollReference;
  final String kind;
  final String transactionDate;
  final String reason;

  factory SalaryAdvanceRepayment.fromJson(Map<String, dynamic> json) =>
      SalaryAdvanceRepayment(
        id: json['id'] as String,
        advanceId: json['advanceId'] as String? ?? '',
        employeeCode: json['employeeCode'] as String? ?? '',
        payrollMonth: json['payrollMonth'] as String? ?? '',
        deductedAmount: (json['deductedAmount'] as num?)?.toDouble() ?? 0,
        previousBalance: (json['previousBalance'] as num?)?.toDouble() ?? 0,
        remainingBalance: (json['remainingBalance'] as num?)?.toDouble() ?? 0,
        payrollReference: json['payrollReference'] as String? ?? '',
        kind: json['kind'] as String? ?? 'Payroll',
        transactionDate: json['transactionDate'] as String? ?? '',
        reason: json['reason'] as String? ?? '',
      );
}

class SalaryAdvanceDashboard {
  const SalaryAdvanceDashboard({
    required this.totalAdvanceGiven,
    required this.totalAdvanceRecovered,
    required this.totalOutstanding,
    required this.activeAdvances,
    required this.completedAdvances,
    required this.items,
    required this.repayments,
  });

  final double totalAdvanceGiven;
  final double totalAdvanceRecovered;
  final double totalOutstanding;
  final int activeAdvances;
  final int completedAdvances;
  final List<SalaryAdvanceRecord> items;
  final List<SalaryAdvanceRepayment> repayments;

  SalaryAdvanceDashboard forEmployee(String? employeeId) {
    if (employeeId == null) return this;
    final filtered = items
        .where((item) => item.employeeId == employeeId)
        .toList(growable: false);
    final active = filtered.where((item) => item.status == 'Active');
    return SalaryAdvanceDashboard(
      totalAdvanceGiven: filtered.fold<double>(
        0,
        (sum, item) => sum + item.totalAmount,
      ),
      totalAdvanceRecovered: filtered.fold<double>(
        0,
        (sum, item) => sum + item.recoveredAmount,
      ),
      totalOutstanding: active.fold<double>(
        0,
        (sum, item) => sum + item.remainingBalance,
      ),
      activeAdvances: active.length,
      completedAdvances: filtered
          .where((item) => item.status == 'Completed')
          .length,
      items: filtered,
      repayments: repayments
          .where(
            (item) => filtered.any((advance) => advance.id == item.advanceId),
          )
          .toList(growable: false),
    );
  }

  factory SalaryAdvanceDashboard.fromJson(Map<String, dynamic> json) =>
      SalaryAdvanceDashboard(
        totalAdvanceGiven: (json['totalAdvanceGiven'] as num?)?.toDouble() ?? 0,
        totalAdvanceRecovered:
            (json['totalAdvanceRecovered'] as num?)?.toDouble() ?? 0,
        totalOutstanding: (json['totalOutstanding'] as num?)?.toDouble() ?? 0,
        activeAdvances: (json['activeAdvances'] as num?)?.toInt() ?? 0,
        completedAdvances: (json['completedAdvances'] as num?)?.toInt() ?? 0,
        items: ((json['items'] as List<dynamic>?) ?? const [])
            .map(
              (item) =>
                  SalaryAdvanceRecord.fromJson(item as Map<String, dynamic>),
            )
            .toList(growable: false),
        repayments: ((json['repayments'] as List<dynamic>?) ?? const [])
            .map(
              (item) => SalaryAdvanceRepayment.fromJson(
                item as Map<String, dynamic>,
              ),
            )
            .toList(growable: false),
      );
}
