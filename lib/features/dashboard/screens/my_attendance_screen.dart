import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../auth/models/auth_session.dart';
import '../models/employee_dashboard_data.dart';
import '../models/expense_claim.dart';
import '../models/employee_location.dart';
import '../models/leave_management_data.dart';
import '../models/offline_place.dart';
import '../services/employee_dashboard_data_service.dart';
import '../services/api_attendance_service.dart';
import '../services/api_expense_service.dart';
import '../services/leave_management_service.dart';
import '../services/location_service.dart';
import '../services/attendance_location_label.dart';
import '../services/offline_place_lookup_service.dart';

class MyAttendanceScreen extends StatefulWidget {
  const MyAttendanceScreen({
    super.key,
    required this.session,
    required this.dataService,
    required this.locationService,
    required this.placeLookupService,
    this.attendanceService = const ApiAttendanceService(),
    this.leaveManagementService = const UnconfiguredLeaveManagementService(),
    this.calendarPolicy = const AttendanceCalendarPolicy(),
  });

  final AuthSession session;
  final EmployeeDashboardDataService dataService;
  final LocationService locationService;
  final PlaceLookupService placeLookupService;
  final ApiAttendanceService attendanceService;
  final LeaveManagementService leaveManagementService;
  final AttendanceCalendarPolicy calendarPolicy;

  @override
  State<MyAttendanceScreen> createState() => _MyAttendanceScreenState();
}

