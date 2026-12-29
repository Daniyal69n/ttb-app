import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/core/routes/app_routes.dart';
import 'package:opsdesk/core/theme/app_theme.dart';
import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/dashboard/models/employee_location.dart';
import 'package:opsdesk/features/dashboard/models/offline_place.dart';
import 'package:opsdesk/features/dashboard/screens/attendance_oversight_screen.dart';
import 'package:opsdesk/features/dashboard/screens/gm_admin_dashboard_screen.dart';
import 'package:opsdesk/features/dashboard/screens/leave_governance_screen.dart';
import 'package:opsdesk/features/dashboard/screens/staff_attendance_screen.dart';
import 'package:opsdesk/features/dashboard/services/api_attendance_oversight_service.dart';
import 'package:opsdesk/features/dashboard/services/api_attendance_service.dart';
import 'package:opsdesk/features/dashboard/services/attendance_preview_data.dart';
import 'package:opsdesk/features/dashboard/services/leave_approval_preview_data.dart';
import 'package:opsdesk/features/dashboard/services/location_service.dart';
import 'package:opsdesk/features/dashboard/services/offline_place_lookup_service.dart';

AuthSession _session(UserRole role, String id) => AuthSession(
  user: AuthUser(
    id: id,
    email: '$id@example.test',
    displayName: id,
    role: role,
  ),
);

class _FakeLocationService implements LocationService {
  _FakeLocationService({
    required this.locations,
    this.permission = LocationPermissionState.granted,
    this.requestedPermission = LocationPermissionState.granted,
  });

  final List<EmployeeLocation> locations;
  final LocationPermissionState permission;
  final LocationPermissionState requestedPermission;
  int locationReads = 0;

  @override
  Future<LocationPermissionState> checkPermission() async => permission;

  @override
  Future<LocationPermissionState> requestPermission() async =>
      requestedPermission;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<EmployeeLocation> getCurrentLocation() async =>
      locations[locationReads++];

  @override
  Stream<EmployeeLocation> watchLocation() => const Stream.empty();

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;
}

class _FakePlaceLookupService implements PlaceLookupService {
  @override
  Future<PlaceLookupResult> lookup(EmployeeLocation location) async =>
      const PlaceLookupResult(cityName: 'Test City');
}

class _FakeAttendanceOversightService implements AttendanceOversightService {
  _FakeAttendanceOversightService({List<AttendancePreviewRecord>? records})
    : records = records ?? [];

  final List<AttendancePreviewRecord> records;
  final List<AttendanceCorrectionPreview> corrections = [];

  @override
  Future<AttendanceOversightResult> fetchMonth(
    DateTime month, {
    String? employeeId,
  }) async => AttendanceOversightResult(
    records: records
        .where((record) => employeeId == null || record.userId == employeeId)
        .toList(),
    corrections: List.of(corrections),
  );

  @override
  Future<void> correctCheckOut({
    required String sessionId,
    required DateTime checkOutAt,
    required String reason,
  }) async {
    final record = records.firstWhere((item) => item.id == sessionId);
    record.checkOutAt = checkOutAt;
    corrections.insert(
      0,
      AttendanceCorrectionPreview(
        recordId: sessionId,
        recordedBy: 'Test GM',
        reason: reason,
        correctedAt: DateTime.now(),
        dateTime: checkOutAt,
      ),
    );
  }
}

class _FakeStaffAttendanceService implements StaffAttendanceService {
  _FakeStaffAttendanceService({required this.userId, required this.history});

  final String userId;
  final _FakeAttendanceOversightService history;
  int _nextId = 0;

  @override
  Future<List<Map<String, dynamic>>> fetchToday() async => [];

  @override
  Future<Map<String, dynamic>> checkIn({
    required EmployeeLocation location,
    required String sessionType,
    String? address,
  }) async {
    history.records.add(
      AttendancePreviewRecord(
        id: 'fake-session-${_nextId++}',
        userId: userId,
        name: userId,
        role: UserRole.gmAdministrator,
        date: DateTime(
          location.capturedAt.year,
          location.capturedAt.month,
          location.capturedAt.day,
        ),
        checkInAt: location.capturedAt,
        checkInLocation: location,
        checkInAddress: address,
      ),
    );
    return {};
  }

  @override
  Future<Map<String, dynamic>> checkOut({
    required EmployeeLocation location,
    String? address,
  }) async {
    final record = history.records.lastWhere(
      (item) => item.userId == userId && item.checkOutAt == null,
    );
    record
      ..checkOutAt = location.capturedAt
      ..checkOutLocation = location
      ..checkOutAddress = address;
    return {};
  }
}

