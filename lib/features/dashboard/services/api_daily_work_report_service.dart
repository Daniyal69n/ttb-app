import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../models/daily_work_report.dart';

class ApiDailyWorkReportService {
  const ApiDailyWorkReportService();

  Future<List<DailyWorkReport>> fetchReports({String? status}) async {
    final suffix = status == null
        ? ''
        : '?status=${Uri.encodeQueryComponent(status)}';
    final response = await ApiClient.instance.get('/daily-reports$suffix');
    final data = response['data'];
    if (data is! List) {
      throw const ApiException('The daily report response was invalid.');
    }
    return data
        .map((item) {
          if (item is! Map) {
            throw const ApiException('The daily report response was invalid.');
          }
          try {
            return DailyWorkReport.fromJson(Map<String, dynamic>.from(item));
          } on FormatException {
            throw const ApiException('The daily report response was invalid.');
          }
        })
        .toList(growable: false);
  }

  Future<List<DailyReportExpense>> fetchExpenses() async {
    final response = await ApiClient.instance.get('/expenses');
    final data = response['data'];
    if (data is! List) {
      throw const ApiException('The expense response was invalid.');
    }
    return data
        .whereType<Map>()
        .map((item) {
          final json = Map<String, dynamic>.from(item);
          final id = json['_id'];
          final date = DateTime.tryParse('${json['expenseDate']}');
          final amount = json['amount'];
          if (id is! String || date == null || amount is! num) {
            throw const ApiException('The expense response was invalid.');
          }
          return DailyReportExpense(
            id: id,
            date: DateTime(date.year, date.month, date.day),
            label:
                '${json['category'] as String? ?? 'Expense'} · ${amount.toStringAsFixed(2)}',
          );
        })
        .toList(growable: false);
  }

  Future<DailyWorkReport> create(Map<String, dynamic> fields) async {
    final response = await ApiClient.instance.post(
      '/daily-reports',
      fields,
      authenticated: true,
    );
    return _report(response);
  }

  Future<DailyWorkReport> edit(
    String reportId,
    Map<String, dynamic> fields,
  ) async {
    final response = await ApiClient.instance.patch(
      '/daily-reports/$reportId',
      fields,
      authenticated: true,
    );
    return _report(response);
  }

  Future<void> withdraw(String reportId) async {
    await ApiClient.instance.post(
      '/daily-reports/$reportId/withdraw',
      const {},
      authenticated: true,
    );
  }

  Future<void> resubmit(String reportId) async {
    await ApiClient.instance.post(
      '/daily-reports/$reportId/resubmit',
      const {},
      authenticated: true,
    );
  }

  Future<void> decide({
    required String reportId,
    required bool approve,
    String? remarks,
    String? overrideReason,
  }) async {
    await ApiClient.instance.post('/daily-reports/$reportId/decision', {
      'decision': approve ? 'Approved' : 'Rejected',
      if (remarks != null && remarks.trim().isNotEmpty) 'remarks': remarks,
      if (overrideReason != null) ...{
        'override': true,
        'reason': overrideReason,
      },
    }, authenticated: true);
  }

  Future<void> requestCorrection({
    required String reportId,
    required String reason,
    required String requestedChanges,
  }) async {
    await ApiClient.instance.post(
      '/daily-reports/$reportId/correction-requests',
      {'reason': reason, 'requestedChanges': requestedChanges},
      authenticated: true,
    );
  }

  Future<void> decideCorrection({
    required String reportId,
    required String requestId,
    required bool approve,
    String? remarks,
    String? overrideReason,
  }) async {
    await ApiClient.instance.post(
      '/daily-reports/$reportId/correction-requests/$requestId/decision',
      {
        'decision': approve ? 'Approved' : 'Rejected',
        if (remarks != null && remarks.trim().isNotEmpty) 'remarks': remarks,
        if (overrideReason != null) ...{
          'override': true,
          'reason': overrideReason,
        },
      },
      authenticated: true,
    );
  }

  Future<void> uploadAttachment({
    required String reportId,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
  }) async {
    await ApiClient.instance.postMultipart(
      '/daily-reports/$reportId/attachments',
      fields: const {},
      fileField: 'attachments',
      fileName: fileName,
      contentType: contentType,
      bytes: bytes,
      authenticated: true,
    );
  }

  DailyWorkReport _report(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! Map) {
      throw const ApiException('The daily report response was invalid.');
    }
    try {
      return DailyWorkReport.fromJson(Map<String, dynamic>.from(data));
    } on FormatException {
      throw const ApiException('The daily report response was invalid.');
    }
  }
}

class DailyReportExpense {
  const DailyReportExpense({
    required this.id,
    required this.date,
    required this.label,
  });

  final String id;
  final DateTime date;
  final String label;
}
