import '../../../core/network/api_client.dart';
import '../../auth/models/auth_session.dart';
import '../models/employee_location.dart';
import 'attendance_location_label.dart';
import 'attendance_preview_data.dart';

class AttendanceOversightResult {
  const AttendanceOversightResult({
    required this.records,
    required this.corrections,
  });

  final List<AttendancePreviewRecord> records;
  final List<AttendanceCorrectionPreview> corrections;
}

abstract interface class AttendanceOversightService {
  Future<AttendanceOversightResult> fetchMonth(
    DateTime month, {
    String? employeeId,
  });

  Future<void> correctCheckOut({
    required String sessionId,
    required DateTime checkOutAt,
    required String reason,
  });
}

class ApiAttendanceOversightService implements AttendanceOversightService {
  const ApiAttendanceOversightService();

  @override
  Future<AttendanceOversightResult> fetchMonth(
    DateTime month, {
    String? employeeId,
  }) async {
    final from = DateTime(month.year, month.month, 1);
    final to = DateTime(month.year, month.month + 1, 0);
    final records = <AttendancePreviewRecord>[];
    final corrections = <AttendanceCorrectionPreview>[];
    var page = 1;
    var totalPages = 1;
    while (page <= totalPages) {
      final query = Uri(
        queryParameters: {
          'from': _dateKey(from),
          'to': _dateKey(to),
          'page': '$page',
          'limit': '100',
          'userId': ?employeeId,
        },
      ).query;
      final response = await ApiClient.instance.get('/attendance?$query');
      final data = response['data'];
      if (data is! Map ||
          data['items'] is! List ||
          data['pagination'] is! Map) {
        throw const ApiException('The attendance response was invalid.');
      }
      final pagination = Map<String, dynamic>.from(data['pagination'] as Map);
      final total = pagination['total'];
      if (total is! num || total < 0) {
        throw const ApiException('The attendance pagination was invalid.');
      }
      totalPages = (total / 100).ceil();
      for (final item in data['items'] as List) {
        if (item is! Map) {
          throw const ApiException('The attendance response was invalid.');
        }
        final day = Map<String, dynamic>.from(item);
        final user = _map(day['user']);
        final userId = _id(user?['_id']) ?? _id(day['_id']);
        final name = user?['fullName'] is String
            ? user!['fullName'] as String
            : 'Unknown employee';
        final date = DateTime.tryParse('${day['date']}');
        if (userId == null || date == null) continue;
        final sessions = day['sessions'];
        if (sessions is List) {
          for (final value in sessions) {
            final session = _map(value);
            if (session == null) continue;
            final record = _record(session, userId, name, user?['role'], date);
            if (record != null) records.add(record);
          }
        }
        if (day['status'] == 'LWP' && (sessions is! List || sessions.isEmpty)) {
          records.add(
            AttendancePreviewRecord(
              id: '${day['_id']}',
              userId: userId,
              name: name,
              role: _role(user?['role']),
              date: date,
              checkInAt: null,
              checkInLocation: null,
              checkInAddress: null,
              isLwp: true,
            ),
          );
        }
        final history = day['correctionHistory'];
        if (history is List) {
          for (final value in history) {
            final correction = _map(value);
            if (correction == null) continue;
            final next = _map(correction['next']);
            final actor = _map(correction['by']);
            final correctedAt = DateTime.tryParse('${next?['checkOutAt']}');
            final at = DateTime.tryParse('${correction['at']}');
            if (correctedAt == null || at == null) continue;
            corrections.add(
              AttendanceCorrectionPreview(
                recordId: '${next?['sessionId'] ?? ''}',
                recordedBy: actor?['fullName'] is String
                    ? actor!['fullName'] as String
                    : 'Authorized administrator',
                reason: correction['reason'] is String
                    ? correction['reason'] as String
                    : '',
                correctedAt: at,
                dateTime: correctedAt,
              ),
            );
          }
        }
      }
      page++;
    }
    for (final record in records) {
      record.checkInAddress = await resolveAttendancePlace(
        address: record.checkInAddress,
        location: record.checkInLocation,
      );
      if (record.checkOutAt != null) {
        record.checkOutAddress = await resolveAttendancePlace(
          address: record.checkOutAddress,
          location: record.checkOutLocation,
        );
      }
    }
    return AttendanceOversightResult(
      records: records,
      corrections: corrections,
    );
  }

  @override
  Future<void> correctCheckOut({
    required String sessionId,
    required DateTime checkOutAt,
    required String reason,
  }) async {
    await ApiClient.instance.post('/attendance/$sessionId/correction', {
      'checkOutAt': checkOutAt.toUtc().toIso8601String(),
      'reason': reason,
    }, authenticated: true);
  }

  AttendancePreviewRecord? _record(
    Map<String, dynamic> session,
    String userId,
    String name,
    Object? role,
    DateTime date,
  ) {
    final checkInAt = DateTime.tryParse('${session['checkInAt']}')?.toLocal();
    final id = _id(session['_id']);
    if (checkInAt == null || id == null) return null;
    final checkOutAt = session['checkOutAt'] == null
        ? null
        : DateTime.tryParse('${session['checkOutAt']}')?.toLocal();
    final checkIn = _map(session['checkInLocation']);
    final checkOut = _map(session['checkOutLocation']);
    return AttendancePreviewRecord(
      id: id,
      userId: userId,
      name: name,
      role: _role(role),
      date: date,
      checkInAt: checkInAt,
      checkInLocation: _location(checkIn, checkInAt),
      checkInAddress: readableAttendancePlace(checkIn?['address'] as String?),
      checkOutAt: checkOutAt,
      checkOutLocation: checkOut == null || checkOutAt == null
          ? null
          : _location(checkOut, checkOutAt),
      checkOutAddress: readableAttendancePlace(checkOut?['address'] as String?),
    );
  }

  EmployeeLocation? _location(Map<String, dynamic>? json, DateTime capturedAt) {
    if (json == null || json['latitude'] is! num || json['longitude'] is! num) {
      return null;
    }
    return EmployeeLocation(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      accuracyMeters: json['accuracy'] is num
          ? (json['accuracy'] as num).toDouble()
          : 0,
      capturedAt: capturedAt,
    );
  }

  UserRole _role(Object? value) => switch (value) {
    'GM Admin' => UserRole.gmAdministrator,
    'Tentative Sheet Admin' => UserRole.administrator,
    'CEO Super Admin' => UserRole.ceoSuperAdmin,
    'Store Keeper' => UserRole.storeKeeper,
    'Manager' => UserRole.manager,
    _ => UserRole.employee,
  };

  Map<String, dynamic>? _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;

  String? _id(Object? value) {
    if (value is String) return value;
    final map = _map(value);
    final id = map?['_id'];
    return id is String ? id : null;
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