class _MyAttendanceScreenState extends State<MyAttendanceScreen> {
  late DateTime _selectedMonth;
  late DateTime _selectedDate;
  late Stream<EmployeeDashboardData> _attendanceStream;
  StreamSubscription<LeaveManagementOverview>? _leaveSubscription;
  List<LeaveApplication> _approvedLeaves = const [];
  LeavePolicy? _leavePolicy;
  String? _leaveIntegrationError;
  String? _attendanceIntegrationError;
  bool _isWeekView = false;
  bool _isCapturingLocation = false;
  _LiveAttendance? _todayAttendance;
  final List<_LiveAttendance> _todaySessions = [];
  Timer? _workingTimer;
  DateTime _clock = DateTime.now();
  final List<_ExpenseEntry> _submittedExpenses = [];

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _selectedMonth = DateTime(today.year, today.month);
    _selectedDate = DateTime(today.year, today.month, today.day);
    _attendanceStream = _watchAttendance();
    _watchApprovedLeaves();
    unawaited(_restoreTodaySessions());
  }

  @override
  void didUpdateWidget(covariant MyAttendanceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.user.id != widget.session.user.id ||
        oldWidget.dataService != widget.dataService) {
      _attendanceStream = _watchAttendance();
    }
    if (oldWidget.leaveManagementService != widget.leaveManagementService ||
        oldWidget.session.user.id != widget.session.user.id) {
      _watchApprovedLeaves();
    }
  }

  @override
  void dispose() {
    _workingTimer?.cancel();
    _leaveSubscription?.cancel();
    super.dispose();
  }

  Stream<EmployeeDashboardData> _watchAttendance() {
    return widget.dataService.watchForEmployee(
      employeeId: widget.session.user.id,
      year: _selectedMonth.year,
    );
  }

  void _watchApprovedLeaves() {
    _leaveSubscription?.cancel();
    _leaveSubscription = widget.leaveManagementService
        .watchForEmployee(
          employeeId: widget.session.user.id,
          year: _selectedMonth.year,
        )
        .listen(
          (overview) {
            if (!mounted) return;
            setState(() {
              _approvedLeaves = overview.applications
                  .where(
                    (application) =>
                        application.employeeId == widget.session.user.id &&
                        application.status == LeaveStatus.approved,
                  )
                  .toList(growable: false);
              _leavePolicy = overview.policy;
              _leaveIntegrationError = null;
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _approvedLeaves = const [];
              _leavePolicy = null;
              _leaveIntegrationError = error.toString();
            });
          },
        );
  }

  Future<void> _restoreTodaySessions() async {
    try {
      final records = await widget.attendanceService.fetchToday();
      final sessions = records.map(_liveAttendanceFromJson).toList();
      if (sessions.any((session) => session == null)) {
        throw const ApiException('The attendance response was invalid.');
      }
      final restored = <_LiveAttendance>[];
      for (final session in sessions.cast<_LiveAttendance>()) {
        restored.add(await _withResolvedPlaces(session));
      }
      if (!mounted) return;
      setState(() {
        _todaySessions
          ..clear()
          ..addAll(restored);
        _todayAttendance = restored.isEmpty ? null : restored.last;
        _attendanceIntegrationError = null;
      });
      if (_todayAttendance?.checkOutAt == null && restored.isNotEmpty) {
        _workingTimer?.cancel();
        _clock = DateTime.now();
        _workingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() => _clock = DateTime.now());
        });
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _attendanceIntegrationError = error.message);
    }
  }

  _LiveAttendance? _liveAttendanceFromJson(Map<String, dynamic> json) {
    final checkInAt = DateTime.tryParse('${json['checkInAt']}')?.toLocal();
    if (checkInAt == null) return null;
    final checkInLocation = _employeeLocationFromJson(
      json['checkInLocation'],
      capturedAt: checkInAt,
    );
    if (checkInLocation == null) return null;
    final checkOutAt = json['checkOutAt'] == null
        ? null
        : DateTime.tryParse('${json['checkOutAt']}')?.toLocal();
    final checkOutLocation = json['checkOutLocation'] == null
        ? null
        : _employeeLocationFromJson(
            json['checkOutLocation'],
            capturedAt: checkOutAt ?? checkInAt,
          );
    final sessionType = json['sessionType'];
    if (sessionType != 'WS' && sessionType != 'SB' && sessionType != 'Normal') {
      return null;
    }
    return _LiveAttendance(
      checkInAt: checkInAt,
      checkInLocation: checkInLocation,
      checkInPlace: _placeFromLocation(json['checkInLocation']),
      companyCode: sessionType == 'SB'
          ? CompanyAttendanceCode.sb
          : CompanyAttendanceCode.ws,
      checkOutAt: checkOutAt,
      checkOutLocation: checkOutLocation,
      checkOutPlace: _placeFromLocation(json['checkOutLocation']),
    );
  }

  Future<_LiveAttendance> _withResolvedPlaces(_LiveAttendance session) async {
    final checkInName = await resolveAttendancePlace(
      address: session.checkInPlace?.primaryLabel,
      location: session.checkInLocation,
      places: widget.placeLookupService,
    );
    final checkOutName = session.checkOutLocation == null
        ? null
        : await resolveAttendancePlace(
            address: session.checkOutPlace?.primaryLabel,
            location: session.checkOutLocation,
            places: widget.placeLookupService,
          );
    return _LiveAttendance(
      checkInAt: session.checkInAt,
      checkInLocation: session.checkInLocation,
      checkInPlace: checkInName == null
          ? session.checkInPlace
          : PlaceLookupResult(venueName: checkInName),
      companyCode: session.companyCode,
      checkOutAt: session.checkOutAt,
      checkOutLocation: session.checkOutLocation,
      checkOutPlace: checkOutName == null
          ? session.checkOutPlace
          : PlaceLookupResult(venueName: checkOutName),
    );
  }

  PlaceLookupResult? _placeFromLocation(Object? value) {
    if (value is! Map) return null;
    return placeFromAttendanceAddress(value['address'] as String?);
  }

  EmployeeLocation? _employeeLocationFromJson(
    Object? value, {
    required DateTime capturedAt,
  }) {
    if (value is! Map) return null;
    final latitude = value['latitude'];
    final longitude = value['longitude'];
    if (latitude is! num || longitude is! num) return null;
    final accuracy = value['accuracy'];
    return EmployeeLocation(
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      accuracyMeters: accuracy is num ? accuracy.toDouble() : 0,
      capturedAt: capturedAt,
    );
  }

  void _moveMonth(int offset) {
    final next = DateTime(_selectedMonth.year, _selectedMonth.month + offset);
    final previousYear = _selectedMonth.year;
    setState(() {
      _selectedMonth = next;
      _selectedDate = DateTime(next.year, next.month, 1);
      if (next.year != previousYear) {
        _attendanceStream = _watchAttendance();
        _watchApprovedLeaves();
      }
    });
  }

  Future<void> _selectMonth() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final selected = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: DateTime(2010),
      lastDate: DateTime(now.year + 1, 12, 31),
      currentDate: today,
      helpText: 'SELECT ATTENDANCE MONTH',
    );
    if (!mounted || selected == null) return;
    final previousYear = _selectedMonth.year;
    setState(() {
      _selectedMonth = DateTime(selected.year, selected.month);
      _selectedDate = DateTime(selected.year, selected.month, selected.day);
      if (previousYear != selected.year) {
        _attendanceStream = _watchAttendance();
        _watchApprovedLeaves();
      }
    });
  }

  List<AttendanceHistoryRecord> _recordsFor(EmployeeDashboardData? data) {
    final start = _isWeekView ? _weekStart(_selectedDate) : _selectedMonth;
    final end = _isWeekView
        ? start.add(const Duration(days: 6))
        : DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0);
    bool isHoliday(DateTime date) =>
        widget.calendarPolicy.isHoliday(date) ||
        (_leavePolicy?.holidays.any((holiday) => _sameDay(holiday, date)) ??
            false);
    final records = <AttendanceHistoryRecord>[];
    for (final month
        in data?.attendance?.months ?? const <MonthlyAttendanceSummary>[]) {
      if (!_isWeekView && month.month != _selectedMonth.month) continue;
      records.addAll(
        month.records.where((record) {
          final day = _dayOnly(record.date);
          return !day.isBefore(start) && !day.isAfter(end);
        }),
      );
    }
    final todaySessions = _todaySessions
        .where(
          (session) =>
              session.checkInAt.year == _selectedMonth.year &&
              session.checkInAt.month == _selectedMonth.month,
        )
        .toList();
    if (todaySessions.isNotEmpty) {
      final first = todaySessions.first;
      final latest = todaySessions.last;
      AttendanceHistoryRecord? storedToday;
      for (final record in records) {
        if (_sameDay(record.date, first.checkInAt)) {
          storedToday = record;
          break;
        }
      }
      records.removeWhere((record) => _sameDay(record.date, first.checkInAt));
      records.add(
        AttendanceHistoryRecord(
          date: DateTime(
            first.checkInAt.year,
            first.checkInAt.month,
            first.checkInAt.day,
          ),
          status: latest.checkOutAt == null
              ? AttendanceDayStatus.checkedIn
              : AttendanceDayStatus.present,
          companyCode: first.companyCode,
          companyCodes: todaySessions
              .map((session) => session.companyCode)
              .toSet()
              .toList(),
          checkInAt: first.checkInAt,
          checkOutAt: latest.checkOutAt,
          checkInLocation: first.checkInLocation,
          checkOutLocation: latest.checkOutLocation,
          checkInLocationName:
              first.checkInPlace?.primaryLabel ??
              storedToday?.checkInLocationName,
          checkOutLocationName:
              latest.checkOutPlace?.primaryLabel ??
              storedToday?.checkOutLocationName,
        ),
      );
    }

    for (final application in _approvedLeaves) {
      for (final day in application.dayBreakdown) {
        final date = _dayOnly(day.date);
        final isShortTime = application.type == LeaveType.shortTime;
        if (date.isBefore(start) ||
            date.isAfter(end) ||
            (day.part == null && !isShortTime) ||
            records.any((record) => _sameDay(record.date, date)) ||
            (isHoliday(date) && _leavePolicy?.weekendsCountAsLeave != true)) {
          continue;
        }
        final isHalfDay = day.part != null && day.part != LeaveDayPart.fullDay;
        records.add(
          AttendanceHistoryRecord(
            employeeId: application.employeeId,
            date: date,
            status: isHalfDay
                ? AttendanceDayStatus.halfDay
                : AttendanceDayStatus.leave,
            companyCode: _companyCodeForLeave(application.type),
            halfDayPeriod: switch (day.part) {
              LeaveDayPart.firstHalf => AttendanceHalfDayPeriod.firstHalf,
              LeaveDayPart.secondHalf => AttendanceHalfDayPeriod.secondHalf,
              LeaveDayPart.fullDay || null => null,
            },
            approvedLeaveReference: application.id,
            leaveTypeLabel: application.type.label,
            shortTimeStartMinuteOfDay: application.startMinuteOfDay,
            shortTimeEndMinuteOfDay: application.endMinuteOfDay,
          ),
        );
      }
    }

    for (
      var date = start;
      !date.isAfter(end);
      date = date.add(const Duration(days: 1))
    ) {
      if (isHoliday(date) &&
          !records.any((record) => _sameDay(record.date, date))) {
        records.add(
          AttendanceHistoryRecord(
            date: date,
            status: AttendanceDayStatus.notCheckedIn,
            companyCode: CompanyAttendanceCode.h,
          ),
        );
      }
    }
    records.sort((a, b) => a.date.compareTo(b.date));
    return records;
  }

  _AttendanceStats _statistics(List<AttendanceHistoryRecord> records) {
    final start = _isWeekView ? _weekStart(_selectedDate) : _selectedMonth;
    final end = _isWeekView
        ? start.add(const Duration(days: 6))
        : DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0);
    final matchingRecords = records
        .where((record) {
          final date = DateTime(
            record.date.year,
            record.date.month,
            record.date.day,
          );
          return !date.isBefore(start) && !date.isAfter(end);
        })
        .toList(growable: false);
    int count(CompanyAttendanceCode code) => matchingRecords
        .where((record) => _attendanceCodesFor(record).contains(code))
        .map((record) => _dayKey(record.date))
        .toSet()
        .length;
    final totalCalendarDays = end.difference(start).inDays + 1;
    var workingDays = 0;
    final holidayDates = matchingRecords
        .where(
          (record) => _attendanceCodeFor(record) == CompanyAttendanceCode.h,
        )
        .map((record) => _dayKey(record.date))
        .toSet();
    for (
      var date = start;
      !date.isAfter(end);
      date = date.add(const Duration(days: 1))
    ) {
      if (widget.calendarPolicy.isWorkingDay(date) &&
          !holidayDates.contains(_dayKey(date))) {
        workingDays++;
      }
    }
    final legacyLeaveCount = matchingRecords
        .where(
          (record) =>
              record.status == AttendanceDayStatus.leave &&
              record.companyCode == null,
        )
        .length;
    return _AttendanceStats(
      totalCalendarDays: totalCalendarDays,
      present: count(CompanyAttendanceCode.ws),
      lwp: matchingRecords
          .where(
            (record) =>
                record.status == AttendanceDayStatus.lwp ||
                _attendanceCodesFor(record).contains(CompanyAttendanceCode.lwp),
          )
          .map((record) => _dayKey(record.date))
          .toSet()
          .length,
      casualLeave: count(CompanyAttendanceCode.cl),
      sickLeave: count(CompanyAttendanceCode.sl),
      extraordinaryLeave: count(CompanyAttendanceCode.eol),
      leave:
          count(CompanyAttendanceCode.cl) +
          count(CompanyAttendanceCode.sl) +
          count(CompanyAttendanceCode.lwp) +
          count(CompanyAttendanceCode.eol) +
          legacyLeaveCount,
      halfDay: matchingRecords
          .where((record) => record.status == AttendanceDayStatus.halfDay)
          .length,
      standby: count(CompanyAttendanceCode.sb),
      shortTimeLeave: count(CompanyAttendanceCode.stl),
      holidays: count(CompanyAttendanceCode.h),
      workingDays: workingDays,
    );
  }

  Future<({EmployeeLocation location, PlaceLookupResult? place})>
  _captureLocation() async {
    var permission = await widget.locationService.checkPermission();
    if (permission == LocationPermissionState.denied) {
      permission = await widget.locationService.requestPermission();
    }
    if (permission != LocationPermissionState.granted) {
      throw LocationAccessException(
        reason: permission == LocationPermissionState.permanentlyDenied
            ? LocationFailureReason.permissionPermanentlyDenied
            : LocationFailureReason.permissionDenied,
        message: permission == LocationPermissionState.permanentlyDenied
            ? 'Location permission is permanently denied. Enable it in app settings.'
            : 'Location permission is required to record attendance.',
      );
    }
    if (!await widget.locationService.isLocationServiceEnabled()) {
      throw const LocationAccessException(
        reason: LocationFailureReason.serviceDisabled,
        message: 'GPS is disabled. Enable location services and try again.',
      );
    }
    final location = await widget.locationService.getCurrentLocation();
    PlaceLookupResult? place;
    try {
      place = await widget.placeLookupService.lookup(location);
    } on OfflinePlaceDataException {
      place = null;
    }
    return (location: location, place: place);
  }

  Future<CompanyAttendanceCode?> _chooseSessionCode() =>
      showDialog<CompanyAttendanceCode>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Work assignment'),
          content: const Text('Choose Job or Standby for this check-in.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(CompanyAttendanceCode.sb),
              child: const Text('Standby'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(CompanyAttendanceCode.ws),
              child: const Text('Job'),
            ),
          ],
        ),
      );

  Future<void> _checkIn(List<AttendanceHistoryRecord> records) async {
    if (_isCapturingLocation) return;
    final current = _todayAttendance;
    if (current != null && current.checkOutAt == null) return;
    final now = DateTime.now();
    if (current != null && !_sameDay(current.checkInAt, now)) {
      setState(() {
        _todayAttendance = null;
        _todaySessions.clear();
      });
    }
    final hasTodaySession = _todaySessions.any(
      (session) => _sameDay(session.checkInAt, now),
    );
    if (!hasTodaySession) {
      final todayRecord = records.where((record) => _sameDay(record.date, now));
      if (todayRecord.any(
        (record) =>
            record.checkInAt != null && record.checkOutAt == null ||
            record.status == AttendanceDayStatus.checkedIn,
      )) {
        _showMessage('An attendance session is still open for today.');
        return;
      }
    }
    setState(() => _isCapturingLocation = true);
    try {
      final sessionCode = await _chooseSessionCode();
      if (!mounted || sessionCode == null) return;
      final minutesNow = DateTime.now().hour * 60 + DateTime.now().minute;
      final standby = sessionCode == CompanyAttendanceCode.sb;
      final needsApproval = standby
          ? minutesNow < 9 * 60 || minutesNow > 18 * 60
          : minutesNow > 11 * 60;
      if (needsApproval) {
        final allowLate = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Late check-in'),
            content: Text(
              standby
                  ? 'Standby check-in is 9:00 AM to 6:00 PM. Outside those hours this check-in needs GM or Director approval.'
                  : 'Attendance check-in is 9:00 AM to 11:00 AM. After 11:00 AM this check-in needs GM, Admin, or Director approval.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Submit for approval'),
              ),
            ],
          ),
        );
        if (!mounted || allowLate != true) return;
      }
      final capture = await _captureLocation();
      if (!mounted) return;
      final confirmed = await _confirmLocation(
        title: 'Confirm Check In',
        action: 'Check In',
        location: capture.location,
        place: capture.place,
      );
      if (!mounted || confirmed != true) return;
      final created = await widget.attendanceService.checkIn(
        location: capture.location,
        address: capture.place?.primaryLabel,
        sessionType: sessionCode == CompanyAttendanceCode.sb ? 'SB' : 'WS',
      );
      final session = _liveAttendanceFromJson(created);
      if (session == null) {
        throw const ApiException('The server returned an invalid check-in.');
      }
      setState(() {
        _todayAttendance = session;
        _todaySessions.add(session);
        _selectedDate = _dayOnly(session.checkInAt);
        _selectedMonth = DateTime(
          session.checkInAt.year,
          session.checkInAt.month,
        );
        _attendanceIntegrationError = null;
      });
      _workingTimer?.cancel();
      _clock = DateTime.now();
      _workingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _clock = DateTime.now());
      });
    } on LocationAccessException catch (error) {
      _showMessage(error.message);
    } on ApiException catch (error) {
      _showMessage(error.message);
    } finally {
      if (mounted) setState(() => _isCapturingLocation = false);
    }
  }

  Future<void> _checkOut() async {
    final current = _todayAttendance;
    if (_isCapturingLocation || current == null || current.checkOutAt != null) {
      return;
    }
    setState(() => _isCapturingLocation = true);
    try {
      final capture = await _captureLocation();
      if (!mounted) return;
      final submission = current.companyCode == CompanyAttendanceCode.sb
          ? const _CheckoutSubmission(expenses: [])
          : await showModalBottomSheet<_CheckoutSubmission>(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (context) => _CheckoutSheet(
                employeeId: widget.session.user.id,
                employeeName:
                    widget.session.user.displayName ??
                    widget.session.user.email,
                attendanceRecordId:
                    '${widget.session.user.id}-${current.checkInAt.microsecondsSinceEpoch}',
                attendanceDate: _dayOnly(current.checkInAt),
                workingDuration: DateTime.now().difference(current.checkInAt),
                location: capture.location,
                place: capture.place,
                expenseService: const ApiExpenseService(),
              ),
            );
      if (!mounted || submission == null) return;
      final stored = await widget.attendanceService.checkOut(
        location: capture.location,
        address: capture.place?.primaryLabel,
      );
      final completedSession = _liveAttendanceFromJson(stored);
      if (completedSession == null) {
        throw const ApiException('The server returned an invalid check-out.');
      }
      setState(() {
        _todayAttendance = completedSession;
        if (_todaySessions.isNotEmpty) {
          _todaySessions[_todaySessions.length - 1] = completedSession;
        }
        _submittedExpenses.addAll(submission.expenses);
        _attendanceIntegrationError = null;
      });
      _workingTimer?.cancel();
      _workingTimer = null;
      _showMessage(
        submission.expenses.isEmpty
            ? 'Checked out successfully.'
            : 'Checked out. Expense claims were submitted for review.',
      );
    } on LocationAccessException catch (error) {
      _showMessage(error.message);
    } on ApiException catch (error) {
      _showMessage(error.message);
    } finally {
      if (mounted) setState(() => _isCapturingLocation = false);
    }
  }

  Future<bool?> _confirmLocation({
    required String title,
    required String action,
    required EmployeeLocation location,
    required PlaceLookupResult? place,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: _LocationConfirmationDetails(location: location, place: place),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<EmployeeDashboardData>(
      stream: _attendanceStream,
      builder: (context, snapshot) {
        final records = _recordsFor(snapshot.data);
        final stats = _statistics(records);
        final visibleExpenses = _submittedExpenses
            .where(
              (expense) =>
                  expense.attendanceDate.year == _selectedMonth.year &&
                  expense.attendanceDate.month == _selectedMonth.month,
            )
            .toList();
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_attendanceIntegrationError != null)
                    MaterialBanner(
                      content: Text(_attendanceIntegrationError!),
                      leading: const Icon(Icons.error_outline_rounded),
                      actions: [
                        TextButton(
                          onPressed: _restoreTodaySessions,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  _MonthNavigation(
                    month: _selectedMonth,
                    onPrevious: () => _moveMonth(-1),
                    onNext: () => _moveMonth(1),
                    onSelect: _selectMonth,
                  ),
                  const SizedBox(height: 14),
                  _SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'My Attendance',
                                    style: TextStyle(
                                      color: AppColors.white,
                                      fontSize: 21,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Attendance Status Breakdown',
                                    style: TextStyle(
                                      color: AppColors.white.withValues(
                                        alpha: 0.58,
                                      ),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SegmentedButton<bool>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(value: true, label: Text('Week')),
                                ButtonSegment(
                                  value: false,
                                  label: Text('Month'),
                                ),
                              ],
                              selected: {_isWeekView},
                              onSelectionChanged: (value) => setState(() {
                                _isWeekView = value.first;
                              }),
                              style: ButtonStyle(
                                visualDensity: VisualDensity.compact,
                                textStyle: const WidgetStatePropertyAll(
                                  TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            const Icon(
                              Icons.event_outlined,
                              size: 17,
                              color: AppColors.primaryPurple,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _isWeekView
                                  ? _weekLabel(_selectedDate)
                                  : _monthLabel(_selectedMonth),
                              style: TextStyle(
                                color: AppColors.white.withValues(alpha: 0.82),
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        GridView.count(
                          crossAxisCount: 2,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 1.8,
                          children: [
                            _StatCard(
                              title: 'Present',
                              value: stats.present,
                              icon: Icons.check_circle_outline_rounded,
                              color: const Color(0xFF31C982),
                              tint: const Color(0xFF143629),
                            ),
                            _StatCard(
                              title: 'LWP',
                              value: stats.lwp,
                              icon: Icons.cancel_outlined,
                              color: const Color(0xFFFF6474),
                              tint: const Color(0xFF3B2025),
                            ),
                            _StatCard(
                              title: 'Leave',
                              value: stats.leave,
                              icon: Icons.event_busy_outlined,
                              color: const Color(0xFFBD83F2),
                              tint: const Color(0xFF31213D),
                            ),
                            _StatCard(
                              title: 'Half Day',
                              value: stats.halfDay,
                              icon: Icons.timelapse_rounded,
                              color: const Color(0xFF64B5F6),
                              tint: const Color(0xFF1E3040),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _AttendanceProgress(stats: stats),
                        if (snapshot.hasError) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Attendance records could not be loaded: '
                            '${snapshot.error}',
                            style: const TextStyle(
                              color: Color(0xFFFF8D8D),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _AttendanceActionCard(
                    attendance: _attendanceForAction,
                    sessionCount: _todaySessions
                        .where(
                          (session) =>
                              _sameDay(session.checkInAt, DateTime.now()),
                        )
                        .length,
                    totalWorkingTime: _currentJobDuration(),
                    isBusy: _isCapturingLocation,
                    onCheckIn: () => _checkIn(records),
                    onCheckOut: _checkOut,
                  ),
                  const SizedBox(height: 14),
                  _AttendanceTimeline(
                    isWeekView: _isWeekView,
                    selectedDate: _selectedDate,
                    selectedMonth: _selectedMonth,
                    records: records,
                    policy: widget.calendarPolicy,
                    onSelectDate: (date) =>
                        setState(() => _selectedDate = date),
                  ),
                  const SizedBox(height: 14),
                  _CompanyAttendanceSummary(stats: stats),
                  if (_leaveIntegrationError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Approved leave data is unavailable: '
                      '$_leaveIntegrationError',
                      style: const TextStyle(
                        color: Color(0xFFFFB454),
                        fontSize: 11,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _SelectedDayDetails(
                    date: _selectedDate,
                    record: _recordForDate(records, _selectedDate),
                    live:
                        _sameDay(
                          _selectedDate,
                          _todayAttendance?.checkInAt ?? DateTime(1),
                        )
                        ? _todayAttendance
                        : null,
                    sessions: _todaySessions
                        .where(
                          (session) =>
                              _sameDay(session.checkInAt, _selectedDate),
                        )
                        .toList(),
                    clock: _clock,
                  ),
                  if (visibleExpenses.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _ExpenseHistoryCard(expenses: visibleExpenses),
                  ],
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () => _openHistory(records),
                    icon: const Icon(Icons.history_rounded),
                    label: const Text('Open Attendance History'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.white,
                      side: BorderSide(
                        color: AppColors.primaryPurple.withValues(alpha: 0.7),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      snapshot.data == null) ...[
                    const SizedBox(height: 12),
                    const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primaryPurple,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Duration _currentJobDuration() {
    final current = _attendanceForAction;
    if (current == null) return Duration.zero;
    final elapsed = (current.checkOutAt ?? _clock).difference(current.checkInAt);
    return elapsed.isNegative ? Duration.zero : elapsed;
  }

  _LiveAttendance? get _attendanceForAction {
    final current = _todayAttendance;
    if (current == null) return null;
    return current.checkOutAt == null ||
            _sameDay(current.checkOutAt!, DateTime.now())
        ? current
        : null;
  }

  void _openHistory(List<AttendanceHistoryRecord> records) {
    final start = _isWeekView ? _weekStart(_selectedDate) : _selectedMonth;
    final end = _isWeekView
        ? start.add(const Duration(days: 6))
        : DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0);
    final filtered = records.where((record) {
      final date = _dayOnly(record.date);
      return !date.isBefore(start) && !date.isAfter(end);
    }).toList()..sort((a, b) => b.date.compareTo(a.date));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _HistorySheet(records: filtered),
    );
  }
}

class _MonthNavigation extends StatelessWidget {
  const _MonthNavigation({
    required this.month,
    required this.onPrevious,
    required this.onNext,
    required this.onSelect,
  });

  final DateTime month;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _MonthArrow(icon: Icons.chevron_left_rounded, onPressed: onPrevious),
        Expanded(
          child: InkWell(
            onTap: onSelect,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
              decoration: BoxDecoration(
                color: AppColors.darkSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: .08)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.calendar_month_outlined,
                    size: 18,
                    color: AppColors.primaryPurple,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _monthLabel(month),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.white,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 19,
                    color: AppColors.white,
                  ),
                ],
              ),
            ),
          ),
        ),
        _MonthArrow(icon: Icons.chevron_right_rounded, onPressed: onNext),
      ],
    );
  }
}

class _MonthArrow extends StatelessWidget {
  const _MonthArrow({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: icon == Icons.chevron_left_rounded
        ? 'Previous month'
        : 'Next month',
    icon: Icon(icon, color: AppColors.white),
  );
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.darkSurface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
    ),
    child: child,
  );
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.tint,
  });

  final String title;
  final int value;
  final IconData icon;
  final Color color;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    decoration: BoxDecoration(
      color: tint.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: color.withValues(alpha: 0.24)),
    ),
    child: Row(
      children: [
        Container(
          width: 35,
          height: 35,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: color, size: 19),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$value',
                style: TextStyle(
                  color: color,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.7),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _AttendanceProgress extends StatelessWidget {
  const _AttendanceProgress({required this.stats});
  final _AttendanceStats stats;

  @override
  Widget build(BuildContext context) {
    final presentPercent = stats.workingDays == 0
        ? 0.0
        : (stats.present * 100 / stats.workingDays).clamp(0, 100);
    final attendancePercent = stats.workingDays == 0
        ? 0.0
        : ((stats.present + stats.halfDay * 0.5) * 100 / stats.workingDays)
              .clamp(0, 100);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _ProgressLabel(
                title: 'Working days',
                value: '${stats.workingDays}',
              ),
            ),
            Expanded(
              child: _ProgressLabel(
                title: 'Attendance',
                value: '${attendancePercent.toStringAsFixed(0)}%',
                alignEnd: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 11),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: attendancePercent / 100,
            minHeight: 8,
            backgroundColor: AppColors.white.withValues(alpha: 0.09),
            valueColor: const AlwaysStoppedAnimation(AppColors.primaryPurple),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Present days: ${presentPercent.toStringAsFixed(0)}% of working days',
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.58),
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}

class _ProgressLabel extends StatelessWidget {
  const _ProgressLabel({
    required this.title,
    required this.value,
    this.alignEnd = false,
  });
  final String title;
  final String value;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: alignEnd
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.58),
          fontSize: 11,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        style: const TextStyle(
          color: AppColors.white,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _AttendanceTimeline extends StatelessWidget {
  const _AttendanceTimeline({
    required this.isWeekView,
    required this.selectedDate,
    required this.selectedMonth,
    required this.records,
    required this.policy,
    required this.onSelectDate,
  });

  final bool isWeekView;
  final DateTime selectedDate;
  final DateTime selectedMonth;
  final List<AttendanceHistoryRecord> records;
  final AttendanceCalendarPolicy policy;
  final ValueChanged<DateTime> onSelectDate;

  @override
  Widget build(BuildContext context) {
    final dates = isWeekView
        ? List.generate(
            7,
            (index) => _weekStart(selectedDate).add(Duration(days: index)),
          )
        : List.generate(
            DateTime(selectedMonth.year, selectedMonth.month + 1, 0).day,
            (index) =>
                DateTime(selectedMonth.year, selectedMonth.month, index + 1),
          );
    final leadingDays = isWeekView
        ? 0
        : DateTime(selectedMonth.year, selectedMonth.month).weekday - 1;
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Attendance Calendar',
            style: TextStyle(
              color: AppColors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 13),
          Row(
            children: [
              for (final day in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Center(
                    child: Text(
                      day,
                      style: TextStyle(color: Colors.white54, fontSize: 10),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: dates.length + leadingDays,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 5,
              crossAxisSpacing: 2,
              childAspectRatio: 0.82,
            ),
            itemBuilder: (context, index) {
              if (index < leadingDays) return const SizedBox.shrink();
              final date = dates[index - leadingDays];
              final record = _recordForDate(records, date);
              final statusColor = _statusColor(
                record?.status,
                code: record?.companyCode,
              );
              final isSelected = _sameDay(date, selectedDate);
              final isWeekend = !policy.isWorkingDay(date);
              final onApprovedLeave = _isApprovedLeaveDay(record);
              return InkWell(
                key: ValueKey('attendance-day-${_dayKey(date)}'),
                onTap: () => onSelectDate(date),
                borderRadius: BorderRadius.circular(12),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    color: onApprovedLeave
                        ? const Color(0xFFE53935).withValues(alpha: 0.72)
                        : isSelected
                        ? AppColors.primaryPurple.withValues(alpha: 0.26)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    border: isSelected
                        ? Border.all(color: AppColors.primaryPurple)
                        : onApprovedLeave
                        ? Border.all(color: const Color(0xFFFF8A80))
                        : null,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${date.day}',
                        style: TextStyle(
                          color: isWeekend
                              ? AppColors.white.withValues(alpha: 0.38)
                              : AppColors.white.withValues(alpha: 0.85),
                          fontSize: 11,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _calendarCodeLabel(record),
                        maxLines: 1,
                        style: TextStyle(
                          color:
                              statusColor ??
                              AppColors.white.withValues(alpha: 0.28),
                          fontSize: 7,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 13,
            runSpacing: 8,
            children: [
              _LegendDot(label: 'WS · Present', color: Color(0xFF31C982)),
              _LegendDot(label: 'LWP', color: Color(0xFFBD83F2)),
              _LegendDot(label: 'CL', color: Color(0xFFF2C14E)),
              _LegendDot(label: 'SL', color: Color(0xFFE8943A)),
              _LegendDot(label: 'EOL', color: Color(0xFFE56B8A)),
              _LegendDot(label: 'Half Day / STL', color: Color(0xFF64B5F6)),
              _LegendDot(label: 'H · Holiday', color: Color(0xFF8A8A92)),
              _LegendDot(label: 'SB · Standby', color: Color(0xFFFFB454)),
              _LegendDot(
                label: 'Weekend · No record',
                color: Color(0xFF65656A),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.58),
          fontSize: 9,
        ),
      ),
    ],
  );
}

class _CompanyAttendanceSummary extends StatelessWidget {
  const _CompanyAttendanceSummary({required this.stats});

  final _AttendanceStats stats;

  @override
  Widget build(BuildContext context) => _SectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Attendance Summary',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${stats.totalCalendarDays} calendar days · '
          '${stats.workingDays} scheduled working days',
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.55),
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 14),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 2.15,
          children: [
            _SummaryMetric('WS · Present', stats.present),
            _SummaryMetric('LWP', stats.lwp),
            _SummaryMetric('CL · Casual', stats.casualLeave),
            _SummaryMetric('SL · Sick', stats.sickLeave),
            _SummaryMetric('EOL', stats.extraordinaryLeave),
            _SummaryMetric('Half days', stats.halfDay),
            _SummaryMetric('SB · Standby', stats.standby),
            _SummaryMetric('STL', stats.shortTimeLeave),
            _SummaryMetric('H · Holidays', stats.holidays),
          ],
        ),
        Text(
          'Unrecorded days are not classified as LWP.',
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.48),
            fontSize: 10,
          ),
        ),
      ],
    ),
  );
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric(this.label, this.value);

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$value',
          style: const TextStyle(
            color: AppColors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.55),
            fontSize: 9,
          ),
        ),
      ],
    ),
  );
}

class _SelectedDayDetails extends StatelessWidget {
  const _SelectedDayDetails({
    required this.date,
    required this.record,
    required this.live,
    required this.sessions,
    required this.clock,
  });

  final DateTime date;
  final AttendanceHistoryRecord? record;
  final _LiveAttendance? live;
  final List<_LiveAttendance> sessions;
  final DateTime clock;

  @override
  Widget build(BuildContext context) {
    final status = live != null
        ? (live!.checkOutAt == null
              ? AttendanceDayStatus.checkedIn
              : AttendanceDayStatus.present)
        : record?.status;
    final checkIn = live?.checkInAt ?? record?.checkInAt;
    final checkOut = live?.checkOutAt ?? record?.checkOutAt;
    final checkInLocation = live?.checkInLocation;
    final stlStart = record?.shortTimeStartMinuteOfDay;
    final stlEnd = record?.shortTimeEndMinuteOfDay;
    final attendanceCodes = record == null
        ? const <CompanyAttendanceCode>[]
        : _attendanceCodesFor(record!);
    final companyCode = record == null ? null : _attendanceCodeFor(record!);
    final statusLabel = status == AttendanceDayStatus.halfDay
        ? 'Half Day${record?.leaveTypeLabel == null ? '' : ' · ${record!.leaveTypeLabel}'}'
        : attendanceCodes.isNotEmpty
        ? attendanceCodes.map((code) => code.label).join(' / ')
        : companyCode?.label ??
              record?.leaveTypeLabel ??
              (status?.label ?? 'No Attendance Record');
    final duration = live != null
        ? (live!.checkOutAt ?? clock).difference(live!.checkInAt)
        : checkIn != null && checkOut != null
        ? checkOut.difference(checkIn)
        : null;
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _fullDate(date),
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _StatusPill(
                label: statusLabel,
                color:
                    _statusColor(status, code: companyCode) ??
                    const Color(0xFF65656A),
              ),
            ],
          ),
          const SizedBox(height: 13),
          _DetailRow(
            icon: Icons.fact_check_outlined,
            label: 'Attendance status',
            value: attendanceCodes.isNotEmpty
                ? attendanceCodes
                      .map((code) => '${code.code} · ${code.label}')
                      .join('  |  ')
                : companyCode == null
                ? (statusLabel == 'No Attendance Record'
                      ? statusLabel
                      : '$statusLabel · code unavailable')
                : '${companyCode.code} · ${companyCode.label}',
          ),
          if (record?.leaveTypeLabel != null)
            _DetailRow(
              icon: Icons.event_busy_outlined,
              label: 'Approved leave',
              value: record!.leaveTypeLabel!,
            ),
          if (stlStart != null && stlEnd != null)
            _DetailRow(
              icon: Icons.schedule_rounded,
              label: 'Approved STL time',
              value:
                  '${_minuteTimeLabel(stlStart)} – '
                  '${_minuteTimeLabel(stlEnd)}',
            ),
          if (record?.halfDayPeriod != null)
            _DetailRow(
              icon: Icons.timelapse_rounded,
              label: 'Half-day period',
              value: record!.halfDayPeriod == AttendanceHalfDayPeriod.firstHalf
                  ? 'First Half'
                  : 'Second Half',
            ),
          if (record?.remarks != null && record!.remarks!.isNotEmpty)
            _DetailRow(
              icon: Icons.notes_rounded,
              label: 'Remarks',
              value: record!.remarks!,
            ),
          if (record?.approvedLeaveReference != null)
            _DetailRow(
              icon: Icons.link_rounded,
              label: 'Leave reference',
              value: record!.approvedLeaveReference!,
            ),
          const SizedBox(height: 6),
          if (record == null && live == null && sessions.isEmpty)
            Text(
              'No attendance record for this date.',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.58),
                fontSize: 12,
              ),
            )
          else if (sessions.isNotEmpty) ...[
            for (var index = 0; index < sessions.length; index++)
              _AttendanceSessionDetails(
                session: sessions[index],
                number: index + 1,
                clock: clock,
              ),
            _DetailRow(
              icon: Icons.work_outline_rounded,
              label: 'Total WS time',
              value: _durationLabel(
                sessions
                    .where(
                      (session) =>
                          session.companyCode == CompanyAttendanceCode.ws,
                    )
                    .fold(
                      Duration.zero,
                      (total, session) =>
                          total +
                          (session.checkOutAt ?? clock).difference(
                            session.checkInAt,
                          ),
                    ),
              ),
            ),
            _DetailRow(
              icon: Icons.hourglass_bottom_rounded,
              label: 'Total SB time',
              value: _durationLabel(
                sessions
                    .where(
                      (session) =>
                          session.companyCode == CompanyAttendanceCode.sb,
                    )
                    .fold(
                      Duration.zero,
                      (total, session) =>
                          total +
                          (session.checkOutAt ?? clock).difference(
                            session.checkInAt,
                          ),
                    ),
              ),
            ),
            _DetailRow(
              icon: Icons.timelapse_rounded,
              label: 'Total attendance time',
              value: _durationLabel(
                sessions.fold(
                  Duration.zero,
                  (total, session) =>
                      total +
                      (session.checkOutAt ?? clock).difference(
                        session.checkInAt,
                      ),
                ),
              ),
            ),
          ] else ...[
            _DetailRow(
              icon: Icons.login_rounded,
              label: 'Check-in',
              value: checkIn == null ? 'Not recorded' : _timeLabel(checkIn),
            ),
            _DetailRow(
              icon: Icons.logout_rounded,
              label: 'Check-out',
              value: checkOut == null ? 'Not recorded' : _timeLabel(checkOut),
            ),
            _DetailRow(
              icon: Icons.timelapse_rounded,
              label: 'Working hours',
              value: duration == null
                  ? 'Not available'
                  : _durationLabel(duration),
            ),
            _DetailRow(
              icon: Icons.location_on_outlined,
              label: 'Check-in location',
              value: _historyLocation(
                live?.checkInPlace?.primaryLabel ?? record?.checkInLocationName,
                checkInLocation ?? record?.checkInLocation,
              ),
            ),
            if (live?.checkOutAt != null || record?.checkOutAt != null)
              _DetailRow(
                icon: Icons.place_outlined,
                label: 'Check-out location',
                value: _historyLocation(
                  live?.checkOutPlace?.primaryLabel ??
                      record?.checkOutLocationName,
                  live?.checkOutLocation ?? record?.checkOutLocation,
                ),
              ),
            if (checkInLocation != null || record?.checkInLocation != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'GPS in ${(checkInLocation ?? record!.checkInLocation!).latitude.toStringAsFixed(5)}, '
                  '${(checkInLocation ?? record!.checkInLocation!).longitude.toStringAsFixed(5)} · '
                  '±${(checkInLocation ?? record!.checkInLocation!).accuracyMeters.toStringAsFixed(0)} m',
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.48),
                    fontSize: 10,
                  ),
                ),
              ),
            if ((live?.checkOutLocation ?? record?.checkOutLocation) != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'GPS out ${(live?.checkOutLocation ?? record!.checkOutLocation!).latitude.toStringAsFixed(5)}, '
                  '${(live?.checkOutLocation ?? record!.checkOutLocation!).longitude.toStringAsFixed(5)} · '
                  '±${(live?.checkOutLocation ?? record!.checkOutLocation!).accuracyMeters.toStringAsFixed(0)} m',
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.48),
                    fontSize: 10,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _AttendanceSessionDetails extends StatelessWidget {
  const _AttendanceSessionDetails({
    required this.session,
    required this.number,
    required this.clock,
  });

  final _LiveAttendance session;
  final int number;
  final DateTime clock;

  @override
  Widget build(BuildContext context) {
    final isActive = session.checkOutAt == null;
    final duration = (session.checkOutAt ?? clock).difference(
      session.checkInAt,
    );
    final checkInLocation = session.checkInLocation;
    final checkOutLocation = session.checkOutLocation;
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AppColors.white.withValues(alpha: 0.07)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Job $number',
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _StatusPill(
                label: isActive ? 'In Progress' : 'Complete',
                color: isActive
                    ? AppColors.primaryPurple
                    : const Color(0xFF31C982),
              ),
            ],
          ),
          _DetailRow(
            icon: Icons.work_outline_rounded,
            label: 'Job status',
            value: '${session.companyCode.code} · ${session.companyCode.label}',
          ),
          _DetailRow(
            icon: Icons.login_rounded,
            label: 'Check-in',
            value: _timeLabel(session.checkInAt),
          ),
          _DetailRow(
            icon: Icons.logout_rounded,
            label: 'Check-out',
            value: session.checkOutAt == null
                ? 'Not recorded'
                : _timeLabel(session.checkOutAt!),
          ),
          _DetailRow(
            icon: Icons.timelapse_rounded,
            label: 'Working hours',
            value: _durationLabel(duration),
          ),
          _DetailRow(
            icon: Icons.location_on_outlined,
            label: 'Check-in location',
            value: session.checkInPlace?.primaryLabel ?? 'Location unavailable',
          ),
          if (session.checkOutAt != null)
            _DetailRow(
              icon: Icons.place_outlined,
              label: 'Check-out location',
              value:
                  session.checkOutPlace?.primaryLabel ?? 'Location unavailable',
            ),
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                'GPS ${checkInLocation.latitude.toStringAsFixed(5)}, '
                '${checkInLocation.longitude.toStringAsFixed(5)} · '
                '±${checkInLocation.accuracyMeters.toStringAsFixed(0)} m'
                '${checkOutLocation == null ? '' : '  |  Out: '
                          '${checkOutLocation.latitude.toStringAsFixed(5)}, '
                          '${checkOutLocation.longitude.toStringAsFixed(5)} · '
                          '±${checkOutLocation.accuracyMeters.toStringAsFixed(0)} m'}',
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.48),
                  fontSize: 9,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Row(
      children: [
        Icon(icon, size: 15, color: AppColors.primaryPurple),
        const SizedBox(width: 8),
        SizedBox(
          width: 112,
          child: Text(
            label,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.55),
              fontSize: 11,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(color: AppColors.white, fontSize: 11),
          ),
        ),
      ],
    ),
  );
}

