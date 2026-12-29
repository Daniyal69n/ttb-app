import 'dart:async';

import '../../../core/network/api_client.dart';
import '../models/employee_dashboard_data.dart';
import '../models/employee_location.dart';
import 'attendance_location_label.dart';
import 'employee_dashboard_data_service.dart';

class ApiEmployeeDashboardDataService implements EmployeeDashboardDataService {
  const ApiEmployeeDashboardDataService();

  @override
  Stream<EmployeeDashboardData> watchForEmployee({
    required String employeeId,
    required int year,
  }) async* {
    if (employeeId.trim().isEmpty) {
      throw const ApiException('The employee account is unavailable.');
    }
    final response = await ApiClient.instance.get(
      '/dashboard/employee?year=$year',
    );
    final data = response['data'];
    if (data is! Map) {
      throw const ApiException('The employee dashboard response was invalid.');
    }
    yield await _resolveAttendancePlaces(
      employeeDashboardDataFromJson(Map<String, dynamic>.from(data)),
    );
  }
}

Future<EmployeeDashboardData> _resolveAttendancePlaces(
  EmployeeDashboardData data,
) async {
  final attendance = data.attendance;
  if (attendance == null) return data;
  final months = <MonthlyAttendanceSummary>[];
  for (final month in attendance.months) {
    final records = <AttendanceHistoryRecord>[];
    for (final record in month.records) {
      records.add(
        AttendanceHistoryRecord(
          date: record.date,
          status: record.status,
          employeeId: record.employeeId,
          companyCode: record.companyCode,
          companyCodes: record.companyCodes,
          halfDayPeriod: record.halfDayPeriod,
          approvedLeaveReference: record.approvedLeaveReference,
          leaveTypeLabel: record.leaveTypeLabel,
          remarks: record.remarks,
          recordSource: record.recordSource,
          checkInAt: record.checkInAt,
          checkOutAt: record.checkOutAt,
          checkInLocation: record.checkInLocation,
          checkOutLocation: record.checkOutLocation,
          checkInLocationName: await resolveAttendancePlace(
            address: record.checkInLocationName,
            location: record.checkInLocation,
          ),
          checkOutLocationName: record.checkOutAt == null
              ? null
              : await resolveAttendancePlace(
                  address: record.checkOutLocationName,
                  location: record.checkOutLocation,
                ),
          shortTimeStartMinuteOfDay: record.shortTimeStartMinuteOfDay,
          shortTimeEndMinuteOfDay: record.shortTimeEndMinuteOfDay,
        ),
      );
    }
    months.add(
      MonthlyAttendanceSummary(
        month: month.month,
        workingDays: month.workingDays,
        presentDays: month.presentDays,
        leaveDays: month.leaveDays,
        halfDays: month.halfDays,
        lwpDays: month.lwpDays,
        records: records,
      ),
    );
  }
  return EmployeeDashboardData(
    todayAttendanceStatus: data.todayAttendanceStatus,
    attendance: AnnualAttendanceSummary(
      year: attendance.year,
      workingDays: attendance.workingDays,
      presentDays: attendance.presentDays,
      leaveDays: attendance.leaveDays,
      halfDays: attendance.halfDays,
      lwpDays: attendance.lwpDays,
      months: months,
    ),
    expenses: data.expenses,
    dailyReports: data.dailyReports,
  );
}

