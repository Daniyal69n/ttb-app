import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import 'local_file_bytes.dart';

const _xlsxType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

enum _ExcelAction { download, share }

Future<void> downloadCompanyRecords(BuildContext context) async {
  final choice = await showModalBottomSheet<_RecordsChoice>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.darkSurface,
    builder: (context) => const _RecordsPicker(),
  );
  if (choice == null || !context.mounted) return;
  final from = _dateKey(choice.from);
  final to = _dateKey(choice.to);
  try {
    final bytes = await ApiClient.instance.getBytes(
      '/exports/records?kind=${choice.kind}&from=$from&to=$to',
    );
    if (!context.mounted) return;
    final name = 'ttb-${choice.kind}-$from-to-$to.xlsx';
    await _offerExcelActions(
      context,
      name: name,
      bytes: bytes,
      saveTitle: 'Save company records',
      openHint: 'Open it with Google Sheets or Excel.',
    );
  } on ApiException catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

Future<void> _offerExcelActions(
  BuildContext context, {
  required String name,
  required List<int> bytes,
  required String saveTitle,
  required String openHint,
}) async {
  final action = await showModalBottomSheet<_ExcelAction>(
    context: context,
    backgroundColor: AppColors.darkSurface,
    builder: (context) => Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Excel file ready',
            style: TextStyle(
              color: AppColors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            name,
            style: const TextStyle(color: AppColors.white),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, _ExcelAction.share),
            icon: const Icon(Icons.share_outlined),
            label: const Text('Share via WhatsApp'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(context, _ExcelAction.download),
            icon: const Icon(Icons.download_outlined),
            label: const Text('Download'),
          ),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  if (action == _ExcelAction.share) {
    await _shareExcel(context, name, bytes);
    return;
  }
  await _saveExcel(
    context,
    name: name,
    bytes: bytes,
    saveTitle: saveTitle,
    openHint: openHint,
  );
}

Future<void> _shareExcel(
  BuildContext context,
  String name,
  List<int> bytes,
) async {
  try {
    final data = Uint8List.fromList(bytes);
    final file = kIsWeb
        ? XFile.fromData(data, name: name, mimeType: _xlsxType)
        : XFile(
            await copyBytesForOpening(name, bytes),
            name: name,
            mimeType: _xlsxType,
          );
    await SharePlus.instance.share(
      ShareParams(
        files: [file],
        fileNameOverrides: [name],
        title: 'Share Excel',
        subject: name,
        downloadFallbackEnabled: true,
      ),
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not share $name. Download it instead.')),
    );
  }
}

Future<void> _saveExcel(
  BuildContext context, {
  required String name,
  required List<int> bytes,
  required String saveTitle,
  required String openHint,
}) async {
  final saved = await FilePicker.saveFile(
    dialogTitle: saveTitle,
    fileName: name,
    mimeType: _xlsxType,
    bytes: Uint8List.fromList(bytes),
  );
  if (saved == null || !context.mounted) return;
  final path = saved.isScheme('file')
      ? saved.toFilePath()
      : kIsWeb
      ? null
      : await copyBytesForOpening(name, bytes);
  if (path == null) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved as $name. $openHint')),
    );
    return;
  }
  final opened = await OpenFilex.open(path, type: _xlsxType);
  if (!context.mounted) return;
  if (opened.type != ResultType.done) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved as $name. $openHint')),
    );
  }
}

class _RecordsChoice {
  const _RecordsChoice({
    required this.kind,
    required this.from,
    required this.to,
  });

  final String kind;
  final DateTime from;
  final DateTime to;
}

class _RecordsPicker extends StatefulWidget {
  const _RecordsPicker();

  @override
  State<_RecordsPicker> createState() => _RecordsPickerState();
}

