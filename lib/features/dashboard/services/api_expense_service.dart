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
    String? otherDetail,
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
        if (otherDetail != null && otherDetail.trim().isNotEmpty)
          'otherDetail': otherDetail.trim(),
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

  Future<double> fetchMyAdvance() async {
    final response = await ApiClient.instance.get('/expenses/my-advance');
    final data = response['data'];
    if (data is! Map || data['advanceBalance'] is! num) {
      throw const ApiException('The advance balance response was invalid.');
    }
    return (data['advanceBalance'] as num).toDouble();
  }

  Future<List<EmployeeAdvanceBalance>> fetchAdvances() async {
    final response = await ApiClient.instance.get('/expenses/advances');
    final data = response['data'];
    if (data is! List) {
      throw const ApiException('The advance list response was invalid.');
    }
    return data.map((item) {
      if (item is! Map) {
        throw const ApiException('The advance list response was invalid.');
      }
      try {
        return EmployeeAdvanceBalance.fromJson(Map<String, dynamic>.from(item));
      } on FormatException {
        throw const ApiException('The advance list response was invalid.');
      }
    }).toList(growable: false);
  }

  Future<EmployeeAdvanceBalance> setAdvance({
    required String userId,
    required double advanceBalance,
  }) async {
    final response = await ApiClient.instance.patch(
      '/expenses/advances/$userId',
      {'advanceBalance': advanceBalance},
      authenticated: true,
    );
    final data = response['data'];
    if (data is! Map) {
      throw const ApiException('The advance balance response was invalid.');
    }
    try {
      return EmployeeAdvanceBalance.fromJson(Map<String, dynamic>.from(data));
    } on FormatException {
      throw const ApiException('The advance balance response was invalid.');
    }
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
