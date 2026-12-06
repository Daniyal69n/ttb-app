import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/core/theme/app_theme.dart';
import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/dashboard/models/leave_management_data.dart';
import 'package:opsdesk/features/dashboard/screens/leave_management_screen.dart';
import 'package:opsdesk/features/dashboard/services/leave_management_service.dart';

class _FakeLeaveService implements LeaveManagementService {
  _FakeLeaveService(this.overview);

  final LeaveManagementOverview overview;
  LeaveApplicationDraft? submittedDraft;

  @override
  Stream<LeaveManagementOverview> watchForEmployee({
    required String employeeId,
    required int year,
  }) => Stream.value(overview);

  @override
  Future<LeaveApplication> submitApplication(
    LeaveApplicationDraft draft,
  ) async {
    submittedDraft = draft;
    return LeaveApplication(
      id: 'leave-101',
      employeeId: draft.employeeId,
      type: draft.type,
      fromDate: draft.fromDate,
      toDate: draft.toDate,
      days: draft.days,
      reason: draft.reason,
      submittedAt: DateTime(2026, 12, 2),
      status: LeaveStatus.pending,
      dayBreakdown: draft.dayBreakdown,
    );
  }

  @override
  Future<LeaveApplication> cancelApplication({
    required String employeeId,
    required String applicationId,
  }) => throw UnimplementedError();

  @override
  Future<LeaveApplication> decideApproval({
    required String approverId,
    required String applicationId,
    required LeaveDecision decision,
    String? comment,
  }) => throw UnimplementedError();
}

AuthSession _session(UserRole role) => AuthSession(
  user: AuthUser(
    id: 'employee-42',
    email: 'employee@example.com',
    displayName: 'Ayesha Khan',
    role: role,
  ),
);

LeaveManagementOverview _overview({
  bool canViewTeam = false,
  bool canApprove = false,
}) {
  return LeaveManagementOverview(
    balances: const [
      LeaveBalance(
        type: LeaveType.casual,
        availableDays: 5,
        entitlementDays: 12,
        usedDays: 7,
      ),
      LeaveBalance(
        type: LeaveType.sick,
        availableDays: 8,
        entitlementDays: 10,
        usedDays: 2,
      ),
      LeaveBalance(
        type: LeaveType.extraordinary,
        availableDays: 14,
        entitlementDays: 18,
        usedDays: 4,
      ),
      LeaveBalance(
        type: LeaveType.shortTime,
        availableDays: 0,
        entitlementDays: 0,
        usedDays: 0,
      ),
    ],
    applications: [
      LeaveApplication(
        id: 'leave-1',
        employeeId: 'employee-42',
        type: LeaveType.casual,
        fromDate: DateTime(2026, 12, 7),
        toDate: DateTime(2026, 12, 8),
        days: 2,
        reason: 'Family commitment',
        submittedAt: DateTime(2026, 12, 1),
        status: LeaveStatus.pending,
      ),
      LeaveApplication(
        id: 'leave-2',
        employeeId: 'employee-42',
        type: LeaveType.sick,
        fromDate: DateTime(2026, 11, 12),
        toDate: DateTime(2026, 11, 12),
        days: 1,
        reason: 'Medical appointment',
        submittedAt: DateTime(2026, 11, 10),
        status: LeaveStatus.rejected,
        approvalComment: 'Please attach supporting documentation.',
      ),
    ],
    policy: LeavePolicy(
      allowPastDates: false,
      weekendsCountAsLeave: false,
      holidaysCountAsLeave: false,
      allowPendingCancellation: true,
    ),
    canViewTeamLeaves: canViewTeam,
    canApproveLeaves: canApprove,
    teamLeaves: [
      TeamLeaveRecord(
        employeeId: 'employee-91',
        employeeName: 'Team Member',
        department: 'Operations',
        type: LeaveType.casual,
        fromDate: DateTime(2026, 12, 3),
        toDate: DateTime(2026, 12, 3),
        status: LeaveStatus.approved,
      ),
    ],
    approvalRequests: const [],
  );
}