void main() {
  testWidgets('staff check-in and check-out capture distinct GPS fixes', (
    tester,
  ) async {
    const userId = 'attendance-gps-test-user';
    final now = DateTime.now();
    final service = _FakeLocationService(
      locations: [
        EmployeeLocation(
          latitude: 33.1,
          longitude: 73.1,
          accuracyMeters: 5,
          capturedAt: now,
        ),
        EmployeeLocation(
          latitude: 33.2,
          longitude: 73.2,
          accuracyMeters: 7,
          capturedAt: now.add(const Duration(hours: 8)),
        ),
      ],
    );
    final history = _FakeAttendanceOversightService();
    final attendance = _FakeStaffAttendanceService(
      userId: userId,
      history: history,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: StaffAttendanceScreen(
          session: _session(UserRole.gmAdministrator, userId),
          locationService: service,
          placeLookupService: _FakePlaceLookupService(),
          attendanceService: attendance,
          historyService: history,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check In'));
    await tester.pumpAndSettle();
    expect(service.locationReads, 1);
    await tester.tap(find.text('Check Out'));
    await tester.pumpAndSettle();

    final record = history.records.singleWhere((item) => item.userId == userId);
    expect(service.locationReads, 2);
    expect(record.checkInLocation?.latitude, 33.1);
    expect(record.checkOutLocation?.latitude, 33.2);
    expect(record.checkInLocation, isNot(same(record.checkOutLocation)));
    expect(find.text('Check In Again'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('denied staff location permission blocks attendance capture', (
    tester,
  ) async {
    const userId = 'attendance-denied-test-user';
    final service = _FakeLocationService(
      locations: const [],
      permission: LocationPermissionState.denied,
      requestedPermission: LocationPermissionState.denied,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: StaffAttendanceScreen(
          session: _session(UserRole.storeKeeper, userId),
          locationService: service,
          placeLookupService: _FakePlaceLookupService(),
          attendanceService: _FakeStaffAttendanceService(
            userId: userId,
            history: _FakeAttendanceOversightService(),
          ),
          historyService: _FakeAttendanceOversightService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check In'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Location permission is required for attendance check-in and check-out.',
      ),
      findsOneWidget,
    );
    expect(service.locationReads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('GM dashboard opens own staff attendance', (tester) async {
    tester.view.physicalSize = const Size(393, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final history = _FakeAttendanceOversightService();
    const userId = 'gm-navigation-test';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        routes: {
          AppRoutes.staffAttendance: (context) => StaffAttendanceScreen(
            session: ModalRoute.of(context)!.settings.arguments! as AuthSession,
            historyService: history,
            attendanceService: _FakeStaffAttendanceService(
              userId: userId,
              history: history,
            ),
          ),
        },
        home: GmAdminDashboardScreen(
          session: _session(UserRole.gmAdministrator, userId),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('My Staff Attendance'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('My Staff Attendance'));
    await tester.tap(find.text('My Staff Attendance'));
    await tester.pumpAndSettle();
    expect(find.byType(StaffAttendanceScreen), findsOneWidget);
    expect(find.text('Today\'s Attendance'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('rejecting leave requires a reason and updates the preview', (
    tester,
  ) async {
    final request = LeaveRequestPreview(
      id: 'leave-reject-form-test',
      employeeId: 'leave-form-employee',
      employeeName: 'Leave Form Test',
      role: UserRole.employee,
      category: 'EOL',
      fromDate: DateTime.now().add(const Duration(days: 3)),
      toDate: DateTime.now().add(const Duration(days: 4)),
      isSample: true,
    );
    final data = LeaveApprovalPreviewData.instance;
    data.requests.insert(0, request);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: LeaveGovernanceScreen(
          session: AuthSession(
            user: AuthUser(
              id: 'gm-leave-form-test',
              email: 'gm-leave-form-test@example.test',
              displayName: 'gm-leave-form-test',
              role: UserRole.gmAdministrator,
              authorities: const {'employeeLeave'},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final requestCard = find.ancestor(
      of: find.text('Leave Form Test'),
      matching: find.byType(Card),
    );
    final rejectButton = find.descendant(
      of: requestCard,
      matching: find.widgetWithText(OutlinedButton, 'Reject'),
    );
    await tester.ensureVisible(rejectButton);
    await tester.tap(rejectButton);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a rejection reason.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Not enough coverage');
    await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
    await tester.pumpAndSettle();
    expect(request.status, LeaveApprovalStatus.rejected);
    expect(request.decisionReason, 'Not enough coverage');

    data.requests.removeWhere((item) => item.id == request.id);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('attendance corrections require reason and are audited', (
    tester,
  ) async {
    final now = DateTime.now();
    final record = AttendancePreviewRecord(
      id: 'attendance-correction-test',
      userId: 'another-gm-user',
      name: 'Correction Test Staff',
      role: UserRole.employee,
      date: DateTime(now.year, now.month, now.day),
      checkInAt: now.subtract(const Duration(hours: 8)),
      checkInLocation: null,
      checkInAddress: null,
      isSample: true,
    );
    final service = _FakeAttendanceOversightService(records: [record]);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: AttendanceOversightScreen(
          session: AuthSession(
            user: AuthUser(
              id: 'gm-correction-test',
              email: 'gm-correction-test@example.test',
              displayName: 'gm-correction-test',
              role: UserRole.gmAdministrator,
              authorities: const {'missingCheckOut'},
            ),
          ),
          initialSection: AttendanceOversightSection.missingCheckOuts,
          service: service,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Correct attendance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Correction'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a correction reason.'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField),
      'Manager-confirmed site departure',
    );
    await tester.tap(find.text('Save Correction'));
    await tester.pumpAndSettle();
    expect(
      service.corrections.first.reason,
      'Manager-confirmed site departure',
    );
    expect(record.checkOutAt, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('only authorized roles can make leave decisions and first is final', () {
    final data = LeaveApprovalPreviewData.instance;
    final employeeRequest = LeaveRequestPreview(
      id: 'leave-first-decision-test',
      employeeId: 'test-employee',
      employeeName: 'Test Employee',
      role: UserRole.employee,
      category: 'CL',
      fromDate: DateTime(2026, 12, 8),
      toDate: DateTime(2026, 12, 8),
      isSample: true,
    );
    final gmRequest = LeaveRequestPreview(
      id: 'leave-gm-test',
      employeeId: 'test-gm',
      employeeName: 'Test GM',
      role: UserRole.gmAdministrator,
      category: 'SL',
      fromDate: DateTime(2026, 12, 8),
      toDate: DateTime(2026, 12, 8),
      isSample: true,
    );
    final rejectionRequest = LeaveRequestPreview(
      id: 'leave-reason-required-test',
      employeeId: 'test-employee-2',
      employeeName: 'Another Test Employee',
      role: UserRole.employee,
      category: 'SL',
      fromDate: DateTime(2026, 12, 9),
      toDate: DateTime(2026, 12, 9),
      isSample: true,
    );
    data.requests.addAll([employeeRequest, gmRequest, rejectionRequest]);

    expect(
      data.decide(
        requestId: employeeRequest.id,
        actor: AuthUser(
          id: 'test-gm',
          email: 'test-gm@example.test',
          displayName: 'test-gm',
          role: UserRole.gmAdministrator,
          authorities: const {'employeeLeave'},
        ),
        approve: true,
      ),
      isTrue,
    );
    expect(
      data.decide(
        requestId: employeeRequest.id,
        actor: _session(UserRole.ceoSuperAdmin, 'test-ceo').user,
        approve: false,
        reason: 'Too late',
      ),
      isFalse,
    );
    expect(
      data.decide(
        requestId: gmRequest.id,
        actor: AuthUser(
          id: 'test-gm',
          email: 'test-gm@example.test',
          displayName: 'test-gm',
          role: UserRole.gmAdministrator,
          authorities: const {'staffLeave'},
        ),
        approve: true,
      ),
      isFalse,
    );
    expect(
      data.decide(
        requestId: gmRequest.id,
        actor: _session(UserRole.ceoSuperAdmin, 'test-ceo').user,
        approve: false,
        reason: 'Coverage required',
      ),
      isTrue,
    );
    expect(
      () => data.decide(
        requestId: rejectionRequest.id,
        actor: _session(UserRole.ceoSuperAdmin, 'test-ceo').user,
        approve: false,
      ),
      throwsArgumentError,
    );
    data.requests.removeWhere(
      (request) =>
          request.id == employeeRequest.id ||
          request.id == gmRequest.id ||
          request.id == rejectionRequest.id,
    );
  });

  testWidgets('GM cannot see GM leave while CEO can review it', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: LeaveGovernanceScreen(
          session: AuthSession(
            user: AuthUser(
              id: 'gm-approver',
              email: 'gm-approver@example.test',
              displayName: 'gm-approver',
              role: UserRole.gmAdministrator,
              authorities: const {'staffLeave'},
            ),
          ),
          scope: LeaveGovernanceScope.staff,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Demo GM Admin'), findsNothing);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: LeaveGovernanceScreen(
          session: _session(UserRole.ceoSuperAdmin, 'ceo-approver'),
          scope: LeaveGovernanceScope.staff,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Demo GM Admin'), findsOneWidget);
    expect(find.textContaining('From 10:30 AM to 12:00 PM'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('attendance oversight is role guarded and loads live data', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: AttendanceOversightScreen(
          session: _session(UserRole.employee, 'ordinary-employee'),
        ),
      ),
    );
    expect(
      find.text('Attendance oversight access is required.'),
      findsOneWidget,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: AttendanceOversightScreen(
          session: _session(UserRole.ceoSuperAdmin, 'test-ceo'),
          service: _FakeAttendanceOversightService(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('No attendance records for this month.'),
      findsOneWidget,
    );
    expect(find.text('Attendance Overview'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('staff attendance route rejects employee sessions', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        initialRoute: AppRoutes.staffAttendance,
        routes: AppRoutes.routes,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(StaffAttendanceScreen), findsNothing);
  });
}
