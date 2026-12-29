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
  Map<LeaveType, double>? savedEntitlements;
  List<DateTime>? savedHolidays;
  List<DateTime>? savedGazettedHolidays;
  List<DateTime>? savedCompanyHolidays;
  bool? savedActive;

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
  Future<LeaveApplication> updateApplication({
    required String applicationId,
    required LeaveApplicationDraft draft,
  }) async {
    submittedDraft = draft;
    return LeaveApplication(
      id: applicationId,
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
  Future<void> requestApprovedLeaveChange({
    required String applicationId,
    required String reason,
  }) async {}

  @override
  Future<LeaveApplication> decideApproval({
    required String approverId,
    required String applicationId,
    required LeaveDecision decision,
    String? comment,
  }) => throw UnimplementedError();

  @override
  Future<void> savePolicy({
    required Map<LeaveType, double> annualEntitlements,
    required Iterable<DateTime> holidays,
    required bool active,
    Iterable<DateTime> gazettedHolidays = const [],
    Iterable<DateTime>? companyHolidays,
  }) async {
    savedEntitlements = annualEntitlements;
    savedHolidays = holidays.toList();
    savedGazettedHolidays = gazettedHolidays.toList();
    savedCompanyHolidays = companyHolidays?.toList();
    savedActive = active;
  }

  @override
  Future<void> saveEmployeePolicy({
    required String userId,
    required Map<LeaveType, double> annualEntitlements,
    bool useCompanyDefault = false,
  }) async {}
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
  bool initialPolicyTab = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      home: Scaffold(
        body: SafeArea(
          child: LeaveManagementScreen(
            session: session,
            service: service,
            initialPolicyTab: initialPolicyTab,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 12 && finder.evaluate().isEmpty; attempt++) {
    await tester.drag(find.byType(ListView).first, const Offset(0, -280));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('leave categories are exactly CL, SL, EOL, and STL', () {
    expect(LeaveType.values.map((type) => type.code), [
      'CL',
      'SL',
      'EOL',
      'STL',
    ]);
  });

  testWidgets('leave screen supplies Material when used as a pushed route', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: LeaveManagementScreen(
          session: _session(UserRole.employee),
          service: _FakeLeaveService(_overview()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(ChoiceChip), findsNWidgets(5));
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
      expect(find.text('Team Leaves'), findsNothing);
      expect(find.text('Leave Approvals'), findsNothing);
      expect(find.text('Apply Leave'), findsOneWidget);
      expect(find.text('Policy'), findsNothing);

      await _pumpLeaveScreen(
        tester,
        session: AuthSession(
          user: AuthUser(
            id: 'employee-42',
            email: 'employee@example.com',
            displayName: 'Ayesha Khan',
            role: UserRole.gmAdministrator,
            authorities: const {'employeeLeave'},
          ),
        ),
        service: _FakeLeaveService(
          _overview(canViewTeam: true, canApprove: true),
        ),
      );
      expect(find.text('Team Leaves'), findsOneWidget);
      expect(find.text('Leave Approvals'), findsOneWidget);
      expect(find.text('Apply Leave'), findsOneWidget);
      expect(find.text('Policy'), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Team Leaves'));
      await tester.pumpAndSettle();
      expect(find.text('Team Leave Timeline'), findsOneWidget);
      expect(find.text('Team Member'), findsOneWidget);
    },
  );

  testWidgets('CEO opens the pending approval queue', (tester) async {
    final overview = _overview(canViewTeam: true, canApprove: true);
    await _pumpLeaveScreen(
      tester,
      session: _session(UserRole.ceoSuperAdmin),
      service: _FakeLeaveService(
        LeaveManagementOverview(
          balances: overview.balances,
          applications: overview.applications,
          policy: overview.policy,
          canViewTeamLeaves: true,
          canApproveLeaves: true,
          teamLeaves: overview.teamLeaves,
          approvalRequests: [
            LeaveApplication(
              id: 'leave-9',
              employeeId: 'TTB-EMP-1024',
              employeeName: 'Ali Hanzla',
              employeeRole: 'Employee',
              type: LeaveType.casual,
              fromDate: DateTime(2026, 12, 9),
              toDate: DateTime(2026, 12, 12),
              days: 4,
              reason: 'monthly leaves',
              submittedAt: DateTime(2026, 12, 8),
              status: LeaveStatus.pending,
            ),
          ],
        ),
      ),
    );

    expect(find.textContaining('Pending Approvals'), findsOneWidget);
    expect(find.textContaining('Ali Hanzla'), findsOneWidget);
    expect(find.text('My Applications'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('active policy is reported accurately to the CEO', (
    tester,
  ) async {
    await _pumpLeaveScreen(
      tester,
      session: _session(UserRole.ceoSuperAdmin),
      service: _FakeLeaveService(_overview()),
    );

    expect(find.text('Leave policy active'), findsOneWidget);
    expect(find.text('Leave policy not configured'), findsNothing);
  });

  testWidgets('CEO policy deep link opens the policy editor directly', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: LeaveManagementScreen(
          session: _session(UserRole.ceoSuperAdmin),
          service: _FakeLeaveService(_overview()),
          initialPolicyTab: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Director Leave Policy'), findsOneWidget);
  });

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
    await tester.tap(find.text('Select'));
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

  testWidgets('only CEO can configure and activate annual leave entitlements', (
    tester,
  ) async {
    final service = _FakeLeaveService(
      LeaveManagementOverview(
        balances: const [],
        applications: const [],
        policy: LeavePolicy(
          allowPastDates: true,
          weekendsCountAsLeave: false,
          holidaysCountAsLeave: false,
          allowPendingCancellation: true,
          nonWorkingWeekdays: const [DateTime.sunday],
          annualEntitlements: const {},
          isActive: false,
        ),
        canApproveLeaves: true,
      ),
    );
    await _pumpLeaveScreen(
      tester,
      session: _session(UserRole.ceoSuperAdmin),
      service: service,
    );

    expect(find.text('Leave policy inactive'), findsOneWidget);
    expect(find.text('Leave Balances'), findsNothing);
    expect(find.text('Policy'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Policy'));
    await tester.pumpAndSettle();
    expect(find.text('Director Leave Policy'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), '12');
    await tester.enterText(find.byType(TextFormField).at(1), '10');
    await tester.enterText(find.byType(TextFormField).at(2), '18');
    await tester.enterText(find.byType(TextFormField).at(3), '2026-01-01');
    await tester.pumpAndSettle();
    expect(find.text('Holiday calendar'), findsOneWidget);
    await _reveal(tester, find.text('Activate leave policy'));
    await tester.tap(find.text('Activate leave policy'));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('Save and activate'));
    await tester.tap(find.text('Save and activate'));
    await tester.pumpAndSettle();

    expect(service.savedActive, isTrue);
    expect(service.savedEntitlements, {
      LeaveType.casual: 12,
      LeaveType.sick: 10,
      LeaveType.extraordinary: 18,
    });
    expect(service.savedHolidays, [DateTime(2026, 1, 1)]);
    expect(service.savedCompanyHolidays, [DateTime(2026, 1, 1)]);
    expect(service.savedGazettedHolidays, isEmpty);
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
      await tester.drag(find.byType(ListView).last, const Offset(0, -450));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Submit Application'));
      expect(find.text('Submit Application'), findsOneWidget);
      await tester.tap(find.text('Submit Application'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Select both a from date and a to date.'),
        findsOneWidget,
      );
      expect(find.textContaining('Application submitted'), findsNothing);
    },
  );

  testWidgets('pending leave dates can be edited and employee policy is selectable', (
    tester,
  ) async {
    final overview = _overview();
    await _pumpLeaveScreen(
      tester,
      session: _session(UserRole.employee),
      service: _FakeLeaveService(overview),
    );
    await _reveal(tester, find.text('View Details').first);
    await tester.tap(find.text('View Details').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Edit leave dates'));
    await tester.tap(find.text('Edit leave dates'));
    await tester.pumpAndSettle();
    expect(find.text('Edit leave dates'), findsOneWidget);
    expect(
      find.text('Save leave dates', skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('director can select an employee for a separate leave policy', (
    tester,
  ) async {
    await _pumpLeaveScreen(
      tester,
      session: _session(UserRole.ceoSuperAdmin),
      initialPolicyTab: true,
      service: _FakeLeaveService(
        LeaveManagementOverview(
          balances: const [],
          applications: const [],
          employees: const [
            LeavePolicyEmployee(
              id: 'employee-42',
              fullName: 'Ayesha Khan',
              employeeId: 'EMP-42',
              role: 'Employee',
            ),
          ],
          policy: LeavePolicy(
            allowPastDates: false,
            weekendsCountAsLeave: true,
            holidaysCountAsLeave: true,
            allowPendingCancellation: true,
            annualEntitlements: const {LeaveType.casual: 10},
            isActive: true,
          ),
        ),
      ),
    );
    await _reveal(tester, find.text('Employee leave policy'));
    expect(find.text('Employee leave policy'), findsOneWidget);
    expect(find.text('Select employee'), findsOneWidget);
    await tester.tap(find.text('Select employee'));
    await tester.pumpAndSettle();
    expect(find.text('Ayesha Khan · EMP-42'), findsOneWidget);
  });
}
