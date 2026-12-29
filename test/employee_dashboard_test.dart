import 'dart:async';
import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/core/routes/app_routes.dart';
import 'package:opsdesk/core/theme/app_theme.dart';
import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/dashboard/models/employee_dashboard_data.dart';
import 'package:opsdesk/features/dashboard/models/employee_location.dart';
import 'package:opsdesk/features/dashboard/models/daily_sheet.dart';
import 'package:opsdesk/features/dashboard/models/leave_management_data.dart';
import 'package:opsdesk/features/dashboard/models/offline_place.dart';
import 'package:opsdesk/features/dashboard/screens/employee_dashboard_screen.dart';
import 'package:opsdesk/features/dashboard/services/api_attendance_service.dart';
import 'package:opsdesk/features/dashboard/services/daily_sheet_service.dart';
import 'package:opsdesk/features/dashboard/services/employee_dashboard_data_service.dart';
import 'package:opsdesk/features/dashboard/services/employee_profile_service.dart';
import 'package:opsdesk/features/dashboard/services/leave_management_service.dart';
import 'package:opsdesk/features/dashboard/services/location_service.dart';
import 'package:opsdesk/features/dashboard/services/offline_place_lookup_service.dart';

class _FakeAttendanceService extends ApiAttendanceService {
  final List<Map<String, dynamic>> _sessions = [];

  @override
  Future<List<Map<String, dynamic>>> fetchToday() async =>
      List<Map<String, dynamic>>.from(_sessions);

  @override
  Future<Map<String, dynamic>> checkIn({
    required EmployeeLocation location,
    required String sessionType,
    String? address,
  }) async {
    final session = <String, dynamic>{
      '_id': 'session-${_sessions.length + 1}',
      'checkInAt': DateTime.now().toUtc().toIso8601String(),
      'sessionType': sessionType,
      'checkInLocation': {
        'latitude': location.latitude,
        'longitude': location.longitude,
        'accuracy': location.accuracyMeters,
        'address': address,
      },
    };
    _sessions.add(session);
    return session;
  }

  @override
  Future<Map<String, dynamic>> checkOut({
    required EmployeeLocation location,
    String? address,
  }) async {
    final session = _sessions.last;
    session
      ..['checkOutAt'] = DateTime.now().toUtc().toIso8601String()
      ..['checkOutLocation'] = {
        'latitude': location.latitude,
        'longitude': location.longitude,
        'accuracy': location.accuracyMeters,
        'address': address,
      };
    return session;
  }
}

class _FakeLocationService implements LocationService {
  _FakeLocationService({
    this.permission = LocationPermissionState.denied,
    this.requestedPermission = LocationPermissionState.granted,
    this.gpsEnabled = true,
  });

  LocationPermissionState permission;
  final LocationPermissionState requestedPermission;
  final bool gpsEnabled;
  int permissionChecks = 0;
  int permissionRequests = 0;
  int locationReads = 0;
  int appSettingsOpens = 0;
  int locationSettingsOpens = 0;

  @override
  Future<LocationPermissionState> checkPermission() async {
    permissionChecks++;
    return permission;
  }

  @override
  Future<LocationPermissionState> requestPermission() async {
    permissionRequests++;
    permission = requestedPermission;
    return permission;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => gpsEnabled;

  @override
  Future<EmployeeLocation> getCurrentLocation() async {
    locationReads++;
    return EmployeeLocation(
      latitude: 33.6844,
      longitude: 73.0479,
      accuracyMeters: 8.5,
      capturedAt: DateTime.utc(2026, 12, 1, 5, 30),
    );
  }

  @override
  Stream<EmployeeLocation> watchLocation() => const Stream.empty();

  @override
  Future<bool> openAppSettings() async {
    appSettingsOpens++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettingsOpens++;
    return true;
  }
}

class _FakePlaceLookupService implements PlaceLookupService {
  _FakePlaceLookupService(this.result);

  final PlaceLookupResult result;
  EmployeeLocation? lookedUpLocation;

  @override
  Future<PlaceLookupResult> lookup(EmployeeLocation location) async {
    lookedUpLocation = location;
    return result;
  }
}

class _FakeDashboardDataService implements EmployeeDashboardDataService {
  _FakeDashboardDataService(this.data);

