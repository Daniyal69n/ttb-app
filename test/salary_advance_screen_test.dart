import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/payroll/models/payroll_data.dart';
import 'package:opsdesk/features/payroll/models/salary_advance_data.dart';
import 'package:opsdesk/features/payroll/screens/salary_advance_management_screen.dart';
import 'package:opsdesk/features/payroll/services/payroll_service.dart';

class _FakeAdvanceService implements PayrollService {
  @override
  Future<List<PayrollEmployee>> getEmployees() async => const [
    PayrollEmployee(
      id: 'employee-mongo-id',
      employeeId: 'EMP-01',
      name: 'Ayesha Khan',
      role: 'Employee',
      monthlySalary: 30000,
    ),
    PayrollEmployee(
      id: 'employee-no-advance',
      employeeId: 'EMP-02',
      name: 'Hira Khan',
      role: 'Employee',
      monthlySalary: 28000,
    ),
  ];

  @override
  Future<SalaryAdvanceDashboard> getSalaryAdvances() async =>
      const SalaryAdvanceDashboard(
        totalAdvanceGiven: 20000,
        totalAdvanceRecovered: 5000,
        totalOutstanding: 15000,
        activeAdvances: 1,
        completedAdvances: 0,
        items: [
          SalaryAdvanceRecord(
            id: 'advance-1',
            employeeId: 'employee-mongo-id',
            employeeCode: 'EMP-01',
            employeeName: 'Ayesha Khan',
            monthlySalary: 30000,
            totalAmount: 20000,
            monthlyDeduction: 5000,
            remainingBalance: 15000,
            recoveredAmount: 5000,
            advanceDate: '2026-12-01',
            firstDeductionMonth: '2026-12',
            reason: 'Medical support',
            status: 'Active',
          ),
        ],
        repayments: [],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('director sees salary advance dashboard totals', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SalaryAdvanceManagementScreen(
          session: AuthSession(
            user: const AuthUser(
              id: 'ceo-id',
              email: 'ceo@example.test',
              role: UserRole.ceoSuperAdmin,
            ),
          ),
          service: _FakeAdvanceService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Salary Advance Management'), findsOneWidget);
    expect(find.text('PKR 20000.00'), findsWidgets);
    expect(find.text('PKR 15000.00'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Ayesha Khan'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Ayesha Khan'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
  });

  testWidgets('employee filter shows only that employee advance totals', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SalaryAdvanceManagementScreen(
          session: AuthSession(
            user: const AuthUser(
              id: 'ceo-id',
              email: 'ceo@example.test',
              role: UserRole.ceoSuperAdmin,
            ),
          ),
          service: _FakeAdvanceService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('All employees'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('All employees'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hira Khan').last);
    await tester.pumpAndSettle();

    expect(find.text('PKR 0.00'), findsWidgets);
    expect(find.text('No salary advances yet.'), findsOneWidget);
    expect(find.text('PKR 20000.00'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Hira Khan'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Hira Khan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ayesha Khan').last);
    await tester.pumpAndSettle();

    expect(find.text('PKR 20000.00'), findsWidgets);
    expect(find.text('PKR 15000.00'), findsWidgets);
    expect(find.text('Ayesha Khan'), findsWidgets);
  });

  testWidgets('GM cannot open salary advance amounts', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SalaryAdvanceManagementScreen(
          session: AuthSession(
            user: const AuthUser(
              id: 'gm-id',
              email: 'gm@example.test',
              role: UserRole.gmAdministrator,
            ),
          ),
          service: _FakeAdvanceService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Director access is required.'), findsOneWidget);
    expect(find.text('PKR 20000.00'), findsNothing);
  });
}
