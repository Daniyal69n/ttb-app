import 'dart:convert';

import 'package:geolocator/geolocator.dart';

import '../../../core/network/api_client.dart';
import '../models/leave_management_data.dart';
import 'leave_management_service.dart';

class ApiLeaveManagementService implements LeaveManagementService {
  const ApiLeaveManagementService();

  @override
  Stream<LeaveManagementOverview> watchForEmployee({
    required String employeeId,
    required int year,
  }) async* {
    try {
      final response = await ApiClient.instance.get(
        '/leave/overview?year=$year',
      );
      yield _overview(_map(response['data']));
    } on ApiException catch (error) {
      throw LeaveManagementServiceException(error.message);
    }
  }

  @override
  Future<LeaveApplication> submitApplication(
    LeaveApplicationDraft draft,
  ) async {
    try {
      final response = await ApiClient.instance.post(
        '/leave',
        await _leavePayload(draft),
        authenticated: true,
      );
      return _application(_map(response['data']), null);
    } on ApiException catch (error) {
      throw LeaveManagementServiceException(error.message);
    }
  }

  @override
  Future<LeaveApplication> updateApplication({
    required String applicationId,
    required LeaveApplicationDraft draft,
  }) async {
    try {
      final response = await ApiClient.instance.patch(
        '/leave/$applicationId',
        await _leavePayload(draft),
        authenticated: true,
      );
      return _application(_map(response['data']), null);
    } on ApiException catch (error) {
      throw LeaveManagementServiceException(error.message);
    }
  }

  Future<Map<String, dynamic>> _leavePayload(LeaveApplicationDraft draft) async {
    final location = await _leaveLocation();
    return {
      'category': draft.type.code,
      'fromDate': _dateKey(draft.fromDate),
      'toDate': _dateKey(draft.toDate),
      'dayBreakdown': draft.dayBreakdown
          .map(
            (day) => {
              'date': _dateKey(day.date),
              'part': day.part == null ? null : _partCode(day.part!),
            },
          )
          .toList(),
      'reason': draft.reason,
      if (draft.executiveExtension) 'executiveExtension': true,
      if (draft.doctorAttachmentBytes != null)
        'doctorAttachment': {
          'fileName': draft.doctorAttachmentName,
          'contentType': draft.doctorAttachmentContentType,
          'dataBase64': base64Encode(draft.doctorAttachmentBytes!),
        },
      if (draft.startMinuteOfDay != null)
        'fromTime': _timeKey(draft.startMinuteOfDay!),
      if (draft.endMinuteOfDay != null)
        'toTime': _timeKey(draft.endMinuteOfDay!),
      ...?location,
    };
  }

  @override
  Future<LeaveApplication> cancelApplication({
    required String employeeId,
    required String applicationId,
  }) async {
    try {
      final response = await ApiClient.instance.post(
        '/leave/$applicationId/cancel',
        const {},
        authenticated: true,
      );
      return _application(_map(response['data']), null);
    } on ApiException catch (error) {
      throw LeaveManagementServiceException(error.message);
    }
  }

  @override
  Future<void> requestApprovedLeaveChange({
    required String applicationId,
    required String reason,
  }) async {
    try {
      await ApiClient.instance.post('/leave/$applicationId/change-request', {
        'reason': reason,
      }, authenticated: true);
    } on ApiException catch (error) {
      throw LeaveManagementServiceException(error.message);
    }
  }

  @override
  Future<LeaveApplication> decideApproval({
    required String approverId,
    required String applicationId,
    required LeaveDecision decision,
    String? comment,
  }) async {
    try {
      final response = await ApiClient.instance
          .post('/leave/$applicationId/decision', {
            'decision': decision == LeaveDecision.approved
                ? 'Approved'
                : 'Rejected',
            if (comment != null && comment.trim().isNotEmpty)
              'reason': comment.trim(),
          }, authenticated: true);
      return _application(_map(response['data']), null);
    } on ApiException catch (error) {
      throw LeaveManagementServiceException(error.message);
    }
  }