class _AttendanceActionCard extends StatelessWidget {
  const _AttendanceActionCard({
    required this.attendance,
    required this.sessionCount,
    required this.totalWorkingTime,
    required this.isBusy,
    required this.onCheckIn,
    required this.onCheckOut,
  });

  final _LiveAttendance? attendance;
  final int sessionCount;
  final Duration totalWorkingTime;
  final bool isBusy;
  final VoidCallback onCheckIn;
  final VoidCallback onCheckOut;

  @override
  Widget build(BuildContext context) {
    final live = attendance;
    final checkOutAt = live?.checkOutAt;
    final checkedOut = checkOutAt != null;
    final checkedIn = live != null && !checkedOut;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF382047), Color(0xFF21152B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.primaryPurple.withValues(alpha: 0.43),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.fingerprint_rounded,
                color: AppColors.primaryPurple,
                size: 24,
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Today’s Attendance',
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (checkedIn || checkedOut)
                _StatusPill(
                  label: checkedOut ? 'Checked Out' : 'Checked In',
                  color: const Color(0xFF31C982),
                ),
            ],
          ),
          const SizedBox(height: 13),
          if (live == null) ...[
            Text(
              'Record your start time with a fresh GPS fix.',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.63),
                fontSize: 12,
              ),
            ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: _SmallMetric(
                    label: 'CHECK IN',
                    value: _timeLabel(live.checkInAt),
                  ),
                ),
                Expanded(
                  child: _SmallMetric(
                    label: 'WORKING TIME',
                    value: _durationLabel(totalWorkingTime),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (sessionCount > 1) ...[
              Text(
                '$sessionCount jobs today',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.55),
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              live.checkInPlace?.primaryLabel ?? 'Location name unavailable',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.65),
                fontSize: 11,
              ),
            ),
          ],
          const SizedBox(height: 15),
          if (checkedOut)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF143629),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Job $sessionCount complete · '
                    '${_timeLabel(checkOutAt)}. You can check in again '
                    'when you start your next job.',
                    style: const TextStyle(
                      color: Color(0xFF7DE0B0),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: isBusy ? null : onCheckIn,
                  icon: isBusy
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login_rounded),
                  label: Text(
                    isBusy ? 'Getting GPS location…' : 'Check In Again',
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryPurple,
                    foregroundColor: AppColors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    textStyle: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                ),
              ],
            )
          else
            FilledButton.icon(
              onPressed: isBusy ? null : (checkedIn ? onCheckOut : onCheckIn),
              icon: isBusy
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      checkedIn ? Icons.logout_rounded : Icons.login_rounded,
                    ),
              label: Text(
                isBusy
                    ? 'Getting GPS location…'
                    : checkedIn
                    ? 'Check Out'
                    : 'Check In',
              ),
              style: FilledButton.styleFrom(
                backgroundColor: checkedIn
                    ? const Color(0xFFB63D4D)
                    : AppColors.primaryPurple,
                foregroundColor: AppColors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                textStyle: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SmallMetric extends StatelessWidget {
  const _SmallMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.48),
          fontSize: 9,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(
          color: AppColors.white,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w700),
    ),
  );
}

