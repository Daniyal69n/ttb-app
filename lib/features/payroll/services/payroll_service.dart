import '../models/payroll_data.dart';

abstract interface class PayrollService {
  Future<List<PayrollEmployee>> getEmployees();

  Future<List<SalaryHistoryEntry>> getSalaryHistory(String employeeId);

  Future<void> setSalary({
    required String employeeId,
    required double monthlySalary,
    required DateTime effectiveDate,
    required String reason,
  });

  Future<PayrollSummary> getPayroll({required int month, required int year});

  Future<PayrollSummary> calculatePayroll({
    required int month,
    required int year,
    String? employeeId,
  });

  Future<void> approvePayroll(String payrollId);

  Future<void> adjustPayroll({
    required String payrollId,
    required double amount,
    required String reason,
  });

  Future<AnnualPayrollReport> getAnnualReport(int year);

  Future<PayrollHolidayCalendar> getHolidayCalendar();

  Future<void> saveHolidayCalendar({
    required List<String> companyHolidays,
    required List<String> gazettedHolidays,
  });

  Future<void> authorizeHalfDay({
    required String employeeId,
    required DateTime date,
    required String reason,
  });

  Future<String> uploadSalarySlip({
    required String payrollId,
    required List<int> pdfBytes,
  });
}
