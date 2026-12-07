import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../auth/models/auth_session.dart';
import '../models/employee_location.dart';
import '../services/api_attendance_oversight_service.dart';
import '../services/api_attendance_service.dart';
import '../services/attendance_preview_data.dart';
import '../services/geolocator_location_service.dart';
import '../services/location_service.dart';
import '../services/offline_place_lookup_service.dart';

class StaffAttendanceScreen extends StatefulWidget {
  const StaffAttendanceScreen({
    super.key,
    required this.session,
    this.locationService = const GeolocatorLocationService(),
    this.placeLookupService = const OfflinePlaceLookupService(),
    this.attendanceService = const ApiAttendanceService(),
    this.historyService = const ApiAttendanceOversightService(),
  });

  final AuthSession session;
  final LocationService locationService;
  final PlaceLookupService placeLookupService;
  final StaffAttendanceService attendanceService;
  final AttendanceOversightService historyService;

  @override
  State<StaffAttendanceScreen> createState() => _StaffAttendanceScreenState();
}

class _StaffAttendanceScreenState extends State<StaffAttendanceScreen> {
  List<AttendancePreviewRecord> _records = const [];
  late DateTime _visibleMonth;
  DateTime? _selectedDate;
  Timer? _timer;
  bool _isCapturing = false;
  bool _isLoading = true;
  String? _loadError;
  AttendancePreviewRecord? _todayAttendance;

  bool get _hasStaffRole => {
    UserRole.gmAdministrator,
    UserRole.administrator,
    UserRole.storeKeeper,
  }.contains(widget.session.user.role);

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _visibleMonth = DateTime(now.year, now.month);
    _selectedDate = DateTime(now.year, now.month, now.day);
    if (_hasStaffRole) unawaited(_loadMonth());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadMonth() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    try {
      final result = await widget.historyService.fetchMonth(
        _visibleMonth,
        employeeId: widget.session.user.id,
      );
      final now = DateTime.now();
      final currentMonth = DateTime(now.year, now.month);
      final todayResult = _sameMonth(_visibleMonth, currentMonth)
          ? result
          : await widget.historyService.fetchMonth(
              currentMonth,
              employeeId: widget.session.user.id,
            );
      if (!mounted) return;
      setState(() {
        _records = result.records
            .where((record) => record.userId == widget.session.user.id)
            .toList(growable: false);
        final todayRecords =
            todayResult.records
                .where(
                  (record) =>
                      record.userId == widget.session.user.id &&
                      _sameDay(record.date, now) &&
                      !record.isLwp &&
                      !record.isSample,
                )
                .toList()
              ..sort((a, b) => a.checkInAt!.compareTo(b.checkInAt!));
        _todayAttendance = todayRecords.isEmpty ? null : todayRecords.last;
        _isLoading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _loadError = error.message;
          _isLoading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loadError = 'Unable to load attendance: $error';
          _isLoading = false;
        });
      }
    }
  }

  Future<({EmployeeLocation location, String? address})>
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
            ? 'Location permission is permanently denied. Enable it in Android settings to record attendance.'
            : 'Location permission is required for attendance check-in and check-out.',
      );
    }
    if (!await widget.locationService.isLocationServiceEnabled()) {
      throw const LocationAccessException(
        reason: LocationFailureReason.serviceDisabled,
        message: 'GPS is disabled. Enable location services and try again.',
      );
    }
    final location = await widget.locationService.getCurrentLocation();
    String? address;
    try {
      final result = await widget.placeLookupService.lookup(location);
      address = result.primaryLabel;
    } on OfflinePlaceDataException {
      address = null;
    }
    return (location: location, address: address);
  }

  Future<void> _recordAttendance({required bool checkOut}) async {
    if (_isCapturing) return;
    final current = _todayAttendance;
    if (checkOut &&
        (current?.checkInAt == null || current?.checkOutAt != null)) {
      return;
    }
    if (!checkOut &&
        current?.checkInAt != null &&
        current?.checkOutAt == null) {
      return;
    }
    setState(() => _isCapturing = true);
    try {
      final capture = await _captureLocation();
      if (!mounted) return;
      if (checkOut) {
        await widget.attendanceService.checkOut(
          location: capture.location,
          address: capture.address,
        );
        if (!mounted) return;
        setState(() {
          _visibleMonth = DateTime(
            capture.location.capturedAt.year,
            capture.location.capturedAt.month,
          );
          _selectedDate = _dateOnly(capture.location.capturedAt);
        });
        await _loadMonth();
        _showMessage('Check-out saved to your attendance record.');
      } else {
        await widget.attendanceService.checkIn(
          location: capture.location,
          sessionType: 'Normal',
          address: capture.address,
        );
        if (!mounted) return;
        setState(() {
          _visibleMonth = DateTime(
            capture.location.capturedAt.year,
            capture.location.capturedAt.month,
          );
          _selectedDate = _dateOnly(capture.location.capturedAt);
        });
        await _loadMonth();
        _showMessage('Check-in saved to your attendance record.');
      }
    } on LocationAccessException catch (error) {
      _showMessage(error.message);
    } on StateError catch (error) {
      _showMessage(error.message);
    } on ApiException catch (error) {
      _showMessage(error.message);
    } catch (error) {
      _showMessage('Unable to record attendance: $error');
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasStaffRole) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'Staff attendance access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }
    final records =
        _records.where((record) => !record.isLwp && !record.isSample).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final today = _todayAttendance;
    final selected = _selectedDate ?? DateTime.now();
    final selectedRecords = records
        .where((record) => _sameDay(record.date, selected))
        .toList();
    return Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: const Text('My Attendance'),
        backgroundColor: AppColors.darkSurface,
        actions: [
          IconButton(
            tooltip: 'Refresh attendance',
            onPressed: _isLoading ? null : _loadMonth,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () => Navigator.of(
              context,
            ).pushNamedAndRemoveUntil('/login', (_) => false),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_loadError != null)
            _AttendanceLoadError(message: _loadError!, onRetry: _loadMonth),
          if (_loadError == null) const _AttendanceSyncNotice(),
          const SizedBox(height: 12),
          _TodayAttendanceCard(
            record: today,
            workingDuration: today?.workingDuration ?? Duration.zero,
            isBusy: _isCapturing,
            onCheckIn: () => _recordAttendance(checkOut: false),
            onCheckOut: () => _recordAttendance(checkOut: true),
          ),
          const SizedBox(height: 14),
          _MonthCalendar(
            month: _visibleMonth,
            records: records,
            selectedDate: selected,
            onPrevious: () => _moveMonth(-1),
            onNext: () => _moveMonth(1),
            onSelect: (date) => setState(() => _selectedDate = date),
          ),
          const SizedBox(height: 14),
          _HistoryDetails(
            date: selected,
            records: selectedRecords,
            clock: DateTime.now(),
          ),
          const SizedBox(height: 14),
          const _LocationPrivacyNote(),
          const SizedBox(height: 18),
          const Text(
            'Attendance History',
            style: TextStyle(
              color: AppColors.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (_isLoading && records.isEmpty)
            const Center(child: CircularProgressIndicator())
          else if (records.isEmpty)
            const _EmptyAttendance(
              message: 'No attendance sessions recorded for this month.',
            ),
          for (final record in records) _HistoryRecordTile(record: record),
        ],
      ),
    );
  }

  void _moveMonth(int offset) {
    setState(() {
      _visibleMonth = DateTime(
        _visibleMonth.year,
        _visibleMonth.month + offset,
      );
    });
    unawaited(_loadMonth());
  }
}

