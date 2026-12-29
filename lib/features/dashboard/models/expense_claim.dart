enum ExpenseClaimStatus { pending, approved, rejected, paid }

class EmployeeAdvanceBalance {
  const EmployeeAdvanceBalance({
    required this.id,
    required this.fullName,
    required this.employeeId,
    required this.role,
    required this.advanceBalance,
  });

  final String id;
  final String fullName;
  final String employeeId;
  final String role;
  final double advanceBalance;

  factory EmployeeAdvanceBalance.fromJson(Map<String, dynamic> json) {
    final id = json['id'] ?? json['_id'];
    final balance = json['advanceBalance'];
    if (id == null || json['fullName'] is! String || balance is! num) {
      throw const FormatException('The advance balance response was invalid.');
    }
    return EmployeeAdvanceBalance(
      id: id.toString(),
      fullName: json['fullName'] as String,
      employeeId: json['employeeId'] as String? ?? '',
      role: json['role'] as String? ?? '',
      advanceBalance: balance.toDouble(),
    );
  }
}

String? _personName(Object? value) {
  if (value is! Map) return null;
  final name = value['fullName'];
  return name is String && name.isNotEmpty ? name : null;
}

String? _personRole(Object? value) {
  if (value is! Map) return null;
  final role = value['role'];
  return role is String && role.isNotEmpty ? role : null;
}

class ExpenseClaim {
  const ExpenseClaim({
    required this.id,
    required this.employeeId,
    required this.employeeName,
    required this.expenseType,
    required this.category,
    required this.amount,
    required this.expenseDate,
    required this.status,
    required this.submittedAt,
    required this.receiptUrl,
    this.description,
    this.otherDetail,
    this.decisionReason,
    this.advanceApplied = 0,
    this.advanceBalanceBefore = 0,
    this.advanceBalanceAfter = 0,
    this.employeeAdvanceBalance,
    this.decidedAt,
    this.paidAt,
    this.employeeRole,
    this.approverName,
    this.approverRole,
    this.paidByName,
    this.paidByRole,
  });

  final String id;
  final String employeeId;
  final String employeeName;
  final String expenseType;
  final String category;
  final double amount;
  final DateTime expenseDate;
  final ExpenseClaimStatus status;
  final DateTime submittedAt;
  final String receiptUrl;
  final String? description;
  final String? otherDetail;
  final String? decisionReason;
  final double advanceApplied;
  final double advanceBalanceBefore;
  final double advanceBalanceAfter;
  final double? employeeAdvanceBalance;
  final DateTime? decidedAt;
  final DateTime? paidAt;
  final String? employeeRole;
  final String? approverName;
  final String? approverRole;
  final String? paidByName;
  final String? paidByRole;

  double get payableAmount =>
      (amount - advanceApplied).clamp(0, amount).toDouble();

  factory ExpenseClaim.fromJson(Map<String, dynamic> json) {
    final employeeValue = json['employee'];
    final employee = employeeValue is Map
        ? Map<String, dynamic>.from(employeeValue)
        : const <String, dynamic>{};
    final amount = json['amount'];
    final expenseDate = DateTime.tryParse('${json['expenseDate']}');
    final submittedAt = DateTime.tryParse('${json['createdAt']}');
    final receiptValue = json['receipt'];
    final receipt = receiptValue is Map
        ? Map<String, dynamic>.from(receiptValue)
        : const <String, dynamic>{};
    if (json['_id'] is! String ||
        amount is! num ||
        expenseDate == null ||
        submittedAt == null ||
        receipt['secureUrl'] is! String) {
      throw const FormatException('The expense response was invalid.');
    }
    return ExpenseClaim(
      id: json['_id'] as String,
      employeeId: employee['_id']?.toString() ?? '',
      employeeName: employee['fullName'] as String? ?? 'Employee',
      expenseType: json['expenseType'] as String? ?? 'OPEX',
      category: json['category'] as String? ?? 'Other',
      amount: amount.toDouble(),
      expenseDate: expenseDate.toLocal(),
      status: switch (json['approvalStatus']) {
        'Approved' => ExpenseClaimStatus.approved,
        'Paid' => ExpenseClaimStatus.paid,
        'Rejected' => ExpenseClaimStatus.rejected,
        _ => ExpenseClaimStatus.pending,
      },
      submittedAt: submittedAt.toLocal(),
      receiptUrl: receipt['secureUrl'] as String,
      description: json['description'] as String?,
      otherDetail: json['otherDetail'] as String?,
      decisionReason: json['decisionReason'] as String?,
      advanceApplied: (json['advanceApplied'] as num?)?.toDouble() ?? 0,
      advanceBalanceBefore:
          (json['advanceBalanceBefore'] as num?)?.toDouble() ?? 0,
      advanceBalanceAfter: (json['advanceBalanceAfter'] as num?)?.toDouble() ?? 0,
      employeeAdvanceBalance: (employee['advanceBalance'] as num?)?.toDouble(),
      decidedAt: DateTime.tryParse('${json['decidedAt']}')?.toLocal(),
      paidAt: DateTime.tryParse('${json['paidAt']}')?.toLocal(),
      employeeRole: employee['role'] as String?,
      approverName: _personName(json['approver']),
      approverRole: _personRole(json['approver']),
      paidByName: _personName(json['paidBy']),
      paidByRole: _personRole(json['paidBy']),
    );
  }
}
