import 'package:flutter/foundation.dart';

import '../../auth/models/auth_session.dart';
import '../models/employee_location.dart';

class AttendancePreviewRecord {
  AttendancePreviewRecord({
    required this.id,
    required this.userId,
    required this.name,
    required this.role,
    required this.date,
    required this.checkInAt,
    required this.checkInLocation,
    required this.checkInAddress,
    this.checkOutAt,
    this.checkOutLocation,
    this.checkOutAddress,
    this.isLwp = false,
    this.isSample = false,
  });

  final String id;
  final String userId;
  final String name;
  final UserRole role;
  final DateTime date;
  DateTime? checkInAt;
  EmployeeLocation? checkInLocation;
  String? checkInAddress;
  DateTime? checkOutAt;
  EmployeeLocation? checkOutLocation;
  String? checkOutAddress;
  final bool isLwp;
  final bool isSample;

  Duration get workingDuration {
    final start = checkInAt;
    if (start == null) return Duration.zero;
    return (checkOutAt ?? DateTime.now()).difference(start);
  }
}

class AttendanceCorrectionPreview {
  const AttendanceCorrectionPreview({
    required this.recordId,
    required this.recordedBy,
    required this.reason,
    required this.correctedAt,
    required this.dateTime,
  });

  final String recordId;
  final String recordedBy;
  final String reason;
  final DateTime correctedAt;
  final DateTime dateTime;
}

class AttendancePreviewData extends ChangeNotifier {
  AttendancePreviewData._() {
    final today = DateTime.now();
    records.addAll([
      AttendancePreviewRecord(
        id: 'preview-employee-001',
        userId: 'demo-employee-001',
        name: 'Ahmed Khan',
        role: UserRole.employee,
        date: DateTime(today.year, today.month, today.day),
        checkInAt: today.subtract(const Duration(hours: 4)),
        checkInLocation: EmployeeLocation(
          latitude: 33.6844,
          longitude: 73.0479,
          accuracyMeters: 8.5,
          capturedAt: today.subtract(const Duration(hours: 4)),
        ),
        checkInAddress: 'Sample location · Islamabad',
        checkOutAt: today.subtract(const Duration(hours: 1)),
        checkOutLocation: EmployeeLocation(
          latitude: 33.6851,
          longitude: 73.0482,
          accuracyMeters: 7.2,
          capturedAt: today.subtract(const Duration(hours: 1)),
        ),
        checkOutAddress: 'Sample location · Islamabad',
        isSample: true,
      ),
      AttendancePreviewRecord(
        id: 'preview-employee-002',
        userId: 'demo-employee-002',
        name: 'Sara Ali',
        role: UserRole.employee,
        date: DateTime(today.year, today.month, today.day),
        checkInAt: today.subtract(const Duration(hours: 5)),
        checkInLocation: EmployeeLocation(
          latitude: 31.5204,
          longitude: 74.3587,
          accuracyMeters: 11,
          capturedAt: today.subtract(const Duration(hours: 5)),
        ),
        checkInAddress: 'Sample location · Lahore',
        isSample: true,
      ),
      AttendancePreviewRecord(
        id: 'preview-gm-001',
        userId: 'debug-demo-gm-admin',
        name: 'Demo GM Admin',
        role: UserRole.gmAdministrator,
        date: DateTime(today.year, today.month, today.day),
        checkInAt: today.subtract(const Duration(hours: 3)),
        checkInLocation: EmployeeLocation(
          latitude: 33.6938,
          longitude: 73.0652,
          accuracyMeters: 9,
          capturedAt: today.subtract(const Duration(hours: 3)),
        ),
        checkInAddress: 'Sample location · Blue Area',
        checkOutAt: today.subtract(const Duration(minutes: 30)),
        checkOutLocation: EmployeeLocation(
          latitude: 33.6941,
          longitude: 73.0655,
          accuracyMeters: 8,
          capturedAt: today.subtract(const Duration(minutes: 30)),
        ),
        checkOutAddress: 'Sample location · Blue Area',
        isSample: true,
      ),
      AttendancePreviewRecord(
        id: 'preview-admin-001',
        userId: 'debug-demo-admin',
        name: 'Demo Tentative Sheet Admin',
        role: UserRole.administrator,
        date: DateTime(today.year, today.month, today.day),
        checkInAt: today.subtract(const Duration(hours: 2)),
        checkInLocation: EmployeeLocation(
          latitude: 24.8607,
          longitude: 67.0011,
          accuracyMeters: 12,
          capturedAt: today.subtract(const Duration(hours: 2)),
        ),
        checkInAddress: 'Sample location · Karachi',
        isSample: true,
      ),
      AttendancePreviewRecord(
        id: 'preview-store-001',
        userId: 'debug-demo-store-keeper',
        name: 'Demo Store Keeper',
        role: UserRole.storeKeeper,
        date: DateTime(today.year, today.month, today.day),
        checkInAt: today.subtract(const Duration(hours: 6)),
        checkInLocation: EmployeeLocation(
          latitude: 34.0151,
          longitude: 71.5249,
          accuracyMeters: 10,
          capturedAt: today.subtract(const Duration(hours: 6)),
        ),
        checkInAddress: 'Sample location · Peshawar',
        checkOutAt: today.subtract(const Duration(hours: 1)),
        checkOutLocation: EmployeeLocation(
          latitude: 34.0154,
          longitude: 71.5252,
          accuracyMeters: 9,
          capturedAt: today.subtract(const Duration(hours: 1)),
        ),
        checkOutAddress: 'Sample location · Peshawar',
        isSample: true,
      ),
      AttendancePreviewRecord(
        id: 'preview-lwp-001',
        userId: 'demo-employee-003',
        name: 'Bilal Hussain',
        role: UserRole.employee,
        date: DateTime(today.year, today.month, today.day - 1),
        checkInAt: null,
        checkInLocation: null,
        checkInAddress: null,
        isLwp: true,
        isSample: true,
      ),
    ]);
  }

