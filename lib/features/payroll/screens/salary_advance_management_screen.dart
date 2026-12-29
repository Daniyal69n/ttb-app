import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../auth/models/auth_session.dart';
import '../models/payroll_data.dart';
import '../models/salary_advance_data.dart';
import '../services/api_payroll_service.dart';
import '../services/payroll_service.dart';

class SalaryAdvanceManagementScreen extends StatefulWidget {
  const SalaryAdvanceManagementScreen({
    super.key,
    required this.session,
    this.service = const ApiPayrollService(),
  });

  final AuthSession session;
  final PayrollService service;

  @override
  State<SalaryAdvanceManagementScreen> createState() =>
      _SalaryAdvanceManagementScreenState();
}

class _SalaryAdvanceManagementScreenState
    extends State<SalaryAdvanceManagementScreen> {
  bool _loading = true;
  String? _error;
  List<PayrollEmployee> _employees = const [];
  SalaryAdvanceDashboard? _dashboard;
  String? _historyEmployeeId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.service.getEmployees(),
        widget.service.getSalaryAdvances(),
      ]);
      if (!mounted) return;
      setState(() {
        _employees = results[0] as List<PayrollEmployee>;
        _dashboard = results[1] as SalaryAdvanceDashboard;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _money(double value) => 'PKR ${value.toStringAsFixed(2)}';

  Future<void> _createAdvance() async {
    if (_employees.isEmpty) {
      _message('No employees are available.');
      return;
    }
    PayrollEmployee selected = _employees.first;
    final amount = TextEditingController();
    final deduction = TextEditingController();
    final reason = TextEditingController();
    var advanceDate = DateTime.now();
    var firstMonth = DateTime(DateTime.now().year, DateTime.now().month);
    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create salary advance'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selected.id,
                  decoration: const InputDecoration(labelText: 'Select employee'),
                  items: [
                    for (final employee in _employees)
                      DropdownMenuItem(
                        value: employee.id,
                        child: Text(employee.name),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setDialogState(() {
                      selected = _employees.firstWhere(
                        (employee) => employee.id == value,
                      );
                    });
                  },
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Employee ID: ${selected.employeeId ?? 'Not assigned'}\n'
                    'Employee name: ${selected.name}\n'
                    'Current monthly salary: ${selected.monthlySalary == null ? 'Not set' : _money(selected.monthlySalary!)}',
                  ),
                ),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Total advance amount',
                  ),
                ),
                TextField(
                  controller: deduction,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Monthly deduction amount',
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Advance date'),
                  subtitle: Text(_dateKey(advanceDate)),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: advanceDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      setDialogState(() => advanceDate = picked);
                    }
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('First deduction month'),
                  subtitle: Text(_monthKey(firstMonth)),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: firstMonth,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      setDialogState(
                        () => firstMonth = DateTime(picked.year, picked.month),
                      );
                    }
                  },
                ),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(
                    labelText: 'Reason / remarks',
                  ),
                ),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Status: Active'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Create advance'),
            ),
          ],
        ),
      ),
    );
    if (created != true) return;
    final totalAmount = double.tryParse(amount.text.trim());
    final monthlyDeduction = double.tryParse(deduction.text.trim());
    if (totalAmount == null ||
        monthlyDeduction == null ||
        reason.text.trim().isEmpty) {
      _message('Enter amount, monthly deduction, and reason.');
      return;
    }
    try {
      await widget.service.createSalaryAdvance(
        employeeId: selected.id,
        totalAmount: totalAmount,
        monthlyDeduction: monthlyDeduction,
        advanceDate: advanceDate,
        firstDeductionMonth: _monthKey(firstMonth),
        reason: reason.text.trim(),
      );
      if (!mounted) return;
      _message('Salary advance created.');
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<String?> _askReason(String title) async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Reason'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (confirmed != true || controller.text.trim().isEmpty) return null;
    return controller.text.trim();
  }

  Future<void> _cancel(SalaryAdvanceRecord advance) async {
    final reason = await _askReason('Cancel salary advance');
    if (reason == null) return;
    try {
      await widget.service.cancelSalaryAdvance(
        advanceId: advance.id,
        reason: reason,
      );
      if (!mounted) return;
      _message('Salary advance cancelled.');
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _adjust(SalaryAdvanceRecord advance) async {
    final deduction = TextEditingController(
      text: advance.monthlyDeduction.toStringAsFixed(2),
    );
    final remaining = TextEditingController(
      text: advance.remainingBalance.toStringAsFixed(2),
    );
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Adjust salary advance'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: deduction,
              decoration: const InputDecoration(
                labelText: 'Monthly deduction amount',
              ),
            ),
            TextField(
              controller: remaining,
              decoration: const InputDecoration(
                labelText: 'Remaining balance',
              ),
            ),
            TextField(
              controller: reason,
              decoration: const InputDecoration(labelText: 'Reason'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save adjustment'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final monthlyDeduction = double.tryParse(deduction.text.trim());
    final remainingBalance = double.tryParse(remaining.text.trim());
    if (monthlyDeduction == null ||
        remainingBalance == null ||
        reason.text.trim().isEmpty) {
      _message('Enter deduction, remaining balance, and reason.');
      return;
    }
    try {
      await widget.service.adjustSalaryAdvance(
        advanceId: advance.id,
        monthlyDeduction: monthlyDeduction,
        remainingBalance: remainingBalance,
        reason: reason.text.trim(),
      );
      if (!mounted) return;
      _message('Salary advance adjusted.');
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _repay(SalaryAdvanceRecord advance) async {
    final amount = TextEditingController();
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Early repayment'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Outstanding: ${_money(advance.remainingBalance)}'),
            TextField(
              controller: amount,
              decoration: const InputDecoration(labelText: 'Repayment amount'),
            ),
            TextField(
              controller: reason,
              decoration: const InputDecoration(labelText: 'Reason'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Record repayment'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final parsed = double.tryParse(amount.text.trim());
    if (parsed == null || reason.text.trim().isEmpty) {
      _message('Enter repayment amount and reason.');
      return;
    }
    try {
      await widget.service.repaySalaryAdvance(
        advanceId: advance.id,
        amount: parsed,
        reason: reason.text.trim(),
      );
      if (!mounted) return;
      _message('Early repayment recorded.');
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _showHistory(SalaryAdvanceRecord advance) async {
    try {
      final repayments = await widget.service.getSalaryAdvanceRepayments(
        advance.id,
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: AppColors.darkSurface,
        builder: (context) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Repayment history · ${advance.employeeName}',
              style: const TextStyle(
                color: AppColors.white,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 12),
            if (repayments.isEmpty)
              const Text(
                'No repayments recorded yet.',
                style: TextStyle(color: AppColors.white),
              )
            else
              for (final item in repayments)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${item.kind} · ${_money(item.deductedAmount)}',
                    style: const TextStyle(color: AppColors.white),
                  ),
                  subtitle: Text(
                    'Month ${item.payrollMonth}\n'
                    'Previous ${_money(item.previousBalance)} · remaining ${_money(item.remainingBalance)}\n'
                    'Reference ${item.payrollReference}\n'
                    '${item.transactionDate}',
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.7),
                    ),
                  ),
                ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.session.user.role != UserRole.ceoSuperAdmin) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'Director access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }
    final dashboard = _dashboard;
    final historyItems = dashboard == null
        ? const <SalaryAdvanceRecord>[]
        : dashboard.items
              .where(
                (item) =>
                    _historyEmployeeId == null ||
                    item.employeeId == _historyEmployeeId,
              )
              .toList(growable: false);
    return Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: const Text('Salary Advance Management'),
        backgroundColor: AppColors.darkSurface,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createAdvance,
        backgroundColor: AppColors.primaryPurple,
        icon: const Icon(Icons.add),
        label: const Text('New advance'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                children: [
                  if (_error != null)
                    Text(_error!, style: const TextStyle(color: Color(0xFFFF8B8B))),
                  if (dashboard != null) ...[
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      childAspectRatio: 1.7,
                      children: [
                        _metric('Total advance given', _money(dashboard.totalAdvanceGiven)),
                        _metric('Total recovered', _money(dashboard.totalAdvanceRecovered)),
                        _metric('Outstanding balance', _money(dashboard.totalOutstanding)),
                        _metric('Active advances', '${dashboard.activeAdvances}'),
                        _metric('Completed advances', '${dashboard.completedAdvances}'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      initialValue: _historyEmployeeId,
                      decoration: const InputDecoration(
                        labelText: 'Employee-wise history',
                      ),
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
                      onChanged: (value) =>
                          setState(() => _historyEmployeeId = value),
                    ),
                    const SizedBox(height: 12),
                    if (historyItems.isEmpty)
                      const Text(
                        'No salary advances yet.',
                        style: TextStyle(color: AppColors.white),
                      )
                    else
                      for (final advance in historyItems) _advanceCard(advance),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _metric(String label, String value) => Card(
    color: AppColors.darkSurface,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(color: AppColors.white.withValues(alpha: 0.7)),
          ),
          const SizedBox(height: 6),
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

  Widget _advanceCard(SalaryAdvanceRecord advance) => Card(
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
                  advance.employeeName,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Chip(label: Text(advance.status)),
            ],
          ),
          Text(
            'ID ${advance.employeeCode.isEmpty ? advance.employeeId : advance.employeeCode}',
            style: TextStyle(color: AppColors.white.withValues(alpha: 0.7)),
          ),
          const SizedBox(height: 8),
          Text('Salary ${_money(advance.monthlySalary)}', style: const TextStyle(color: AppColors.white)),
          Text('Advance ${_money(advance.totalAmount)}', style: const TextStyle(color: AppColors.white)),
          Text('Monthly deduction ${_money(advance.monthlyDeduction)}', style: const TextStyle(color: AppColors.white)),
          Text('Recovered ${_money(advance.recoveredAmount)}', style: const TextStyle(color: AppColors.white)),
          Text('Remaining ${_money(advance.remainingBalance)}', style: const TextStyle(color: AppColors.white)),
          Text('Advance date ${advance.advanceDate}', style: const TextStyle(color: AppColors.white)),
          Text('First deduction ${advance.firstDeductionMonth}', style: const TextStyle(color: AppColors.white)),
          Text(advance.reason, style: TextStyle(color: AppColors.white.withValues(alpha: 0.75))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => _showHistory(advance),
                child: const Text('Repayment history'),
              ),
              if (advance.status == 'Active') ...[
                OutlinedButton(
                  onPressed: () => _adjust(advance),
                  child: const Text('Adjust'),
                ),
                OutlinedButton(
                  onPressed: () => _repay(advance),
                  child: const Text('Early repayment'),
                ),
                OutlinedButton(
                  onPressed: () => _cancel(advance),
                  child: const Text('Cancel'),
                ),
              ],
            ],
          ),
        ],
      ),
    ),
  );
}

String _dateKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String _monthKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';
