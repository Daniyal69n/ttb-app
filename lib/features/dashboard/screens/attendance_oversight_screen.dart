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
  late AttendanceOversightSection _section;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  UserRole? _roleFilter;
  List<AttendancePreviewRecord> _records = const [];
  List<AttendanceCorrectionPreview> _corrections = const [];
  bool _isLoading = true;
  String? _error;

  bool get _isCeo => widget.session.user.role == UserRole.ceoSuperAdmin;
  bool get _hasAccess =>
      _isCeo || widget.session.user.role == UserRole.gmAdministrator;

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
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
    final records = _filteredRecords;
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
      body: Column(
        children: [
          _SectionNavigation(
            selected: _section,
            onSelected: (section) => setState(() => _section = section),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? _OverviewEmpty(message: _error!)
                : _buildSection(records),
          ),
        ],
      ),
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
        _corrections = result.corrections;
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

  String get _title => switch (_section) {
    AttendanceOversightSection.overview => 'Attendance Overview',
    AttendanceOversightSection.employees => 'Employee Attendance',
    AttendanceOversightSection.staff => 'Staff Attendance',
    AttendanceOversightSection.calendar => 'Attendance Calendar',
    AttendanceOversightSection.gpsLocations => 'GPS Location Records',
    AttendanceOversightSection.missingCheckOuts => 'Missing Check-outs',
    AttendanceOversightSection.lwp => 'LWP Records',
    AttendanceOversightSection.reports => 'Attendance Reports',
    AttendanceOversightSection.corrections => 'Correction History',
  };

  List<AttendancePreviewRecord> get _filteredRecords {
    final records = _records.where((record) {
      if (_roleFilter != null && record.role != _roleFilter) return false;
      if (_section == AttendanceOversightSection.employees &&
          record.role != UserRole.employee) {
        return false;
      }
      if (_section == AttendanceOversightSection.staff &&
          record.role == UserRole.employee) {
        return false;
      }
      if (_section == AttendanceOversightSection.missingCheckOuts &&
          (record.isLwp ||
              record.checkInAt == null ||
              record.checkOutAt != null)) {
        return false;
      }
      if (_section == AttendanceOversightSection.lwp && !record.isLwp) {
        return false;
      }
      if (!_sameMonth(record.date, _month)) {
        return false;
      }
      return true;
    }).toList()..sort((a, b) => b.date.compareTo(a.date));
    return records;
  }

  Widget _buildSection(List<AttendancePreviewRecord> records) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      if (_section == AttendanceOversightSection.calendar ||
          _section == AttendanceOversightSection.reports)
        _monthControls(),
      if (_section == AttendanceOversightSection.calendar)
        _MonthGrid(month: _month, records: records),
      if (_section != AttendanceOversightSection.corrections) _rolePicker(),
      if (_section == AttendanceOversightSection.reports)
        _monthlySummary(records),
      if (records.isEmpty)
        const _OverviewEmpty(
          message: 'No attendance records match this selection.',
        ),
      if (_section != AttendanceOversightSection.corrections)
        for (final record in records)
          _AttendanceRecordCard(
            record: record,
            showGps:
                _section == AttendanceOversightSection.gpsLocations ||
                _section == AttendanceOversightSection.overview ||
                _section == AttendanceOversightSection.employees ||
                _section == AttendanceOversightSection.staff ||
                _section == AttendanceOversightSection.missingCheckOuts,
            canCorrect:
                record.userId != widget.session.user.id &&
                (_isCeo ||
                    (widget.session.user.role == UserRole.gmAdministrator &&
                        record.role != UserRole.gmAdministrator &&
                        record.role != UserRole.ceoSuperAdmin)),
            onCorrect: () => _correctCheckOut(record),
          ),
      if (_section == AttendanceOversightSection.corrections) ...[
        const Text(
          'Correction History',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        if (_corrections.isEmpty)
          const _OverviewEmpty(message: 'No attendance corrections recorded.'),
        for (final correction in _corrections)
          _CorrectionTile(correction: correction, records: _records),
      ],
      if (_section == AttendanceOversightSection.calendar)
        _CalendarLegend(month: _month, records: records),
      if (_section == AttendanceOversightSection.gpsLocations)
        const _InfoNote(
          text:
              'GPS details are shown only when they were recorded during a real attendance action.',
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

  Widget _rolePicker() {
    final choices = _section == AttendanceOversightSection.employees
        ? const [UserRole.employee]
        : _section == AttendanceOversightSection.staff
        ? const [
            UserRole.gmAdministrator,
            UserRole.administrator,
            UserRole.storeKeeper,
          ]
        : const [
            UserRole.employee,
            UserRole.gmAdministrator,
            UserRole.administrator,
            UserRole.storeKeeper,
          ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<UserRole?>(
        initialValue: _roleFilter,
        decoration: const InputDecoration(labelText: 'Filter by role'),
        items: [
          const DropdownMenuItem<UserRole?>(
            value: null,
            child: Text('All eligible roles'),
          ),
          for (final role in choices)
            DropdownMenuItem<UserRole?>(
              value: role,
              child: Text(_roleLabel(role)),
            ),
        ],
        onChanged: (role) => setState(() => _roleFilter = role),
      ),
    );
  }

  Widget _monthlySummary(List<AttendancePreviewRecord> records) {
    final groups = <UserRole, List<AttendancePreviewRecord>>{};
    for (final record in records) {
      groups.putIfAbsent(record.role, () => []).add(record);
    }
    return Card(
      color: AppColors.darkSurface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Monthly Summary',
              style: TextStyle(
                color: AppColors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            for (final entry in groups.entries)
              _SummaryLine(
                label: _roleLabel(entry.key),
                value:
                    '${entry.value.length} records · '
                    '${entry.value.where((record) => record.checkInAt != null).length} check-ins',
              ),
          ],
        ),
      ),
    );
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

class _SectionNavigation extends StatelessWidget {
  const _SectionNavigation({required this.selected, required this.onSelected});

  final AttendanceOversightSection selected;
  final ValueChanged<AttendanceOversightSection> onSelected;

  static const _sections = [
    AttendanceOversightSection.overview,
    AttendanceOversightSection.employees,
    AttendanceOversightSection.staff,
    AttendanceOversightSection.calendar,
    AttendanceOversightSection.gpsLocations,
    AttendanceOversightSection.missingCheckOuts,
    AttendanceOversightSection.lwp,
    AttendanceOversightSection.reports,
    AttendanceOversightSection.corrections,
  ];

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: Row(
      children: [
        for (final section in _sections)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              label: Text(_sectionLabel(section)),
              selected: selected == section,
              onSelected: (_) => onSelected(section),
              selectedColor: AppColors.primaryPurple.withValues(alpha: 0.3),
              labelStyle: TextStyle(
                color: selected == section
                    ? AppColors.white
                    : AppColors.white.withValues(alpha: 0.72),
                fontSize: 11,
              ),
            ),
          ),
      ],
    ),
  );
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