class _LocationConfirmationDetails extends StatelessWidget {
  const _LocationConfirmationDetails({
    required this.location,
    required this.place,
  });
  final EmployeeLocation location;
  final PlaceLookupResult? place;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        place?.primaryLabel ?? 'Location name unavailable',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      if (place?.areaName != null) Text('Area: ${place!.areaName}'),
      if (place?.cityName != null) Text('City: ${place!.cityName}'),
      const SizedBox(height: 10),
      Text(
        'Latitude  ${location.latitude.toStringAsFixed(6)}\n'
        'Longitude ${location.longitude.toStringAsFixed(6)}\n'
        'GPS accuracy  ±${location.accuracyMeters.toStringAsFixed(1)} m\n'
        'GPS time  ${_dateTimeLabel(location.capturedAt)}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 8),
      const Text('Submit this actual GPS location for attendance?'),
    ],
  );
}

class _HistorySheet extends StatelessWidget {
  const _HistorySheet({required this.records});
  final List<AttendanceHistoryRecord> records;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.75,
      ),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
      decoration: const BoxDecoration(
        color: AppColors.darkSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Attendance History',
            style: TextStyle(
              color: AppColors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: records.isEmpty
                ? Center(
                    child: Text(
                      'No attendance records are available for this period.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.white.withValues(alpha: 0.6),
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: records.length,
                    separatorBuilder: (_, _) =>
                        Divider(color: AppColors.white.withValues(alpha: 0.08)),
                    itemBuilder: (context, index) =>
                        _HistoryRecordTile(record: records[index]),
                  ),
          ),
        ],
      ),
    ),
  );
}

