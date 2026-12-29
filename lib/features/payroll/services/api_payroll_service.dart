import '../../../core/network/api_client.dart';
import '../models/payroll_data.dart';
import '../models/salary_advance_data.dart';
import 'payroll_service.dart';

class ApiPayrollService implements PayrollService {
  const ApiPayrollService();

  @override
  Future<List<PayrollEmployee>> getEmployees() async {
    final response = await ApiClient.instance.get('/payroll/employees');
    final data = response['data'] as Map<String, dynamic>;
    return (data['items'] as List<dynamic>)
        .map((item) => PayrollEmployee.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
  }

  @override
  Future<List<SalaryHistoryEntry>> getSalaryHistory(String employeeId) async {
    final response = await ApiClient.instance.get(
      '/payroll/employees/${Uri.encodeComponent(employeeId)}/salary-history',
    );
    final data = response['data'] as Map<String, dynamic>;
    return (data['items'] as List<dynamic>)
        .map(
          (item) => SalaryHistoryEntry.fromJson(item as Map<String, dynamic>),
        )
        .toList(growable: false);
  }

  @override
  Future<void> setSalary({
    required String employeeId,
    required double monthlySalary,
    required DateTime effectiveDate,
    required String reason,
  }) async {
    await ApiClient.instance.post('/payroll/salaries', {
      'employeeId': employeeId,
      'monthlySalary': monthlySalary,
      'effectiveDate': _dateKey(effectiveDate),
      'reason': reason,
    }, authenticated: true);
  }

  @override
  Future<PayrollSummary> getPayroll({
    required int month,
    required int year,
  }) async {
    final response = await ApiClient.instance.get(
      '/payroll?month=$month&year=$year',
    );
    return PayrollSummary.fromJson(response['data'] as Map<String, dynamic>);
  }

  @override
  Future<PayrollSummary> calculatePayroll({
    required int month,
    required int year,
    String? employeeId,
  }) async {
    final response = await ApiClient.instance.post('/payroll/calculate', {
      'month': month,
      'year': year,
      'employeeId': ?employeeId,
    }, authenticated: true);
    return PayrollSummary.fromJson(response['data'] as Map<String, dynamic>);
  }

  @override
  Future<void> approvePayroll(String payrollId) async {
    await ApiClient.instance.post(
      '/payroll/${Uri.encodeComponent(payrollId)}/approve',
      const {},
      authenticated: true,
    );
  }

  @override
  Future<void> adjustPayroll({
    required String payrollId,
    required double amount,
    required String reason,
  }) async {
    await ApiClient.instance.post(
      '/payroll/${Uri.encodeComponent(payrollId)}/adjustments',
      {'amount': amount, 'reason': reason},
      authenticated: true,
    );
  }

  @override
  Future<AnnualPayrollReport> getAnnualReport(int year) async {
    final response = await ApiClient.instance.get('/payroll/annual?year=$year');
    return AnnualPayrollReport.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  @override
  Future<PayrollHolidayCalendar> getHolidayCalendar() async {
    final response = await ApiClient.instance.get('/payroll/holidays');
    return PayrollHolidayCalendar.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  @override
  Future<void> saveHolidayCalendar({
    required List<String> companyHolidays,
    required List<String> gazettedHolidays,
  }) async {
    await ApiClient.instance.post('/payroll/holidays', {
      'companyHolidays': companyHolidays,
      'gazettedHolidays': gazettedHolidays,
    }, authenticated: true);
  }

  @override
  Future<void> authorizeHalfDay({
    required String employeeId,
    required DateTime date,
    required String reason,
  }) async {
    await ApiClient.instance.post('/payroll/attendance/half-day', {
      'employeeId': employeeId,
      'date': _dateKey(date),
      'reason': reason,
    }, authenticated: true);
  }

  @override
  Future<String> uploadSalarySlip({
    required String payrollId,
    required List<int> pdfBytes,
  }) async {
    final response = await ApiClient.instance.postMultipart(
      '/payroll/${Uri.encodeComponent(payrollId)}/slip',
      fields: const {},
      fileField: 'file',
      fileName: 'salary-slip-$payrollId.pdf',
      contentType: 'application/pdf',
      bytes: pdfBytes,
      authenticated: true,
    );
    final data = response['data'] as Map<String, dynamic>;
    return data['salarySlipUrl'] as String;
  }

  @override
  Future<SalaryAdvanceDashboard> getSalaryAdvances() async {
    final response = await ApiClient.instance.get('/payroll/advances');
    return SalaryAdvanceDashboard.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  @override
  Future<SalaryAdvanceRecord> createSalaryAdvance({
    required String employeeId,
    required double totalAmount,
    required double monthlyDeduction,
    required DateTime advanceDate,
    required String firstDeductionMonth,
    required String reason,
  }) async {
    final response = await ApiClient.instance.post('/payroll/advances', {
      'employeeId': employeeId,
      'totalAmount': totalAmount,
      'monthlyDeduction': monthlyDeduction,
      'advanceDate': _dateKey(advanceDate),
      'firstDeductionMonth': firstDeductionMonth,
      'reason': reason,
    }, authenticated: true);
    return SalaryAdvanceRecord.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  @override
  Future<SalaryAdvanceRecord> adjustSalaryAdvance({
    required String advanceId,
    double? monthlyDeduction,
    double? remainingBalance,
    required String reason,
  }) async {
    final response = await ApiClient.instance.patch(
      '/payroll/advances/${Uri.encodeComponent(advanceId)}',
      {
        'monthlyDeduction': ?monthlyDeduction,
        'remainingBalance': ?remainingBalance,
        'reason': reason,
      },
      authenticated: true,
    );
    return SalaryAdvanceRecord.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  @override
  Future<SalaryAdvanceRecord> cancelSalaryAdvance({
    required String advanceId,
    required String reason,
  }) async {
    final response = await ApiClient.instance.post(
      '/payroll/advances/${Uri.encodeComponent(advanceId)}/cancel',
      {'reason': reason},
      authenticated: true,
    );
    return SalaryAdvanceRecord.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  @override
  Future<SalaryAdvanceRecord> repaySalaryAdvance({
    required String advanceId,
    required double amount,
    required String reason,
  }) async {
    final response = await ApiClient.instance.post(
      '/payroll/advances/${Uri.encodeComponent(advanceId)}/repay',
      {'amount': amount, 'reason': reason},
      authenticated: true,
    );
    return SalaryAdvanceRecord.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  @override
  Future<List<SalaryAdvanceRepayment>> getSalaryAdvanceRepayments(
    String advanceId,
  ) async {
    final response = await ApiClient.instance.get(
      '/payroll/advances/${Uri.encodeComponent(advanceId)}',
    );
    final data = response['data'] as Map<String, dynamic>;
    return ((data['repayments'] as List<dynamic>?) ?? const [])
        .map(
          (item) =>
              SalaryAdvanceRepayment.fromJson(item as Map<String, dynamic>),
        )
        .toList(growable: false);
  }
}

String _dateKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