class _CorrectionTile extends StatelessWidget {
  const _CorrectionTile({required this.correction, required this.records});

  final AttendanceCorrectionPreview correction;
  final List<AttendancePreviewRecord> records;

  @override
  Widget build(BuildContext context) {
    final record = records.where((item) => item.id == correction.recordId);
    return Card(
      color: AppColors.darkSurface,
      child: ListTile(
        leading: const Icon(Icons.history, color: AppColors.primaryPurple),
        title: Text(
          record.isEmpty ? correction.recordId : record.first.name,
          style: const TextStyle(color: AppColors.white),
        ),
        subtitle: Text(
          '${_timeLabel(correction.dateTime)} · ${correction.reason}\n'
          'Recorded by ${correction.recordedBy} · ${_timeLabel(correction.correctedAt)}',
        ),
        isThreeLine: true,
      ),
    );
  }
}

class _CalendarLegend extends StatelessWidget {
  const _CalendarLegend({required this.month, required this.records});

  final DateTime month;
  final List<AttendancePreviewRecord> records;

  @override
  Widget build(BuildContext context) {
    final workDays = records
        .where((record) => record.checkInAt != null && !record.isLwp)
        .length;
    final missing = records
        .where(
          (record) => record.checkInAt != null && record.checkOutAt == null,
        )
        .length;
    final lwp = records.where((record) => record.isLwp).length;
    return Card(
      color: AppColors.darkSurface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_monthName(month.month)} summary',
              style: const TextStyle(
                color: AppColors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            _SummaryLine(label: 'Attendance records', value: '$workDays'),
            _SummaryLine(label: 'Missing check-outs', value: '$missing'),
            _SummaryLine(label: 'LWP records', value: '$lwp'),
          ],
        ),
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.month, required this.records});

  final DateTime month;
  final List<AttendancePreviewRecord> records;

  @override
  Widget build(BuildContext context) {
    final firstDay = DateTime(month.year, month.month, 1);
    final offset = firstDay.weekday % 7;
    final dayCount = DateTime(month.year, month.month + 1, 0).day;
    final cellCount = ((offset + dayCount + 6) ~/ 7) * 7;
    const weekdays = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
    return Card(
      color: AppColors.darkSurface,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Row(
              children: [
                for (final day in weekdays)
                  Expanded(
                    child: Center(
                      child: Text(
                        day,
                        style: TextStyle(
                          color: AppColors.white.withValues(alpha: 0.5),
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 7),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: cellCount,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                childAspectRatio: 1.15,
              ),
              itemBuilder: (context, index) {
                final day = index - offset + 1;
                if (day < 1 || day > dayCount) {
                  return const SizedBox.shrink();
                }
                final dayRecords = records
                    .where((record) => record.date.day == day)
                    .toList();
                final hasLwp = dayRecords.any((record) => record.isLwp);
                final hasMissingCheckOut = dayRecords.any(
                  (record) =>
                      !record.isLwp &&
                      record.checkInAt != null &&
                      record.checkOutAt == null,
                );
                final color = hasLwp
                    ? const Color(0xFFFFB454)
                    : hasMissingCheckOut
                    ? const Color(0xFFE9C65C)
                    : dayRecords.isNotEmpty
                    ? const Color(0xFF63D69A)
                    : AppColors.white.withValues(alpha: 0.3);
                return Container(
                  decoration: BoxDecoration(
                    color: color.withValues(
                      alpha: dayRecords.isEmpty ? 0.06 : 0.13,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$day',
                        style: TextStyle(
                          color: AppColors.white.withValues(alpha: 0.82),
                          fontSize: 11,
                        ),
                      ),
                      if (dayRecords.isNotEmpty)
                        Container(
                          width: 5,
                          height: 5,
                          margin: const EdgeInsets.only(top: 2),
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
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

class _InfoNote extends StatelessWidget {
  const _InfoNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(
      text,
      style: TextStyle(
        color: AppColors.white.withValues(alpha: 0.55),
        fontSize: 11,
      ),
    ),
  );
}

String _sectionLabel(AttendanceOversightSection section) => switch (section) {
  AttendanceOversightSection.overview => 'Overview',
  AttendanceOversightSection.employees => 'Employees',
  AttendanceOversightSection.staff => 'Staff',
  AttendanceOversightSection.calendar => 'Calendar',
  AttendanceOversightSection.gpsLocations => 'GPS',
  AttendanceOversightSection.missingCheckOuts => 'Missing Out',
  AttendanceOversightSection.lwp => 'LWP',
  AttendanceOversightSection.reports => 'Reports',
  AttendanceOversightSection.corrections => 'Corrections',
};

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