  final EmployeeDashboardData data;
  String? requestedEmployeeId;
  int? requestedYear;

  @override
  Stream<EmployeeDashboardData> watchForEmployee({
    required String employeeId,
    required int year,
  }) {
    requestedEmployeeId = employeeId;
    requestedYear = year;
    return Stream.value(data);
  }
}

class _FakeDailySheetService implements DailySheetService {
  _FakeDailySheetService({this.failDownload = false});

  final bool failDownload;
  final sheet = DailySheet(
    id: 'test-sheet',
    date: DateTime(2026, 12, 2),
    title: '02-Dec-2026 Tentative Sheet',
    pdfReference: 'test.pdf',
    status: DailySheetPublicationStatus.published,
  );
  String? requestedEmployeeId;
  String? requestedFileName;
  Uri? openedUri;
  Uri? sharedUri;

  @override
  Stream<List<DailySheet>> watchPublishedForEmployee({
    required String employeeId,
  }) {
    requestedEmployeeId = employeeId;
    return Stream.value([sheet]);
  }

  @override
  Future<Uint8List> loadPublishedPdf(DailySheet sheet) async => Uint8List(0);

  @override
  Future<Uri> downloadPublishedSheet({
    required DailySheet sheet,
    required String fileName,
  }) async {
    requestedFileName = fileName;
    if (failDownload) {
      throw const DailySheetFileException('Storage is unavailable.');
    }
    return Uri.parse('content://downloads/test.pdf');
  }

  @override
  Future<void> openDownloadedSheet(Uri uri) async {
    openedUri = uri;
  }

  @override
  Future<void> shareDownloadedSheet(Uri uri) async {
    sharedUri = uri;
  }
}

class _FakeLeaveManagementService implements LeaveManagementService {
  _FakeLeaveManagementService(this.overview);

  final LeaveManagementOverview overview;

  @override
  Stream<LeaveManagementOverview> watchForEmployee({
    required String employeeId,
    required int year,
  }) => Stream.value(overview);

  @override
  Future<LeaveApplication> submitApplication(LeaveApplicationDraft draft) =>
      throw UnimplementedError();

  @override
  Future<LeaveApplication> updateApplication({
    required String applicationId,
    required LeaveApplicationDraft draft,
  }) => throw UnimplementedError();

  @override
  Future<LeaveApplication> cancelApplication({
    required String employeeId,
    required String applicationId,
  }) => throw UnimplementedError();

  @override
  Future<void> requestApprovedLeaveChange({
    required String applicationId,
    required String reason,
  }) => throw UnimplementedError();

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
  }) => throw UnimplementedError();

  @override
  Future<void> saveEmployeePolicy({
    required String userId,
    required Map<LeaveType, double> annualEntitlements,
    bool useCompanyDefault = false,
  }) => throw UnimplementedError();
}

class _FakeEmployeeProfileService implements EmployeeProfileService {
  String? savedName;
  String? savedPhone;

  @override
  Future<String?> saveProfile({
    required String fullName,
    required String email,
    required String employeeId,
    required String phoneNumber,
    required String department,
    required String jobTitle,
    required String supervisorName,
    required DateTime? dateOfBirth,
    required String address,
    required String emergencyContactName,
    required String emergencyContactPhone,
    List<int>? photoBytes,
    String? photoName,
    String? photoContentType,
  }) async {
    savedName = fullName;
    savedPhone = phoneNumber;
    return null;
  }

  @override
  Future<String?> currentPhotoUrl() async => null;
}

AuthSession _testSession() => const AuthSession(
  user: AuthUser(
    id: 'employee-42',
    email: 'employee@example.com',
    displayName: 'Ayesha Khan',
    role: UserRole.employee,
    profile: EmployeeProfile(photoUrl: 'test-photo'),
  ),
);

