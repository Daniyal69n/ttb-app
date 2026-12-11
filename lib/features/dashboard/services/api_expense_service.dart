import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../models/expense_claim.dart';

class ApiExpenseService {
  const ApiExpenseService();

  Future<List<ExpenseClaim>> fetchClaims() async {
    final response = await ApiClient.instance.get('/expenses');
    final data = response['data'];
    if (data is! List) {
      throw const ApiException('The expense response was invalid.');
    }
    return data.map((item) {
      if (item is! Map) {
        throw const ApiException('The expense response was invalid.');
      }
      try {
        return ExpenseClaim.fromJson(Map<String, dynamic>.from(item));
      } on FormatException {
        throw const ApiException('The expense response was invalid.');
      }
    }).toList(growable: false);
  }

  Future<ExpenseClaim> submit({
    required double amount,
    required String expenseType,
    required String category,
    required String expenseDate,
    required String receiptName,
    required String receiptContentType,
    required Uint8List receiptBytes,
    String? description,
    double advanceAmount = 0,
  }) async {
    final response = await ApiClient.instance.postMultipart(
      '/expenses',
      fields: {
        'amount': amount.toStringAsFixed(2),
        'expenseType': expenseType,
        'category': category,
        'expenseDate': expenseDate,
        if (advanceAmount > 0) 'advanceAmount': advanceAmount.toStringAsFixed(2),
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
      },
      fileField: 'receipt',
      fileName: receiptName,
      contentType: receiptContentType,
      bytes: receiptBytes,
      authenticated: true,
    );
    return _claim(response);
  }

  Future<ExpenseClaim> decide({
    required String claimId,
    required bool approve,
    String? reason,
  }) async {
    final response = await ApiClient.instance.post(
      '/expenses/$claimId/decision',
      {
        'decision': approve ? 'Approved' : 'Rejected',
        'reason': ?reason,
      },
      authenticated: true,
    );
    return _claim(response);
  }

  Future<ExpenseClaim> markPaid({required String claimId}) async {
    final response = await ApiClient.instance.post(
      '/expenses/$claimId/payment',
      const {},
      authenticated: true,
    );
    return _claim(response);
  }

  ExpenseClaim _claim(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! Map) {
      throw const ApiException('The expense response was invalid.');
    }
    try {
      return ExpenseClaim.fromJson(Map<String, dynamic>.from(data));
    } on FormatException {
      throw const ApiException('The expense response was invalid.');
    }
  }
}
