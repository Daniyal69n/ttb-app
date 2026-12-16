import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/dispose_after_frame.dart';
import '../../auth/models/auth_session.dart';
import '../models/payroll_data.dart';
import '../services/api_payroll_service.dart';
import '../services/payroll_service.dart';

class CeoPayrollScreen extends StatefulWidget {
  const CeoPayrollScreen({
    super.key,
    required this.session,
    this.service = const ApiPayrollService(),
  });

  final AuthSession session;
  final PayrollService service;

  @override
  State<CeoPayrollScreen> createState() => _CeoPayrollScreenState();
}

class _CeoPayrollScreenState extends State<CeoPayrollScreen> {
  PayrollService get _service => widget.service;
  late int _month = DateTime.now().month;
  late int _year = DateTime.now().year;
  late int _annualYear = DateTime.now().year;
  String? _selectedEmployeeId;
  List<PayrollEmployee> _employees = const [];
  PayrollSummary? _payroll;
  AnnualPayrollReport? _annualReport;
  bool _loading = true;
  bool _calculating = false;
  bool _authorizingHalfDay = false;
  String? _error;
  String? _halfDayEmployeeId;
  DateTime _halfDayDate = DateTime.now();
  final TextEditingController _halfDayReasonController =
      TextEditingController();
  final TextEditingController _companyHolidayController =
      TextEditingController();
  final TextEditingController _gazettedHolidayController =
      TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.session.user.role == UserRole.ceoSuperAdmin) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final employees = await _service.getEmployees();
      final payroll = await _service.getPayroll(month: _month, year: _year);
      if (!mounted) return;
      setState(() {
        _employees = employees;
        _halfDayEmployeeId ??= employees.isEmpty ? null : employees.first.id;
        _payroll = payroll;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadAnnualReport() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await _service.getAnnualReport(_annualYear);
      final holidays = await _service.getHolidayCalendar();
      if (mounted) {
        setState(() {
          _annualReport = report;
          _companyHolidayController.text = holidays.companyHolidays.join('\n');
          _gazettedHolidayController.text = holidays.gazettedHolidays.join(
            '\n',
          );
        });
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _changePeriod(int month, int year) async {
    setState(() {
      _month = month;
      _year = year;
    });
    await _load();
  }

  Future<void> _calculatePayroll({String? employeeId}) async {
    setState(() {
      _calculating = true;
      _error = null;
    });
    try {
      final payroll = await _service.calculatePayroll(
        month: _month,
        year: _year,
        employeeId: employeeId,
      );
      if (mounted) {
        setState(() => _payroll = payroll);
        _message('Payroll calculated and saved for review.');
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _calculating = false);
    }
  }

  Future<void> _authorizeHalfDay() async {
    final employeeId = _halfDayEmployeeId;
    final reason = _halfDayReasonController.text.trim();
    if (employeeId == null || reason.isEmpty) {
      _message(
        'Select an employee and enter the authorization reason.',
        isError: true,
      );
      return;
    }
    setState(() => _authorizingHalfDay = true);
    try {
      await _service.authorizeHalfDay(
        employeeId: employeeId,
        date: _halfDayDate,
        reason: reason,
      );
      _halfDayReasonController.clear();
      await _loadAnnualReport();
      if (mounted) _message('Verified half-day authorization recorded.');
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _authorizingHalfDay = false);
    }
  }

  Future<void> _saveHolidayCalendar() async {
    final companyHolidays = _holidayDates(_companyHolidayController);
    final gazettedHolidays = _holidayDates(_gazettedHolidayController);
    final allDates = [...companyHolidays, ...gazettedHolidays];
    if (allDates.length > 500 ||
        allDates.any((date) => !_isValidDateKey(date)) ||
        companyHolidays.toSet().length != companyHolidays.length ||
        gazettedHolidays.toSet().length != gazettedHolidays.length ||
        companyHolidays.any(gazettedHolidays.toSet().contains)) {
      _message(
        'Use unique valid YYYY-MM-DD dates in one holiday category only.',
        isError: true,
      );
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _service.saveHolidayCalendar(
        companyHolidays: companyHolidays,
        gazettedHolidays: gazettedHolidays,
      );
      await _loadAnnualReport();
      if (mounted) _message('Holiday calendar saved.');
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<String> _holidayDates(TextEditingController controller) => controller
      .text
      .split(RegExp(r'[\r\n,]+'))
      .map((date) => date.trim())
      .where((date) => date.isNotEmpty)
      .toList(growable: false);

  bool _isValidDateKey(String value) {
    final date = DateTime.tryParse(value);
    return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) &&
        date != null &&
        date.toIso8601String().substring(0, 10) == value;
  }

  @override
  void dispose() {
    _halfDayReasonController.dispose();
    _companyHolidayController.dispose();
    _gazettedHolidayController.dispose();
    super.dispose();
  }

  Future<void> _approve(PayrollRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Approve payroll?'),
        content: Text('Approve ${record.employeeName} for ${_periodLabel()}?'),
        actions: [
          TextButton(
            onPressed: () => closeDialog(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => closeDialog(context, true),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _service.approvePayroll(record.id);
      await _load();
      if (mounted) _message('Payroll approved.');
    } on ApiException catch (error) {
      if (mounted) _message(error.message, isError: true);
    }
  }

  Future<void> _adjustPayroll(PayrollRecord record) async {
    final amountController = TextEditingController();
    final reasonController = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Adjust approved payroll · ${record.employeeName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Adjustment amount (PKR)',
                helperText: 'Use a negative amount to reduce payable salary.',
              ),
            ),
            TextField(
              controller: reasonController,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Reason'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => closeDialog(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final amount = double.tryParse(amountController.text.trim());
              if (amount == null ||
                  amount == 0 ||
                  reasonController.text.trim().isEmpty) {
                _message(
                  'Enter a non-zero amount and a reason.',
                  isError: true,
                );
                return;
              }
              closeDialog(context, true);
            },
            child: const Text('Record adjustment'),
          ),
        ],
      ),
    );
    final amount = double.tryParse(amountController.text.trim());
    final reason = reasonController.text.trim();
    disposeAfterFrame([amountController, reasonController]);
    if (submitted != true || amount == null) return;
    try {
      await _service.adjustPayroll(
        payrollId: record.id,
        amount: amount,
        reason: reason,
      );
      await _load();
      if (mounted) _message('Adjustment recorded in payroll audit history.');
    } on ApiException catch (error) {
      if (mounted) _message(error.message, isError: true);
    }
  }

  Future<void> _editSalary(PayrollEmployee employee) async {
    final amountController = TextEditingController(
      text: employee.monthlySalary?.toStringAsFixed(2) ?? '',
    );
    final reasonController = TextEditingController();
    var effectiveDate = DateTime.now();
    var saving = false;
    String? dialogError;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Set salary · ${employee.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Monthly salary (PKR)',
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: saving
                      ? null
                      : () async {
                          final now = DateTime.now();
                          final today = DateTime(now.year, now.month, now.day);
                          final selected = await showDatePicker(
                            context: context,
                            initialDate: today,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                            currentDate: today,
                          );
                          if (selected != null) {
                            setDialogState(() => effectiveDate = selected);
                          }
                        },
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('Effective ${_dateLabel(effectiveDate)}'),
                ),
                TextField(
                  controller: reasonController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Reason for salary change',
                  ),
                ),
                if (dialogError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      dialogError!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () => closeDialog(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final salary = double.tryParse(
                        amountController.text.trim(),
                      );
                      final reason = reasonController.text.trim();
                      if (salary == null || salary <= 0 || reason.isEmpty) {
                        setDialogState(
                          () => dialogError =
                              'Enter a positive salary and a reason.',
                        );
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        dialogError = null;
                      });
                      try {
                        await _service.setSalary(
                          employeeId: employee.id,
                          monthlySalary: salary,
                          effectiveDate: effectiveDate,
                          reason: reason,
                        );
                        if (dialogContext.mounted) {
                          closeDialog(dialogContext, true);
                        }
                      } on ApiException catch (error) {
                        setDialogState(() {
                          saving = false;
                          dialogError = error.message;
                        });
                      }
                    },
              child: Text(saving ? 'Saving…' : 'Save salary'),
            ),
          ],
        ),
      ),
    );
    disposeAfterFrame([amountController, reasonController]);
    if (saved == true) {
      await _load();
      if (mounted) _message('Salary history updated.');
    }
  }

  Future<void> _showSalaryHistory(PayrollEmployee employee) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Salary history · ${employee.name}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: FutureBuilder<List<SalaryHistoryEntry>>(
                    future: _service.getSalaryHistory(employee.id),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(
                          child: Text(
                            'Unable to load salary history: '
                            '${snapshot.error}',
                          ),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final entries = snapshot.data!;
                      if (entries.isEmpty) {
                        return const Center(
                          child: Text('No salary history recorded.'),
                        );
                      }
                      return ListView.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          return ListTile(
                            title: Text(_money(entry.monthlySalary)),
                            subtitle: Text(
                              'Effective ${_dateLabel(entry.effectiveDate)} · '
                              '${entry.reason}',
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _viewSalarySlip(PayrollRecord record) async {
    final document = pw.Document();
    document.addPage(
      pw.Page(
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'T&T Brothers',
              style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            pw.Text('Salary slip · ${_periodLabel()}'),
            pw.SizedBox(height: 18),
            pw.Text('Employee: ${record.employeeName}'),
            pw.Text('Employee ID: ${record.employeeId}'),
            pw.SizedBox(height: 16),
            _pdfRow('Monthly salary', _money(record.monthlySalary)),
            _pdfRow('Per-day salary', _money(record.perDaySalary)),
            _pdfRow('Approved LWP days', record.lwpDays.toStringAsFixed(2)),
            _pdfRow('Half-day records', '${record.halfDays}'),
            _pdfRow(
              'Half-day LWP equivalents',
              (record.lwpEquivalentDays - record.lwpDays).toStringAsFixed(2),
            ),
            _pdfRow('Total LWP deduction', _money(record.deduction)),
            _pdfRow('Authorized adjustments', _money(record.adjustmentTotal)),
            _pdfRow('Final payable salary', _money(record.netPayable)),
            _pdfRow('Approval status', record.status),
            _pdfRow(
              'Approved on',
              record.approvedAt == null
                  ? 'Not approved'
                  : _dateLabel(record.approvedAt!),
            ),
          ],
        ),
      ),
    );
    final bytes = await document.save();
    try {
      await _service.uploadSalarySlip(payrollId: record.id, pdfBytes: bytes);
      if (mounted) _message('Salary slip saved to secure document storage.');
    } on ApiException catch (error) {
      if (mounted) _message(error.message, isError: true);
    }
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  pw.Widget _pdfRow(String label, String value) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 4),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [pw.Text(label), pw.Text(value)],
    ),
  );

  String _periodLabel() => '${_monthName(_month)} $_year';

  String _selectedEmployeeName() {
    for (final employee in _employees) {
      if (employee.id == _selectedEmployeeId) return employee.name;
    }
    return 'Selected employee';
  }

  void _message(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.session.user.role != UserRole.ceoSuperAdmin) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'CEO Super Admin access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: AppColors.black,
        appBar: AppBar(
          title: const Text('Salary & Payroll'),
          backgroundColor: AppColors.darkSurface,
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Payroll'),
              Tab(text: 'Salary setup'),
              Tab(text: 'Annual report'),
            ],
          ),
        ),
        body: _loading && _employees.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _employees.isEmpty
            ? _ErrorPanel(message: _error!, onRetry: _load)
            : TabBarView(
                children: [
                  _buildPayrollTab(),
                  _buildSalaryTab(),
                  _buildAnnualTab(),
                ],
              ),
      ),
    );
  }

  PayrollSummary? _visiblePayroll() {
    final payroll = _payroll;
    if (payroll == null) return null;
    final selectedId = _selectedEmployeeId;
    if (selectedId == null) return payroll;
    PayrollEmployee? employee;
    for (final item in _employees) {
      if (item.id == selectedId) employee = item;
    }
    final items = payroll.items
        .where((record) => _recordMatchesEmployee(record, employee, selectedId))
        .toList(growable: false);
    if (items.isEmpty) {
      return PayrollSummary(
        totalEmployees: 1,
        employeesWithSalary: employee?.monthlySalary == null ? 0 : 1,
        monthlySalary: employee?.monthlySalary ?? 0,
        lwpDays: 0,
        halfDays: 0,
        lwpDeduction: 0,
        totalPayable: 0,
        pendingApprovals: 0,
        items: const [],
      );
    }
    return PayrollSummary(
      totalEmployees: items.length,
      employeesWithSalary: items.length,
      monthlySalary: items.fold(0, (sum, item) => sum + item.monthlySalary),
      lwpDays: items.fold(0, (sum, item) => sum + item.lwpDays),
      halfDays: items.fold(0, (sum, item) => sum + item.halfDays),
      lwpDeduction: items.fold(0, (sum, item) => sum + item.deduction),
      totalPayable: items.fold(0, (sum, item) => sum + item.netPayable),
      pendingApprovals: items
          .where((item) => item.status.toLowerCase() == 'pending')
          .length,
      items: items,
    );
  }

  bool _recordMatchesEmployee(
    PayrollRecord record,
    PayrollEmployee? employee,
    String selectedId,
  ) {
    if (record.userId == selectedId) return true;
    final code = employee?.employeeId;
    return code != null && code.isNotEmpty && record.employeeId == code;
  }

  Widget _buildPayrollTab() {
    final payroll = _visiblePayroll();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _periodSelector(),
          _employeeSelector(),
          const SizedBox(height: 12),
          if (_error != null) _InlineError(message: _error!),
          FilledButton.icon(
            onPressed: _calculating
                ? null
                : () => _calculatePayroll(employeeId: _selectedEmployeeId),
            icon: _calculating
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.calculate_outlined),
            label: Text(
              _calculating
                  ? 'Calculating…'
                  : _selectedEmployeeId == null
                  ? 'Calculate payroll for all'
                  : 'Calculate selected employee',
            ),
          ),
          const SizedBox(height: 14),
          if (payroll != null) ...[
            _summaryGrid(payroll),
            const SizedBox(height: 12),
            Text(
              _selectedEmployeeId == null
                  ? 'Employee payroll · ${_periodLabel()}'
                  : '${_selectedEmployeeName()} · ${_periodLabel()}',
              style: const TextStyle(
                color: AppColors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            if (payroll.items.isEmpty)
              _EmptyPanel(
                text: _selectedEmployeeId == null
                    ? 'No payroll records for this period. Calculate payroll '
                          'after salaries are configured.'
                    : 'No payroll record for ${_selectedEmployeeName()} in '
                          'this month. Calculate this employee after the '
                          'salary is configured.',
              )
            else
              for (final record in payroll.items) _payrollCard(record),
          ],
        ],
      ),
    );
  }

  Widget _periodSelector() => Card(
    color: AppColors.darkSurface,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.calendar_month, color: AppColors.primaryPurple),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButton<int>(
              value: _month,
              isExpanded: true,
              items: List.generate(
                12,
                (index) => DropdownMenuItem(
                  value: index + 1,
                  child: Text(_monthName(index + 1)),
                ),
              ),
              onChanged: (value) {
                if (value != null) _changePeriod(value, _year);
              },
            ),
          ),
          const SizedBox(width: 8),
          DropdownButton<int>(
            value: _year,
            items: List.generate(7, (index) => DateTime.now().year - 3 + index)
                .map(
                  (year) => DropdownMenuItem(value: year, child: Text('$year')),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) _changePeriod(_month, value);
            },
          ),
        ],
      ),
    ),
  );

  Widget _summaryGrid(PayrollSummary payroll) => GridView.count(
    crossAxisCount: 2,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    childAspectRatio: 1.65,
    children: [
      _MetricTile(label: 'Employees', value: '${payroll.totalEmployees}'),
      _MetricTile(
        label: 'With salary',
        value: '${payroll.employeesWithSalary}',
      ),
      _MetricTile(
        label: 'Monthly salary',
        value: _money(payroll.monthlySalary),
      ),
      _MetricTile(label: 'LWP days', value: _days(payroll.lwpDays)),
      _MetricTile(label: 'Half-days', value: '${payroll.halfDays}'),
      _MetricTile(label: 'LWP deduction', value: _money(payroll.lwpDeduction)),
      _MetricTile(label: 'Total payable', value: _money(payroll.totalPayable)),
      _MetricTile(
        label: 'Pending approvals',
        value: '${payroll.pendingApprovals}',
      ),
    ],
  );

  Widget _employeeSelector() => Card(
    color: AppColors.darkSurface,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: DropdownButton<String?>(
        value: _selectedEmployeeId,
        isExpanded: true,
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('All employees'),
          ),
          for (final employee in _employees)
            DropdownMenuItem<String?>(
              value: employee.id,
              child: Text(employee.name),
            ),
        ],
        onChanged: (value) => setState(() => _selectedEmployeeId = value),
      ),
    ),
  );

  Widget _payrollCard(PayrollRecord record) => Card(
    color: AppColors.darkSurface,
    margin: const EdgeInsets.only(bottom: 10),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  record.employeeName,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Chip(label: Text(record.status)),
            ],
          ),
          if (record.employeeId.isNotEmpty)
            Text(
              'ID ${record.employeeId}',
              style: TextStyle(color: AppColors.white.withValues(alpha: 0.65)),
            ),
          const Divider(height: 20),
          _dataRow('Monthly salary', _money(record.monthlySalary)),
          _dataRow('LWP days', _days(record.lwpDays)),
          _dataRow('Half-days', '${record.halfDays}'),
          _dataRow('LWP equivalents', _days(record.lwpEquivalentDays)),
          _dataRow('Deduction', _money(record.deduction)),
          _dataRow('Authorized adjustments', _money(record.adjustmentTotal)),
          _dataRow('Net payable', _money(record.netPayable), strong: true),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              if (record.status.toLowerCase() != 'approved')
                OutlinedButton.icon(
                  onPressed: () => _approve(record),
                  icon: const Icon(Icons.verified_outlined),
                  label: const Text('Approve'),
                ),
              if (record.status.toLowerCase() == 'approved') ...[
                OutlinedButton.icon(
                  onPressed: () => _adjustPayroll(record),
                  icon: const Icon(Icons.edit_note_outlined),
                  label: const Text('Add adjustment'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _viewSalarySlip(record),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Generate & view slip'),
                ),
              ],
            ],
          ),
        ],
      ),
    ),
  );

  Widget _dataRow(String label, String value, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(color: AppColors.white.withValues(alpha: 0.7)),
        ),
        Text(
          value,
          style: TextStyle(
            color: AppColors.white,
            fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    ),
  );

  Widget _buildSalaryTab() => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Employee salary records',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        const _InfoPanel(
          text:
              'Salary updates create dated history entries. Existing salary '
              'records are preserved. Payroll uses the salary effective on '
              'the first day of the selected month; later effective dates '
              'apply to the next full month.',
        ),
        const SizedBox(height: 10),
        if (_employees.isEmpty)
          const _EmptyPanel(text: 'No eligible employees were returned.')
        else
          for (final employee in _employees)
            Card(
              color: AppColors.darkSurface,
              child: ListTile(
                title: Text(employee.name),
                subtitle: Text(
                  '${employee.employeeId ?? employee.id} · ${employee.role}\n'
                  '${employee.monthlySalary == null ? 'Salary not set' : _money(employee.monthlySalary!)}'
                  '${employee.salaryEffectiveDate == null ? '' : ' · Effective ${_dateLabel(employee.salaryEffectiveDate!)}'}',
                ),
                isThreeLine: true,
                trailing: PopupMenuButton<String>(
                  onSelected: (action) {
                    if (action == 'set') _editSalary(employee);
                    if (action == 'history') _showSalaryHistory(employee);
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'set', child: Text('Set salary')),
                    PopupMenuItem(
                      value: 'history',
                      child: Text('Salary history'),
                    ),
                  ],
                ),
              ),
            ),
      ],
    ),
  );

  Widget _buildAnnualTab() {
    final report = _annualReport;
    return RefreshIndicator(
      onRefresh: _loadAnnualReport,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Annual employee report',
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              DropdownButton<int>(
                value: _annualYear,
                items:
                    List.generate(7, (index) => DateTime.now().year - 3 + index)
                        .map(
                          (year) => DropdownMenuItem(
                            value: year,
                            child: Text('$year'),
                          ),
                        )
                        .toList(),
                onChanged: (year) {
                  if (year != null) {
                    setState(() => _annualYear = year);
                    _loadAnnualReport();
                  }
                },
              ),
            ],
          ),
          FilledButton.icon(
            onPressed: _loading ? null : _loadAnnualReport,
            icon: const Icon(Icons.assessment_outlined),
            label: const Text('Load annual report'),
          ),
          const SizedBox(height: 12),
          Card(
            color: AppColors.darkSurface,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Authorize verified half-day',
                    style: TextStyle(
                      color: AppColors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButton<String?>(
                    value: _halfDayEmployeeId,
                    isExpanded: true,
                    hint: const Text('Select employee'),
                    items: [
                      for (final employee in _employees)
                        DropdownMenuItem<String?>(
                          value: employee.id,
                          child: Text(employee.name),
                        ),
                    ],
                    onChanged: _authorizingHalfDay
                        ? null
                        : (value) => setState(() => _halfDayEmployeeId = value),
                  ),
                  OutlinedButton.icon(
                    onPressed: _authorizingHalfDay
                        ? null
                        : () async {
                            final now = DateTime.now();
                            final today = DateTime(now.year, now.month, now.day);
                            final selected = await showDatePicker(
                              context: context,
                              initialDate: today,
                              firstDate: DateTime(2000),
                              lastDate: today,
                              currentDate: today,
                            );
                            if (selected != null) {
                              setState(() => _halfDayDate = selected);
                            }
                          },
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text('Date ${_dateLabel(_halfDayDate)}'),
                  ),
                  TextField(
                    key: const ValueKey('half-day-verification-reason'),
                    controller: _halfDayReasonController,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Verification reason',
                    ),
                  ),
                  FilledButton(
                    onPressed: _authorizingHalfDay || _employees.isEmpty
                        ? null
                        : _authorizeHalfDay,
                    child: Text(
                      _authorizingHalfDay
                          ? 'Authorizing…'
                          : 'Authorize half-day',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: AppColors.darkSurface,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Holiday calendar',
                    style: TextStyle(
                      color: AppColors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const ValueKey('company-holiday-dates'),
                    controller: _companyHolidayController,
                    minLines: 2,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: 'Company holidays',
                      hintText: 'YYYY-MM-DD, one date per line',
                    ),
                  ),
                  TextField(
                    key: const ValueKey('gazetted-holiday-dates'),
                    controller: _gazettedHolidayController,
                    minLines: 2,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: 'Gazetted holidays',
                      hintText: 'YYYY-MM-DD, one date per line',
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _loading ? null : _saveHolidayCalendar,
                    child: const Text('Save holiday calendar'),
                  ),
                ],
              ),
            ),
          ),
          if (_error != null) _InlineError(message: _error!),
          if (report != null) ...[
            const SizedBox(height: 10),
            _dataRow('Calendar days', '${report.totalCalendarDays}'),
            _dataRow(
              'Scheduled working days',
              '${report.scheduledWorkingDays}',
            ),
            _dataRow('Present days', _days(report.presentDays)),
            _dataRow('Approved LWP days', _days(report.lwpDays)),
            _dataRow('Casual leave', _days(report.casualLeaveDays)),
            _dataRow('Sick leave', _days(report.sickLeaveDays)),
            _dataRow('Half-day records', '${report.halfDays}'),
            _dataRow(
              'Half-day LWP equivalents',
              _days(report.halfDayLwpEquivalents),
            ),
            _dataRow('Sundays', '${report.sundays}'),
            _dataRow('Gazetted holidays', '${report.gazettedHolidays}'),
            _dataRow('Company holidays', '${report.companyHolidays}'),
            _dataRow(
              'Attendance',
              '${report.attendancePercentage.toStringAsFixed(2)}%',
            ),
            _dataRow('Salary deductions', _money(report.totalDeductions)),
            _dataRow(
              'Annual payroll',
              _money(report.totalPayroll),
              strong: true,
            ),
            const SizedBox(height: 12),
            for (final employee in report.employeeRows)
              Card(
                color: AppColors.darkSurface,
                child: ListTile(
                  title: Text(
                    employee['employeeName'] as String? ?? 'Employee',
                  ),
                  subtitle: Text(
                    'Present ${employee['presentDays'] ?? 0} · '
                    'LWP ${employee['lwpDays'] ?? 0} · '
                    'Deduction ${_money((employee['totalDeductions'] as num?)?.toDouble() ?? 0)} · '
                    'Annual pay ${_money((employee['annualPayroll'] as num?)?.toDouble() ?? 0)}',
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(color: AppColors.white.withValues(alpha: 0.65)),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(message, style: const TextStyle(color: Colors.redAccent)),
  );
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.primaryPurple.withValues(alpha: 0.12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Text(text, style: const TextStyle(color: AppColors.white)),
    ),
  );
}

String _money(double amount) => 'PKR ${amount.toStringAsFixed(2)}';

String _days(double value) =>
    value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2);

String _dateLabel(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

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