class _RecordsPickerState extends State<_RecordsPicker> {
  static const _kinds = [
    ('all', 'All records'),
    ('leave', 'Leave records'),
    ('attendance', 'Attendance records'),
    ('expenses', 'Expense records'),
    ('accounts', 'Account records'),
    ('dailyReports', 'Daily work reports'),
    ('inventory', 'Inventory records'),
  ];

  String _kind = 'all';
  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  late DateTime _to = DateTime.now();

  Future<void> _pick(bool start) async {
    final initial = start ? _from : _to;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      currentDate: DateTime.now(),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _from = picked;
        if (_from.isAfter(_to)) _to = _from;
      } else {
        _to = picked;
        if (_to.isBefore(_from)) _from = _to;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      16,
      16,
      16 + MediaQuery.paddingOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Download records',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose what to include and the date range. Attendance, leave, expenses, daily work reports, and issued inventory use those dates. Account and stock totals are the current lists.',
          style: TextStyle(color: AppColors.white),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _kind,
          decoration: const InputDecoration(labelText: 'Records'),
          items: [
            for (final kind in _kinds)
              DropdownMenuItem(value: kind.$1, child: Text(kind.$2)),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _kind = value);
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _pick(true),
                child: Text('From ${_dateKey(_from)}'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => _pick(false),
                child: Text('To ${_dateKey(_to)}'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            _RecordsChoice(kind: _kind, from: _from, to: _to),
          ),
          child: const Text('Download'),
        ),
      ],
    ),
  );
}

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

Future<void> downloadAttendanceSheet(BuildContext context) async {
  final choice = await showModalBottomSheet<_AttendanceChoice>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.darkSurface,
    builder: (context) => const _AttendanceSheetPicker(),
  );
  if (choice == null || !context.mounted) return;
  try {
    final ids = choice.ids.join(',');
    final bytes = await ApiClient.instance.getBytes(
      '/exports/attendance-sheet?year=${choice.year}&month=${choice.month}'
      '&scope=${choice.scope}&from=${choice.from}&to=${choice.to}'
      '${ids.isEmpty ? '' : '&ids=$ids'}',
    );
    final name =
        'monthly-attendance-${choice.year}-${choice.month.toString().padLeft(2, '0')}-${choice.from}-to-${choice.to}.xlsx';
    if (!context.mounted) return;
    await _offerExcelActions(
      context,
      name: name,
      bytes: bytes,
      saveTitle: 'Save monthly attendance',
      openHint: 'Open it with Excel or Sheets.',
    );
  } on ApiException catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _AttendanceChoice {
  const _AttendanceChoice({
    required this.year,
    required this.month,
    required this.scope,
    required this.ids,
    required this.from,
    required this.to,
  });

  final int year;
  final int month;
  final String scope;
  final List<String> ids;
  final String from;
  final String to;
}

class _AttendancePerson {
  const _AttendancePerson({
    required this.id,
    required this.name,
    required this.role,
  });

  final String id;
  final String name;
  final String role;
}

class _AttendanceSheetPicker extends StatefulWidget {
  const _AttendanceSheetPicker();

  @override
  State<_AttendanceSheetPicker> createState() => _AttendanceSheetPickerState();
}

class _AttendanceSheetPickerState extends State<_AttendanceSheetPicker> {
  late int _year = DateTime.now().year;
  late int _month = DateTime.now().month;
  late DateTime _from = DateTime(_year, _month, 1);
  late DateTime _to = _monthEnd(_year, _month);
  String _scope = 'all';
  List<_AttendancePerson> _people = const [];
  final Set<String> _selected = {};
  bool _loading = true;
  String? _error;

  DateTime _monthEnd(int year, int month) {
    final last = DateTime(year, month + 1, 0);
    final today = DateTime.now();
    if (year == today.year && month == today.month && last.isAfter(today)) {
      return DateTime(today.year, today.month, today.day);
    }
    return last;
  }

  void _resetDates() {
    _from = DateTime(_year, _month, 1);
    _to = _monthEnd(_year, _month);
  }