class _TodayAttendanceCard extends StatelessWidget {
  const _TodayAttendanceCard({
    required this.record,
    required this.workingDuration,
    required this.isBusy,
    required this.onCheckIn,
    required this.onCheckOut,
  });

  final AttendancePreviewRecord? record;
  final Duration workingDuration;
  final bool isBusy;
  final VoidCallback onCheckIn;
  final VoidCallback onCheckOut;

  @override
  Widget build(BuildContext context) {
    final isOpen = record?.checkInAt != null && record?.checkOutAt == null;
    final isComplete = record?.checkOutAt != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF382047), Color(0xFF21152B)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.primaryPurple.withValues(alpha: 0.4),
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
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  "Today's Attendance",
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _AttendanceStatus(
                label: isOpen
                    ? 'Checked In'
                    : isComplete
                    ? 'Checked Out'
                    : 'Not Checked In',
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (record?.checkInAt != null) ...[
            _EventDetails(
              label: 'Check-in',
              time: record!.checkInAt!,
              location: record!.checkInLocation,
              address: record!.checkInAddress,
            ),
            const Divider(height: 22),
            if (record!.checkOutAt != null)
              _EventDetails(
                label: 'Check-out',
                time: record!.checkOutAt!,
                location: record!.checkOutLocation,
                address: record!.checkOutAddress,
              )
            else
              Text(
                'Check-out location will be captured separately when you check out.',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.57),
                  fontSize: 11,
                ),
              ),
            const SizedBox(height: 10),
            _SummaryRow(
              label: 'Total working hours',
              value: _durationLabel(workingDuration),
            ),
          ] else
            Text(
              'Check in to record your start time and current GPS location.',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.66),
                fontSize: 12,
              ),
            ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: isBusy
                ? null
                : isOpen
                ? onCheckOut
                : isComplete
                ? onCheckIn
                : onCheckIn,
            icon: isBusy
                ? const SizedBox(
                    height: 17,
                    width: 17,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(isOpen ? Icons.logout_rounded : Icons.login_rounded),
            label: Text(
              isBusy
                  ? 'Capturing GPS location…'
                  : isOpen
                  ? 'Check Out'
                  : isComplete
                  ? 'Check In Again'
                  : 'Check In',
            ),
            style: FilledButton.styleFrom(
              backgroundColor: isOpen
                  ? const Color(0xFFB63D4D)
                  : AppColors.primaryPurple,
              foregroundColor: AppColors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ],
      ),
    );
  }
}