  static final AttendancePreviewData instance = AttendancePreviewData._();

  final List<AttendancePreviewRecord> records = [];
  final List<AttendanceCorrectionPreview> corrections = [];
  int _nextId = 0;

  AttendancePreviewRecord? todayFor(String userId) {
    final now = DateTime.now();
    for (final record in records.reversed) {
      if (record.userId == userId &&
          _sameDay(record.date, now) &&
          !record.isLwp &&
          !record.isSample) {
        return record;
      }
    }
    return null;
  }

  AttendancePreviewRecord checkIn({
    required AuthUser user,
    required EmployeeLocation location,
    required String? address,
  }) {
    final current = todayFor(user.id);
    if (current?.checkInAt != null && current?.checkOutAt == null) {
      throw StateError('There is already an open check-in for today.');
    }
    final record = AttendancePreviewRecord(
      id: 'staff-attendance-${DateTime.now().microsecondsSinceEpoch}-${_nextId++}',
      userId: user.id,
      name: user.displayName ?? user.email,
      role: user.role,
      date: DateTime(
        location.capturedAt.year,
        location.capturedAt.month,
        location.capturedAt.day,
      ),
      checkInAt: location.capturedAt,
      checkInLocation: location,
      checkInAddress: address,
    );
    records.add(record);
    notifyListeners();
    return record;
  }

  void checkOut({
    required AttendancePreviewRecord record,
    required EmployeeLocation location,
    required String? address,
  }) {
    if (record.checkOutAt != null) {
      throw StateError('This attendance session is already checked out.');
    }
    record
      ..checkOutAt = location.capturedAt
      ..checkOutLocation = location
      ..checkOutAddress = address;
    notifyListeners();
  }

  void correctCheckOut({
    required AttendancePreviewRecord record,
    required DateTime checkOutAt,
    required AuthUser actor,
    required String reason,
  }) {
    if (reason.trim().isEmpty) {
      throw ArgumentError.value(reason, 'reason');
    }
    record.checkOutAt = checkOutAt;
    corrections.insert(
      0,
      AttendanceCorrectionPreview(
        recordId: record.id,
        recordedBy: actor.displayName ?? actor.email,
        reason: reason.trim(),
        correctedAt: DateTime.now(),
        dateTime: checkOutAt,
      ),
    );
    notifyListeners();
  }

  bool _sameDay(DateTime first, DateTime second) =>
      first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;
}