class _HistoryRecordTile extends StatelessWidget {
  const _HistoryRecordTile({required this.record});
  final AttendanceHistoryRecord record;

  @override
  Widget build(BuildContext context) {
    final duration = record.checkInAt != null && record.checkOutAt != null
        ? record.checkOutAt!.difference(record.checkInAt!)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: (_statusColor(record.status) ?? Colors.grey).withValues(
                alpha: 0.15,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.event_available_outlined,
              color: _statusColor(record.status) ?? Colors.grey,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _fullDate(record.date),
                  style: const TextStyle(
                    color: AppColors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'In ${record.checkInAt == null ? '—' : _timeLabel(record.checkInAt!)}'
                  '  ·  Out ${record.checkOutAt == null ? '—' : _timeLabel(record.checkOutAt!)}',
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.57),
                    fontSize: 10,
                  ),
                ),
                if (record.checkInAt != null ||
                    record.checkInLocation != null ||
                    record.checkOutLocation != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'In: ${_historyLocation(record.checkInLocationName, record.checkInLocation)}',
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.46),
                      fontSize: 9,
                    ),
                  ),
                  Text(
                    'Out: ${_historyLocation(record.checkOutLocationName, record.checkOutLocation)}',
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.46),
                      fontSize: 9,
                    ),
                  ),
                  if (record.checkInLocation != null)
                    Text(
                      'GPS in ${record.checkInLocation!.latitude.toStringAsFixed(5)}, '
                      '${record.checkInLocation!.longitude.toStringAsFixed(5)}'
                      ' · ±${record.checkInLocation!.accuracyMeters.toStringAsFixed(0)} m',
                      style: TextStyle(
                        color: AppColors.white.withValues(alpha: 0.4),
                        fontSize: 9,
                      ),
                    ),
                  if (record.checkOutLocation != null)
                    Text(
                      'GPS out ${record.checkOutLocation!.latitude.toStringAsFixed(5)}, '
                      '${record.checkOutLocation!.longitude.toStringAsFixed(5)}'
                      ' · ±${record.checkOutLocation!.accuracyMeters.toStringAsFixed(0)} m',
                      style: TextStyle(
                        color: AppColors.white.withValues(alpha: 0.4),
                        fontSize: 9,
                      ),
                    ),
                ],
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _StatusPill(
                label: record.status.label,
                color: _statusColor(record.status) ?? Colors.grey,
              ),
              const SizedBox(height: 4),
              Text(
                duration == null ? '—' : _durationLabel(duration),
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.55),
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ExpenseHistoryCard extends StatelessWidget {
  const _ExpenseHistoryCard({required this.expenses});
  final List<_ExpenseEntry> expenses;

  @override
  Widget build(BuildContext context) => _SectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Submitted Expenses',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        for (final expense in expenses) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  expense.otherDetail?.trim().isNotEmpty == true
                      ? '${expense.category} · ${expense.otherDetail}'
                      : expense.category,
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.75),
                    fontSize: 12,
                  ),
                ),
              ),
              Text(
                'PKR ${expense.amountPkr.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: AppColors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (expense.notes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              expense.notes,
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.52),
                fontSize: 11,
              ),
            ),
          ],
          if (expense.receiptPath != null) ...[
            const SizedBox(height: 4),
            Text(
              'Receipt attached',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.52),
                fontSize: 10,
              ),
            ),
          ],
          if (expense != expenses.last)
            Divider(color: AppColors.white.withValues(alpha: 0.08)),
        ],
      ],
    ),
  );
}