  @override
  Future<void> savePolicy({
    required Map<LeaveType, double> annualEntitlements,
    required Iterable<DateTime> holidays,
    required bool active,
    Iterable<DateTime> gazettedHolidays = const [],
    Iterable<DateTime>? companyHolidays,
  }) async {
    try {
      await ApiClient.instance.patch('/leave/policy', {
        'active': active,
        'holidays': holidays.map(_dateKey).toList(growable: false),
        'gazettedHolidays': gazettedHolidays
            .map(_dateKey)
            .toList(growable: false),
        'companyHolidays': (companyHolidays ?? holidays)
            .map(_dateKey)
            .toList(growable: false),
        'annualEntitlements': {
          for (final type in const [
            LeaveType.casual,
            LeaveType.sick,
            LeaveType.extraordinary,
          ])
            type.code: annualEntitlements[type],
        },
      }, authenticated: true);
    } on ApiException catch (error) {
      throw LeaveManagementServiceException(error.message);
    }
  }

  @override
  Future<void> saveEmployeePolicy({
    required String userId,
    required Map<LeaveType, double> annualEntitlements,
    bool useCompanyDefault = false,
  }) async {
    try {
      await ApiClient.instance.patch('/leave/policy/employee', {
        'userId': userId,
        'useCompanyDefault': useCompanyDefault,
        if (!useCompanyDefault)
          'annualEntitlements': {
            for (final type in const [
              LeaveType.casual,
              LeaveType.sick,
              LeaveType.extraordinary,
            ])
              type.code: annualEntitlements[type],
          },
      }, authenticated: true);
    } on ApiException catch (error) {
      throw LeaveManagementServiceException(error.message);
    }
  }
}

LeaveManagementOverview _overview(Map<String, dynamic> data) {
  final policy = data['policy'] == null ? null : _policy(_map(data['policy']));
  return LeaveManagementOverview(
    policy: policy,
    balances: _list(
      data['balances'],
    ).map((row) => _balance(_map(row))).toList(growable: false),
    applications: _list(
      data['applications'],
    ).map((row) => _application(_map(row), policy)).toList(growable: false),
    teamLeaves: _list(
      data['teamLeaves'],
    ).map((row) => _teamLeave(_map(row))).toList(growable: false),
    approvalRequests: _list(
      data['approvalRequests'],
    ).map((row) => _application(_map(row), policy)).toList(growable: false),
    canViewTeamLeaves: data['canViewTeamLeaves'] == true,
    canApproveLeaves: data['canApproveLeaves'] == true,
    employees: _listOrEmpty(data['employees']).map((row) {
      final item = _map(row);
      return LeavePolicyEmployee(
        id: _string(item['id']),
        fullName: item['fullName'] as String? ?? 'Employee',
        employeeId: item['employeeId'] as String? ?? '',
        role: item['role'] as String? ?? '',
      );
    }).toList(growable: false),
  );
}

LeavePolicy _policy(Map<String, dynamic> json) {
  final rawEntitlements = _map(json['annualEntitlements']);
  return LeavePolicy(
    allowPastDates: json['allowPastDates'] == true,
    weekendsCountAsLeave: json['weekendsCountAsLeave'] == true,
    holidaysCountAsLeave: json['holidaysCountAsLeave'] == true,
    allowPendingCancellation: json['allowPendingCancellation'] == true,
    nonWorkingWeekdays: _list(
      json['nonWorkingWeekdays'],
    ).whereType<num>().map((day) => day.toInt()),
    annualEntitlements: {
      if (rawEntitlements['CL'] is num)
        LeaveType.casual: _number(rawEntitlements['CL']),
      if (rawEntitlements['SL'] is num)
        LeaveType.sick: _number(rawEntitlements['SL']),
      if (rawEntitlements['EOL'] is num)
        LeaveType.extraordinary: _number(rawEntitlements['EOL']),
    },
    employeeEntitlements: _listOrEmpty(json['employeeEntitlements']).map((row) {
      final item = _map(row);
      return EmployeeLeaveEntitlement(
        userId: _string(item['userId']),
        annualEntitlements: {
          if (item['CL'] is num) LeaveType.casual: _number(item['CL']),
          if (item['SL'] is num) LeaveType.sick: _number(item['SL']),
          if (item['EOL'] is num)
            LeaveType.extraordinary: _number(item['EOL']),
        },
      );
    }).toList(growable: false),
    holidays: _listOrEmpty(json['holidays']).map(_date),
    gazettedHolidays: _listOrEmpty(json['gazettedHolidays']).map(_date),
    companyHolidays: json['companyHolidays'] == null
        ? null
        : _list(json['companyHolidays']).map(_date),
    isActive: json['active'] == true,
  );
}

