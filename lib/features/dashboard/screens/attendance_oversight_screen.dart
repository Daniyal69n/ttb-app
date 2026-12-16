import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../auth/models/auth_session.dart';
import '../models/employee_location.dart';
import '../services/api_attendance_oversight_service.dart';
import '../services/attendance_preview_data.dart';

enum AttendanceOversightSection {
  overview,
  employees,
  staff,
  calendar,
  gpsLocations,
  missingCheckOuts,
  lwp,
  reports,
  corrections,
}

class AttendanceOversightScreen extends StatefulWidget {
  const AttendanceOversightScreen({
    super.key,
    required this.session,
    this.initialSection = AttendanceOversightSection.overview,
    this.service = const ApiAttendanceOversightService(),
  });

  final AuthSession session;
  final AttendanceOversightSection initialSection;
  final AttendanceOversightService service;

  @override
  State<AttendanceOversightScreen> createState() =>
      _AttendanceOversightScreenState();
}

class _AttendanceOversightScreenState extends State<AttendanceOversightScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<AttendancePreviewRecord> _records = const [];
  bool _isLoading = true;
  String? _error;

  bool get _isCeo => widget.session.user.role == UserRole.ceoSuperAdmin;
  bool get _hasAccess =>
      _isCeo || widget.session.user.role == UserRole.gmAdministrator;

  @override
  void initState() {
    super.initState();
    if (_hasAccess) unawaited(_loadMonth());
  }

  @override
  void didUpdateWidget(covariant AttendanceOversightScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_hasAccess &&
        (oldWidget.session.user.id != widget.session.user.id ||
            oldWidget.service != widget.service)) {
      unawaited(_loadMonth());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasAccess) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'Attendance oversight access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: Text(_title),
        backgroundColor: AppColors.darkSurface,
        actions: [
          IconButton(
            tooltip: 'Refresh attendance',
            onPressed: _isLoading ? null : _loadMonth,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _OverviewEmpty(message: _error!)
          : _buildRecords(_filteredRecords),
    );
  }

  Future<void> _loadMonth() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await widget.service.fetchMonth(_month);
      if (!mounted) return;
      setState(() {
        _records = result.records;
        _isLoading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load attendance: $error';
        _isLoading = false;
      });
    }
  }

  String get _title => 'Attendance Overview';

  List<AttendancePreviewRecord> get _filteredRecords {
    final records = _records.where((record) => _sameMonth(record.date, _month)).toList()
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        if (byDate != 0) return byDate;
        return a.name.compareTo(b.name);
      });
    return records;
  }

  Widget _buildRecords(List<AttendancePreviewRecord> records) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _monthControls(),
      if (records.isEmpty)
        const _OverviewEmpty(message: 'No attendance records for this month.')
      else
        for (final record in records)
          _AttendanceRecordCard(
            record: record,
            showGps: true,
            canCorrect:
                record.userId != widget.session.user.id &&
                (_isCeo ||
                    (widget.session.user.role == UserRole.gmAdministrator &&
                        record.role != UserRole.gmAdministrator &&
                        record.role != UserRole.ceoSuperAdmin)),
            onCorrect: () => _correctCheckOut(record),
          ),
    ],
  );

  Widget _monthControls() => Card(
    color: AppColors.darkSurface,
    child: Row(
      children: [
        IconButton(
          onPressed: () => _moveMonth(-1),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Center(
            child: Text(
              '${_monthName(_month.month)} ${_month.year}',
              style: const TextStyle(
                color: AppColors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: () => _moveMonth(1),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    ),
  );

  void _moveMonth(int offset) {
    setState(() => _month = DateTime(_month.year, _month.month + offset));
    unawaited(_loadMonth());
  }

  Future<void> _correctCheckOut(AttendancePreviewRecord record) async {
    final result = await showDialog<({DateTime checkOutAt, String reason})>(
      context: context,
      builder: (_) => _CorrectionDialog(record: record),
    );
    if (!mounted || result == null) return;
    try {
      await widget.service.correctCheckOut(
        sessionId: record.id,
        checkOutAt: result.checkOutAt,
        reason: result.reason,
      );
      await _loadMonth();
      if (mounted) _showMessage('Attendance correction saved.');
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (error) {
      if (mounted) _showMessage('Unable to save attendance correction: $error');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _AttendanceRecordCard extends StatelessWidget {
  const _AttendanceRecordCard({
    required this.record,
    required this.showGps,
    required this.canCorrect,
    required this.onCorrect,
  });

  final AttendancePreviewRecord record;
  final bool showGps;
  final bool canCorrect;
  final VoidCallback onCorrect;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    margin: const EdgeInsets.only(bottom: 9),
    child: Padding(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  record.name,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _TinyTag(label: _roleLabel(record.role)),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${_dateLabel(record.date)} · ${record.isLwp ? 'LWP' : 'Present'}'
            '${record.isSample ? ' · SAMPLE' : ''}',
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.52),
              fontSize: 10,
            ),
          ),
          if (record.isLwp)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Leave without pay record · no check-in location captured.',
                style: TextStyle(color: Color(0xFFFFB454), fontSize: 11),
              ),
            )
          else ...[
            const SizedBox(height: 8),
            _LocationDetail(
              label: 'Check-in',
              time: record.checkInAt,
              location: record.checkInLocation,
              address: record.checkInAddress,
              showGps: showGps,
            ),
            const SizedBox(height: 7),
            _LocationDetail(
              label: 'Check-out',
              time: record.checkOutAt,
              location: record.checkOutLocation,
              address: record.checkOutAddress,
              showGps: showGps,
            ),
            const SizedBox(height: 7),
            _SummaryLine(
              label: 'Working duration',
              value: record.checkInAt == null
                  ? 'Not available'
                  : _durationLabel(record.workingDuration),
            ),
          ],
          if (canCorrect && !record.isLwp) ...[
            const SizedBox(height: 7),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onCorrect,
                icon: const Icon(Icons.edit_calendar_outlined, size: 16),
                label: const Text('Correct attendance'),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog({required this.record});

  final AttendancePreviewRecord record;

  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  late DateTime _correctedTime;

  @override
  void initState() {
    super.initState();
    _correctedTime = widget.record.checkOutAt ?? DateTime.now();
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _selectTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_correctedTime),
    );
    if (time == null || !mounted) return;
    setState(() {
      _correctedTime = DateTime(
        widget.record.date.year,
        widget.record.date.month,
        widget.record.date.day,
        time.hour,
        time.minute,
      );
    });
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, (
      checkOutAt: _correctedTime,
      reason: _reasonController.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Correct Attendance'),
    content: Form(
      key: _formKey,
      child: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${widget.record.name} · ${_dateLabel(widget.record.date)}',
                style: const TextStyle(color: AppColors.white),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Corrected check-out time'),
                subtitle: Text(_timeOnly(_correctedTime)),
                trailing: const Icon(Icons.schedule),
                onTap: _selectTime,
              ),
              TextFormField(
                controller: _reasonController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Mandatory correction reason *',
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a correction reason.'
                    : null,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save Correction')),
    ],
  );
}

class _LocationDetail extends StatelessWidget {
  const _LocationDetail({
    required this.label,
    required this.time,
    required this.location,
    required this.address,
    required this.showGps,
  });

  final String label;
  final DateTime? time;
  final EmployeeLocation? location;
  final String? address;
  final bool showGps;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        label == 'Check-in' ? Icons.login_rounded : Icons.logout_rounded,
        size: 15,
        color: AppColors.primaryPurple,
      ),
      const SizedBox(width: 7),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$label · ${time == null ? 'Not recorded' : _timeLabel(time!)}',
              style: const TextStyle(color: AppColors.white, fontSize: 11),
            ),
            if (showGps && time != null) ...[
              Text(
                address ?? 'Readable location unavailable',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.57),
                  fontSize: 10,
                ),
              ),
              if (location != null)
                Text(
                  '${location!.latitude.toStringAsFixed(5)}, ${location!.longitude.toStringAsFixed(5)} · ±${location!.accuracyMeters.toStringAsFixed(0)} m',
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.48),
                    fontSize: 9,
                  ),
                ),
            ],
          ],
        ),
      ),
    ],
  );
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.58),
              fontSize: 11,
            ),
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
    ),
  );
}

class _TinyTag extends StatelessWidget {
  const _TinyTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.primaryPurple.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: const TextStyle(color: Color(0xFFBD83F2), fontSize: 9),
    ),
  );
}

class _OverviewEmpty extends StatelessWidget {
  const _OverviewEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(18),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: TextStyle(color: AppColors.white.withValues(alpha: 0.57)),
    ),
  );
}

String _roleLabel(UserRole role) => switch (role) {
  UserRole.employee || UserRole.manager => 'Employee',
  UserRole.administrator => 'Tentative Sheet Admin',
  UserRole.gmAdministrator => 'GM Admin',
  UserRole.ceoSuperAdmin => 'CEO',
  UserRole.storeKeeper => 'Store Keeper',
};

bool _sameMonth(DateTime first, DateTime second) =>
    first.year == second.year && first.month == second.month;

String _timeLabel(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')} · ${_dateLabel(date)}';

String _timeOnly(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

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
  return '${safe.inHours} h ${safe.inMinutes.remainder(60).toString().padLeft(2, '0')} m';
}