class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet({
    required this.employeeId,
    required this.employeeName,
    required this.attendanceRecordId,
    required this.attendanceDate,
    required this.workingDuration,
    required this.location,
    required this.place,
    required this.expenseService,
  });

  final String employeeId;
  final String employeeName;
  final String attendanceRecordId;
  final DateTime attendanceDate;
  final Duration workingDuration;
  final EmployeeLocation location;
  final PlaceLookupResult? place;
  final ApiExpenseService expenseService;

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  static const _categories = ['Transport', 'Food', 'Purchases', 'Other'];

  final _picker = ImagePicker();
  final List<_ExpenseDraft> _drafts = [];
  _ExpenseType? _expenseType;
  bool _noExpenses = false;
  bool _isSubmitting = false;
  bool _loadingAdvance = true;
  bool _advanceLoadFailed = false;
  double _advanceBalance = 0;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAdvance());
  }

  Future<void> _loadAdvance() async {
    try {
      final balance = await widget.expenseService.fetchMyAdvance();
      if (!mounted) return;
      setState(() {
        _advanceBalance = balance;
        _loadingAdvance = false;
        _advanceLoadFailed = false;
      });
    } on ApiException {
      if (!mounted) return;
      setState(() {
        _loadingAdvance = false;
        _advanceLoadFailed = true;
      });
    }
  }

  @override
  void dispose() {
    for (final draft in _drafts) {
      draft.dispose();
    }
    super.dispose();
  }

  double get _advance {
    if (_advanceBalance <= 0 || _total <= 0) return 0;
    return _advanceBalance < _total ? _advanceBalance : _total;
  }

  double get _total => _drafts.fold(0, (total, draft) {
    final amount = double.tryParse(draft.amountController.text.trim());
    return total + (amount != null && amount > 0 ? amount : 0);
  });

  Future<void> _pickImage(_ExpenseDraft draft, ImageSource source) async {
    try {
      final image = await _picker.pickImage(source: source, imageQuality: 82);
      if (mounted && image != null) {
        final bytes = await image.readAsBytes();
        setState(() {
          draft.receiptPath = image.path;
          draft.receiptName = image.name;
          draft.receiptBytes = bytes;
          draft.receiptContentType = 'image/jpeg';
        });
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _validationError =
              'Could not open ${source == ImageSource.camera ? 'camera' : 'gallery'}: '
              '${error.message ?? 'please try again.'}',
        );
      }
    }
  }

  Future<void> _pickReceiptFile(_ExpenseDraft draft) async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png'],
      );
      final file = result.isEmpty ? null : result.first;
      if (mounted && file != null) {
        final extension = file.extension?.toLowerCase();
        final bytes = await file.readAsBytes();
        setState(() {
          draft.receiptPath = file.path;
          draft.receiptName = file.name;
          draft.receiptBytes = bytes;
          draft.receiptContentType = extension == 'png'
              ? 'image/png'
              : 'image/jpeg';
        });
      } else if (mounted && file != null) {
        setState(
          () => _validationError = 'Could not read the selected receipt.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _validationError =
              'Could not attach the receipt: ${error.message ?? 'please try again.'}',
        );
      }
    }
  }

  Future<void> _setNoExpenses(bool value) async {
    if (value && _drafts.any((draft) => draft.submittedClaim != null)) {
      setState(
        () => _validationError =
            'Submitted expense claims cannot be withdrawn from this form.',
      );
      return;
    }
    if (value && _drafts.any((draft) => draft.hasInput)) {
      final clear = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Clear expense entries?'),
          content: const Text(
            'Selecting No Expenses Today will remove the entries you added.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep Editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Clear Entries'),
            ),
          ],
        ),
      );
      if (clear != true || !mounted) return;
      for (final draft in _drafts) {
        draft.dispose();
      }
      _drafts.clear();
      _expenseType = null;
    }
    setState(() {
      _noExpenses = value;
      _validationError = null;
    });
  }

  void _addExpense() {
    if (_expenseType == null) {
      setState(() => _validationError = 'Choose OPEX, CAPEX, or OTHER first.');
      return;
    }
    setState(() {
      _drafts.add(_ExpenseDraft());
      _validationError = null;
    });
  }

  void _removeExpense(_ExpenseDraft draft) {
    if (draft.submittedClaim != null) {
      setState(
        () => _validationError =
            'Submitted expense claims cannot be removed from this form.',
      );
      return;
    }
    setState(() {
      _drafts.remove(draft);
      draft.dispose();
      _validationError = null;
    });
  }

  Future<void> _submitExpense() async {
    if (_expenseType == null) {
      setState(() => _validationError = 'Choose OPEX, CAPEX, or OTHER first.');
      return;
    }
    if (_drafts.isEmpty) {
      setState(() => _validationError = 'Add at least one expense entry.');
      return;
    }
    for (final draft in _drafts) {
      final amount = double.tryParse(draft.amountController.text.trim());
      if (draft.siteController.text.trim().isEmpty) {
        setState(
          () => _validationError = 'Enter a site name for each expense.',
        );
        return;
      }
      if (draft.category == null) {
        setState(
          () => _validationError = 'Choose a category for each expense.',
        );
        return;
      }
      if (draft.category == 'Other' &&
          draft.otherDetailController.text.trim().isEmpty) {
        setState(
          () => _validationError =
              'Enter what the other expense is for each Other category.',
        );
        return;
      }
      if (amount == null || amount <= 0) {
        setState(
          () => _validationError = 'Enter an expense amount greater than zero.',
        );
        return;
      }
      if (draft.receiptBytes == null ||
          draft.receiptName == null ||
          draft.receiptContentType == null) {
        setState(
          () => _validationError =
              'Attach a JPG or PNG receipt for each expense.',
        );
        return;
      }
    }
    setState(() {
      _isSubmitting = true;
      _validationError = null;
    });
    final entries = <_ExpenseEntry>[];
    var advanceRemaining = _advance;
    try {
      for (final draft in _drafts) {
        final amount = double.parse(draft.amountController.text.trim());
        final appliedAdvance = advanceRemaining <= 0
            ? 0.0
            : (advanceRemaining < amount ? advanceRemaining : amount);
        advanceRemaining -= appliedAdvance;
        final claim = draft.submittedClaim;
        if (claim == null) {
          final saved = await widget.expenseService.submit(
            amount: amount,
            advanceAmount: appliedAdvance,
            expenseType: _expenseType!.name.toUpperCase(),
            category: draft.category!,
            expenseDate: widget.attendanceDate.toIso8601String().substring(
              0,
              10,
            ),
            receiptName: draft.receiptName!,
            receiptContentType: draft.receiptContentType!,
            receiptBytes: draft.receiptBytes!,
            description: [
              draft.siteController.text.trim(),
              draft.notesController.text.trim(),
            ].where((value) => value.isNotEmpty).join(' · '),
            otherDetail: draft.category == 'Other'
                ? draft.otherDetailController.text.trim()
                : null,
          );
          draft.submittedClaim = saved;
        }
        final submitted = draft.submittedClaim!;
        entries.add(
          _ExpenseEntry(
            id: submitted.id,
            employeeId: widget.employeeId,
            attendanceRecordId: widget.attendanceRecordId,
            attendanceDate: widget.attendanceDate,
            expenseType: _expenseType!,
            siteName: draft.siteController.text.trim(),
            amountPkr: submitted.amount,
            category: submitted.category,
            otherDetail: submitted.otherDetail,
            notes: draft.notesController.text.trim(),
            receiptPath: draft.receiptPath,
            receiptName: draft.receiptName,
            submittedAt: submitted.submittedAt,
          ),
        );
      }
      if (mounted) {
        Navigator.pop(context, _CheckoutSubmission(expenses: entries));
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(
          () => _validationError =
              'Expense submission failed. Saved entries will not be sent twice. ${error.message}',
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.88,
          ),
          decoration: const BoxDecoration(
            color: AppColors.darkSurface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            shrinkWrap: true,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 17),
              const Text(
                'Today’s Expenses',
                style: TextStyle(
                  color: AppColors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Employee: ${widget.employeeName}',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.72),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Check-out location: ${widget.place?.primaryLabel ?? 'Location name unavailable'}',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.62),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '${widget.location.latitude.toStringAsFixed(5)}, '
                '${widget.location.longitude.toStringAsFixed(5)} · '
                '±${widget.location.accuracyMeters.toStringAsFixed(0)} m · '
                '${_dateTimeLabel(widget.location.capturedAt)}',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.45),
                  fontSize: 10,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${_durationLabel(widget.workingDuration)} worked · '
                '${_dateTimeLabel(DateTime.now())}',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.52),
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 16),
              Material(
                color: AppColors.darkSurface,
                child: CheckboxListTile(
                  value: _noExpenses,
                  onChanged: (value) => _setNoExpenses(value ?? false),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: AppColors.primaryPurple,
                  title: const Text(
                    'No Expenses Today',
                    style: TextStyle(color: AppColors.white, fontSize: 13),
                  ),
                ),
              ),
              if (!_noExpenses) ...[
                const SizedBox(height: 8),
                const Text(
                  'Expense Type',
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: _ExpenseType.values.map((type) {
                    final selected = _expenseType == type;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: type == _ExpenseType.other ? 0 : 6,
                        ),
                        child: InkWell(
                          key: ValueKey('expense-type-${type.name}'),
                          borderRadius: BorderRadius.circular(13),
                          onTap: () => setState(() {
                            _expenseType = type;
                            _validationError = null;
                          }),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppColors.primaryPurple.withValues(
                                      alpha: 0.18,
                                    )
                                  : AppColors.black.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: selected
                                    ? AppColors.primaryPurple
                                    : AppColors.white.withValues(alpha: 0.1),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  type.label,
                                  style: const TextStyle(
                                    color: AppColors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  type.description,
                                  style: TextStyle(
                                    color: AppColors.white.withValues(
                                      alpha: 0.55,
                                    ),
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                for (var index = 0; index < _drafts.length; index++)
                  _ExpenseEntryCard(
                    key: ValueKey('expense-entry-$index'),
                    index: index,
                    draft: _drafts[index],
                    categories: _categories,
                    onChanged: () => setState(() {}),
                    onRemove: () => _removeExpense(_drafts[index]),
                    onToggleEdit: () => setState(() {
                      _drafts[index].isEditing = !_drafts[index].isEditing;
                    }),
                    onPickCamera: () =>
                        _pickImage(_drafts[index], ImageSource.camera),
                    onPickGallery: () =>
                        _pickImage(_drafts[index], ImageSource.gallery),
                    onPickFile: () => _pickReceiptFile(_drafts[index]),
                    onRemoveReceipt: () => setState(() {
                      _drafts[index].receiptPath = null;
                      _drafts[index].receiptName = null;
                    }),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('add-expense'),
                  onPressed: _addExpense,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add Another Expense'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.white,
                    side: const BorderSide(color: AppColors.primaryPurple),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: AppColors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _loadingAdvance
                        ? 'Advance balance · loading…'
                        : _advanceLoadFailed
                        ? 'Advance balance · saved account balance will be used'
                        : 'Advance balance · PKR ${_advanceBalance.toStringAsFixed(2)} already given',
                    style: const TextStyle(
                      color: AppColors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: AppColors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_expenseType?.label ?? 'Expenses'} · '
                          '${_drafts.length} entries',
                          style: const TextStyle(
                            color: AppColors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Text(
                        'PKR ${_total.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: AppColors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_advance > 0 || _advanceBalance > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Advance deducted PKR ${_advance.toStringAsFixed(2)} · '
                    'payable PKR ${(_total - _advance).clamp(0, _total).toStringAsFixed(2)} · '
                    'remaining PKR ${(_advanceBalance - _advance).clamp(0, _advanceBalance).toStringAsFixed(2)}',
                    style: const TextStyle(color: AppColors.white, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'A receipt is required. Submitted expenses are stored '
                  'securely and sent to an administrator for review.',
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.48),
                    fontSize: 10,
                  ),
                ),
              ] else ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Total expenses · PKR 0.00',
                    style: TextStyle(
                      color: AppColors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              if (_validationError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _validationError!,
                  style: const TextStyle(
                    color: Color(0xFFFF8D8D),
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _noExpenses || _isSubmitting ? null : _submitExpense,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primaryPurple,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: Text(
                  _isSubmitting
                      ? 'Submitting Expenses…'
                      : 'Submit Expenses & Check Out',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.pop(
                  context,
                  _CheckoutSubmission(expenses: const []),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                child: const Text('Check Out Without Expenses'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpenseEntryCard extends StatelessWidget {
  const _ExpenseEntryCard({
    super.key,
    required this.index,
    required this.draft,
    required this.categories,
    required this.onChanged,
    required this.onRemove,
    required this.onToggleEdit,
    required this.onPickCamera,
    required this.onPickGallery,
    required this.onPickFile,
    required this.onRemoveReceipt,
  });

  final int index;
  final _ExpenseDraft draft;
  final List<String> categories;
  final VoidCallback onChanged;
  final VoidCallback onRemove;
  final VoidCallback onToggleEdit;
  final VoidCallback onPickCamera;
  final VoidCallback onPickGallery;
  final VoidCallback onPickFile;
  final VoidCallback onRemoveReceipt;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.black.withValues(alpha: 0.24),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.white.withValues(alpha: 0.09)),
    ),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Expense ${index + 1}',
                style: const TextStyle(
                  color: AppColors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: onToggleEdit,
              icon: Icon(
                draft.isEditing ? Icons.check_rounded : Icons.edit_outlined,
                size: 16,
              ),
              label: Text(draft.isEditing ? 'Done' : 'Edit Expense'),
            ),
            IconButton(
              tooltip: 'Remove expense',
              onPressed: onRemove,
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: Color(0xFFFF8D8D),
                size: 20,
              ),
            ),
          ],
        ),
        if (!draft.isEditing)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${draft.siteController.text} · '
                '${draft.category ?? 'Category not selected'}'
                '${draft.category == 'Other' && draft.otherDetailController.text.trim().isNotEmpty ? ' · ${draft.otherDetailController.text.trim()}' : ''}',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.75),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'PKR ${double.tryParse(draft.amountController.text)?.toStringAsFixed(2) ?? '0.00'}',
                style: const TextStyle(
                  color: AppColors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (draft.notesController.text.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    draft.notesController.text.trim(),
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.55),
                      fontSize: 11,
                    ),
                  ),
                ),
              if (draft.receiptName != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    'Receipt: ${draft.receiptName}',
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.58),
                      fontSize: 10,
                    ),
                  ),
                ),
            ],
          ),
        if (draft.isEditing) ...[
          TextField(
            key: ValueKey('expense-site-$index'),
            controller: draft.siteController,
            decoration: _entryDecoration('Site Name'),
            onChanged: (_) => onChanged(),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            key: ValueKey('expense-category-$index'),
            initialValue: draft.category,
            items: categories
                .map(
                  (category) =>
                      DropdownMenuItem(value: category, child: Text(category)),
                )
                .toList(),
            onChanged: (value) {
              draft.category = value;
              onChanged();
            },
            decoration: _entryDecoration('Expense Category'),
            dropdownColor: AppColors.darkSurface,
          ),
          if (draft.category == 'Other') ...[
            const SizedBox(height: 10),
            TextField(
              key: ValueKey('expense-other-$index'),
              controller: draft.otherDetailController,
              decoration: _entryDecoration('What are the other items?'),
              onChanged: (_) => onChanged(),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            key: ValueKey('expense-amount-$index'),
            controller: draft.amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            decoration: _entryDecoration(
              'Expense Amount (PKR)',
              prefixText: 'PKR ',
            ),
            onChanged: (_) => onChanged(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: draft.notesController,
            maxLines: 2,
            decoration: _entryDecoration('Description / Notes (optional)'),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              TextButton.icon(
                onPressed: onPickCamera,
                icon: const Icon(Icons.camera_alt_outlined, size: 17),
                label: const Text('Camera'),
              ),
              TextButton.icon(
                onPressed: onPickGallery,
                icon: const Icon(Icons.photo_library_outlined, size: 17),
                label: const Text('Gallery'),
              ),
              TextButton.icon(
                onPressed: onPickFile,
                icon: const Icon(Icons.attach_file_rounded, size: 17),
                label: const Text('JPG / PNG Receipt'),
              ),
            ],
          ),
          if (draft.receiptName != null)
            Row(
              children: [
                const Icon(
                  Icons.receipt_long_outlined,
                  color: AppColors.primaryPurple,
                  size: 17,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    draft.receiptName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.7),
                      fontSize: 11,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove receipt',
                  onPressed: onRemoveReceipt,
                  icon: const Icon(Icons.close, size: 17),
                ),
              ],
            ),
        ],
      ],
    ),
  );
}