EmployeeDashboardData employeeDashboardDataFromJson(Map<String, dynamic> json) {
  final year = json['year'];
  final today = _dateOnly(json['today']);
  if (year is! int || today == null) {
    throw const ApiException('The employee dashboard response was invalid.');
  }

  final attendanceDays = _mapList(json['attendanceDays']);
  final approvedLeaves = _mapList(json['approvedLeaves']);
  final expenses = _mapList(json['expenses']);
  final reports = _mapList(json['reports']);
  final holidays = _stringSet(json['holidays']);
  final records = attendanceDays.map(_attendanceRecord).toList(growable: false);
  final leaveWeights = _approvedLeaveWeights(approvedLeaves, year);
  final cutoff = today.year < year
      ? DateTime(year - 1, 12, 31)
      : today.year > year
      ? DateTime(year, 12, 31)
      : today;

  final monthlyAttendance = <MonthlyAttendanceSummary>[];
  for (var month = 1; month <= 12; month++) {
    final first = DateTime(year, month, 1);
    final last = DateTime(year, month + 1, 0);
    final monthCutoff = cutoff.isBefore(first)
        ? DateTime(year, month, 0)
        : cutoff.isBefore(last)
        ? cutoff
        : last;
    final monthRecords = records
        .where(
          (record) => record.date.year == year && record.date.month == month,
        )
        .toList(growable: false);
    final presentDates = <String>{};
    final halfDayDates = <String>{};
    final lwpDates = <String>{};
    for (final record in monthRecords) {
      final dateKey = _dateKey(record.date);
      if (record.status == AttendanceDayStatus.present ||
          record.status == AttendanceDayStatus.checkedIn ||
          record.status == AttendanceDayStatus.checkedOut) {
        if (record.companyCodes.contains(CompanyAttendanceCode.ws)) {
          presentDates.add(dateKey);
        }
      }
      if (record.status == AttendanceDayStatus.halfDay) {
        halfDayDates.add(dateKey);
      }
      if (record.status == AttendanceDayStatus.lwp) lwpDates.add(dateKey);
    }

    var workingDays = 0;
    for (
      var date = first;
      !date.isAfter(monthCutoff);
      date = date.add(const Duration(days: 1))
    ) {
      if (date.weekday != DateTime.sunday &&
          !holidays.contains(_dateKey(date))) {
        workingDays++;
      }
    }
    var leaveDays = 0.0;
    for (final entry in leaveWeights.entries) {
      if (entry.key.startsWith('$year-${month.toString().padLeft(2, '0')}-')) {
        if (entry.value >= 1) leaveDays++;
        if (entry.value == 0.5) halfDayDates.add(entry.key);
      }
    }
    monthlyAttendance.add(
      MonthlyAttendanceSummary(
        month: month,
        workingDays: workingDays,
        presentDays: presentDates.length,
        leaveDays: leaveDays.round(),
        halfDays: halfDayDates.length,
        lwpDays: lwpDates.length,
        records: monthRecords,
      ),
    );
  }

  final attendance = AnnualAttendanceSummary(
    year: year,
    workingDays: monthlyAttendance.fold(
      0,
      (total, month) => total + month.workingDays,
    ),
    presentDays: monthlyAttendance.fold(
      0,
      (total, month) => total + month.presentDays,
    ),
    leaveDays: monthlyAttendance.fold(
      0,
      (total, month) => total + month.leaveDays,
    ),
    halfDays: monthlyAttendance.fold(
      0,
      (total, month) => total + month.halfDays,
    ),
    lwpDays: monthlyAttendance.fold(0, (total, month) => total + month.lwpDays),
    months: monthlyAttendance,
  );
  AttendanceHistoryRecord? todayRecord;
  for (final record in records) {
    if (_sameDate(record.date, today)) {
      todayRecord = record;
      break;
    }
  }

  final expenseSummary = _expenseSummary(
    expenses,
    year,
    today,
    advanceInHand: (json['advanceBalance'] as num?)?.toDouble() ?? 0,
  );
  final reportSummary = _reportSummary(reports, year, today);
  return EmployeeDashboardData(
    todayAttendanceStatus: todayRecord?.status,
    attendance: attendance,
    expenses: expenseSummary,
    dailyReports: reportSummary,
  );
}

AttendanceHistoryRecord _attendanceRecord(Map<String, dynamic> day) {
  final date = _dateOnly(day['date']);
  if (date == null) {
    throw const ApiException('An employee attendance date was invalid.');
  }
  final sessions = _mapList(day['sessions'])
    ..sort((left, right) {
      final leftTime = DateTime.tryParse('${left['checkInAt']}');
      final rightTime = DateTime.tryParse('${right['checkInAt']}');
      return (leftTime ?? DateTime(0)).compareTo(rightTime ?? DateTime(0));
    });
  final first = sessions.isEmpty ? null : sessions.first;
  final last = sessions.isEmpty ? null : sessions.last;
  final checkInAt = first == null ? null : _timestamp(first['checkInAt']);
  if (first != null && checkInAt == null) {
    throw const ApiException('An employee attendance session was invalid.');
  }
  final checkOutAt = last == null ? null : _timestamp(last['checkOutAt']);
  final codes =
      sessions
          .map(
            (session) => session['sessionType'] == 'SB'
                ? CompanyAttendanceCode.sb
                : CompanyAttendanceCode.ws,
          )
          .toSet()
          .toList()
        ..sort((left, right) => left.index.compareTo(right.index));
  final status = switch (day['status']) {
    'LWP' => AttendanceDayStatus.lwp,
    'H' => AttendanceDayStatus.halfDay,
    'Missing Check-out' when first != null && checkOutAt == null =>
      AttendanceDayStatus.checkedIn,
    'Present' when first != null && checkOutAt == null =>
      AttendanceDayStatus.checkedIn,
    'Present' => AttendanceDayStatus.present,
    _ => AttendanceDayStatus.notCheckedIn,
  };
  return AttendanceHistoryRecord(
    date: date,
    status: status,
    companyCode: codes.isEmpty ? null : codes.first,
    companyCodes: codes,
    recordSource: day['autoGenerated'] == true
        ? AttendanceRecordSource.automatic
        : null,
    checkInAt: checkInAt,
    checkOutAt: checkOutAt,
    checkInLocation: first == null
        ? null
        : _location(first['checkInLocation'], checkInAt!),
    checkOutLocation: last == null || checkOutAt == null
        ? null
        : _location(last['checkOutLocation'], checkOutAt),
    checkInLocationName: first == null
        ? null
        : _locationName(first['checkInLocation']),
    checkOutLocationName: last == null || checkOutAt == null
        ? null
        : _locationName(last['checkOutLocation']),
  );
}