class _EventDetails extends StatelessWidget {
  const _EventDetails({
    required this.label,
    required this.time,
    required this.location,
    required this.address,
  });

  final String label;
  final DateTime time;
  final EmployeeLocation? location;
  final String? address;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _SummaryRow(label: label, value: _timeLabel(time)),
      const SizedBox(height: 5),
      Text(
        address ?? 'Readable location unavailable',
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.7),
          fontSize: 11,
        ),
      ),
      if (location != null) ...[
        const SizedBox(height: 3),
        Text(
          'GPS ${location!.latitude.toStringAsFixed(5)}, '
          '${location!.longitude.toStringAsFixed(5)} · '
          '±${location!.accuracyMeters.toStringAsFixed(0)} m · '
          '${_timeLabel(location!.capturedAt)}',
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.52),
            fontSize: 10,
          ),
        ),
      ],
    ],
  );
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(color: AppColors.white.withValues(alpha: 0.6)),
        ),
      ),
      Text(
        value,
        style: const TextStyle(
          color: AppColors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _AttendanceStatus extends StatelessWidget {
  const _AttendanceStatus({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final color = label == 'Checked In'
        ? const Color(0xFF31C982)
        : label == 'Checked Out'
        ? const Color(0xFF64B5F6)
        : const Color(0xFFFFB454);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 10)),
    );
  }
}

class _MonthCalendar extends StatelessWidget {
  const _MonthCalendar({
    required this.month,
    required this.records,
    required this.selectedDate,
    required this.onPrevious,
    required this.onNext,
    required this.onSelect,
  });