Future<void> _pumpDashboard(
  WidgetTester tester,
  _FakeLocationService locationService,
  _FakePlaceLookupService placeLookupService, {
  EmployeeDashboardDataService? dashboardDataService,
  DailySheetService? dailySheetService,
  LeaveManagementService? leaveManagementService,
  ApiAttendanceService? attendanceService,
  EmployeeProfileService? profileService,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      home: EmployeeDashboardScreen(
        session: _testSession(),
        locationService: locationService,
        placeLookupService: placeLookupService,
        dashboardDataService:
            dashboardDataService ??
            const UnconfiguredEmployeeDashboardDataService(),
        attendanceService: attendanceService ?? _FakeAttendanceService(),
        dailySheetService:
            dailySheetService ?? const UnconfiguredDailySheetService(),
        leaveManagementService:
            leaveManagementService ??
            const UnconfiguredLeaveManagementService(),
        profileService: profileService ?? _FakeEmployeeProfileService(),
      ),
      routes: {
        AppRoutes.login: (_) =>
            const Scaffold(body: Center(child: Text('Login Screen'))),
      },
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('rejecting location access returns to Login without requesting', (
    tester,
  ) async {
    final service = _FakeLocationService();
    await _pumpDashboard(
      tester,
      service,
      _FakePlaceLookupService(const PlaceLookupResult()),
    );

    expect(
      find.text(
        'TTB OpsDesk needs your current GPS location to verify your '
        'attendance and location.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Reject'));
    await tester.pumpAndSettle();

    expect(find.text('Login Screen'), findsOneWidget);
    expect(service.permissionChecks, 1);
    expect(service.permissionRequests, 0);
    expect(service.locationReads, 0);
  });

  testWidgets('allowing access requests permission and displays live location', (
    tester,
  ) async {
    final service = _FakeLocationService();
    final placeLookup = _FakePlaceLookupService(
      const PlaceLookupResult(
        venueName: 'Test Landmark',
        areaName: 'DHA Phase II',
        cityName: 'Islamabad',
      ),
    );
    await _pumpDashboard(tester, service, placeLookup);
    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome, Ayesha Khan'), findsOneWidget);
    await tester.tap(find.text('Current GPS Location'));
    await tester.pumpAndSettle();
    expect(find.text('Location detected'), findsOneWidget);
    expect(find.text('Detected Location: Test Landmark'), findsOneWidget);
    expect(find.text('Area: DHA Phase II'), findsOneWidget);
    expect(find.text('City: Islamabad'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap'), findsNothing);
    expect(find.textContaining('33.684400'), findsOneWidget);
    expect(find.textContaining('73.047900'), findsOneWidget);
    expect(find.textContaining('Accuracy ±8.5 m'), findsOneWidget);
    expect(find.textContaining('10:30 AM PKT'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Location data attribution'));
    await tester.tap(find.byTooltip('Location data attribution'));
    await tester.pumpAndSettle();
    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Today’s Attendance'), findsNothing);
    expect(find.text('Quick Modules'), findsNothing);
    await tester.ensureVisible(find.text('Annual Attendance'));
    await tester.tap(find.text('Annual Attendance'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Attendance records are not available yet.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Expense Summary'));
    await tester.tap(find.text('Expense Summary'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Expense records are not connected yet.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Daily Reports'));
    await tester.tap(find.text('Daily Reports'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Daily report records are not connected yet.'),
      findsOneWidget,
    );
    expect(find.byType(NavigationDestination), findsNWidgets(5));
    expect(service.permissionChecks, 2);
    expect(service.permissionRequests, 1);
    expect(service.locationReads, 1);
    expect(placeLookup.lookedUpLocation?.latitude, 33.6844);
    expect(placeLookup.lookedUpLocation?.longitude, 73.0479);

    await tester.tap(find.byType(NavigationDestination).at(2));
    await tester.pumpAndSettle();
    expect(find.text('Daily Sheet'), findsWidgets);
    expect(
      find.textContaining(
        'Published sheets could not be loaded: Shared published-sheet storage is not connected.',
      ),
      findsOneWidget,
    );
    expect(find.byType(NavigationDestination), findsNWidgets(5));

    await tester.tap(find.byType(NavigationDestination).at(3));
    await tester.pumpAndSettle();
    expect(find.text('Leave Management'), findsOneWidget);
    expect(find.text('Leave data unavailable'), findsOneWidget);

    await tester.tap(find.byType(NavigationDestination).at(4));
    await tester.pumpAndSettle();
    expect(find.text('Profile'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('permanently denied permission explains Android Settings', (
    tester,
  ) async {
    final service = _FakeLocationService(
      requestedPermission: LocationPermissionState.permanentlyDenied,
    );
    await _pumpDashboard(
      tester,
      service,
      _FakePlaceLookupService(const PlaceLookupResult()),
    );
    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();

    expect(find.text('Location Permission Required'), findsOneWidget);
    expect(find.textContaining('permanently denied'), findsOneWidget);
    expect(find.text('Open Android Settings'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNothing);
    expect(service.locationReads, 0);
    expect(service.appSettingsOpens, 0);
  });

  testWidgets('daily sheet downloads and offers open and share actions', (
    tester,
  ) async {
    final dailySheetService = _FakeDailySheetService();
    await _pumpDashboard(
      tester,
      _FakeLocationService(),
      _FakePlaceLookupService(const PlaceLookupResult()),
      dailySheetService: dailySheetService,
    );
    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NavigationDestination).at(2));
    await tester.pumpAndSettle();

    expect(dailySheetService.requestedEmployeeId, 'employee-42');
    await tester.tap(find.byTooltip('Download PDF'));
    await tester.pumpAndSettle();

    expect(
      dailySheetService.requestedFileName,
      '02-Dec-2026-Tentative-Sheet.pdf',
    );
    expect(find.text('PDF downloaded'), findsOneWidget);
    await tester.tap(find.text('Open PDF'));
    await tester.pumpAndSettle();
    expect(
      dailySheetService.openedUri,
      Uri.parse('content://downloads/test.pdf'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('daily sheet download reports failures without success state', (
    tester,
  ) async {
    await _pumpDashboard(
      tester,
      _FakeLocationService(),
      _FakePlaceLookupService(const PlaceLookupResult()),
      dailySheetService: _FakeDailySheetService(failDownload: true),
    );
    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NavigationDestination).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Download PDF'));
    await tester.pumpAndSettle();

    expect(find.text('PDF downloaded'), findsNothing);
    expect(
      find.text('Download failed: Storage is unavailable.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('attendance calendar maps approved leave and Sunday holiday codes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final firstOfMonth = DateTime(now.year, now.month, 1);
    final approvedDate = firstOfMonth.add(
      Duration(days: (DateTime.monday - firstOfMonth.weekday + 7) % 7),
    );
    final pendingDate = approvedDate.add(const Duration(days: 1));
    var sunday = firstOfMonth;
    while (sunday.weekday != DateTime.sunday) {
      sunday = sunday.add(const Duration(days: 1));
    }

    final approved = LeaveApplication(
      id: 'approved-cl-1',
      employeeId: 'employee-42',
      type: LeaveType.casual,
      fromDate: approvedDate,
      toDate: approvedDate,
      days: 0.5,
      reason: 'Personal appointment',
      submittedAt: now,
      status: LeaveStatus.approved,
      dayBreakdown: [
        LeaveDayBreakdown(date: approvedDate, part: LeaveDayPart.firstHalf),
      ],
    );
    final pending = LeaveApplication(
      id: 'pending-sl-1',
      employeeId: 'employee-42',
      type: LeaveType.sick,
      fromDate: pendingDate,
      toDate: pendingDate,
      days: 1,
      reason: 'Pending request',
      submittedAt: now,
      status: LeaveStatus.pending,
      dayBreakdown: [
        LeaveDayBreakdown(date: pendingDate, part: LeaveDayPart.fullDay),
      ],
    );
    final leaveService = _FakeLeaveManagementService(
      LeaveManagementOverview(
        balances: const [],
        applications: [approved, pending],
        policy: LeavePolicy(
          allowPastDates: true,
          weekendsCountAsLeave: false,
          holidaysCountAsLeave: false,
          allowPendingCancellation: true,
        ),
      ),
    );
    await _pumpDashboard(
      tester,
      _FakeLocationService(),
      _FakePlaceLookupService(const PlaceLookupResult()),
      leaveManagementService: leaveService,
    );
    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(
        ValueKey(
          'attendance-day-${approvedDate.year}-${approvedDate.month}-${approvedDate.day}',
        ),
      ),
    );
    await tester.tap(
      find.byKey(
        ValueKey(
          'attendance-day-${approvedDate.year}-${approvedDate.month}-${approvedDate.day}',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('CL · Casual Leave'), findsOneWidget);
    expect(find.text('First Half'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(
        ValueKey(
          'attendance-day-${pendingDate.year}-${pendingDate.month}-${pendingDate.day}',
        ),
      ),
    );
    await tester.tap(
      find.byKey(
        ValueKey(
          'attendance-day-${pendingDate.year}-${pendingDate.month}-${pendingDate.day}',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No Attendance Record'), findsWidgets);

    await tester.ensureVisible(
      find.byKey(
        ValueKey('attendance-day-${sunday.year}-${sunday.month}-${sunday.day}'),
      ),
    );
    await tester.tap(
      find.byKey(
        ValueKey('attendance-day-${sunday.year}-${sunday.month}-${sunday.day}'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('H · Holiday'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('skips the prompt when location is already allowed', (
    tester,
  ) async {
    final service = _FakeLocationService(
      permission: LocationPermissionState.granted,
    );
    await _pumpDashboard(
      tester,
      service,
      _FakePlaceLookupService(const PlaceLookupResult(cityName: 'Islamabad')),
    );

    expect(find.text('Location Access'), findsNothing);
    await tester.tap(find.text('Current GPS Location'));
    await tester.pumpAndSettle();
    expect(find.text('Location detected'), findsOneWidget);
    expect(service.permissionRequests, 0);
    expect(service.locationReads, 1);

    await tester.ensureVisible(find.byKey(const ValueKey('update-location')));
    await tester.tap(find.byKey(const ValueKey('update-location')));
    await tester.pumpAndSettle();

    expect(service.locationReads, 2);
    expect(find.text('Detected Location: Location name unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disabled GPS explains how to enable location services', (
    tester,
  ) async {
    final service = _FakeLocationService(
      permission: LocationPermissionState.granted,
      gpsEnabled: false,
    );
    await _pumpDashboard(
      tester,
      service,
      _FakePlaceLookupService(const PlaceLookupResult()),
    );
    expect(find.text('Location Access'), findsNothing);
    expect(find.text('GPS Is Disabled'), findsOneWidget);
    expect(find.textContaining('enable your phone’s GPS'), findsOneWidget);
    expect(find.text('Enable GPS'), findsOneWidget);
    expect(service.permissionRequests, 0);
    expect(service.locationReads, 0);
  });

  testWidgets('shows an honest fallback when no nearby place is mapped', (
    tester,
  ) async {
    final service = _FakeLocationService();
    await _pumpDashboard(
      tester,
      service,
      _FakePlaceLookupService(const PlaceLookupResult(cityName: 'Islamabad')),
    );
    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Current GPS Location'));
    await tester.pumpAndSettle();

    expect(
      find.text('Detected Location: Location name unavailable'),
      findsOneWidget,
    );
    expect(find.text('City: Islamabad'), findsOneWidget);
    expect(find.textContaining('33.684400'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders dashboard statistics from the employee data stream', (
    tester,
  ) async {
    final service = _FakeLocationService();
    final now = DateTime.now();
    final dataService = _FakeDashboardDataService(
      EmployeeDashboardData(
        attendance: AnnualAttendanceSummary(
          year: now.year,
          workingDays: 20,
          presentDays: 16,
          leaveDays: 1,
          halfDays: 2,
          lwpDays: 1,
          months: [
            MonthlyAttendanceSummary(
              month: now.month,
              workingDays: 5,
              presentDays: 4,
              leaveDays: 0,
              halfDays: 1,
              lwpDays: 0,
              records: [
                AttendanceHistoryRecord(
                  date: DateTime(now.year, now.month, 1),
                  status: AttendanceDayStatus.present,
                  checkInAt: DateTime(now.year, now.month, 1, 8),
                ),
              ],
            ),
          ],
        ),
        expenses: ExpenseSummary(
          monthToDateAmount: 2500,
          yearToDateAmount: 15800,
          claimsSubmitted: 5,
          approvedClaims: 3,
          pendingClaims: 1,
          rejectedClaims: 1,
          months: [MonthlyExpenseSummary(month: now.month, amount: 2500)],
          categories: [
            const ExpenseCategorySummary(category: 'Transport', amount: 2500),
          ],
          recentClaims: [
            ExpenseClaimSummary(
              title: 'Site travel',
              amount: 2500,
              submittedAt: DateTime(now.year, now.month, 2),
              status: ExpenseClaimStatus.pending,
              category: 'Transport',
            ),
          ],
        ),
        dailyReports: DailyReportSummary(
          reportsThisMonth: 2,
          reportsThisYear: 8,
          submittedReports: 6,
          pendingReports: 1,
          reviewedReports: 1,
          months: [MonthlyDailyReportSummary(month: now.month, reportCount: 2)],
          weeklyActivity: [
            DailyReportDayActivity(
              date: now.subtract(const Duration(days: 1)),
              reportCount: 1,
            ),
            DailyReportDayActivity(date: now, reportCount: 1),
          ],
          recentReports: [
            DailyReportItem(
              title: 'Site inspection',
              submittedAt: DateTime(now.year, now.month, 1),
              status: 'Submitted',
            ),
          ],
        ),
      ),
    );

    await _pumpDashboard(
      tester,
      service,
      _FakePlaceLookupService(const PlaceLookupResult()),
      dashboardDataService: dataService,
    );
    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();

    expect(dataService.requestedEmployeeId, 'employee-42');
    expect(dataService.requestedYear, now.year);
    expect(find.text('Today’s Attendance'), findsNothing);
    expect(find.text('Quick Modules'), findsNothing);
    expect(find.text('Annual Attendance'), findsOneWidget);
    expect(find.text('Expense Summary'), findsOneWidget);
    expect(find.text('Daily Reports'), findsOneWidget);
    expect(find.text('80%'), findsNothing);
    await tester.tap(find.text('Annual Attendance'));
    await tester.pumpAndSettle();
    expect(find.text('80%'), findsNWidgets(2));
    expect(find.text('Attendance history'), findsOneWidget);
    expect(find.byType(DropdownButton<int>), findsOneWidget);
    await tester.tap(find.text('Expense Summary'));
    await tester.pumpAndSettle();
    expect(find.text('PKR 2500'), findsNWidgets(2));
    expect(find.text('PKR 15800'), findsOneWidget);
    expect(find.text('Approved'), findsWidgets);
    expect(find.text('Pending'), findsWidgets);
    expect(find.text('Rejected'), findsWidgets);
    expect(find.text('Transport'), findsWidgets);
    expect(find.text('Site travel'), findsOneWidget);
    expect(find.byType(BarChart), findsWidgets);
    expect(find.byType(PieChart), findsWidgets);
    await tester.ensureVisible(find.text('Daily Reports'));
    await tester.tap(find.text('Daily Reports'));
    await tester.pumpAndSettle();
    expect(find.text('Submit Daily Report'), findsOneWidget);
    expect(find.text('Site inspection'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'work checkout collects expenses while standby skips the expense sheet',
    (tester) async {
      tester.view.physicalSize = const Size(400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _FakeLocationService();
      await _pumpDashboard(
        tester,
        service,
        _FakePlaceLookupService(
          const PlaceLookupResult(
            venueName: 'Test Landmark',
            areaName: 'DHA Phase II',
            cityName: 'Islamabad',
          ),
        ),
      );
      await tester.tap(find.text('Allow Location'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(NavigationDestination).at(1));
      await tester.pumpAndSettle();

      expect(find.text('My Attendance'), findsOneWidget);
      expect(find.text('Present'), findsWidgets);
      expect(find.text('Check In'), findsOneWidget);
      final attendanceTitleTop = tester
          .getTopLeft(find.text('My Attendance'))
          .dy;
      final actionCardTop = tester
          .getTopLeft(find.text('Today’s Attendance'))
          .dy;
      final calendarTitleTop = tester
          .getTopLeft(find.text('Attendance Calendar'))
          .dy;
      expect(attendanceTitleTop, lessThan(actionCardTop));
      expect(actionCardTop, lessThan(calendarTitleTop));

      await tester.ensureVisible(find.text('Check In'));
      await tester.tap(find.text('Check In'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Standby'), findsOneWidget);
      await tester.tap(find.text('Job'));
      await tester.pump(const Duration(milliseconds: 300));
      if (find.text('Late check-in').evaluate().isNotEmpty) {
        await tester.tap(find.text('Submit for approval'));
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.text('Confirm Check In'), findsOneWidget);
      await tester.tap(find.text('Check In').last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Check Out'), findsOneWidget);
      expect(service.locationReads, 2);

      await tester.ensureVisible(find.text('Check Out'));
      await tester.tap(find.text('Check Out'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Today’s Expenses'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.text('Submit Expenses & Check Out'));
      await tester.tap(find.text('Submit Expenses & Check Out'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Choose OPEX, CAPEX, or OTHER first.'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('expense-type-opex')),
      );
      await tester.tap(find.byKey(const ValueKey('expense-type-opex')));
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('add-expense')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
        find.byKey(const ValueKey('expense-site-0')),
        'Giga Mall Site',
      );
      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-0')),
        '1500',
      );
      await tester.tap(find.byKey(const ValueKey('expense-category-0')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Transport').last);
      await tester.pump(const Duration(milliseconds: 300));
      tester.testTextInput.hide();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('add-expense')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.drag(find.byType(ListView).last, const Offset(0, -350));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.byKey(const ValueKey('expense-site-1')));
      await tester.enterText(
        find.byKey(const ValueKey('expense-site-1')),
        'Islamabad Site',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('expense-amount-1')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-1')),
        '800',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('expense-category-1')),
      );
      await tester.tap(find.byKey(const ValueKey('expense-category-1')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Food').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.text('PKR 2300.00'));
      expect(find.text('PKR 2300.00'), findsOneWidget);
      await tester.ensureVisible(find.text('Submit Expenses & Check Out'));
      await tester.tap(find.text('Submit Expenses & Check Out'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Attach a JPG or PNG receipt for each expense.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Check Out Without Expenses'));
      await tester.tap(find.text('Check Out Without Expenses'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Expenses are recorded on this device only'),
        findsNothing,
      );
      expect(find.text('Checked Out'), findsOneWidget);
      expect(find.text('Check In Again'), findsOneWidget);
      expect(service.locationReads, 3);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('Check In Again'));
      await tester.tap(find.text('Check In Again'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Standby'));
      await tester.pump(const Duration(milliseconds: 300));
      if (find.text('Late check-in').evaluate().isNotEmpty) {
        await tester.tap(find.text('Submit for approval'));
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.text('Confirm Check In'), findsOneWidget);
      await tester.tap(find.text('Check In').last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Check Out'), findsOneWidget);
      expect(find.text('2 jobs today'), findsOneWidget);
      expect(service.locationReads, 4);

      await tester.ensureVisible(find.text('Check Out'));
      await tester.tap(find.text('Check Out'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Today’s Expenses'), findsNothing);
      expect(find.textContaining('Job 2 complete'), findsOneWidget);
      expect(find.text('2 jobs today'), findsOneWidget);
      expect(service.locationReads, 5);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('dashboard overview fits a compact Android screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _FakeLocationService();
    await _pumpDashboard(
      tester,
      service,
      _FakePlaceLookupService(const PlaceLookupResult()),
    );
    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();

    expect(find.text('Annual Attendance'), findsOneWidget);
    expect(find.text('Expense Summary'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('employee can edit personal profile fields', (tester) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final profileService = _FakeEmployeeProfileService();
    await _pumpDashboard(
      tester,
      _FakeLocationService(),
      _FakePlaceLookupService(const PlaceLookupResult()),
      profileService: profileService,
    );
    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NavigationDestination).at(4));
    await tester.pumpAndSettle();

    expect(find.text('Employee ID'), findsOneWidget);
    expect(find.text('employee-42'), findsOneWidget);
    expect(find.text('Ayesha Khan'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('profile-edit')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('profile-name-field')),
      'Ayesha Zahra',
    );
    await tester.enterText(
      find.byKey(const ValueKey('profile-phone-field')),
      '03001234567',
    );
    await tester.tap(find.byKey(const ValueKey('profile-save')));
    await tester.pumpAndSettle();

    expect(find.text('Ayesha Zahra'), findsOneWidget);
    expect(find.text('03001234567'), findsOneWidget);
    expect(find.text('Profile saved to your company account.'), findsOneWidget);
    expect(profileService.savedName, 'Ayesha Zahra');
    expect(profileService.savedPhone, '03001234567');
    expect(tester.takeException(), isNull);
  });
}