EmployeeLocation? _location(Object? value, DateTime capturedAt) {
  if (value is! Map ||
      value['latitude'] is! num ||
      value['longitude'] is! num) {
    return null;
  }
  final accuracy = value['accuracy'];
  return EmployeeLocation(
    latitude: (value['latitude'] as num).toDouble(),
    longitude: (value['longitude'] as num).toDouble(),
    accuracyMeters: accuracy is num ? accuracy.toDouble() : 0,
    capturedAt: capturedAt,
  );
}

String? _locationName(Object? value) {
  if (value is! Map) return null;
  final address = value['address'];
  if (address is String && address.trim().isNotEmpty) {
    final cleaned = address
        .replaceAll(RegExp(r'Last known location\s*·\s*', caseSensitive: false), '')
        .replaceAll(
          RegExp(r'\s*·?\s*Automatic checkout at 6:01 PM', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'^\s*·\s*|\s*·\s*$'), '')
        .trim();
    if (cleaned.isNotEmpty) return cleaned;
  }
  return null;
}

Map<String, double> _approvedLeaveWeights(
  List<Map<String, dynamic>> applications,
  int year,
) {
  final weights = <String, double>{};
  for (final application in applications) {
    if (!const {'CL', 'SL', 'EOL'}.contains(application['category'])) continue;
    final breakdown = _mapList(application['dayBreakdown']);
    if (breakdown.isNotEmpty) {
      for (final day in breakdown) {
        final date = _dateOnly(day['date']);
        if (date == null || date.year != year) continue;
        final weight = day['part'] == 'firstHalf' || day['part'] == 'secondHalf'
            ? 0.5
            : 1.0;
        final key = _dateKey(date);
        weights[key] = (weights[key] ?? 0) > weight ? weights[key]! : weight;
      }
      continue;
    }
    final from = _dateOnly(application['fromDate']);
    final to = _dateOnly(application['toDate']) ?? from;
    if (from == null || to == null) continue;
    for (
      var date = from;
      !date.isAfter(to);
      date = date.add(const Duration(days: 1))
    ) {
      if (date.year == year) weights[_dateKey(date)] = 1;
    }
  }
  return weights;
}

ExpenseSummary _expenseSummary(
  List<Map<String, dynamic>> items,
  int year,
  DateTime today, {
  double advanceInHand = 0,
}) {
  final monthly = <int, double>{};
  final categories = <String, double>{};
  var approved = 0;
  var pending = 0;
  var rejected = 0;
  var submitted = 0;
  final recent = <ExpenseClaimSummary>[];
  for (final item in items) {
    final date = _dateOnly(item['expenseDate']);
    final amount = item['amount'];
    final createdAt = _timestamp(item['createdAt']);
    if (date == null || amount is! num || createdAt == null) {
      throw const ApiException('An employee expense record was invalid.');
    }
    if (date.isAfter(_lastIncludedDate(year, today))) continue;
    submitted++;
    final category = item['category'] as String? ?? 'Other';
    final otherDetail = item['otherDetail'] as String?;
    final categoryLabel =
        category == 'Other' && otherDetail?.trim().isNotEmpty == true
        ? 'Other · ${otherDetail!.trim()}'
        : category;
    monthly.update(
      date.month,
      (value) => value + amount.toDouble(),
      ifAbsent: () => amount.toDouble(),
    );
    categories.update(
      category,
      (value) => value + amount.toDouble(),
      ifAbsent: () => amount.toDouble(),
    );
    final status = item['approvalStatus'];
    if (status == 'Approved' || status == 'Paid') {
      approved++;
    } else if (status == 'Rejected') {
      rejected++;
    } else {
      pending++;
    }
    recent.add(
      ExpenseClaimSummary(
        title: categoryLabel,
        category: categoryLabel,
        amount: amount.toDouble(),
        submittedAt: createdAt,
        advanceApplied: (item['advanceApplied'] as num?)?.toDouble() ?? 0,
        status: switch (status) {
          'Approved' || 'Paid' => ExpenseClaimStatus.approved,
          'Rejected' => ExpenseClaimStatus.rejected,
          _ => ExpenseClaimStatus.pending,
        },
      ),
    );
  }
  final currentMonthAmount = today.year == year
      ? monthly[today.month] ?? 0.0
      : 0.0;
  final months =
      monthly.entries
          .map(
            (entry) =>
                MonthlyExpenseSummary(month: entry.key, amount: entry.value),
          )
          .toList()
        ..sort((left, right) => left.month.compareTo(right.month));
  final categoryItems =
      categories.entries
          .map(
            (entry) => ExpenseCategorySummary(
              category: entry.key,
              amount: entry.value,
            ),
          )
          .toList()
        ..sort((left, right) => right.amount.compareTo(left.amount));
  recent.sort((left, right) => right.submittedAt.compareTo(left.submittedAt));
  return ExpenseSummary(
    monthToDateAmount: currentMonthAmount,
    yearToDateAmount: monthly.values.fold(
      0.0,
      (total, amount) => total + amount,
    ),
    claimsSubmitted: submitted,
    approvedClaims: approved,
    pendingClaims: pending,
    rejectedClaims: rejected,
    months: months,
    categories: categoryItems,
    recentClaims: recent.toList(growable: false),
    advanceInHand: advanceInHand,
  );
}