  final DateTime month;
  final List<AttendancePreviewRecord> records;
  final DateTime selectedDate;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final firstWeekday = DateTime(month.year, month.month, 1).weekday % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final rows = ((firstWeekday + daysInMonth) / 7).ceil();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.darkSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Monthly Attendance Calendar',
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                onPressed: onPrevious,
                icon: const Icon(Icons.chevron_left),
                visualDensity: VisualDensity.compact,
              ),
              Text(
                '${_monthName(month.month)} ${month.year}',
                style: const TextStyle(color: AppColors.white, fontSize: 12),
              ),
              IconButton(
                onPressed: onNext,
                icon: const Icon(Icons.chevron_right),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          Row(
            children: [
              for (final day in ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
                Expanded(
                  child: Center(
                    child: Text(
                      day,
                      style: TextStyle(color: Color(0xFF96969C), fontSize: 10),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          for (var row = 0; row < rows; row++)
            Row(
              children: [
                for (var column = 0; column < 7; column++)
                  Expanded(
                    child: _calendarCell(
                      firstWeekday,
                      daysInMonth,
                      row,
                      column,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _calendarCell(int firstWeekday, int daysInMonth, int row, int column) {
    final day = row * 7 + column - firstWeekday + 1;
    if (day < 1 || day > daysInMonth) return const SizedBox(height: 38);
    final date = DateTime(month.year, month.month, day);
    final hasRecord = records.any((record) => _sameDay(record.date, date));
    final selected = _sameDay(date, selectedDate);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onSelect(date),
        child: Container(
          height: 34,
          decoration: BoxDecoration(
            color: selected
                ? AppColors.primaryPurple.withValues(alpha: 0.3)
                : Colors.transparent,
            border: selected
                ? Border.all(color: AppColors.primaryPurple)
                : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$day',
                style: TextStyle(
                  color: hasRecord
                      ? AppColors.white
                      : AppColors.white.withValues(alpha: 0.55),
                  fontSize: 11,
                ),
              ),
              if (hasRecord)
                Container(
                  width: 4,
                  height: 4,
                  decoration: const BoxDecoration(
                    color: Color(0xFF31C982),
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryDetails extends StatelessWidget {
  const _HistoryDetails({
    required this.date,
    required this.records,
    required this.clock,
  });

  final DateTime date;
  final List<AttendancePreviewRecord> records;
  final DateTime clock;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.darkSurface,
      borderRadius: BorderRadius.circular(15),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Attendance Details · ${_dateLabel(date)}',
          style: const TextStyle(
            color: AppColors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        if (records.isEmpty)
          Text(
            'No attendance record for this date.',
            style: TextStyle(color: AppColors.white.withValues(alpha: 0.55)),
          ),
        for (final record in records) ...[
          _EventDetails(
            label: 'Check-in',
            time: record.checkInAt!,
            location: record.checkInLocation,
            address: record.checkInAddress,
          ),
          const Divider(height: 20),
          if (record.checkOutAt != null)
            _EventDetails(
              label: 'Check-out',
              time: record.checkOutAt!,
              location: record.checkOutLocation,
              address: record.checkOutAddress,
            )
          else
            const Text(
              'Check-out not recorded.',
              style: TextStyle(color: Color(0xFFFFB454), fontSize: 11),
            ),
          const SizedBox(height: 8),
          _SummaryRow(
            label: 'Working duration',
            value: _durationLabel(
              record.checkOutAt == null
                  ? clock.difference(record.checkInAt!)
                  : record.workingDuration,
            ),
          ),
        ],
      ],
    ),
  );
}

class _HistoryRecordTile extends StatelessWidget {
  const _HistoryRecordTile({required this.record});

  final AttendancePreviewRecord record;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    margin: const EdgeInsets.only(top: 7),
    child: ExpansionTile(
      leading: const Icon(
        Icons.event_available,
        color: AppColors.primaryPurple,
      ),
      title: Text(
        _dateLabel(record.date),
        style: const TextStyle(color: AppColors.white),
      ),
      subtitle: Text(
        '${_timeLabel(record.checkInAt!)} · '
        '${record.checkOutAt == null ? 'Check-out missing' : _durationLabel(record.workingDuration)}',
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _HistoryDetails(
            date: record.date,
            records: [record],
            clock: DateTime.now(),
          ),
        ),
      ],
    ),
  );
}

class _AttendanceSyncNotice extends StatelessWidget {
  const _AttendanceSyncNotice();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(
      color: const Color(0xFF1F332B),
      borderRadius: BorderRadius.circular(12),
    ),
    child: const Row(
      children: [
        Icon(Icons.cloud_done_outlined, color: Color(0xFF63D69A), size: 18),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'Attendance is saved to the company server. GPS is captured only when you check in or out.',
            style: TextStyle(color: AppColors.white, fontSize: 11),
          ),
        ),
      ],
    ),
  );
}

class _AttendanceLoadError extends StatelessWidget {
  const _AttendanceLoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: ListTile(
      leading: const Icon(Icons.cloud_off_outlined, color: Color(0xFFFFB454)),
      title: Text(message, style: const TextStyle(color: AppColors.white)),
      trailing: IconButton(
        tooltip: 'Retry',
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
      ),
    ),
  );
}

class _LocationPrivacyNote extends StatelessWidget {
  const _LocationPrivacyNote();

  @override
  Widget build(BuildContext context) => Text(
    'Location is requested only when you tap Check In or Check Out. '
    'No continuous or background tracking is used.',
    style: TextStyle(
      color: AppColors.white.withValues(alpha: 0.5),
      fontSize: 11,
    ),
  );
}

class _EmptyAttendance extends StatelessWidget {
  const _EmptyAttendance({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: TextStyle(color: AppColors.white.withValues(alpha: 0.55)),
    ),
  );
}

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

bool _sameMonth(DateTime first, DateTime second) =>
    first.year == second.year && first.month == second.month;

bool _sameDay(DateTime first, DateTime second) =>
    first.year == second.year &&
    first.month == second.month &&
    first.day == second.day;

String _timeLabel(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')} · ${_dateLabel(date)}';

String _dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')} ${_monthName(date.month)} ${date.year}';

String _monthName(int month) => const [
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
][month - 1];

String _durationLabel(Duration duration) {
  final safe = duration.isNegative ? Duration.zero : duration;
  final hours = safe.inHours.toString().padLeft(2, '0');
  final minutes = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
  return '$hours h $minutes m';
}