LeaveBalance _balance(Map<String, dynamic> json) => LeaveBalance(
  type: _leaveType(json['category'] as String),
  availableDays: _number(json['availableDays']),
  entitlementDays: _number(json['entitlementDays']),
  usedDays: _number(json['usedDays']),
);

LeaveApplication _application(Map<String, dynamic> json, LeavePolicy? policy) {
  final userValue = json['user'];
  final user = userValue is Map ? Map<String, dynamic>.from(userValue) : null;
  final profileValue = user?['profile'];
  final profile = profileValue is Map
      ? Map<String, dynamic>.from(profileValue)
      : null;
  final fromDate = _date(json['fromDate']);
  final toDate = json['toDate'] == null ? fromDate : _date(json['toDate']);
  final category = _leaveType(json['category'] as String);
  final dayBreakdown = _listOrEmpty(json['dayBreakdown']);
  return LeaveApplication(
    id: _string(json['_id']),
    employeeId:
        user?['employeeId'] as String? ??
        (user?['_id'] is String ? user!['_id'] as String : ''),
    employeeName: user?['fullName'] as String?,
    department: profile?['department'] as String?,
    supervisorName: profile?['supervisorName'] as String?,
    type: category,
    fromDate: fromDate,
    toDate: toDate,
    days: category == LeaveType.shortTime ? 0 : _number(json['requestedDays']),
    reason: _string(json['reason']),
    submittedAt: _date(json['createdAt']),
    status: _status(json['status'] as String),
    dayBreakdown: dayBreakdown.isEmpty
        ? _deriveBreakdown(fromDate, toDate, category)
        : dayBreakdown
              .whereType<Map>()
              .map((row) => _dayBreakdown(Map<String, dynamic>.from(row)))
              .toList(growable: false),
    approvalComment: json['reasonForDecision'] as String?,
    approvalRecords: _approvalRecords(json),
    employeeRole: user?['role'] as String?,
    startMinuteOfDay: _minuteOfDay(json['fromTime']),
    endMinuteOfDay: _minuteOfDay(json['toTime']),
  );
}

List<LeaveDayBreakdown> _deriveBreakdown(
  DateTime fromDate,
  DateTime toDate,
  LeaveType type,
) => [
  for (
    var date = DateTime(fromDate.year, fromDate.month, fromDate.day);
    !date.isAfter(toDate);
    date = date.add(const Duration(days: 1))
  )
    LeaveDayBreakdown(
      date: date,
      part: type == LeaveType.shortTime ? null : LeaveDayPart.fullDay,
    ),
];

LeaveDayBreakdown _dayBreakdown(Map<String, dynamic> json) => LeaveDayBreakdown(
  date: _date(json['date']),
  part: switch (json['part']) {
    'fullDay' => LeaveDayPart.fullDay,
    'firstHalf' => LeaveDayPart.firstHalf,
    'secondHalf' => LeaveDayPart.secondHalf,
    _ => null,
  },
);

