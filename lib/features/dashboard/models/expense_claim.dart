enum ExpenseClaimStatus { pending, approved, rejected, paid }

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
    this.decisionReason,
    this.advanceApplied = 0,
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
  final String? decisionReason;
  final double advanceApplied;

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
      decisionReason: json['decisionReason'] as String?,
      advanceApplied: (json['advanceApplied'] as num?)?.toDouble() ?? 0,
    );
  }
}
