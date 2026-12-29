import '../models/payroll_data.dart';
import '../models/salary_advance_data.dart';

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

  Future<SalaryAdvanceDashboard> getSalaryAdvances();

  Future<SalaryAdvanceRecord> createSalaryAdvance({
    required String employeeId,
    required double totalAmount,
    required double monthlyDeduction,
    required DateTime advanceDate,
    required String firstDeductionMonth,
    required String reason,
  });

  Future<SalaryAdvanceRecord> adjustSalaryAdvance({
    required String advanceId,
    double? monthlyDeduction,
    double? remainingBalance,
    required String reason,
  });

  Future<SalaryAdvanceRecord> cancelSalaryAdvance({
    required String advanceId,
    required String reason,
  });

  Future<SalaryAdvanceRecord> repaySalaryAdvance({
    required String advanceId,
    required double amount,
    required String reason,
  });

  Future<List<SalaryAdvanceRepayment>> getSalaryAdvanceRepayments(
    String advanceId,
  );
}