List<LeaveApprovalRecord> _approvalRecords(Map<String, dynamic> json) {
  if (json['approver'] == null || json['decidedAt'] == null) return const [];
  final approverValue = json['approver'];
  final approver = approverValue is Map
      ? Map<String, dynamic>.from(approverValue)
      : const <String, dynamic>{};
  return [
    LeaveApprovalRecord(
      approverId: approver['_id'] is String ? approver['_id'] as String : '',
      approverName: approver['fullName'] as String? ?? 'Approver',
      decision: json['status'] == 'Approved'
          ? LeaveDecision.approved
          : LeaveDecision.rejected,
      decidedAt: _date(json['decidedAt']),
      comment: json['reasonForDecision'] as String?,
    ),
  ];
}

TeamLeaveRecord _teamLeave(Map<String, dynamic> json) {
  final userValue = json['user'];
  final user = userValue is Map
      ? Map<String, dynamic>.from(userValue)
      : const <String, dynamic>{};
  return TeamLeaveRecord(
    employeeId: user['_id']?.toString() ?? '',
    employeeName:
        user['fullName'] is String && (user['fullName'] as String).isNotEmpty
        ? user['fullName'] as String
        : 'Unknown employee',
    department: user['role'] as String? ?? '',
    type: _leaveType(json['category'] as String),
    fromDate: _date(json['fromDate']),
    toDate: json['toDate'] == null
        ? _date(json['fromDate'])
        : _date(json['toDate']),
    status: _status(json['status'] as String),
  );
}

LeaveType _leaveType(String code) => switch (code) {
  'CL' => LeaveType.casual,
  'SL' => LeaveType.sick,
  'EOL' => LeaveType.extraordinary,
  'STL' => LeaveType.shortTime,
  _ => throw const LeaveManagementServiceException(
    'The leave response contains an unknown category.',
  ),
};

LeaveStatus _status(String status) => switch (status) {
  'Pending' => LeaveStatus.pending,
  'Approved' => LeaveStatus.approved,
  'Rejected' => LeaveStatus.rejected,
  'Cancelled' => LeaveStatus.cancelled,
  _ => throw const LeaveManagementServiceException(
    'The leave response contains an unknown status.',
  ),
};

String _partCode(LeaveDayPart part) => switch (part) {
  LeaveDayPart.fullDay => 'fullDay',
  LeaveDayPart.firstHalf => 'firstHalf',
  LeaveDayPart.secondHalf => 'secondHalf',
};

int? _minuteOfDay(Object? value) {
  if (value is! String) return null;
  final parts = value.split(':');
  if (parts.length != 2) return null;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null) return null;
  return hour * 60 + minute;
}

String _timeKey(int minuteOfDay) =>
    '${(minuteOfDay ~/ 60).toString().padLeft(2, '0')}:'
    '${(minuteOfDay % 60).toString().padLeft(2, '0')}';

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

DateTime _date(Object? value) {
  if (value is! String) {
    throw const LeaveManagementServiceException(
      'The leave response contains an invalid date.',
    );
  }
  final date = DateTime.tryParse(value);
  if (date == null) {
    throw const LeaveManagementServiceException(
      'The leave response contains an invalid date.',
    );
  }
  return DateTime(date.year, date.month, date.day);
}

String _string(Object? value) {
  if (value is! String) {
    throw const LeaveManagementServiceException(
      'The leave response contains invalid text.',
    );
  }
  return value;
}

double _number(Object? value) {
  if (value is! num) {
    throw const LeaveManagementServiceException(
      'The leave response contains an invalid number.',
    );
  }
  return value.toDouble();
}

Map<String, dynamic> _map(Object? value) {
  if (value is! Map) {
    throw const LeaveManagementServiceException(
      'The leave response has an invalid shape.',
    );
  }
  return Map<String, dynamic>.from(value);
}

List<dynamic> _list(Object? value) {
  if (value is! List) {
    throw const LeaveManagementServiceException(
      'The leave response has an invalid shape.',
    );
  }
  return value;
}

List<dynamic> _listOrEmpty(Object? value) => value is List ? value : const [];

Future<Map<String, Object>?> _leaveLocation() async {
  try {
    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 8),
      ),
    );
    return {
      'latitude': position.latitude,
      'longitude': position.longitude,
      'accuracy': position.accuracy,
    };
  } catch (_) {
    return null;
  }
}