DailyReportSummary _reportSummary(
  List<Map<String, dynamic>> items,
  int year,
  DateTime today,
) {
  final monthly = <int, int>{};
  final daily = <String, int>{};
  var pending = 0;
  var reviewed = 0;
  var submitted = 0;
  final recent = <DailyReportItem>[];
  for (final item in items) {
    final reportDate = _dateOnly(item['reportDate']);
    final submittedAt = _timestamp(item['submittedAt']);
    if (reportDate == null || submittedAt == null) {
      throw const ApiException('An employee daily report was invalid.');
    }
    if (reportDate.isAfter(_lastIncludedDate(year, today))) continue;
    submitted++;
    monthly.update(reportDate.month, (value) => value + 1, ifAbsent: () => 1);
    daily.update(_dateKey(reportDate), (value) => value + 1, ifAbsent: () => 1);
    if (item['status'] == 'Pending') {
      pending++;
    } else if (item['status'] == 'Approved' || item['status'] == 'Rejected') {
      reviewed++;
    }
    recent.add(
      DailyReportItem(
        title: item['siteName'] as String? ?? 'Daily work report',
        submittedAt: submittedAt,
        status: item['status'] as String?,
      ),
    );
  }
  final monthItems =
      monthly.entries
          .map(
            (entry) => MonthlyDailyReportSummary(
              month: entry.key,
              reportCount: entry.value,
            ),
          )
          .toList()
        ..sort((left, right) => left.month.compareTo(right.month));
  final weekly = <DailyReportDayActivity>[];
  for (var offset = 6; offset >= 0; offset--) {
    final date = today.subtract(Duration(days: offset));
    final count = daily[_dateKey(date)] ?? 0;
    if (count > 0) {
      weekly.add(DailyReportDayActivity(date: date, reportCount: count));
    }
  }
  recent.sort((left, right) => right.submittedAt.compareTo(left.submittedAt));
  return DailyReportSummary(
    reportsThisMonth: today.year == year ? monthly[today.month] ?? 0 : 0,
    reportsThisYear: submitted,
    submittedReports: submitted,
    pendingReports: pending,
    reviewedReports: reviewed,
    months: monthItems,
    recentReports: recent.toList(growable: false),
    weeklyActivity: weekly,
  );
}

List<Map<String, dynamic>> _mapList(Object? value) {
  if (value is! List) {
    if (value == null) return const [];
    throw const ApiException('The employee dashboard response was invalid.');
  }
  return value
      .map((item) {
        if (item is! Map) {
          throw const ApiException(
            'The employee dashboard response was invalid.',
          );
        }
        return Map<String, dynamic>.from(item);
      })
      .toList(growable: false);
}

Set<String> _stringSet(Object? value) {
  if (value == null) return const {};
  if (value is! List || value.any((item) => item is! String)) {
    throw const ApiException(
      'The employee dashboard holiday data was invalid.',
    );
  }
  return value.cast<String>().toSet();
}

DateTime? _dateOnly(Object? value) {
  if (value is! String) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (match == null) return null;
  final date = DateTime(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
  );
  return _dateKey(date) == value ? date : null;
}

DateTime? _timestamp(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

bool _sameDate(DateTime left, DateTime right) =>
    left.year == right.year &&
    left.month == right.month &&
    left.day == right.day;

DateTime _lastIncludedDate(int year, DateTime today) {
  if (today.year < year) return DateTime(year - 1, 12, 31);
  if (today.year > year) return DateTime(year, 12, 31);
  return today;
}