InputDecoration _entryDecoration(String label, {String? prefixText}) =>
    InputDecoration(
      labelText: label,
      prefixText: prefixText,
      filled: true,
      fillColor: AppColors.black.withValues(alpha: 0.28),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.white.withValues(alpha: 0.1)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.white.withValues(alpha: 0.1)),
      ),
    );

class _CheckoutSubmission {
  const _CheckoutSubmission({required this.expenses});
  final List<_ExpenseEntry> expenses;
}

enum _ExpenseType {
  opex('OPEX', 'Operating expense'),
  capex('CAPEX', 'Capital expenditure'),
  other('OTHER', 'Other expense');

  const _ExpenseType(this.label, this.description);

  final String label;
  final String description;
}

class _ExpenseDraft {
  final siteController = TextEditingController();
  final amountController = TextEditingController();
  final notesController = TextEditingController();
  final otherDetailController = TextEditingController();
  String? category;
  String? receiptPath;
  String? receiptName;
  Uint8List? receiptBytes;
  String? receiptContentType;
  ExpenseClaim? submittedClaim;
  bool isEditing = true;

  bool get hasInput =>
      siteController.text.trim().isNotEmpty ||
      amountController.text.trim().isNotEmpty ||
      notesController.text.trim().isNotEmpty ||
      otherDetailController.text.trim().isNotEmpty ||
      category != null ||
      receiptPath != null;

