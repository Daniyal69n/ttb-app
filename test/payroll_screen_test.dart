import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/payroll/models/payroll_data.dart';
import 'package:opsdesk/features/payroll/models/salary_advance_data.dart';
import 'package:opsdesk/features/payroll/screens/ceo_payroll_screen.dart';
import 'package:opsdesk/features/payroll/services/payroll_service.dart';

class _FakePayrollService implements PayrollService {
  String? calculatedEmployeeId;
  String? authorizedEmployeeId;
  String? halfDayReason;
  List<String>? savedCompanyHolidays;
  List<String>? savedGazettedHolidays;

  @override
  Future<List<PayrollEmployee>> getEmployees() async => const [
    PayrollEmployee(
      id: 'employee-mongo-id',
      employeeId: 'EMP-01',
      name: 'Ayesha Khan',
      role: 'Employee',
      monthlySalary: 30000,
      salaryEffectiveDate: null,
    ),
  ];

  @override
  Future<List<SalaryHistoryEntry>> getSalaryHistory(String employeeId) async =>
      const [];

  @override
  Future<void> setSalary({
    required String employeeId,
    required double monthlySalary,
    required DateTime effectiveDate,
    required String reason,
  }) async {}

  @override
  Future<PayrollSummary> getPayroll({
    required int month,
    required int year,
  }) async => _summary();

  @override
  Future<PayrollSummary> calculatePayroll({
    required int month,
    required int year,
    String? employeeId,
  }) async {
    calculatedEmployeeId = employeeId;
    return _summary();
  }

  @override
  Future<void> approvePayroll(String payrollId) async {}

  @override
  Future<void> adjustPayroll({
    required String payrollId,
    required double amount,
    required String reason,
  }) async {}

  @override
  Future<AnnualPayrollReport> getAnnualReport(int year) async =>
      AnnualPayrollReport(
        year: year,
        totalCalendarDays: 365,
        scheduledWorkingDays: 313,
        presentDays: 200,
        lwpDays: 5,
        casualLeaveDays: 2,
        sickLeaveDays: 1,
        halfDays: 3,
        halfDayLwpEquivalents: 1,
        sundays: 52,
        gazettedHolidays: 10,
        companyHolidays: 5,
        attendancePercentage: 63.9,
        totalDeductions: 6000,
        totalPayroll: 294000,
        employeeRows: const [],
      );

  @override
  Future<PayrollHolidayCalendar> getHolidayCalendar() async =>
      const PayrollHolidayCalendar(companyHolidays: [], gazettedHolidays: []);

  @override
  Future<void> saveHolidayCalendar({
    required List<String> companyHolidays,
    required List<String> gazettedHolidays,
  }) async {
    savedCompanyHolidays = companyHolidays;
    savedGazettedHolidays = gazettedHolidays;
  }

  @override
  Future<void> authorizeHalfDay({
    required String employeeId,
    required DateTime date,
    required String reason,
  }) async {
    authorizedEmployeeId = employeeId;
    halfDayReason = reason;
  }

  @override
  Future<String> uploadSalarySlip({
    required String payrollId,
    required List<int> pdfBytes,
  }) async => 'https://cloudinary.example.test/salary-slip.pdf';

  @override
  Future<SalaryAdvanceDashboard> getSalaryAdvances() async =>
      const SalaryAdvanceDashboard(
        totalAdvanceGiven: 0,
        totalAdvanceRecovered: 0,
        totalOutstanding: 0,
        activeAdvances: 0,
        completedAdvances: 0,
        items: [],
        repayments: [],
      );

  @override
  Future<SalaryAdvanceRecord> createSalaryAdvance({
    required String employeeId,
    required double totalAmount,
    required double monthlyDeduction,
    required DateTime advanceDate,
    required String firstDeductionMonth,
    required String reason,
  }) => throw UnimplementedError();

  @override
  Future<SalaryAdvanceRecord> adjustSalaryAdvance({
    required String advanceId,
    double? monthlyDeduction,
    double? remainingBalance,
    required String reason,
  }) => throw UnimplementedError();

  @override
  Future<SalaryAdvanceRecord> cancelSalaryAdvance({
    required String advanceId,
    required String reason,
  }) => throw UnimplementedError();

  @override
  Future<SalaryAdvanceRecord> repaySalaryAdvance({
    required String advanceId,
    required double amount,
    required String reason,
  }) => throw UnimplementedError();

  @override
  Future<List<SalaryAdvanceRepayment>> getSalaryAdvanceRepayments(
    String advanceId,
  ) async => const [];
}

PayrollSummary _summary() => const PayrollSummary(
  totalEmployees: 1,
  employeesWithSalary: 1,
  monthlySalary: 30000,
  lwpDays: 5,
  halfDays: 3,
  lwpDeduction: 6000,
  totalPayable: 24000,
  pendingApprovals: 1,
  items: [
    PayrollRecord(
      id: 'payroll-id',
      employeeId: 'EMP-01',
      employeeName: 'Ayesha Khan',
      monthlySalary: 30000,
      perDaySalary: 1000,
      lwpDays: 5,
      halfDays: 3,
      lwpEquivalentDays: 6,
      deduction: 6000,
      adjustmentTotal: 0,
      netPayable: 24000,
      status: 'Pending',
    ),
  ],
);

AuthSession _session(UserRole role) => AuthSession(
  user: AuthUser(id: 'user-id', email: 'user@example.test', role: role),
);

void main() {
  testWidgets('CEO payroll screen displays live payroll API data', (
    tester,
  ) async {
    final service = _FakePayrollService();
    await tester.pumpWidget(
      MaterialApp(
        home: CeoPayrollScreen(
          session: _session(UserRole.ceoSuperAdmin),
          service: service,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Calculate payroll for all'), findsOneWidget);
    expect(find.text('PKR 24000.00'), findsOneWidget);
    await tester.tap(find.text('Salary setup'));
    await tester.pumpAndSettle();

    expect(find.text('Ayesha Khan'), findsOneWidget);
    expect(find.textContaining('PKR 30000.00'), findsOneWidget);
  });

  testWidgets('salary data is hidden from non-CEO roles', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CeoPayrollScreen(
          session: _session(UserRole.gmAdministrator),
          service: _FakePayrollService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Director access is required.'), findsOneWidget);
    expect(find.text('PKR 30000.00'), findsNothing);
  });

  testWidgets('annual report tab does not show half-day or holiday editing', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CeoPayrollScreen(
          session: _session(UserRole.ceoSuperAdmin),
          service: _FakePayrollService(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annual report'));
    await tester.pumpAndSettle();

    expect(find.text('Annual employee report'), findsOneWidget);
    expect(find.text('Authorize half-day'), findsNothing);
    expect(find.text('Holiday calendar'), findsNothing);
  });
}