Future<void> _pumpLeaveScreen(
  WidgetTester tester, {
  required AuthSession session,
  required LeaveManagementService service,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      home: Scaffold(
        body: SafeArea(
          child: LeaveManagementScreen(session: session, service: service),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('leave categories are exactly CL, SL, EOL, and STL', () {
    expect(LeaveType.values.map((type) => type.code), ['CL', 'SL', 'EOL', 'STL']);
  });

  testWidgets('employee sees configured own balances and status filters only', (
    tester,
  ) async {
    await _pumpLeaveScreen(
      tester,
      session: _session(UserRole.employee),
      service: _FakeLeaveService(_overview()),
    );

    expect(find.text('Leave Management'), findsOneWidget);
    expect(find.text('/ 12 days'), findsOneWidget);
    expect(find.text('My Leaves'), findsNothing);
    expect(find.text('Team Leaves'), findsNothing);
    expect(find.text('Leave Approvals'), findsNothing);
    expect(find.text('Family commitment'), findsOneWidget);
    expect(find.text('Medical appointment'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(5));

    await tester.tap(find.widgetWithText(ChoiceChip, 'Pending'));
    await tester.pumpAndSettle();
    expect(find.text('Family commitment'), findsOneWidget);
    expect(find.text('Medical appointment'), findsNothing);
  });

  testWidgets(
    'team and approvals tabs are restricted to GM Admin and service grants',
    (tester) async {
      await _pumpLeaveScreen(
        tester,
        session: _session(UserRole.employee),
        service: _FakeLeaveService(
          _overview(canViewTeam: true, canApprove: true),
        ),
      );
      expect(find.text('Team Leaves'), findsNothing);
      expect(find.text('Leave Approvals'), findsNothing);

      await _pumpLeaveScreen(
        tester,
        session: _session(UserRole.manager),
        service: _FakeLeaveService(
          _overview(canViewTeam: true, canApprove: true),
        ),
      );
      expect(find.text('Team Leaves'), findsNothing);
      expect(find.text('Leave Approvals'), findsNothing);

      await _pumpLeaveScreen(
        tester,
        session: _session(UserRole.administrator),
        service: _FakeLeaveService(
          _overview(canViewTeam: true, canApprove: true),
        ),
      );
      expect(find.text('My Leaves'), findsNothing);
      expect(find.text('Team Leaves'), findsNothing);
      expect(find.text('Leave Approvals'), findsNothing);

      await _pumpLeaveScreen(
        tester,
        session: _session(UserRole.gmAdministrator),
        service: _FakeLeaveService(
          _overview(canViewTeam: true, canApprove: true),
        ),
      );
      expect(find.text('Team Leaves'), findsOneWidget);
      expect(find.text('Leave Approvals'), findsOneWidget);
      expect(find.text('Apply for Leave'), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Team Leaves'));
      await tester.pumpAndSettle();
      expect(find.text('Team Leave Timeline'), findsOneWidget);
      expect(find.text('Team Member'), findsOneWidget);
    },
  );

  testWidgets('configured service receives confirmed valid leave draft', (
    tester,
  ) async {
    final service = _FakeLeaveService(
      LeaveManagementOverview(
        balances: const [
          LeaveBalance(
            type: LeaveType.casual,
            availableDays: 5,
            entitlementDays: 12,
            usedDays: 7,
          ),
        ],
        applications: const [],
        policy: LeavePolicy(
          allowPastDates: false,
          weekendsCountAsLeave: true,
          holidaysCountAsLeave: true,
          allowPendingCancellation: true,
        ),
      ),
    );
    await _pumpLeaveScreen(
      tester,
      session: _session(UserRole.employee),
      service: service,
    );

    await tester.tap(find.text('Apply Leave'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From Date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Personal appointment');
    await tester.drag(find.byType(ListView).at(2), const Offset(0, -350));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Submit Application'));
    await tester.tap(find.text('Submit Application'));
    await tester.pumpAndSettle();
    expect(find.text('Review leave application'), findsOneWidget);

    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(service.submittedDraft, isNotNull);
    expect(service.submittedDraft!.reason, 'Personal appointment');
    expect(service.submittedDraft!.days, 1);
    expect(
      find.textContaining('Application submitted · Pending'),
      findsOneWidget,
    );
  });

  testWidgets('STL form requests one date and exact time values', (
    tester,
  ) async {
    await _pumpLeaveScreen(
      tester,
      session: _session(UserRole.employee),
      service: _FakeLeaveService(_overview()),
    );
    await tester.tap(find.text('Apply Leave'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<LeaveType>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Short Time Leave').last);
    await tester.pumpAndSettle();

    expect(find.text('STL Date'), findsOneWidget);
    expect(find.text('From Time'), findsOneWidget);
    expect(find.text('To Time'), findsOneWidget);
    expect(
      find.text('STL is time-based · Company hours 9:00 AM–6:00 PM'),
      findsOneWidget,
    );
  });

  testWidgets(
    'unconfigured service shows unavailable data and blocks false submit',
    (tester) async {
      await _pumpLeaveScreen(
        tester,
        session: _session(UserRole.employee),
        service: const UnconfiguredLeaveManagementService(),
      );
      expect(find.text('Leave data unavailable'), findsOneWidget);
      expect(find.text('Balance unavailable'), findsNothing);
      expect(find.textContaining('not connected yet'), findsOneWidget);

      await tester.tap(find.text('Apply Leave'));
      await tester.pumpAndSettle();
      expect(find.text('Apply for Leave'), findsOneWidget);
      expect(find.text('Available balance unavailable'), findsOneWidget);
      expect(find.text('Submit Application'), findsOneWidget);

      await tester.drag(find.byType(ListView).last, const Offset(0, -450));
      await tester.ensureVisible(find.text('Submit Application'));
      await tester.tap(find.text('Submit Application'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Select both a from date and a to date.'),
        findsOneWidget,
      );
      expect(find.textContaining('Application submitted'), findsNothing);
    },
  );
}