  void dispose() {
    siteController.dispose();
    amountController.dispose();
    notesController.dispose();
    otherDetailController.dispose();
  }
}

class _ExpenseEntry {
  const _ExpenseEntry({
    required this.id,
    required this.employeeId,
    required this.attendanceRecordId,
    required this.attendanceDate,
    required this.expenseType,
    required this.siteName,
    required this.amountPkr,
    required this.category,
    required this.notes,
    this.otherDetail,
    required this.submittedAt,
    this.receiptPath,
    this.receiptName,
  });

  final String id;
  final String employeeId;
  final String attendanceRecordId;
  final DateTime attendanceDate;
  final _ExpenseType expenseType;
  final String siteName;
  final double amountPkr;
  final String category;
  final String? otherDetail;
  final String notes;
  final DateTime submittedAt;
  final String? receiptPath;
  final String? receiptName;
}

class _LiveAttendance {
  const _LiveAttendance({
    required this.checkInAt,
    required this.checkInLocation,
    required this.checkInPlace,
    required this.companyCode,
    this.checkOutAt,
    this.checkOutLocation,
    this.checkOutPlace,
  });

  final DateTime checkInAt;
  final EmployeeLocation checkInLocation;
  final PlaceLookupResult? checkInPlace;
  final CompanyAttendanceCode companyCode;
  final DateTime? checkOutAt;
  final EmployeeLocation? checkOutLocation;
  final PlaceLookupResult? checkOutPlace;

  _LiveAttendance copyWith({
    DateTime? checkOutAt,
    EmployeeLocation? checkOutLocation,
    PlaceLookupResult? checkOutPlace,
  }) => _LiveAttendance(
    checkInAt: checkInAt,
    checkInLocation: checkInLocation,
    checkInPlace: checkInPlace,
    checkOutAt: checkOutAt,
    checkOutLocation: checkOutLocation,
    checkOutPlace: checkOutPlace,
    companyCode: companyCode,
  );
}

class _AttendanceStats {
  const _AttendanceStats({
    required this.totalCalendarDays,
    required this.present,
    required this.lwp,
    required this.casualLeave,
    required this.sickLeave,
    required this.extraordinaryLeave,
    required this.leave,
    required this.halfDay,
    required this.standby,
    required this.shortTimeLeave,
    required this.holidays,
    required this.workingDays,
  });

  final int totalCalendarDays;
  final int present;
  final int lwp;
  final int casualLeave;
  final int sickLeave;
  final int extraordinaryLeave;
  final int leave;
  final int halfDay;
  final int standby;
  final int shortTimeLeave;
  final int holidays;
  final int workingDays;
}

DateTime _weekStart(DateTime date) =>
    _dayOnly(date).subtract(Duration(days: date.weekday - 1));

DateTime _dayOnly(DateTime date) => DateTime(date.year, date.month, date.day);

bool _sameDay(DateTime first, DateTime second) =>
    first.year == second.year &&
    first.month == second.month &&
    first.day == second.day;

String _dayKey(DateTime date) => '${date.year}-${date.month}-${date.day}';

AttendanceHistoryRecord? _recordForDate(
  List<AttendanceHistoryRecord> records,
  DateTime date,
) {
  for (final record in records) {
    if (_sameDay(record.date, date)) return record;
  }
  return null;
}

bool _isApprovedLeaveDay(AttendanceHistoryRecord? record) {
  if (record == null) return false;
  if (record.approvedLeaveReference != null) return true;
  final codes = _attendanceCodesFor(record);
  return codes.contains(CompanyAttendanceCode.cl) ||
      codes.contains(CompanyAttendanceCode.sl) ||
      codes.contains(CompanyAttendanceCode.eol) ||
      codes.contains(CompanyAttendanceCode.stl);
}

CompanyAttendanceCode? _attendanceCodeFor(AttendanceHistoryRecord record) {
  final codes = _attendanceCodesFor(record);
  if (codes.contains(CompanyAttendanceCode.ws)) return CompanyAttendanceCode.ws;
  if (codes.isNotEmpty) return codes.first;
  return switch (record.status) {
    AttendanceDayStatus.present ||
    AttendanceDayStatus.checkedIn ||
    AttendanceDayStatus.checkedOut => CompanyAttendanceCode.ws,
    _ => null,
  };
}

List<CompanyAttendanceCode> _attendanceCodesFor(
  AttendanceHistoryRecord record,
) {
  if (record.companyCodes.isNotEmpty) return record.companyCodes;
  if (record.companyCode != null) return [record.companyCode!];
  return switch (record.status) {
    AttendanceDayStatus.present ||
    AttendanceDayStatus.checkedIn ||
    AttendanceDayStatus.checkedOut => [CompanyAttendanceCode.ws],
    AttendanceDayStatus.lwp => [CompanyAttendanceCode.lwp],
    _ => const [],
  };
}

String _calendarCodeLabel(AttendanceHistoryRecord? record) {
  if (record == null) return '';
  final codes = _attendanceCodesFor(record);
  if (codes.isNotEmpty) return codes.map((code) => code.code).join(' / ');
  return switch (record.status) {
    AttendanceDayStatus.lwp => 'LWP',
    AttendanceDayStatus.halfDay => '½ DAY',
    AttendanceDayStatus.leave => 'LEAVE',
    _ => '',
  };
}

CompanyAttendanceCode? _companyCodeForLeave(LeaveType type) => switch (type) {
  LeaveType.casual => CompanyAttendanceCode.cl,
  LeaveType.sick => CompanyAttendanceCode.sl,
  LeaveType.extraordinary => CompanyAttendanceCode.eol,
  LeaveType.shortTime => CompanyAttendanceCode.stl,
};

Color? _statusColor(
  AttendanceDayStatus? status, {
  CompanyAttendanceCode? code,
}) {
  if (status == AttendanceDayStatus.halfDay) {
    return const Color(0xFF64B5F6);
  }
  if (code != null) {
    return switch (code) {
      CompanyAttendanceCode.ws => const Color(0xFF31C982),
      CompanyAttendanceCode.lwp => const Color(0xFFBD83F2),
      CompanyAttendanceCode.cl => const Color(0xFFF2C14E),
      CompanyAttendanceCode.sl => const Color(0xFFE8943A),
      CompanyAttendanceCode.eol => const Color(0xFFE56B8A),
      CompanyAttendanceCode.h => const Color(0xFF8A8A92),
      CompanyAttendanceCode.sb => const Color(0xFFFFB454),
      CompanyAttendanceCode.stl => const Color(0xFF64B5F6),
    };
  }
  return switch (status) {
    AttendanceDayStatus.present ||
    AttendanceDayStatus.checkedIn ||
    AttendanceDayStatus.checkedOut => const Color(0xFF31C982),
    AttendanceDayStatus.lwp => const Color(0xFFBD83F2),
    AttendanceDayStatus.leave => const Color(0xFFBD83F2),
    AttendanceDayStatus.halfDay => const Color(0xFF64B5F6),
    AttendanceDayStatus.notCheckedIn || null => null,
  };
}

String _monthLabel(DateTime date) =>
    '${_monthNames[date.month - 1]} ${date.year}';

String _weekLabel(DateTime date) {
  final start = _weekStart(date);
  final end = start.add(const Duration(days: 6));
  return '${_shortMonthNames[start.month - 1]} ${start.day} – '
      '${_shortMonthNames[end.month - 1]} ${end.day}, ${end.year}';
}

String _historyLocation(String? name, EmployeeLocation? location) {
  final cleaned = readableAttendancePlace(name);
  if (cleaned != null) return cleaned;
  if (location != null) {
    return '${location.latitude.toStringAsFixed(5)}, '
        '${location.longitude.toStringAsFixed(5)}';
  }
  return 'Location unavailable';
}

String _fullDate(DateTime date) =>
    '${_weekdayNames[date.weekday - 1]}, ${_monthNames[date.month - 1]} ${date.day}, ${date.year}';

String _timeLabel(DateTime date) {
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${date.hour < 12 ? 'AM' : 'PM'}';
}

String _minuteTimeLabel(int minuteOfDay) {
  final hour24 = minuteOfDay ~/ 60;
  final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
  final minute = (minuteOfDay % 60).toString().padLeft(2, '0');
  return '$hour12:$minute ${hour24 < 12 ? 'AM' : 'PM'}';
}

String _dateTimeLabel(DateTime date) =>
    '${_fullDate(date)} · ${_timeLabel(date)}';

String _durationLabel(Duration duration) {
  final totalMinutes = duration.inMinutes;
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
}

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const _shortMonthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