  Future<void> _pickDate(bool start) async {
    final first = DateTime(_year, _month, 1);
    final last = DateTime(_year, _month + 1, 0);
    final initial = start ? _from : _to;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first)
          ? first
          : initial.isAfter(last)
          ? last
          : initial,
      firstDate: first,
      lastDate: last,
      currentDate: DateTime.now(),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _from = picked;
        if (_from.isAfter(_to)) _to = _from;
      } else {
        _to = picked;
        if (_to.isBefore(_from)) _from = _to;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final response = await ApiClient.instance.get(
        '/exports/attendance-people',
      );
      final data = response['data'];
      if (data is! List)
        throw const ApiException('The people list was invalid.');
      final people = data.map((item) {
        final row = Map<String, dynamic>.from(item as Map);
        final id = row['employeeId'];
        final name = row['fullName'] as String? ?? 'Employee';
        return _AttendancePerson(
          id: '${row['id']}',
          name: id is String && id.isNotEmpty ? '$name ($id)' : name,
          role: row['role'] as String? ?? '',
        );
      }).toList();
      if (mounted) setState(() => _people = people);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _download() {
    if (_scope == 'selected' && _selected.isEmpty) {
      setState(() => _error = 'Select at least one person.');
      return;
    }
    Navigator.pop(
      context,
      _AttendanceChoice(
        year: _year,
        month: _month,
        scope: _scope,
        ids: _scope == 'selected' ? _selected.toList() : const [],
        from: _dateKey(_from),
        to: _dateKey(_to),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const months = [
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
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.86,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Text(
                  'Monthly attendance sheet',
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Colors match the attendance legend: WS, LWP, CL, SL, H, SB, STL, EOL. Choose dates to show only that range.',
                  style: TextStyle(color: AppColors.white, fontSize: 12),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: DropdownButton<int>(
                        value: _month,
                        isExpanded: true,
                        items: [
                          for (var month = 1; month <= 12; month++)
                            DropdownMenuItem(
                              value: month,
                              child: Text(months[month - 1]),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _month = value;
                              _resetDates();
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    DropdownButton<int>(
                      value: _year,
                      items: [
                        for (
                          var year = DateTime.now().year - 2;
                          year <= DateTime.now().year + 1;
                          year++
                        )
                          DropdownMenuItem(value: year, child: Text('$year')),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() {
                            _year = value;
                            _resetDates();
                          });
                        }
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _pickDate(true),
                        child: Text('From ${_dateKey(_from)}'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _pickDate(false),
                        child: Text('To ${_dateKey(_to)}'),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'all', label: Text('All')),
                    ButtonSegment(value: 'admins', label: Text('Admins')),
                    ButtonSegment(value: 'selected', label: Text('Selected')),
                  ],
                  selected: {_scope},
                  onSelectionChanged: (value) =>
                      setState(() => _scope = value.first),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFFF8D8D)),
                  ),
                ),
              Expanded(
                child: _scope != 'selected'
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          _scope == 'admins'
                              ? 'Downloads GM, tentative sheet, store keeper, and Director rows only.'
                              : 'Downloads every approved employee and admin.',
                          style: const TextStyle(color: AppColors.white),
                        ),
                      )
                    : _loading
                    ? const Center(child: CircularProgressIndicator())
                    : ListView(
                        children: [
                          for (final person in _people)
                            CheckboxListTile(
                              value: _selected.contains(person.id),
                              onChanged: (checked) {
                                setState(() {
                                  if (checked == true) {
                                    _selected.add(person.id);
                                  } else {
                                    _selected.remove(person.id);
                                  }
                                });
                              },
                              title: Text(
                                person.name,
                                style: const TextStyle(color: AppColors.white),
                              ),
                              subtitle: Text(
                                person.role == 'CEO Super Admin'
                                    ? 'Director'
                                    : person.role,
                              ),
                            ),
                        ],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: _download,
                  child: const Text('Download Excel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
